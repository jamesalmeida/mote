import AVFoundation

/// The one audio engine Mote uses: the microphone in, and everything Mote
/// says out. Issue #10.
///
/// Both go through one engine so that, with voice processing on, the phone
/// can subtract Mote's own voice from what the microphone hears (echo
/// cancellation only works when the played-back audio passes through the
/// same voice-processing unit that records). That is what lets the person
/// talk over Mote: the microphone stays open while it speaks, and what it
/// picks up is the person, not Mote.
///
/// Voice processing is on for as long as the engine runs. It can only be
/// switched while the engine is stopped, and it needs a moment to settle
/// (`settled`), so speech in that moment isn't taken as the person.
///
/// The microphone tap is installed once per engine; who gets the sound is
/// looked up on each buffer (`onMicrophone`), so one recognizer after another
/// can listen without the microphone closing in between.
@MainActor
final class VoiceIO {
    static let shared = VoiceIO()

    enum Failure: LocalizedError {
        case noAudio(String)

        var errorDescription: String? {
            switch self {
            case .noAudio(let detail): detail
            }
        }
    }

    /// The format Mote's own voice is played in: the server's neural voice
    /// sends 24 kHz mono, and the phone's voice is converted to it.
    let voiceFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: MoteBackend.speechSampleRate, channels: 1, interleaved: false)!

    private(set) var engine: AVAudioEngine
    /// Always attached to `engine`: a node asked for its clock before it is
    /// attached throws, which is a crash.
    private(set) var player: AVAudioPlayerNode
    private(set) var isRunning = false
    /// Whether voice processing came on. Without it the microphone hears
    /// Mote's own voice, so nobody may talk over Mote.
    private(set) var echoCancelled = false
    /// When the engine last started; echo cancellation needs a moment after that.
    private(set) var startedAt: ContinuousClock.Instant?

    /// Microphone sound, on the audio thread. Set by whoever is listening.
    nonisolated let microphone = MicrophoneTap()
    /// Output loudness (0...1) while Mote speaks, on the main actor.
    var onOutputLevel: ((Double) -> Void)?
    /// Told when the audio setup changed (headphones, a call, a broadcast)
    /// and the engine was rebuilt. Anything scheduled on the old player is
    /// gone, and the microphone may have a new format.
    func whenRebuilt(_ action: @escaping @MainActor () -> Void) {
        rebuiltActions.append(action)
    }
    private var rebuiltActions: [@MainActor () -> Void] = []

    private var tapsInstalled = false

    private init() {
        (engine, player) = Self.makeEngine()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            let changed = (note.object as AnyObject?).map(ObjectIdentifier.init)
            Task { @MainActor in self?.configurationChanged(changed) }
        }
    }

    /// Starts the engine, with voice processing, if it isn't running.
    func start() throws {
        if isRunning, engine.isRunning { return }
        try AudioRoute.enterConversation()
        if !tapsInstalled { try build() }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            throw Failure.noAudio("Audio failed to start: \(error.localizedDescription)")
        }
        player.play()
        isRunning = true
        startedAt = .now
    }

    /// Kept running between uses: for a whole conversation, and while the
    /// screen is shared (the app is in the background then, where iOS lets
    /// audio continue but not start).
    var heldOpen = false

    /// Done with it for now. Stops unless it is being held open.
    func release() {
        guard !heldOpen else { return }
        stop()
    }

    /// Stops everything and lets the session go, so the microphone indicator clears.
    func stop() {
        guard isRunning || engine.isRunning else { return }
        player.stop()
        engine.stop()
        isRunning = false
        startedAt = nil
        AudioRoute.leaveConversation()
    }

    /// Whether echo cancellation has had time to settle since the engine
    /// started. Before that, Mote's own voice can leak into the microphone.
    func settled(now: ContinuousClock.Instant = .now) -> Bool {
        guard let startedAt else { return false }
        return now - startedAt > .milliseconds(400)
    }

    private func build() throws {
        let input = engine.inputNode
        do {
            // Echo cancellation and noise suppression for the microphone, with
            // the player as its reference. Must be set before the engine starts.
            try input.setVoiceProcessingEnabled(true)
            // Other apps' sound isn't pushed down while the microphone listens.
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
            echoCancelled = true
        } catch {
            // Mote still listens and speaks, just not both at once.
            echoCancelled = false
            Breadcrumbs.shared.note("audio: no voice processing (\(error.localizedDescription)); no talking over Mote")
        }

        let micFormat = input.outputFormat(forBus: 0)
        guard micFormat.sampleRate > 0, micFormat.channelCount > 0 else {
            throw Failure.noAudio("The microphone isn't ready yet.")
        }
        let microphone = microphone
        input.installTap(onBus: 0, bufferSize: 2048, format: micFormat) { buffer, _ in
            microphone.deliver(buffer)
        }

        engine.connect(player, to: engine.mainMixerNode, format: voiceFormat)
        let report = { [weak self] (level: Double) in Task { @MainActor in self?.onOutputLevel?(level) } }
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            report(AudioLevel.level(of: buffer))
        }
        tapsInstalled = true
    }

    private static func makeEngine() -> (AVAudioEngine, AVAudioPlayerNode) {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        return (engine, player)
    }

    /// The route changed under the engine. Its formats are stale, and
    /// installing a tap with a stale format is a crash, so start over with a
    /// new engine and pick up where things were.
    private func configurationChanged(_ changed: ObjectIdentifier?) {
        guard changed == ObjectIdentifier(engine) else { return }
        let wasRunning = isRunning
        Breadcrumbs.shared.note("audio: the setup changed, rebuilding")
        engine.stop()
        (engine, player) = Self.makeEngine()
        tapsInstalled = false
        isRunning = false
        rebuiltActions.forEach { $0() }
        guard wasRunning else { return }
        do {
            try start()
        } catch {
            Breadcrumbs.shared.note("audio: couldn't restart (\(error.localizedDescription))")
        }
    }
}

/// Hands microphone buffers to whoever is listening, on the audio thread.
final class MicrophoneTap: @unchecked Sendable {
    private let lock = NSLock()
    private var receiver: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private var off = false

    /// The person turned the microphone off (the `microphone` setting): its
    /// sound goes nowhere, for every way Mote listens, until it is on again.
    var muted: Bool {
        get { lock.withLock { off } }
        set { lock.withLock { off = newValue } }
    }

    /// Set to start receiving, nil to stop.
    func listen(_ receiver: (@Sendable (AVAudioPCMBuffer) -> Void)?) {
        lock.withLock { self.receiver = receiver }
    }

    func deliver(_ buffer: AVAudioPCMBuffer) {
        let receiver = lock.withLock { off ? nil : self.receiver }
        receiver?(buffer)
    }
}

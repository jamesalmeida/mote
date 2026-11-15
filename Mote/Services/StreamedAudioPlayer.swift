import AVFoundation

/// Plays PCM audio as it arrives from the network, so a sentence starts
/// sounding before all of it has been downloaded.
///
/// Samples are scheduled back to back on one player node; `drain()` waits for
/// what has been scheduled to finish sounding. Progress is read from the
/// player's clock rather than per-buffer callbacks, so a route change or a
/// stopped engine can never leave a caller waiting forever.
@MainActor
final class StreamedAudioPlayer {
    enum Failure: Error {
        /// There is nowhere for sound to go right now.
        case noOutput
    }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var chunker = PCMChunker()
    private var queue = PlaybackQueue()
    private var running = false
    private var tapInstalled = false

    /// Keep the engine running between replies instead of starting it for
    /// each one. Set while the app is being talked to from the background,
    /// where iOS won't let audio start, only continue.
    var staysRunning = false

    /// Called on the main actor with the output loudness (0...1) while playing.
    var onLevel: ((Double) -> Void)?

    init(sampleRate: Double) {
        format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
        engine.attach(node)
        // Held open, the engine has to come straight back after the audio
        // setup changes; waiting for the next reply would mean starting it
        // from the background, which iOS may refuse.
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.resumeIfHeldOpen() }
        }
    }

    private func resumeIfHeldOpen() {
        guard staysRunning, running, !engine.isRunning else { return }
        do {
            try engine.start()
            Breadcrumbs.shared.note("speaker: restarted after the audio setup changed")
        } catch {
            Breadcrumbs.shared.note("speaker: couldn't restart (\(error.localizedDescription))")
        }
    }

    /// Adds raw 16-bit little-endian mono PCM to the end of what is playing.
    /// Starts the engine on first use. Throws if audio can't start.
    func schedule(_ data: Data) throws {
        let samples = chunker.push(data)
        guard !samples.isEmpty else { return }
        try startIfNeeded()
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            buffer.floatChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }
        node.scheduleBuffer(buffer)
        queue.queue(seconds: Double(samples.count) / format.sampleRate, playerTime: playerTime ?? 0)
    }

    /// Marks the end of one piece of audio: a stray half sample must not shift
    /// every sample of the next piece.
    func endOfPiece() {
        chunker = PCMChunker()
    }

    /// Returns when everything scheduled has been heard, or playback stopped.
    func drain() async {
        // Never longer than the audio itself plus a margin, whatever the clock says.
        let limit = ContinuousClock.now + .seconds(queue.remaining(playerTime: playerTime ?? 0) + 3)
        while running, !Task.isCancelled, ContinuousClock.now < limit {
            guard engine.isRunning, let remaining = remainingSeconds, remaining > 0 else { return }
            try? await Task.sleep(for: .milliseconds(min(Int(remaining * 1_000) + 20, 100)))
        }
    }

    /// Starts the engine now, with nothing to play yet.
    func warmUp() throws {
        try startIfNeeded()
    }

    /// Cuts the sound off and forgets anything scheduled.
    func stop() {
        guard running else { return }
        if staysRunning {
            // Silence the player but leave the engine going.
            node.stop()
            queue = PlaybackQueue()
            chunker = PCMChunker()
            onLevel?(0)
            return
        }
        running = false
        node.stop()
        if tapInstalled {
            engine.mainMixerNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        engine.stop()
        queue = PlaybackQueue()
        chunker = PCMChunker()
        onLevel?(0)
    }

    /// Seconds of scheduled audio not yet played, or nil if nothing is rendering.
    private var remainingSeconds: Double? {
        guard engine.isRunning else { return nil }
        // No clock yet means the first buffers haven't reached the hardware.
        guard let playerTime else { return queue.endsAt > 0 ? 0.05 : 0 }
        return queue.remaining(playerTime: playerTime)
    }

    /// The player time at which audio queued now would start to sound.
    var nextStart: Double {
        max(queue.endsAt, playerTime ?? 0)
    }

    /// Where the player is on its own timeline, in seconds. Nil until sound is rendering.
    var playerTime: Double? {
        guard let renderTime = node.lastRenderTime, renderTime.isSampleTimeValid,
              let time = node.playerTime(forNodeTime: renderTime)
        else { return nil }
        return Double(time.sampleTime) / time.sampleRate
    }

    private func startIfNeeded() throws {
        guard !running else {
            // A route change (headphones in or out) stops the engine; pick up where it left off.
            if !engine.isRunning { try engine.start() }
            if !node.isPlaying { node.play() }
            return
        }
        // The output can be missing for a moment while the audio route is
        // changing (a call ending, headphones connecting). Starting the engine
        // then is a crash, not an error, so check first; the caller falls back
        // to the phone's own voice.
        let hardware = engine.outputNode.outputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0 else { throw Failure.noOutput }

        let mixer = engine.mainMixerNode
        // Connected afresh each time: the route may have changed since last time.
        engine.connect(node, to: mixer, format: format)
        let onLevel = onLevel
        mixer.installTap(onBus: 0, bufferSize: 1_024, format: nil) { buffer, _ in
            let level = AudioLevel.level(of: buffer)
            Task { @MainActor in onLevel?(level) }
        }
        tapInstalled = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            mixer.removeTap(onBus: 0)
            tapInstalled = false
            throw error
        }
        node.play()
        running = true
    }
}

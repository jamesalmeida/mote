import AVFoundation
import Foundation
import Observation
import os

/// The voice loop: listen → think → speak → listen again.
///
/// The orb is the only UI, so this class owns the phase the orb shows and
/// turns every failure into something Mote says out loud. Nothing here knows
/// which model answers; that is decided on the server.
@MainActor
@Observable
final class Conversation {
    private(set) var phase: OrbPhase = .idle {
        didSet {
            // Loudness belongs to listening and speaking; don't carry it across.
            if phase != oldValue { level.reset() }
            if phase != .listening { heardSoFar = "" }
        }
    }
    /// How loud the person (while listening) or Mote (while speaking) is; the orb moves with it.
    let level = AudioLevel()
    /// True while Mote is being talked to from other apps: the person is
    /// sharing their screen, the app is minimized, and it listens continuously.
    private(set) var companion = false
    /// The words recognized so far in the turn being listened to.
    private(set) var heardSoFar = ""
    /// Mote's own words, for captions: the sentence it is saying right now, or,
    /// when it isn't speaking aloud, the reply so far. Empty when there is nothing to show.
    private(set) var saying = ""
    @ObservationIgnored private var sayingFade: Task<Void, Never>?
    /// The last thing that went wrong, for Safe Mode. Cleared by a good turn.
    private(set) var lastProblem: String?
    /// `provider:model` that produced the most recent reply.
    private(set) var lastModel: String?
    /// What Mote last said, for Safe Mode's typing fallback (where there may be no sound).
    private(set) var lastReply: String?
    /// How the last reply was spoken: which kind of voice, how soon, and what went wrong if anything.
    private(set) var lastVoice: SpeechVoice.Summary?
    /// How long the last turn took to produce its first words, for comparing models.
    private(set) var lastAnswerTime: Duration?

    /// Where the person's `handsFree` and `speakReplies` choices are read from.
    @ObservationIgnored private let settings: CanvasStore
    @ObservationIgnored private let listener = SpeechListener()
    @ObservationIgnored private let voice = SpeechVoice()
    @ObservationIgnored private let backend = MoteBackend()
    @ObservationIgnored private var turn: Task<Void, Never>?
    @ObservationIgnored private var silenceTimer: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "com.gsv.mote", category: "conversation")

    /// How long a pause ends the person's turn once they have said something.
    private static let endOfSpeechPause: Duration = .milliseconds(1_700)
    /// How long to wait for a first word before giving up and going quiet.
    private static let noSpeechTimeout: Duration = .seconds(8)
    /// Alongside another app there is no giving up; this is only how often a
    /// silent recognizer is replaced with a fresh one.
    private static let companionQuiet: Duration = .seconds(90)

    init(settings: CanvasStore) {
        self.settings = settings
        voice.usesNeuralVoice = { [settings] in settings.usesNeuralVoice }
        voice.onLevel = { [level] in level.set($0) }
        // The orb says "speaking" when sound starts, not while the voice is
        // still being fetched: a silent orb labelled Speaking looks broken.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let ended = raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .ended
            Task { @MainActor in
                guard let self, self.companion else { return }
                Breadcrumbs.shared.note(ended ? "audio: interruption over" : "audio: interrupted by something else")
                if ended { self.audioReturned() }
            }
        }
        listener.onMicrophoneLost = { [weak self] in self?.audioReturned() }
        voice.onSentence = { [weak self] sentence in
            self?.saying = sentence ?? ""
        }
        voice.onSound = { [weak self] in
            guard let self, self.phase == .thinking else { return }
            self.phase = .speaking
        }
        listener.onLevel = { [level] in level.set($0) }
    }

    /// The one gesture. What a tap means depends on what Mote is doing.
    func orbTapped() {
        switch phase {
        case .idle:
            start { await $0.listenAndAnswer() }
        case .listening:
            // "I'm done talking": send what was heard now instead of waiting for a pause.
            silenceTimer?.cancel()
            Task { await finishListening() }
        case .preparing, .thinking:
            // Tap to call it off.
            turn?.cancel()
        case .speaking:
            // Interrupt, and listen straight away.
            voice.stop()
            start { await $0.listenAndAnswer() }
        }
    }

    /// Stops everything, e.g. when the app leaves the foreground.
    func standDown() {
        sayingFade?.cancel()
        saying = ""
        turn?.cancel()
        silenceTimer?.cancel()
        voice.stop()
        Task {
            await listener.cancel()
            phase = .idle
        }
    }

    /// A turn from text instead of speech: the typing field, or a shortcut
    /// button. Interrupts whatever Mote was doing. Doesn't open the microphone
    /// afterwards, since the person chose not to speak.
    ///
    /// `images` are JPEGs (see `ImagePrep`) to send along with the words.
    func say(_ text: String, images: [Data] = []) {
        voice.stop()
        silenceTimer?.cancel()
        start { conversation in
            await conversation.listener.cancel()
            await conversation.answer(text, images: images)
        }
    }

    #if DEBUG
    /// Simulator hook for looking at one orb phase: the simulator has no
    /// speech model, so listening can't be reached there any other way.
    func debugShow(_ phase: OrbPhase, heard: String, level: Double) {
        self.phase = phase
        heardSoFar = heard
        self.level.set(level)
    }
    #endif

    /// For a "start listening" button the person asked for.
    func startListeningIfIdle() {
        if phase == .idle { orbTapped() }
    }

    /// Replaces whatever Mote was doing with `work`. The old turn is cancelled
    /// and allowed to finish unwinding first, so its cleanup can never land
    /// after the new turn has started and leave the orb showing the wrong phase.
    private func start(_ work: @escaping @MainActor (Conversation) async -> Void) {
        let previous = turn
        previous?.cancel()
        turn = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await work(self)
        }
    }

    // MARK: Listening

    @ObservationIgnored private var heard: CheckedContinuation<String, Never>?

    /// The hands-free loop: listen, answer, and keep going until the person
    /// stops talking, turns hands-free off, or something goes wrong.
    private func listenAndAnswer() async {
        var failures = 0
        while !Task.isCancelled {
            // Not `.listening` yet: the microphone isn't open until start() returns.
            phase = .preparing
            do {
                try await listener.start()
            } catch {
                await report(error)
                // Minimized, nobody can tap the orb to try again, so try a few times before giving up.
                failures += 1
                guard companion, failures < 3, !Task.isCancelled else { return }
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            guard !Task.isCancelled else {
                await listener.cancel()
                phase = .idle
                return
            }
            phase = .listening

            let text = await waitForSpeech()
            guard !Task.isCancelled else {
                await listener.cancel()
                phase = .idle
                return
            }
            guard !text.isEmpty else {
                // Nothing said. Alongside another app, keep listening: there
                // is no orb in reach to start again. Otherwise go quiet rather than nag.
                if companion { continue }
                phase = .idle
                return
            }
            let finished = await answer(text)
            if finished { failures = 0 }
            guard !Task.isCancelled else { return }
            if companion { continue }
            guard finished, settings.flag("handsFree", default: true) else { return }
        }
    }

    // MARK: Alongside another app

    /// Starts or ends the mode Mote is in while the person shares their
    /// screen: listening and answering continuously, with the app minimized.
    func setCompanion(_ on: Bool) {
        guard on != companion else { return }
        companion = on
        voice.stop()
        silenceTimer?.cancel()
        if on {
            start { conversation in
                // Let go of the turn-by-turn microphone first; the held-open session replaces it.
                Breadcrumbs.shared.note("screen sharing on: listening from other apps")
                await conversation.listener.cancel()
                // A new engine: this one last saw the microphone under a different audio setup.
                conversation.listener.closeMicrophone(fresh: true)
                conversation.listener.staysOpen = true
                do {
                    try AudioRoute.enterContinuous()
                } catch {
                    Breadcrumbs.shared.note("audio: couldn't hold a session open (\(error.localizedDescription))")
                }
                // Both halves start now, while Mote is on screen. From the
                // background iOS lets audio continue but not begin.
                conversation.voice.holdOpen(true)
                await conversation.listenAndAnswer()
            }
        } else {
            start { conversation in
                Breadcrumbs.shared.note("screen sharing off")
                conversation.listener.staysOpen = false
                await conversation.listener.cancel()
                conversation.voice.holdOpen(false)
                conversation.listener.closeMicrophone(fresh: true)
                AudioRoute.leaveContinuous()
                conversation.phase = .idle
            }
        }
    }

    /// A phone call or an alarm took the audio away. When it comes back,
    /// start listening again; minimized, nothing else would.
    private func audioReturned() {
        guard companion else { return }
        Breadcrumbs.shared.note("audio: starting over")
        voice.stop()
        silenceTimer?.cancel()
        start { conversation in
            await conversation.listener.cancel()
            conversation.listener.closeMicrophone(fresh: true)
            do {
                try AudioRoute.enterContinuous()
            } catch {
                Breadcrumbs.shared.note("audio: couldn't take the session back (\(error.localizedDescription))")
            }
            conversation.voice.holdOpen(true)
            await conversation.listenAndAnswer()
        }
    }

    /// Resolves with what was heard when the person pauses, taps, or never speaks.
    private func waitForSpeech() async -> String {
        listener.onTextChange = { [weak self] text in
            guard let self, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            self.heardSoFar = text
            self.restartSilenceTimer(after: Self.endOfSpeechPause)
        }
        restartSilenceTimer(after: companion ? Self.companionQuiet : Self.noSpeechTimeout)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                heard = continuation
            }
        } onCancel: {
            Task { @MainActor in self.resolveHeard("") }
        }
    }

    private func restartSilenceTimer(after pause: Duration) {
        silenceTimer?.cancel()
        silenceTimer = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            await self?.finishListening()
        }
    }

    private func finishListening() async {
        guard heard != nil else { return }
        silenceTimer?.cancel()
        listener.onTextChange = nil
        resolveHeard(await listener.stop())
    }

    private func resolveHeard(_ text: String) {
        heard?.resume(returning: text)
        heard = nil
    }

    // MARK: Answering

    /// Sends `text`, speaks the reply as it arrives, and leaves Mote idle.
    /// Returns whether the turn completed, so the hands-free loop knows
    /// whether to listen again.
    @discardableResult
    private func answer(_ text: String, images: [Data] = []) async -> Bool {
        phase = .thinking
        lastReply = nil
        sayingFade?.cancel()
        saying = ""
        log.debug("heard: \(text, privacy: .public)")

        // Alongside another app the answer can only be heard, whatever the setting says.
        let aloud = companion || settings.flag("speakReplies", default: true)
        let asked = ContinuousClock.now
        var reply = ""
        var sentences = SentenceSplitter()
        var firstWords: Duration?

        func say(_ chunk: String) {
            guard aloud else { return }
            voice.enqueue(chunk)
        }

        // A broadcast that has gone is only declared over once this turn has been
        // answered and spoken: leaving the mode any sooner would cut the answer off.
        var broadcastGone = false
        defer { if broadcastGone { Task { await ScreenShare.shared.confirm() } } }

        do {
            // Pictures go up first; the turn then names them.
            var attachments: [String] = []
            for image in images {
                attachments.append(try await backend.upload(image))
            }
            // While they are sharing their screen, what it shows right now goes with the question.
            var showsScreen = false
            var sharing = ScreenShare.shared.isActive
            if companion {
                Breadcrumbs.shared.note("heard: \(text.prefix(60))")
                if let frame = await ScreenShare.shared.latestFrame() {
                    attachments.append(frame)
                    showsScreen = true
                } else {
                    // No picture: either it was slow, or the broadcast is gone and Mote should offer to start it again.
                    sharing = await ScreenShare.shared.isAlive()
                }
                Breadcrumbs.shared.note(
                    showsScreen ? "screen: picture arrived"
                        : sharing ? "screen: no picture in time, asking without it"
                        : "screen: the broadcast isn't answering, asking without it"
                )
            }
            broadcastGone = companion && !sharing
            for try await event in backend.turn(text, attachments: attachments, showsScreen: showsScreen, sharing: sharing, can: Vocabulary.capability) {
                switch event {
                case .text(let piece):
                    if firstWords == nil { firstWords = ContinuousClock.now - asked }
                    reply += piece
                    lastReply = reply
                    // With speech off, the caption is the only place the answer appears.
                    if !aloud { saying = reply.trimmingCharacters(in: .whitespacesAndNewlines) }
                    // Start talking at the first whole sentence instead of waiting for the end.
                    sentences.push(piece).forEach(say)
                case .done(let model):
                    lastModel = model
                }
            }
            sentences.finish().map(say)
        } catch {
            voice.stop()
            if error is CancellationError || Task.isCancelled {
                phase = .idle
            } else {
                await report(error)
            }
            return false
        }

        lastReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        lastAnswerTime = firstWords
        lastProblem = nil
        log.debug("reply (\(self.lastModel ?? "?", privacy: .public)): \(self.lastReply ?? "", privacy: .public)")

        if companion { Breadcrumbs.shared.note("reply: \(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))") }
        await voice.finish()
        if companion {
            let after = voice.summary?.soundAfter.map { "sound after \($0.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))" }
            Breadcrumbs.shared.note("spoken: \(after ?? "no sound started")")
        }
        if aloud {
            lastVoice = voice.summary
        } else {
            leaveCaptionUp(for: Self.readingTime(for: saying))
        }
        phase = .idle
        return !Task.isCancelled
    }

    /// Takes a silent reply's caption down once there has been time to read it.
    private func leaveCaptionUp(for time: Duration) {
        sayingFade?.cancel()
        sayingFade = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled else { return }
            self?.saying = ""
        }
    }

    /// Long enough to read `text` at an unhurried pace: never under six
    /// seconds, never over a minute.
    static func readingTime(for text: String) -> Duration {
        let words = text.split(whereSeparator: \.isWhitespace).count
        return .seconds(min(max(Double(words) * 0.45, 6), 60))
    }

    /// There is no screen to put an error on, so Mote says it. The exact
    /// problem is kept for Safe Mode.
    private func report(_ error: Error) async {
        let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        lastProblem = detail
        Breadcrumbs.shared.note("problem: \(detail)")
        log.error("problem: \(detail, privacy: .public)")
        guard !Task.isCancelled else {
            phase = .idle
            return
        }
        phase = .thinking
        await voice.speak(Self.spokenLine(for: error))
        phase = .idle
    }

    private static func spokenLine(for error: Error) -> String {
        switch error {
        case SpeechListener.Failure.permissionDenied:
            "I can't hear you yet. Turn on Microphone and Speech Recognition for Mote in Settings, then tap me again."
        case SpeechListener.Failure.localeNotSupported:
            "I can't understand speech in this language on this device yet."
        case SpeechListener.Failure.assetUnavailable:
            "I couldn't download what I need to understand speech. Try again on Wi-Fi."
        case is SpeechListener.Failure:
            "I couldn't start the microphone. Tap me to try again."
        case MoteBackend.Failure.offline:
            "I can't reach my server right now. Check your connection and tap me to try again."
        case MoteBackend.Failure.rateLimited:
            "That's a lot at once. Give me a moment, then try again."
        default:
            "Something went wrong on my side. Tap me to try again."
        }
    }
}

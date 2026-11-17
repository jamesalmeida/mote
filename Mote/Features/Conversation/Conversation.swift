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
    /// While Mote answers, how long the microphone waits for the person before
    /// starting a fresh recognizer (it keeps listening either way).
    private static let whileAnswering: Duration = .seconds(45)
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
            guard let self else { return }
            // When the voice has said all it was given and the rest of the
            // answer came as text, the text takes over the caption.
            if sentence == nil, !self.shownAsText.isEmpty {
                self.saying = self.textCaption
            } else {
                self.saying = sentence ?? ""
            }
        }
        voice.onSound = { [weak self] in
            guard let self, self.phase == .thinking else { return }
            self.phase = .speaking
        }
        listener.onLevel = { [level] in level.set($0) }
        // Muting mid-answer: the sound goes off at once, what was already
        // made into speech plays out silently with its captions, and the rest
        // of the answer comes as text. Unmuting: the voice takes over from the
        // next sentence. Speech is only made while it can be heard (issue #8).
        settings.whenSettingChanges { [weak self] key, value in
            guard let self else { return }
            switch key {
            case "speakReplies": self.voice.muted = !self.speaksAloud
            case "microphone": VoiceIO.shared.microphone.muted = value == .bool(false)
            default: break
            }
        }
        VoiceIO.shared.microphone.muted = !settings.flag("microphone", default: true)
    }

    /// The sentences of the current answer that came as text rather than speech.
    @ObservationIgnored private var shownAsText: [String] = []
    private var textCaption: String { shownAsText.joined(separator: " ") }

    /// Whether replies can be heard. Alongside another app (screen sharing)
    /// the answer can only be heard, whatever the setting says.
    private var speaksAloud: Bool {
        companion || settings.flag("speakReplies", default: true)
    }

    /// The one gesture. What a tap means depends on what Mote is doing.
    func orbTapped() {
        // On a live call, the orb hangs up.
        if call != nil {
            endCall()
            return
        }
        switch phase {
        case .idle:
            if settings.setting("voiceMode")?.value.stringValue ?? "standard" != "standard" {
                startCall()
            } else {
                beginConversation()
            }
        case .listening:
            if heardSoFar.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && reply == nil {
                // Nothing said and nothing being answered: the conversation is over.
                endConversation()
            } else {
                // "I'm done talking": send what was heard now instead of waiting for a pause.
                silenceTimer?.cancel()
                Task { await finishListening() }
            }
        case .preparing:
            endConversation()
        case .thinking, .speaking:
            // Call the answer off; the microphone is still open, so they can just talk.
            interruptReply()
        }
    }

    /// Stops everything, e.g. when the app leaves the foreground.
    func standDown() {
        endCall()
        endConversation()
    }

    // MARK: A live call

    /// A speech-to-speech call (the `voiceMode` setting; issue #10, part C).
    @ObservationIgnored private var call: RealtimeCall?

    private func startCall() {
        let call = RealtimeCall()
        self.call = call
        phase = .preparing
        call.onState = { [weak self] state in
            guard let self, self.call === call else { return }
            switch state {
            case .connecting: self.phase = .preparing
            case .listening: self.phase = .listening
            case .thinking: self.phase = .thinking
            case .speaking: if self.phase != .speaking { self.phase = .speaking }
            }
        }
        call.onCaption = { [weak self] words in self?.saying = words }
        call.onLevel = { [level] in level.set($0) }
        call.onEnded = { [weak self] reason in
            guard let self, self.call === call else { return }
            self.lastProblem = reason
            self.call = nil
            self.phase = .idle
        }
        Task {
            do {
                try await call.start()
            } catch {
                guard self.call === call else { return }
                self.call = nil
                call.end()
                await report(error)
            }
        }
    }

    /// Hangs up a live call, if there is one.
    func endCall() {
        guard let call else { return }
        self.call = nil
        call.end()
        saying = ""
        phase = .idle
    }

    /// A turn from text instead of speech: the typing field, or a shortcut
    /// button. Replaces anything being answered. In a conversation the
    /// microphone stays open; otherwise it isn't opened, since the person
    /// chose not to speak.
    ///
    /// `images` are JPEGs (see `ImagePrep`) to send along with the words.
    func say(_ text: String, images: [Data] = []) {
        if let call, images.isEmpty {
            call.say(text)
            return
        }
        if inConversation {
            interruptReply()
            sendReply(text, images: images)
            return
        }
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

    // MARK: The conversation

    /// True from the first tap until the conversation ends: the microphone is
    /// open the whole time, including while Mote thinks and speaks, so the
    /// person can talk over it (issue #10).
    private(set) var inConversation = false
    /// The answer being worked on or spoken, if any. Runs alongside listening.
    @ObservationIgnored private var reply: Task<Void, Never>?
    /// What that answer was asked, so that words said while it is still
    /// being thought about can be sent together with it as a correction.
    @ObservationIgnored private var asked: String?
    /// Set when the person spoke up while an answer was still being thought
    /// about: their next words go with it.
    @ObservationIgnored private var correcting: String?
    @ObservationIgnored private var heard: CheckedContinuation<String, Never>?

    private func beginConversation() {
        start { await $0.converse() }
    }

    /// Ends the conversation: the answer, the voice and the microphone.
    func endConversation() {
        sayingFade?.cancel()
        saying = ""
        turn?.cancel()
        interruptReply()
        silenceTimer?.cancel()
        voice.stop()
        Task {
            await listener.cancel()
            phase = .idle
        }
    }

    /// Stops the answer in progress, if any, and goes back to listening.
    private func interruptReply() {
        guard let reply else { return }
        reply.cancel()
        self.reply = nil
        voice.stop()
        if inConversation { phase = .listening }
    }

    /// The conversation: listen, answer while still listening, and keep going
    /// until the person goes quiet, taps the orb with nothing to say, or the
    /// app leaves the foreground. Alongside another app (screen sharing) it
    /// never ends by itself.
    private func converse() async {
        inConversation = true
        VoiceIO.shared.heldOpen = true
        listener.staysOpen = true
        if companion { voice.warmUp() }
        defer {
            inConversation = false
            reply?.cancel()
            reply = nil
            correcting = nil
            listener.staysOpen = false
            VoiceIO.shared.heldOpen = false
            VoiceIO.shared.release()
        }
        var failures = 0
        while !Task.isCancelled {
            // Not `.listening` yet: the microphone isn't open until start() returns.
            if reply == nil { phase = .preparing }
            do {
                try await listener.start()
                failures = 0
            } catch {
                await report(error)
                // Minimized, nobody can tap the orb to try again, so try a few times before giving up.
                failures += 1
                guard companion, failures < 3, !Task.isCancelled else { break }
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            guard !Task.isCancelled else { break }
            if reply == nil { phase = .listening }

            let words = await waitForSpeech()
            guard !Task.isCancelled else { break }
            guard !words.isEmpty else {
                // Quiet. While an answer is still going, keep listening for
                // the person to cut in; alongside another app, always keep
                // listening. Otherwise the conversation is over.
                if reply != nil || companion { continue }
                break
            }
            let text = correcting.map { "\($0) … \(words)" } ?? words
            correcting = nil
            sendReply(text)
            // With hands-free off, one answer and done (it can still be talked over).
            if !companion, !settings.flag("handsFree", default: true) {
                await reply?.value
                break
            }
        }
        await listener.cancel()
        phase = .idle
    }

    /// Starts answering `text` while the conversation keeps listening.
    private func sendReply(_ text: String, images: [Data] = []) {
        asked = text
        let task = Task { [weak self] in
            guard let self else { return }
            await self.answer(text, images: images)
        }
        reply = task
        Task { [weak self] in
            await task.value
            guard let self, self.reply == task else { return }
            self.reply = nil
            // Answered and quiet: give them a moment, then the conversation ends by itself.
            if self.inConversation, self.heard != nil, self.heardSoFar.isEmpty {
                self.restartSilenceTimer(after: self.companion ? Self.companionQuiet : Self.noSpeechTimeout)
            }
        }
    }

    // MARK: Alongside another app

    /// Starts or ends the mode Mote is in while the person shares their
    /// screen: the conversation, held open in the background, with what is on
    /// the screen sent with each question.
    func setCompanion(_ on: Bool) {
        guard on != companion else { return }
        companion = on
        if on {
            Breadcrumbs.shared.note("screen sharing on: listening from other apps")
            interruptReply()
            beginConversation()
        } else {
            Breadcrumbs.shared.note("screen sharing off")
            endConversation()
        }
    }

    /// A phone call or an alarm took the audio away. When it comes back,
    /// start listening again; minimized, nothing else would.
    private func audioReturned() {
        guard companion else { return }
        Breadcrumbs.shared.note("audio: starting over")
        interruptReply()
        beginConversation()
    }

    /// Resolves with what was heard when the person pauses, taps, or never
    /// speaks. While an answer is going, their first words interrupt it.
    private func waitForSpeech() async -> String {
        listener.onTextChange = { [weak self] text in
            guard let self, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if self.reply != nil {
                // Talking over Mote: only once it is clearly the person (see
                // `BargeIn`), and only where Mote's own voice is being taken
                // out of the microphone.
                guard VoiceIO.shared.echoCancelled,
                      BargeIn.counts(text, saying: self.saying, settled: VoiceIO.shared.settled())
                else { return }
                if self.phase == .thinking || self.phase == .preparing { self.correcting = self.asked }
                Breadcrumbs.shared.note("talked over Mote")
                self.interruptReply()
            }
            if self.phase != .listening { self.phase = .listening }
            self.heardSoFar = text
            self.restartSilenceTimer(after: Self.endOfSpeechPause)
        }
        // Mote may talk for a while; don't give up on the person meanwhile.
        let quiet: Duration = companion ? Self.companionQuiet : reply != nil ? Self.whileAnswering : Self.noSpeechTimeout
        restartSilenceTimer(after: quiet)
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

    /// Where the orb goes when an answer is done: back to listening in a conversation, otherwise to rest.
    private func settle() {
        phase = inConversation ? .listening : .idle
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

        // Each sentence is spoken or shown as it arrives, by whether speech is
        // on at that moment (see `speaksAloud`, and `whenSettingChanges` above).
        voice.muted = false
        shownAsText = []
        let asked = ContinuousClock.now
        var reply = ""
        var sentences = SentenceSplitter()
        var firstWords: Duration?

        func say(_ chunk: String) {
            if speaksAloud {
                voice.enqueue(chunk)
            } else {
                shownAsText.append(chunk.trimmingCharacters(in: .whitespacesAndNewlines))
                // While muted speech is still playing out, its captions keep the stage.
                if !voice.isSpeaking { saying = textCaption }
            }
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
                if !inConversation { phase = .idle }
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
        lastVoice = voice.summary
        // An answer that ended as text stays up long enough to read.
        if !shownAsText.isEmpty {
            saying = textCaption
            leaveCaptionUp(for: Self.readingTime(for: textCaption))
        }
        if !Task.isCancelled { settle() }
        return !Task.isCancelled
    }

    /// Takes a text answer's caption down once there has been time to read it.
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
            if !inConversation { phase = .idle }
            return
        }
        phase = .thinking
        await voice.speak(Self.spokenLine(for: error))
        settle()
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

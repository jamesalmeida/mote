import AVFoundation

/// Plays Mote's voice through `VoiceIO`'s player, as it arrives, so a
/// sentence starts sounding before all of it has been downloaded. Both the
/// server's neural voice (16-bit PCM over the network) and the phone's own
/// voice (rendered to buffers) come through here, so both are in the
/// microphone's echo reference and the person can talk over either.
///
/// Samples are scheduled back to back; `drain()` waits for what has been
/// scheduled to finish sounding. Progress is read from the player's clock
/// rather than per-buffer callbacks, so a route change or a stopped engine
/// can never leave a caller waiting forever.
@MainActor
final class StreamedAudioPlayer {
    private var io: VoiceIO { .shared }
    private var chunker = PCMChunker()
    private var queue = PlaybackQueue()
    private var rampUp: Task<Void, Never>?

    /// Plays on, silently: the words keep their timing, so captions follow
    /// them and turning the sound back on picks up mid-sentence (issue #8).
    var muted = false {
        didSet { io.player.volume = muted ? 0 : 1 }
    }

    /// Called on the main actor with the output loudness (0...1) while playing.
    var onLevel: ((Double) -> Void)? {
        didSet { io.onOutputLevel = onLevel }
    }

    init() {
        // A rebuilt engine has a new player with an empty timeline.
        io.whenRebuilt { [weak self] in
            guard let self else { return }
            self.queue = PlaybackQueue()
            self.chunker = PCMChunker()
            self.io.player.volume = self.muted ? 0 : 1
        }
    }

    /// Adds raw 16-bit little-endian mono PCM to the end of what is playing.
    /// Starts the audio on first use. Throws if it can't start.
    func schedule(_ data: Data) throws {
        let samples = chunker.push(data)
        guard !samples.isEmpty else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: io.voiceFormat, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            buffer.floatChannelData![0].update(from: source.baseAddress!, count: samples.count)
        }
        try schedule(buffer)
    }

    /// Adds a buffer already in `VoiceIO.voiceFormat`.
    func schedule(_ buffer: AVAudioPCMBuffer) throws {
        guard buffer.frameLength > 0 else { return }
        try startIfNeeded()
        io.player.scheduleBuffer(buffer)
        queue.queue(seconds: Double(buffer.frameLength) / io.voiceFormat.sampleRate, playerTime: playerTime ?? 0)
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
        while !Task.isCancelled, ContinuousClock.now < limit {
            guard io.engine.isRunning, let remaining = remainingSeconds, remaining > 0 else { return }
            try? await Task.sleep(for: .milliseconds(min(Int(remaining * 1_000) + 20, 100)))
        }
    }

    /// Starts the audio now, with nothing to play yet.
    func warmUp() throws {
        try startIfNeeded()
    }

    /// Cuts the sound off and forgets anything scheduled. The engine, and
    /// with it the microphone, keeps running.
    func stop() {
        rampUp?.cancel()
        io.player.stop()
        if io.isRunning { io.player.play() }
        io.engine.mainMixerNode.outputVolume = 1
        queue = PlaybackQueue()
        chunker = PCMChunker()
        onLevel?(0)
    }

    /// Seconds of scheduled audio not yet played, or nil if nothing is rendering.
    private var remainingSeconds: Double? {
        guard io.engine.isRunning else { return nil }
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
        guard let renderTime = io.player.lastRenderTime, renderTime.isSampleTimeValid,
              let time = io.player.playerTime(forNodeTime: renderTime)
        else { return nil }
        return Double(time.sampleTime) / time.sampleRate
    }

    private func startIfNeeded() throws {
        let fresh = !io.isRunning
        try io.start()
        io.player.volume = muted ? 0 : 1
        if !io.player.isPlaying { io.player.play() }
        // Echo cancellation needs a moment to learn the room. Starting quietly
        // and coming up to full volume keeps Mote's first words out of the
        // microphone meanwhile.
        if fresh || !io.settled() {
            let mixer = io.engine.mainMixerNode
            mixer.outputVolume = 0.3
            rampUp?.cancel()
            rampUp = Task { @MainActor in
                for step in 1...8 {
                    try? await Task.sleep(for: .milliseconds(25))
                    guard !Task.isCancelled else { return }
                    mixer.outputVolume = 0.3 + 0.7 * Float(step) / 8
                }
            }
        }
    }
}

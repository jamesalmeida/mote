import AVFoundation

/// The audio session Mote uses: one for listening and speaking both, so the
/// microphone can stay open while Mote talks and its voice can be cancelled
/// out of what the microphone hears (see `VoiceIO`). It mixes with other
/// apps' sound rather than pausing it, and plays through the speaker, not the
/// earpiece.
@MainActor
enum AudioRoute {
    private(set) static var isActive = false

    /// Opens, or re-asserts, the session.
    static func enterConversation() throws {
        let session = AVAudioSession.sharedInstance()
        // Asked for once: setting it again while the microphone is running can make the audio hiccup.
        if !isActive || session.category != .playAndRecord || session.mode != .voiceChat {
            try session.setCategory(
                .playAndRecord, mode: .voiceChat,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
            )
        }
        try session.setActive(true)
        isActive = true
    }

    static func leaveConversation() {
        guard isActive else { return }
        isActive = false
        // Deactivate so iOS clears the orange microphone indicator.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

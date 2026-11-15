import AVFoundation

/// Which way the app uses the phone's audio.
///
/// Normally Mote takes turns: it opens the microphone to listen, closes it,
/// then plays its answer, and holds nothing in between. That can't survive
/// the app being minimized, because iOS suspends an app the moment it stops
/// using audio and won't let it start again from the background.
///
/// While the person is sharing their screen they talk to Mote from other
/// apps, so for that time one session is held open for both listening and
/// speaking, and the microphone stays on (the system shows its indicator the
/// whole time). It mixes with other apps' sound rather than pausing it.
@MainActor
enum AudioRoute {
    private(set) static var isContinuous = false

    /// Opens, or re-asserts, the held-open session.
    static func enterContinuous() throws {
        let session = AVAudioSession.sharedInstance()
        // Asked for once: setting it again while the microphone is running can make the audio hiccup.
        if !isContinuous || session.category != .playAndRecord {
            try session.setCategory(
                .playAndRecord, mode: .default,
                // Without the speaker option this category plays through the earpiece.
                options: [.defaultToSpeaker, .allowBluetoothHFP, .mixWithOthers]
            )
        }
        try session.setActive(true)
        isContinuous = true
    }

    static func leaveContinuous() {
        guard isContinuous else { return }
        isContinuous = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

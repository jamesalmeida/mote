import AVFoundation
import Observation

/// How loud the sound going in (the person) or out (Mote) is right now, from
/// 0 to 1. The orb moves with it, which is the proof that Mote hears you and
/// that the voice you hear is Mote's.
@MainActor
@Observable
final class AudioLevel {
    private(set) var value: Double = 0

    func set(_ level: Double) {
        // Rise at once, fall gently: speech is spiky, and a level that drops
        // to zero between syllables makes the orb twitch.
        value = level > value ? level : value * 0.8 + level * 0.2
    }

    func reset() {
        value = 0
    }

    /// Loudness of a buffer mapped onto 0...1, where 0 is a quiet room
    /// (-50 dB) and 1 is close, clear speech (-10 dB). Safe on the audio thread.
    nonisolated static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) {
            sum += samples[index] * samples[index]
        }
        return level(rms: Double((sum / Float(buffer.frameLength)).squareRoot()))
    }

    nonisolated static func level(rms: Double) -> Double {
        guard rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        return min(max((decibels + 50) / 40, 0), 1)
    }
}

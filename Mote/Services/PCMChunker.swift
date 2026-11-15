import Foundation

/// Turns a stream of raw 16-bit little-endian PCM bytes into samples.
///
/// Network chunks end wherever they end, so a sample can be split across two
/// of them; the odd byte is carried over to the next call.
struct PCMChunker {
    private var carry: UInt8?

    /// The whole samples now available, as floats in -1...1.
    mutating func push(_ data: Data) -> [Float] {
        var samples: [Float] = []
        samples.reserveCapacity(data.count / 2 + 1)
        var low = carry
        carry = nil
        for byte in data {
            if let first = low {
                let value = Int16(bitPattern: UInt16(first) | UInt16(byte) << 8)
                samples.append(Float(value) / 32_768)
                low = nil
            } else {
                low = byte
            }
        }
        carry = low
        return samples
    }
}

/// Keeps track of when queued audio will have finished playing.
///
/// Audio arrives in bursts with silences between them (the next sentence is
/// still being written, or a search is running). Whether the player's clock
/// keeps counting through a silence is an implementation detail, so the end
/// of the queue is tracked both ways: new audio starts at the later of "where
/// the queue ended" and "where the player is now".
struct PlaybackQueue {
    /// Player time, in seconds, at which everything queued will have played.
    private(set) var endsAt: Double = 0

    /// Call when `seconds` of audio is queued while the player is at `playerTime`.
    mutating func queue(seconds: Double, playerTime: Double) {
        endsAt = max(endsAt, playerTime) + seconds
    }

    /// Seconds still to play when the player is at `playerTime`.
    func remaining(playerTime: Double) -> Double {
        max(endsAt - playerTime, 0)
    }
}

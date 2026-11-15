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

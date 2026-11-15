import AVFoundation

/// Converts mic buffers into the format `SpeechAnalyzer` requests.
/// Create one per capture session; call `convert` only from the audio tap thread.
final class AudioBufferConverter {
    enum Failure: Error {
        case cannotCreateConverter
        case cannotCreateBuffer
        case conversionFailed(NSError?)
    }

    private var converter: AVAudioConverter?

    func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let inputFormat = buffer.format
        guard inputFormat != format else { return buffer }

        if converter == nil || converter?.outputFormat != format {
            converter = AVAudioConverter(from: inputFormat, to: format)
            converter?.primeMethod = .none
        }
        guard let converter else { throw Failure.cannotCreateConverter }

        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else {
            throw Failure.cannotCreateBuffer
        }

        var nsError: NSError?
        var fed = false
        let status = converter.convert(to: output, error: &nsError) { _, statusPtr in
            defer { fed = true }
            statusPtr.pointee = fed ? .noDataNow : .haveData
            return fed ? nil : buffer
        }
        guard status != .error else { throw Failure.conversionFailed(nsError) }
        return output
    }
}

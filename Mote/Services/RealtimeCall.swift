import AVFoundation
import Foundation
import os

/// A live speech-to-speech call with OpenAI's Realtime API or xAI's Grok
/// Voice, chosen in the `voiceMode` setting (issue #10, part C).
///
/// Both speak the same event protocol over a WebSocket; the server says which
/// one, mints a short-lived key for it, and writes the session (instructions,
/// voice, the `act` tool) in `realtime.ts`. This only moves audio and
/// events. Audio goes through `VoiceIO`, so the person can talk over the
/// voice exactly as in a standard conversation; the provider's turn
/// detection does the rest.
///
/// When the voice model calls its tool (`act`), the request runs as a normal turn
/// on the person's chosen model, with every tool (`turns:fromCall`), and the
/// result goes back to the voice to say.
@MainActor
final class RealtimeCall {
    enum State: Equatable { case connecting, listening, thinking, speaking }

    var onState: ((State) -> Void)?
    /// What the voice is saying, for the caption.
    var onCaption: ((String) -> Void)?
    var onLevel: ((Double) -> Void)?
    /// The call ended by itself (the connection dropped); the reason is for Safe Mode.
    var onEnded: ((String?) -> Void)?

    private let backend = MoteBackend()
    private let player = StreamedAudioPlayer()
    private var socket: URLSessionWebSocketTask?
    private var receiving: Task<Void, Never>?
    private var finishing: Task<Void, Never>?
    /// The person's words so far, per conversation item, for providers that send them piece by piece.
    private var heard: [String: String] = [:]
    private let log = Logger(subsystem: "com.gsv.mote", category: "call")
    private(set) var isLive = false

    func start() async throws {
        onState?(.connecting)
        let data = try await backend.callSession()
        guard let info = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let address = (info["url"] as? String).flatMap(URL.init(string:)),
              let protocols = info["protocols"] as? [String],
              let session = info["session"]
        else { throw MoteBackend.Failure.server("The call couldn't be set up.") }

        VoiceIO.shared.heldOpen = true
        try VoiceIO.shared.start()
        player.onLevel = { [weak self] in self?.onLevel?($0) }

        let socket = URLSession.shared.webSocketTask(with: address, protocols: protocols)
        self.socket = socket
        socket.resume()
        isLive = true
        try await send(session)
        Breadcrumbs.shared.note("call: connected to \(info["provider"] as? String ?? "?")")
        receiving = Task { [weak self] in await self?.receive() }
        listenToMicrophone()
        onState?(.listening)
    }

    /// Hangs up.
    func end() {
        guard isLive else { return }
        isLive = false
        VoiceIO.shared.microphone.listen(nil)
        receiving?.cancel()
        finishing?.cancel()
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        player.stop()
        VoiceIO.shared.heldOpen = false
        VoiceIO.shared.release()
    }

    /// Typed words during a call go to the voice model as the person's turn.
    func say(_ text: String) {
        player.stop()
        Task {
            try? await send(["type": "conversation.item.create", "item": ["type": "message", "role": "user", "content": [["type": "input_text", "text": text]]]])
            try? await send(["type": "response.create"])
            try? await backend.noteFromCall(role: "user", text: text)
        }
    }

    // MARK: Microphone

    /// 24 kHz 16-bit mono, as the session asks for.
    private static let wireFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true)!

    private func listenToMicrophone() {
        let converter = AudioBufferConverter()
        let format = Self.wireFormat
        let socket = socket
        VoiceIO.shared.microphone.listen { [weak self] buffer in
            let level = AudioLevel.level(of: buffer)
            Task { @MainActor in self?.onLevel?(level) }
            guard let converted = try? converter.convert(buffer, to: format), let channel = converted.int16ChannelData else { return }
            let bytes = Data(bytes: channel[0], count: Int(converted.frameLength) * 2)
            let message = #"{"type":"input_audio_buffer.append","audio":""# + bytes.base64EncodedString() + #""}"#
            socket?.send(.string(message)) { _ in }
        }
    }

    // MARK: Events

    private func receive() async {
        while !Task.isCancelled, let socket {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await socket.receive()
            } catch {
                guard isLive else { return }
                Breadcrumbs.shared.note("call: connection ended (\(error.localizedDescription))")
                end()
                onEnded?(error.localizedDescription)
                return
            }
            let data: Data
            switch message {
            case .string(let text): data = Data(text.utf8)
            case .data(let bytes): data = bytes
            @unknown default: continue
            }
            guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let type = event["type"] as? String else { continue }
            handle(type, event)
        }
    }

    private func handle(_ type: String, _ event: [String: Any]) {
        switch type {
        case "response.output_audio.delta", "response.audio.delta":
            guard let delta = event["delta"] as? String, let pcm = Data(base64Encoded: delta) else { return }
            do {
                try player.schedule(pcm)
                onState?(.speaking)
            } catch {
                log.error("call audio: \(error.localizedDescription, privacy: .public)")
            }
        case "response.output_audio.done", "response.audio.done":
            player.endOfPiece()
            finishing?.cancel()
            finishing = Task { [weak self] in
                await self?.player.drain()
                guard let self, !Task.isCancelled, self.isLive else { return }
                self.onState?(.listening)
            }
        case "input_audio_buffer.speech_started":
            // They started talking: the provider stops answering; stop what is already queued here.
            finishing?.cancel()
            player.stop()
            onState?(.listening)
        case "response.output_audio_transcript.done", "response.audio_transcript.done":
            guard let transcript = (event["transcript"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !transcript.isEmpty else { return }
            onCaption?(transcript)
            Task { try? await backend.noteFromCall(role: "assistant", text: transcript) }
        case "conversation.item.input_audio_transcription.completed":
            guard let transcript = (event["transcript"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !transcript.isEmpty else { return }
            if let item = event["item_id"] as? String { heard[item] = nil }
            Task { try? await backend.noteFromCall(role: "user", text: transcript) }
        case "conversation.item.input_audio_transcription.updated":
            // Grok sends the transcript so far; it is kept when the answer starts.
            if let item = event["item_id"] as? String, let transcript = event["transcript"] as? String { heard[item] = transcript }
        case "response.created":
            for (_, transcript) in heard where !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { try? await backend.noteFromCall(role: "user", text: transcript) }
            }
            heard = [:]
        case "response.function_call_arguments.done":
            // The session defines one tool; whatever it is called, it hands the request on.
            guard let callID = event["call_id"] as? String else { return }
            let arguments = (event["arguments"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            let request = arguments?["request"] as? String ?? ""
            onState?(.thinking)
            Task { await ask(request, callID: callID) }
        case "error":
            let detail = (event["error"] as? [String: Any])?["message"] as? String ?? "unknown"
            Breadcrumbs.shared.note("call: provider error (\(detail))")
        default:
            break
        }
    }

    /// Runs the voice's request as a normal turn and hands the result back to it.
    private func ask(_ request: String, callID: String) async {
        let reply: String
        do {
            reply = try await backend.askFromCall(request, can: Vocabulary.capability)
        } catch {
            reply = "I couldn't do that just now: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
        }
        guard isLive else { return }
        let output = (try? JSONSerialization.data(withJSONObject: ["reply": reply])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        try? await send(["type": "conversation.item.create", "item": ["type": "function_call_output", "call_id": callID, "output": output]])
        try? await send(["type": "response.create"])
    }

    private func send(_ object: Any) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        try await socket?.send(.string(String(decoding: data, as: UTF8.self)))
    }
}

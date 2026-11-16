import Foundation
import os

/// Carries out what the model asks of the phone.
///
/// The server queues a request (`device:pending`); this watches the queue
/// while the app is running (in front, or woken by a push for a routine), runs each request once through `PhoneTools`,
/// and reports the result (`device:complete`). The turn that asked is waiting
/// on that answer.
@MainActor
final class PhoneBridge {
    private struct Request: Decodable {
        let id: String
        let tool: String
        let args: String
        /// When it was queued, in milliseconds since 1970.
        let at: Double
    }

    /// One for the whole app: the canvas starts it, and so does a push that wakes the app in the background.
    static let shared = PhoneBridge()

    /// When the server last asked the phone for something.
    private(set) var lastAsked = Date.distantPast
    /// Whether a request is being carried out right now.
    var busy: Bool { inFlight > 0 }
    private var inFlight = 0

    private let backend = MoteBackend()
    private var watching: Task<Void, Never>?
    private var handled: Set<String> = []
    /// What the server is still waiting on, as of its latest word.
    private var stillWanted: Set<String> = []
    private let log = Logger(subsystem: "com.gsv.mote", category: "phone")

    /// Requests older than this were for a turn that has already given up.
    private static let staleAfter: TimeInterval = 60

    /// Safe to call repeatedly.
    func start() {
        guard watching == nil else { return }
        watching = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    for try await requests in MoteConvex.live("device:pending", as: [Request].self) {
                        self?.take(requests)
                    }
                } catch {
                    self?.log.error("phone queue dropped: \(error.localizedDescription, privacy: .public)")
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func take(_ requests: [Request]) {
        stillWanted = Set(requests.map(\.id))
        for request in requests where !handled.contains(request.id) {
            handled.insert(request.id)
            let age = Date().timeIntervalSince1970 - request.at / 1_000
            guard age < Self.staleAfter else { continue }
            lastAsked = Date()
            inFlight += 1
            Task {
                await carryOut(request)
                inFlight -= 1
                lastAsked = Date()
            }
        }
    }

    private func carryOut(_ request: Request) async {
        let ok: Bool
        let result: String
        do {
            let arguments = (try? JSONSerialization.jsonObject(with: Data(request.args.utf8))) as? [String: Any] ?? [:]
            // A permission prompt can sit on screen for longer than the server
            // waits. By then the model has been told the phone didn't answer,
            // and may ask again; carrying this one out as well would do the
            // thing twice. So ask for access first, then check it's still wanted.
            try await PhoneTools.shared.prepare(tool: request.tool)
            guard stillWanted.contains(request.id) else {
                log.debug("\(request.tool, privacy: .public) → dropped, the server stopped waiting")
                return
            }
            let value = try await PhoneTools.shared.run(tool: request.tool, arguments: arguments)
            let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
            result = String(decoding: data, as: UTF8.self)
            ok = true
        } catch {
            result = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            ok = false
        }
        log.debug("\(request.tool, privacy: .public) → \(ok ? "ok" : "failed", privacy: .public)")
        do {
            try await backend.completeDeviceAction(id: request.id, ok: ok, result: result)
        } catch {
            log.error("couldn't report \(request.tool, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}

import ConvexMobile
import Foundation

/// Shared WebSocket client for live queries (`canvas:get`, `history:list`).
/// Transport only: identity is the install token passed in each query's args.
/// One-shot calls (turns, setting changes) go over HTTP in `MoteBackend`.
enum MoteConvex {
    static let shared = ConvexClient(deploymentUrl: ConvexConfig.deploymentURL.absoluteString)

    /// A live query that returns a JSON string, decoded into `Value` on every
    /// update. Ends (by throwing) if the connection can't be kept; callers retry.
    static func live<Value: Decodable>(_ path: String, as type: Value.Type) -> AsyncThrowingStream<Value, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let updates = shared
                        .subscribe(to: path, with: ["installToken": InstallIdentity.token()], yielding: String.self)
                        .values
                    for try await json in updates {
                        // A payload this build can't read is skipped, not fatal:
                        // the last good state stays on screen.
                        if let value = try? JSONDecoder().decode(Value.self, from: Data(json.utf8)) {
                            continuation.yield(value)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

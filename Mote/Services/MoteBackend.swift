import Foundation

/// One-shot calls to the server over HTTP: a conversational turn, and the
/// changes the person makes by touch. Model calls, keys and history all live
/// in Convex; live data comes through `MoteConvex`.
struct MoteBackend {
    struct Reply: Equatable {
        let text: String
        /// `provider:model` that produced this reply.
        let model: String
    }

    enum Failure: LocalizedError {
        case offline
        case rateLimited
        case server(String)

        var errorDescription: String? {
            switch self {
            case .offline: "No connection to the Mote server."
            case .rateLimited: "Too many requests in a short time."
            case .server(let message): message
            }
        }
    }

    private enum Kind: String {
        case action, mutation
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // A turn can involve several tool calls; the server gives up at 60 s.
        config.timeoutIntervalForRequest = 75
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// What the person said (or typed) in, what Mote says out.
    func send(_ text: String) async throws -> Reply {
        let value = try await call(.action, "turns:send", ["text": text])
        guard let fields = value as? [String: Any],
              let reply = fields["reply"] as? String,
              let model = fields["model"] as? String
        else { throw Failure.server("The server's answer was missing its reply.") }
        return Reply(text: reply, model: model)
    }

    /// The person moved a control on screen.
    func setSetting(_ key: String, to value: SettingValue) async throws {
        _ = try await call(.mutation, "settings:setFromApp", ["key": key, "value": value.jsonValue])
    }

    /// Safe Mode: revert the last change. Returns how many things changed back.
    func undoLastChange() async throws -> Int {
        let value = try await call(.mutation, "canvas:undoFromApp", [:])
        return ((value as? [String: Any])?["undone"] as? NSNumber)?.intValue ?? 0
    }

    /// Safe Mode: back to a blank canvas. Returns how many components were removed.
    func resetScreen() async throws -> Int {
        let value = try await call(.mutation, "canvas:resetFromApp", [:])
        return ((value as? [String: Any])?["removed"] as? NSNumber)?.intValue ?? 0
    }

    private func call(_ kind: Kind, _ path: String, _ args: [String: Any]) async throws -> Any? {
        var request = URLRequest(url: ConvexConfig.deploymentURL.appendingPathComponent("api/\(kind.rawValue)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var args = args
        args["installToken"] = InstallIdentity.token()
        request.httpBody = try JSONSerialization.data(withJSONObject: ["path": path, "format": "json", "args": args])

        let data: Data
        do {
            (data, _) = try await Self.session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw Failure.offline
        }

        guard let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.server("The server sent something unreadable.")
        }
        if envelope["status"] as? String == "success" {
            return envelope["value"]
        }
        let errorData = envelope["errorData"] as? [String: Any]
        if errorData?["code"] as? String == "rate_limited" { throw Failure.rateLimited }
        let message = errorData?["message"] as? String
            ?? envelope["errorMessage"] as? String
            ?? "The server couldn't answer."
        throw Failure.server(message)
    }
}

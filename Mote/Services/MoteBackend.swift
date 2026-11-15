import Foundation

/// The app's one line to the server: send what the person said, get back what
/// Mote says. Model calls, keys and history all live in Convex.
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

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func send(_ text: String) async throws -> Reply {
        var request = URLRequest(url: ConvexConfig.deploymentURL.appendingPathComponent("api/action"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "path": "turns:send",
            "format": "json",
            "args": ["installToken": InstallIdentity.token(), "text": text],
        ])

        let data: Data
        do {
            (data, _) = try await session.data(for: request)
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
        if envelope["status"] as? String == "success",
           let value = envelope["value"] as? [String: Any],
           let reply = value["reply"] as? String,
           let model = value["model"] as? String {
            return Reply(text: reply, model: model)
        }

        let errorData = envelope["errorData"] as? [String: Any]
        if errorData?["code"] as? String == "rate_limited" { throw Failure.rateLimited }
        let message = errorData?["message"] as? String
            ?? envelope["errorMessage"] as? String
            ?? "The server couldn't answer."
        throw Failure.server(message)
    }
}

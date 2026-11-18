import Foundation

/// Calls to the server over HTTP: a conversational turn (streamed), and the
/// changes the person makes by touch. Model calls, keys and history all live
/// in Convex; live data comes through `MoteConvex`.
struct MoteBackend {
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
        case action, mutation, query
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // A turn can involve several tool calls; the server gives up at 60 s.
        config.timeoutIntervalForRequest = 75
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// A piece of a streamed turn.
    enum TurnEvent: Equatable {
        /// The next bit of Mote's reply, in order.
        case text(String)
        /// The turn finished; `model` is the `provider:model` that answered.
        case done(model: String)
    }

    /// What the person said (or typed) in; Mote's reply out, piece by piece as
    /// the model writes it, so speech can start before the answer is complete.
    /// The stream ends after `.done`, or throws.
    ///
    /// `attachments` are ids from `upload(_:)`. `fromShareSheet` tells the
    /// server the person is in another app, reading rather than listening.
    /// `showsScreen` says the last attachment is the person's screen as it is now.
    /// `sharing` is whether a screen broadcast is running at all, so the model
    /// doesn't go by what the conversation said earlier; nil where that can't be known.
    /// `can` lists the parts, sources and commands this build can draw (`Vocabulary`).
    func turn(
        _ text: String,
        attachments: [String] = [],
        fromShareSheet: Bool = false,
        showsScreen: Bool = false,
        sharing: Bool? = nil,
        can: [String: [String]]? = nil
    ) -> AsyncThrowingStream<TurnEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: ConvexConfig.siteURL.appendingPathComponent("turn"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    var body: [String: Any] = [
                        "installToken": InstallIdentity.token(),
                        "text": text,
                        "now": Self.now(),
                    ]
                    // What this build can draw, so the model is offered nothing else.
                    if let can { body["can"] = can }
                    if !attachments.isEmpty { body["attachments"] = attachments }
                    if fromShareSheet { body["surface"] = "share" }
                    if showsScreen { body["surface"] = "screen" }
                    if let sharing { body["sharing"] = sharing }
                    request.httpBody = try JSONSerialization.data(withJSONObject: body)

                    let lines: URLSession.AsyncBytes
                    do {
                        (lines, _) = try await Self.session.bytes(for: request)
                    } catch let error as URLError where error.code == .cancelled {
                        throw CancellationError()
                    } catch {
                        throw Failure.offline
                    }

                    var finished = false
                    for try await line in lines.lines {
                        guard let event = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                              let type = event["type"] as? String
                        else { continue }
                        switch type {
                        case "text":
                            if let piece = event["text"] as? String { continuation.yield(.text(piece)) }
                        case "done":
                            finished = true
                            continuation.yield(.done(model: event["model"] as? String ?? ""))
                        case "error":
                            if event["code"] as? String == "rate_limited" { throw Failure.rateLimited }
                            throw Failure.server(event["message"] as? String ?? "The server couldn't answer.")
                        default:
                            // A line type from a newer server: ignore it.
                            break
                        }
                    }
                    // A stream that just stops (connection lost mid-answer) is a failure, not an ending.
                    guard finished else { throw Failure.offline }
                    continuation.finish()
                } catch let error as URLError where error.code == .cancelled {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Sends one picture (a JPEG from `ImagePrep`) ahead of the turn it goes
    /// with, and returns the id to list in that turn's `attachments`.
    func upload(_ jpeg: Data) async throws -> String {
        var request = URLRequest(url: ConvexConfig.siteURL.appendingPathComponent("upload"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(InstallIdentity.token())", forHTTPHeaderField: "Authorization")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Self.session.upload(for: request, from: jpeg)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw Failure.offline
        }
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if (response as? HTTPURLResponse)?.statusCode == 429 { throw Failure.rateLimited }
        guard (response as? HTTPURLResponse)?.statusCode == 200, let id = answer?["id"] as? String else {
            throw Failure.server(answer?["message"] as? String ?? "The picture couldn't be sent.")
        }
        return id
    }

    /// The sample rate of the audio `speech(_:)` returns.
    static let speechSampleRate: Double = 24_000

    /// One sentence in Mote's voice: raw 16-bit little-endian mono PCM, in
    /// pieces as the server synthesizes it. The request starts at once, so
    /// the next sentence can be fetched while the current one is playing.
    /// Throws if the server can't produce it; the caller then uses the
    /// phone's own voice.
    func speech(_ text: String) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: ConvexConfig.siteURL.appendingPathComponent("speak"))
                    request.httpMethod = "POST"
                    // Silence is worse than the phone's voice: give up quickly.
                    request.timeoutInterval = 8
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONSerialization.data(withJSONObject: [
                        "installToken": InstallIdentity.token(),
                        "text": text,
                    ])

                    let (bytes, response) = try await Self.session.bytes(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        throw Failure.server("The voice service couldn't speak.")
                    }
                    // About a twentieth of a second of audio per piece.
                    let pieceSize = 2_400
                    var piece = Data(capacity: pieceSize)
                    for try await byte in bytes {
                        piece.append(byte)
                        if piece.count == pieceSize {
                            continuation.yield(piece)
                            piece = Data(capacity: pieceSize)
                        }
                    }
                    if !piece.isEmpty { continuation.yield(piece) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The phone's local date and time, written out for the model: it has no
    /// clock of its own, and "tomorrow at three" means nothing without one.
    static func now(_ date: Date = .now, in zone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .complete, time: .shortened)
        style.timeZone = zone
        let seconds = zone.secondsFromGMT(for: date)
        let offset = String(format: "%@%02d:%02d", seconds < 0 ? "-" : "+", abs(seconds) / 3_600, abs(seconds) % 3_600 / 60)
        return "\(date.formatted(style)), time zone \(zone.identifier), UTC offset \(offset)"
    }

    /// The app reports how a request from the model to the phone went.
    func completeDeviceAction(id: String, ok: Bool, result: String) async throws {
        _ = try await call(.mutation, "device:complete", ["id": id, "ok": ok, "result": result])
    }

    /// Connect an outside service (Safe Mode). The token goes to the server
    /// once and stays there; nothing here keeps it.
    func addConnection(label: String, address: String, token: String) async throws {
        var args: [String: Any] = ["label": label, "url": address]
        let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !secret.isEmpty { args["token"] = secret }
        _ = try await call(.action, "connections:add", args)
    }

    func removeConnection(named name: String) async throws {
        _ = try await call(.mutation, "connections:remove", ["name": name])
    }

    /// The conversation, oldest first, asked for once: more of it than the
    /// list on screen follows. For an export.
    func history(limit: Int) async throws -> [HistoryMessage] {
        guard let json = try await call(.query, "history:list", ["limit": limit]) as? String,
              let messages = try? JSONDecoder().decode([HistoryMessage].self, from: Data(json.utf8))
        else { throw Failure.server("The server sent something unreadable.") }
        return messages
    }

    /// The person swiped a memory away.
    func forgetMemory(id: String) async throws {
        _ = try await call(.mutation, "memories:forgetFromApp", ["id": id])
    }

    /// How the server answered `join(person:)`.
    struct Joined: Equatable {
        /// "first" (no other device of theirs has checked in), "joined" (now sharing one Mote with their other devices) or "same".
        var status: String
        /// What this device brought with it when it joined.
        var memories = 0
        var settings = 0
        /// Parts of its screen the other devices didn't already have.
        var screen = 0
        var connections = 0
    }

    /// Says which person this device belongs to, by the secret their devices
    /// share (`PersonIdentity`), so they all show the same screen and
    /// conversation and use the same settings, memories and connections.
    func join(person: String) async throws -> Joined {
        let value = try await call(.mutation, "installs:join", ["person": person]) as? [String: Any]
        guard let status = value?["status"] as? String else { throw Failure.server("The server sent something unreadable.") }
        return Joined(
            status: status,
            memories: (value?["memories"] as? NSNumber)?.intValue ?? 0,
            settings: (value?["settings"] as? NSNumber)?.intValue ?? 0,
            screen: (value?["screen"] as? NSNumber)?.intValue ?? 0,
            connections: (value?["connections"] as? NSNumber)?.intValue ?? 0
        )
    }

    /// Gives the server this device's push address. Returns whether the
    /// server can deliver routines by push.
    func registerPush(address: String, sandbox: Bool) async throws -> Bool {
        let value = try await call(.mutation, "routines:register", ["deviceToken": address, "sandbox": sandbox]) as? [String: Any]
        return value?["serverRuns"] as? Bool ?? false
    }

    /// Hands the server this device's whole list of routines (see
    /// `RoutineCenter.wire`). Returns whether the server will run them at
    /// their times; if not, the phone's own notifications stay in charge.
    func syncRoutines(zone: String, routines: [[String: Any]]) async throws -> Bool {
        let value = try await call(.mutation, "routines:sync", ["zone": zone, "routines": routines]) as? [String: Any]
        return value?["serverRuns"] as? Bool ?? false
    }

    /// A live call (issue #10): where to connect and the session to send first, as JSON.
    func callSession() async throws -> Data {
        guard let json = try await call(.action, "realtime:session", ["now": Self.now()]) as? String else {
            throw Failure.server("The server sent something unreadable.")
        }
        return Data(json.utf8)
    }

    /// On a call, the voice model hands a request to Mote; returns what Mote did, to say aloud.
    func askFromCall(_ text: String, can: [String: [String]]) async throws -> String {
        let value = try await call(.action, "turns:fromCall", ["text": text, "now": Self.now(), "can": can]) as? [String: Any]
        return value?["reply"] as? String ?? ""
    }

    /// Keeps a line said on a call in the conversation.
    func noteFromCall(role: String, text: String) async throws {
        _ = try await call(.action, "realtime:note", ["role": role, "text": text])
    }

    /// The person moved a control on screen.
    func setSetting(_ key: String, to value: SettingValue) async throws {
        _ = try await call(.mutation, "settings:setFromApp", ["key": key, "value": value.jsonValue])
    }

    /// Puts back something shown with an earlier answer (from the history).
    func showAgain(_ id: String) async throws {
        _ = try await call(.mutation, "canvas:showAgainFromApp", ["id": id])
    }

    /// A temporary panel was closed; it is removed.
    func dismissPanel(_ key: String) async throws {
        _ = try await call(.mutation, "canvas:dismissFromApp", ["key": key])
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

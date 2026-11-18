import EventKit
import Foundation

/// One item a list shows: a message, a memory, an event. Its fields are named
/// as the server's registry names them (`vocabulary.ts`), so row templates
/// like "{title}" and "{start|time}" can be filled in.
struct SourceRow: Identifiable, Equatable {
    var id: String
    var fields: [String: FieldValue]

    subscript(_ name: String) -> FieldValue? { fields[name] }
}

enum FieldValue: Equatable {
    case text(String)
    case number(Double)
    case bool(Bool)
    case date(Date)
    /// Addresses of pictures.
    case pictures([String])
    /// Things shown on screen with a message, which can be shown again.
    case shown([HistoryMessage.Shown])
}

/// Where each list's rows come from. Phone data (calendar, reminders, alarms)
/// is read here and never passes through the server.
@MainActor
enum Sources {
    /// The sources this build can show. Sent to the server with every turn.
    static let names = ["chat", "memories", "settings", "models", "calendar", "reminders", "alarms", "permissions"]

    enum Feed {
        /// Read in the view's body, so it redraws when what it reads changes.
        case observed(() -> [SourceRow])
        /// Follows a live query or the phone's change notifications while visible.
        case streamed(() -> AsyncThrowingStream<[SourceRow], Error>)
    }

    /// `range` is a ranged source's days (the calendar); nil means today.
    static func feed(_ name: String, range: Component.DayRange? = nil, store: CanvasStore) -> Feed? {
        switch name {
        case "chat":
            return .streamed { mapped(MoteConvex.live("history:list", as: [HistoryMessage].self)) { $0.map { row(for: $0, store: store) } } }
        case "memories":
            return .streamed { mapped(MoteConvex.live("memories:list", as: [RememberedFact].self)) { $0.map(row(for:)) } }
        case "settings":
            return .observed {
                store.state.settings.map { setting in
                    SourceRow(id: setting.key, fields: [
                        "key": .text(setting.key), "label": .text(setting.label), "kind": .text(setting.kind), "value": .text(setting.value.description),
                    ])
                }
            }
        case "models":
            return .observed {
                guard let setting = store.setting("model") else { return [] }
                return (setting.options ?? []).map { option in
                    SourceRow(id: option.value, fields: [
                        "value": .text(option.value), "label": .text(option.label), "selected": .bool(setting.value.stringValue == option.value),
                    ])
                }
            }
        case "calendar":
            let days = range ?? .init(days: 1)
            return .streamed { phone { try await events(in: days) } }
        case "reminders":
            return .streamed { phone { try await PhoneTools.shared.openReminders().map(row(for:)) } }
        case "alarms":
            return .observed { AlarmCenter.shared.entries.map(row(for:)) }
        case "permissions":
            return .observed { PermissionCenter.shared.entries.map(row(for:)) }
        default:
            return nil
        }
    }

    /// The rows as they are now, once: for sharing a source.
    static func snapshot(_ name: String, store: CanvasStore) async throws -> [SourceRow] {
        if name == "chat" {
            // More than the live list holds: the whole conversation, up to the server's limit.
            return try await MoteBackend().history(limit: ShareExport.most).map { row(for: $0, store: store) }
        }
        switch feed(name, store: store) {
        case .observed(let read): return read()
        case .streamed(let follow):
            for try await rows in follow() { return rows }
            return []
        case nil: return []
        }
    }

    // MARK: Rows

    static func row(for message: HistoryMessage, store: CanvasStore) -> SourceRow {
        var fields: [String: FieldValue] = [
            "id": .text(message.id),
            "speaker": .text(store.speaker(of: message)),
            "text": .text(message.text),
            "at": .date(Date(timeIntervalSince1970: message.at / 1_000)),
            "fromPerson": .bool(message.isFromPerson),
        ]
        if let images = message.images, !images.isEmpty { fields["images"] = .pictures(images) }
        if let shown = message.shown, !shown.isEmpty { fields["shown"] = .shown(shown) }
        return SourceRow(id: message.id, fields: fields)
    }

    static func row(for fact: RememberedFact) -> SourceRow {
        SourceRow(id: fact.id, fields: ["id": .text(fact.id), "text": .text(fact.text), "at": .date(Date(timeIntervalSince1970: fact.at / 1_000))])
    }

    static func row(for event: PhoneTools.Event) -> SourceRow {
        var fields: [String: FieldValue] = [
            "id": .text(event.id), "title": .text(event.title), "start": .date(event.start), "end": .date(event.end),
            "allDay": .bool(event.allDay), "calendar": .text(event.calendar),
        ]
        if let location = event.location { fields["location"] = .text(location) }
        if let color = event.color { fields["color"] = .text(color) }
        // One event can repeat, so the day is part of what makes the row itself.
        return SourceRow(id: "\(event.id)@\(event.start.timeIntervalSince1970)", fields: fields)
    }

    static func row(for reminder: PhoneTools.Reminder) -> SourceRow {
        var fields: [String: FieldValue] = ["id": .text(reminder.id), "title": .text(reminder.title), "list": .text(reminder.list)]
        if let due = reminder.due { fields["due"] = .date(due) }
        return SourceRow(id: reminder.id, fields: fields)
    }

    static func row(for entry: AlarmCenter.Entry) -> SourceRow {
        SourceRow(id: entry.id.uuidString, fields: [
            "id": .text(entry.id.uuidString), "title": .text(entry.title), "kind": .text(entry.kind.rawValue),
            "icon": .text(entry.kind == .timer ? "timer" : "alarm"), "firesAt": .date(entry.firesAt),
        ])
    }

    static func row(for permission: PermissionCenter.Permission) -> SourceRow {
        SourceRow(id: permission.id, fields: [
            "id": .text(permission.id), "title": .text(permission.title), "icon": .text(permission.icon),
            "status": .text(permission.state.words), "allowed": .bool(permission.state == .allowed),
        ])
    }

    // MARK: Plumbing

    private static func events(in range: Component.DayRange) async throws -> [SourceRow] {
        let (start, end) = range.interval()
        return try await PhoneTools.shared.events(from: start, to: end).map(row(for:))
    }

    /// Phone data, read now and again whenever the calendar or reminders change.
    private static func phone(_ load: @escaping @MainActor () async throws -> [SourceRow]) -> AsyncThrowingStream<[SourceRow], Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    continuation.yield(try await load())
                    for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged) {
                        continuation.yield(try await load())
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func mapped<Value>(
        _ stream: AsyncThrowingStream<Value, Error>,
        _ transform: @escaping @MainActor (Value) -> [SourceRow]
    ) -> AsyncThrowingStream<[SourceRow], Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    for try await value in stream { continuation.yield(transform(value)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// One thing Mote remembers, as `memories:list` returns it.
struct RememberedFact: Codable, Equatable, Identifiable {
    var id: String
    var text: String
    var at: Double
}

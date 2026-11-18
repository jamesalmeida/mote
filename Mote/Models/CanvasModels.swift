import Foundation

/// What the server says is on screen: the person's components and every
/// setting's current value. Mirrors `CanvasState` in `convex/canvas.ts`.
///
/// Decoding is deliberately forgiving. Types, looks and actions are kept as
/// raw strings, and anything this build doesn't know is simply not drawn, so
/// the canvas always loads. (The server is told what this build can draw, so
/// that should not happen; see `Vocabulary`.)
struct CanvasState: Codable, Equatable {
    var components: [Component] = []
    var settings: [Setting] = []
    /// What each list source is called, says when empty, and how its rows read.
    var sources: [String: SourceInfo]?

    static let empty = CanvasState()
}

/// A list source as the server's registry describes it (`vocabulary.ts`).
struct SourceInfo: Codable, Equatable {
    var title: String
    var empty: String
    var look: String
    var row: Component.RowTemplate?
}

struct Component: Codable, Equatable, Identifiable {
    var key: String
    var type: String
    var slot: String?
    /// The container (panel, section or stack) this sits inside.
    var parent: String?
    /// Inside a panel: "toolbar" puts it in the panel's top bar.
    var placement: String?
    /// How it changes when the screen is wider than tall.
    var wide: Wide?
    var order: Double = 0
    var label: String?
    var icon: String?
    /// A toggle drawn as a button: its symbol while off (`icon` is while on).
    var iconOff: String?
    /// A text's words, a panel's or section's title, a composer's placeholder.
    var text: String?
    /// A section's note under it.
    var footer: String?
    /// How it is drawn; which looks a part has is up to the server's registry.
    var look: String?
    /// An image's https address.
    var url: String?
    /// The setting a control reads and writes.
    var bind: String?
    /// A progress part's fixed value, 0 to 100.
    var value: Double?
    /// A composer that can also send photos.
    var attach: Bool?
    var action: Action?
    /// A menu's choices.
    var items: [MenuItem]?
    /// A list's source, and (filled in by the server when the model left them
    /// out) its row template and what tapping or swiping a row does.
    var source: String?
    var row: RowTemplate?
    var tap: Action?
    var swipe: [SwipeAction]?
    /// A ranged source's days.
    var range: DayRange?
    /// A panel that opens by itself and is removed once closed.
    var temporary: Bool?

    var id: String { key }
    var kind: Kind? { Kind(rawValue: type) }
    var canvasSlot: Slot? { slot.flatMap(Slot.init(rawValue:)) }
    /// How a panel appears. Anything this build doesn't know is a sheet.
    var panelStyle: PanelStyle { look.flatMap(PanelStyle.init(rawValue:)) ?? .sheet }
    var isInToolbar: Bool { placement == "toolbar" }

    /// The parts this build can draw. Sent to the server with every turn
    /// (`Vocabulary.capability`), so the model is never offered one it can't.
    enum Kind: String, CaseIterable {
        case panel, section, stack
        case text, image, progress, divider, spacer
        case button, menu, toggle, picker, slider, stepper, textField, datePicker
        case list, composer

        var isContainer: Bool { self == .panel || self == .section || self == .stack }
    }

    /// Days for a ranged source: from a date (nil for today, moving with the date), for so many days.
    struct DayRange: Codable, Equatable {
        var from: String?
        var days: Int

        /// The first day and the day after the last, in `calendar`. Pure.
        func interval(today: Date = .now, calendar: Calendar = .current) -> (start: Date, end: Date) {
            let first: Date
            if let from, let parsed = Self.date(from, calendar: calendar) {
                first = parsed
            } else {
                first = calendar.startOfDay(for: today)
            }
            let end = calendar.date(byAdding: .day, value: max(days, 1), to: first) ?? first
            return (first, end)
        }

        static func date(_ text: String, calendar: Calendar) -> Date? {
            let parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
    }

    /// Another slot, another look, or hidden, on a wide screen.
    struct Wide: Codable, Equatable {
        var slot: String?
        var look: String?
        var hidden: Bool?
    }

    /// This component as drawn on a screen of this shape: on a wide one, its
    /// `wide` slot and look in place of its own. Pure.
    func shaped(wide isWide: Bool) -> Component? {
        guard isWide, let wide else { return self }
        if wide.hidden == true { return nil }
        var shaped = self
        if let slot = wide.slot { shaped.slot = slot }
        if let look = wide.look { shaped.look = look }
        return shaped
    }

    /// What a button, menu item or row does. In a list, strings may hold
    /// `{field}` references, filled from the row.
    struct Action: Codable, Equatable {
        var kind: String
        var panel: String?
        var text: String?
        var key: String?
        var value: SettingValue?
        var source: String?
        var command: String?
        var args: [String: String]?
        /// Ask first, with these words.
        var confirm: String?
    }

    struct MenuItem: Codable, Equatable {
        var label: String
        var icon: String?
        var action: Action
    }

    /// How one row of a list reads. Each is a template over the row's fields.
    struct RowTemplate: Codable, Equatable {
        var icon: String?
        var title: String?
        var subtitle: String?
        var detail: String?
        /// A field that, when true, puts a checkmark on the row.
        var checked: String?
        /// A yes/no field shown as a switch; flipping it does the row's tap.
        var toggle: String?
        /// For a timeline: the date field a row starts at, and the one it lasts until.
        var at: String?
        var until: String?
        /// A colour, #RRGGBB or a field holding one.
        var tint: String?
    }

    struct SwipeAction: Codable, Equatable {
        var label: String
        var icon: String?
        var destructive: Bool?
        var action: Action
    }
}

/// A panel slides up from the bottom, or in from one side like a menu.
enum PanelStyle: String {
    case sheet, drawerLeading, drawerTrailing
}

/// The fixed places around the orb. The center is the orb's.
enum Slot: String, CaseIterable {
    case topLeading, top, topTrailing
    case leading, trailing
    case bottomLeading, bottom, bottomTrailing
}

struct Setting: Codable, Equatable, Identifiable {
    var key: String
    var label: String
    var kind: String
    var value: SettingValue
    var options: [Option]?
    /// For a number: its range, and how far a stepper or slider moves.
    var min: Double?
    var max: Double?
    var step: Double?
    var custom: Bool = false

    var id: String { key }

    struct Option: Codable, Equatable, Hashable {
        var value: String
        var label: String
    }
}

/// A setting holds a switch position, a number, or a piece of text (a
/// choice's value, or a date as ISO 8601).
enum SettingValue: Codable, Equatable {
    case bool(Bool)
    case number(Double)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = .bool(flag)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let flag): try container.encode(flag)
        case .number(let number): try container.encode(number)
        case .string(let text): try container.encode(text)
        }
    }

    var numberValue: Double? {
        if case .number(let number) = self { return number }
        return nil
    }

    /// The value as words, for a row or a shared list.
    var description: String {
        switch self {
        case .bool(let flag): flag ? "On" : "Off"
        case .number(let number): number.formatted()
        case .string(let text): text
        }
    }

    var boolValue: Bool? {
        if case .bool(let flag) = self { return flag }
        return nil
    }

    var stringValue: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    /// The same value as a plain JSON-compatible object, for requests.
    var jsonValue: Any {
        switch self {
        case .bool(let flag): flag
        case .number(let number): number
        case .string(let text): text
        }
    }
}

/// One line of the conversation, as `history:list` returns it.
struct HistoryMessage: Codable, Equatable, Identifiable {
    var id: String
    var role: String
    var text: String
    var at: Double
    var model: String?
    /// Addresses of pictures sent with the message.
    var images: [String]?
    /// What Mote showed on screen with this answer and has since been closed.
    var shown: [Shown]?

    struct Shown: Codable, Equatable, Hashable {
        var id: String
        var title: String
    }

    var isFromPerson: Bool { role == "user" }
}

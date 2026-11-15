import Foundation

/// What the server says is on screen: the person's components and every
/// setting's current value. Mirrors `CanvasState` in `convex/canvas.ts`.
///
/// Decoding is deliberately forgiving. A newer server may send a component
/// type, slot or action this build doesn't know; those are kept as raw strings
/// and simply not drawn, so an older app never fails to load its canvas.
struct CanvasState: Codable, Equatable {
    var components: [Component] = []
    var settings: [Setting] = []

    static let empty = CanvasState()
}

struct Component: Codable, Equatable, Identifiable {
    var key: String
    var type: String
    var slot: String?
    var parent: String?
    var order: Double = 0
    var label: String?
    var icon: String?
    var text: String?
    var source: String?
    var style: String?
    /// A text field that can also send photos.
    var attach: Bool?
    var settingKey: String?
    var action: Action?

    var id: String { key }
    /// How a panel appears. Anything this build doesn't know is a sheet.
    var panelStyle: PanelStyle { style.flatMap(PanelStyle.init(rawValue:)) ?? .sheet }
    var kind: Kind? { Kind(rawValue: type) }
    var canvasSlot: Slot? { slot.flatMap(Slot.init(rawValue:)) }

    enum Kind: String {
        case button, panel, list, text, textInput, setting
    }

    struct Action: Codable, Equatable {
        var kind: String
        var panel: String?
        var text: String?
        var key: String?
        var value: SettingValue?
        /// `sendImage`: "camera" or "library"; nil asks each time.
        var from: String?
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
    var custom: Bool = false

    var id: String { key }

    struct Option: Codable, Equatable, Hashable {
        var value: String
        var label: String
    }
}

/// A setting holds either a switch position or a piece of text.
enum SettingValue: Codable, Equatable {
    case bool(Bool)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = .bool(flag)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let flag): try container.encode(flag)
        case .string(let text): try container.encode(text)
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

    var isFromPerson: Bool { role == "user" }
}

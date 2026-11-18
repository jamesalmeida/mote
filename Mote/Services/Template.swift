import Foundation

/// Fills in a row template: "{title}" becomes the row's title, "{start|time}"
/// its start as a time of day. The formats are the server's (`vocabulary.ts`).
enum Template {
    private static let reference = /\{([a-zA-Z][a-zA-Z0-9]*)(?:\|([a-z]+))?\}/

    /// The words for one part of a row; nil when nothing in it had a value.
    static func render(_ template: String?, _ row: SourceRow?, locale: Locale = .current, zone: TimeZone = .current) -> String? {
        guard let template else { return nil }
        var filledAny = false
        var referenced = false
        let text = template.replacing(reference) { match in
            referenced = true
            guard let value = row?[String(match.output.1)] else { return "" }
            let words = format(value, as: match.output.2.map(String.init), allDay: row?["allDay"] == .bool(true), locale: locale, zone: zone)
            if !words.isEmpty { filledAny = true }
            return words
        }
        if referenced && !filledAny { return nil }
        return tidy(text)
    }

    /// The field to count down to, when a template is just "{field|countdown}".
    static func countdown(_ template: String?) -> String? {
        guard let template, let match = template.wholeMatch(of: reference), match.output.2 == "countdown" else { return nil }
        return String(match.output.1)
    }

    /// An action with the row's values put into its words and arguments.
    static func fill(_ action: Component.Action, _ row: SourceRow?) -> Component.Action {
        guard let row else { return action }
        var filled = action
        let put: (String?) -> String? = { text in text.map { render($0, row) ?? "" } }
        filled.text = put(action.text)
        filled.confirm = put(action.confirm)
        if case .string(let value) = action.value { filled.value = .string(render(value, row) ?? "") }
        filled.args = action.args?.mapValues { render($0, row) ?? "" }
        return filled
    }

    static func format(_ value: FieldValue, as format: String?, allDay: Bool = false, locale: Locale = .current, zone: TimeZone = .current) -> String {
        switch value {
        case .text(let text): return text
        case .number(let number): return number.formatted()
        case .bool(let flag): return flag ? "Yes" : "No"
        case .pictures(let addresses): return addresses.count == 1 ? "1 picture" : "\(addresses.count) pictures"
        case .shown(let items): return items.map(\.title).joined(separator: ", ")
        case .date(let date):
            var style: Date.FormatStyle
            switch format {
            case "time":
                if allDay { return "All day" }
                style = .dateTime.hour().minute()
            case "date": style = .dateTime.month(.abbreviated).day()
            case "day": style = .dateTime.weekday(.wide).month(.wide).day()
            case "countdown":
                var relative = Date.RelativeFormatStyle(presentation: .named)
                relative.locale = locale
                return date.formatted(relative)
            default:
                style = allDay ? .dateTime.weekday(.abbreviated).month(.abbreviated).day() : .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
            }
            style.locale = locale
            style.timeZone = zone
            return date.formatted(style)
        }
    }

    /// No dangling separators where a field was empty, and a range whose ends
    /// read the same ("All day – All day") reads once.
    static func tidy(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespaces)
        for separator in ["·", "–", "-", ",", "at"] {
            while result.hasPrefix(separator + " ") { result = String(result.dropFirst(separator.count + 1)) }
            while result.hasSuffix(" " + separator) { result = String(result.dropLast(separator.count + 1)) }
        }
        // Each " · " part on its own: a range whose ends read the same reads once.
        result = result.components(separatedBy: " · ").map { part in
            let ends = part.components(separatedBy: " – ")
            return ends.count == 2 && ends[0] == ends[1] ? ends[0] : part
        }.joined(separator: " · ")
        return result.trimmingCharacters(in: .whitespaces)
    }
}

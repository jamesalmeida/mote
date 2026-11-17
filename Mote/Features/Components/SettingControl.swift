import SwiftUI

/// A working control for one setting: whichever control part the person
/// asked for (`part`), or the usual one for the setting's kind. Used for a
/// control bound to a setting, and for each row of a settings list.
struct SettingControl: View {
    let setting: Setting
    var part: Component.Kind? = nil
    var look: String? = nil
    var label: String? = nil
    let placement: ComponentView.Placement

    @Environment(CanvasStore.self) private var store

    private var title: String { label ?? setting.label }

    var body: some View {
        switch placement {
        case .panel:
            control
        case .canvas:
            control
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .frame(maxWidth: 360)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    @ViewBuilder private var control: some View {
        switch setting.kind {
        case "toggle":
            Toggle(title, isOn: Binding(
                get: { setting.value.boolValue ?? false },
                set: { store.set(setting.key, to: .bool($0)) }
            ))
        case "choice":
            let picker = Picker(title, selection: Binding(
                get: { setting.value.stringValue ?? "" },
                set: { store.set(setting.key, to: .string($0)) }
            )) {
                ForEach(setting.options ?? [], id: \.self) { option in
                    Text(option.label).tag(option.value)
                }
            }
            switch look {
            case "segmented": picker.pickerStyle(.segmented)
            case "inline": picker.pickerStyle(.inline)
            default: picker.pickerStyle(.menu)
            }
        case "text":
            TextSetting(setting: setting, title: title)
        case "number":
            if part == .slider {
                SliderSetting(setting: setting, title: title)
            } else {
                Stepper(value: Binding(
                    get: { setting.value.numberValue ?? setting.min ?? 0 },
                    set: { store.set(setting.key, to: .number($0)) }
                ), in: (setting.min ?? 0)...(setting.max ?? 100), step: setting.step ?? 1) {
                    LabeledContent(title, value: (setting.value.numberValue ?? 0).formatted())
                }
            }
        case "date":
            DatePicker(title, selection: Binding(
                get: { Self.date(from: setting.value) ?? .now },
                set: { store.set(setting.key, to: .string(Self.text(from: $0))) }
            ), displayedComponents: Self.components(for: look))
        default:
            // A kind from a newer server: show the value, read-only.
            LabeledContent(title, value: setting.value.description)
        }
    }

    static func components(for look: String?) -> DatePickerComponents {
        switch look {
        case "time": .hourAndMinute
        case "dateAndTime": [.date, .hourAndMinute]
        default: .date
        }
    }

    /// Dates are kept as ISO 8601 text with the phone's offset, as the model writes them.
    static func date(from value: SettingValue) -> Date? {
        guard let text = value.stringValue else { return nil }
        return try? Date(text, strategy: .iso8601)
    }

    static func text(from date: Date, zone: TimeZone = .current) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = zone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

/// A number dragged between its setting's limits, saved when the drag ends.
private struct SliderSetting: View {
    let setting: Setting
    let title: String

    @Environment(CanvasStore.self) private var store
    @State private var draft: Double?

    var body: some View {
        let low = setting.min ?? 0
        let high = max(setting.max ?? 100, low + 1)
        let current = draft ?? setting.value.numberValue ?? low
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title, value: current.formatted())
            Slider(
                value: Binding(get: { current }, set: { draft = $0 }),
                in: low...high,
                step: setting.step ?? 1
            ) { editing in
                guard !editing, let draft else { return }
                store.set(setting.key, to: .number(draft))
                self.draft = nil
            }
            .accessibilityLabel(title)
        }
    }
}

/// Text settings save when the person finishes editing, not on every keystroke.
private struct TextSetting: View {
    let setting: Setting
    let title: String

    @Environment(CanvasStore.self) private var store
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $draft)
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(commit)
        }
        .onAppear { draft = setting.value.stringValue ?? "" }
        .onChange(of: setting.value) { _, fresh in
            if !focused { draft = fresh.stringValue ?? "" }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { commit() }
        }
    }

    private func commit() {
        store.set(setting.key, to: .string(draft.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}

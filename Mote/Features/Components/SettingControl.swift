import SwiftUI

/// A working control for one setting: a switch, a picker or a text field,
/// chosen by the setting's kind. Used both in settings lists and for single
/// settings the person asked to have on the canvas.
struct SettingControl: View {
    let setting: Setting
    let placement: ComponentView.Placement

    @Environment(CanvasStore.self) private var store

    var body: some View {
        switch placement {
        case .panel:
            control
        case .canvas:
            control
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .frame(maxWidth: 360)
                .glassEffect(.regular, in: Capsule())
        }
    }

    @ViewBuilder private var control: some View {
        switch setting.kind {
        case "toggle":
            Toggle(setting.label, isOn: Binding(
                get: { setting.value.boolValue ?? false },
                set: { store.set(setting.key, to: .bool($0)) }
            ))
        case "choice":
            Picker(setting.label, selection: Binding(
                get: { setting.value.stringValue ?? "" },
                set: { store.set(setting.key, to: .string($0)) }
            )) {
                ForEach(setting.options ?? [], id: \.self) { option in
                    Text(option.label).tag(option.value)
                }
            }
            .pickerStyle(.menu)
        case "text":
            TextSetting(setting: setting)
        default:
            // A kind from a newer server: show the value, read-only.
            LabeledContent(setting.label, value: setting.value.stringValue ?? "")
        }
    }
}

/// Text settings save when the person finishes editing, not on every keystroke.
private struct TextSetting: View {
    let setting: Setting

    @Environment(CanvasStore.self) private var store
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent(setting.label) {
            TextField(setting.label, text: $draft)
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

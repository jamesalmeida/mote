import SwiftUI

/// Draws one generated component. `Placement` picks the styling: glass chrome
/// when it floats on the canvas, plain system rows inside a panel's list.
struct ComponentView: View {
    enum Placement {
        case canvas, panel
    }

    let component: Component
    let placement: Placement

    @Environment(CanvasStore.self) private var store
    @Environment(Conversation.self) private var conversation
    @Environment(PanelRouter.self) private var router

    var body: some View {
        switch component.kind {
        case .button:
            GeneratedButton(component: component, placement: placement) {
                CanvasActions(store: store, conversation: conversation, router: router).run(component.action)
            }
        case .text:
            Text(component.text ?? "")
                .font(placement == .canvas ? .callout : .body)
                .foregroundStyle(placement == .canvas ? .secondary : .primary)
                .multilineTextAlignment(.center)
        case .textInput:
            MessageField(placeholder: component.text, placement: placement)
        case .setting:
            if let key = component.settingKey, let setting = store.setting(key) {
                SettingControl(setting: setting, placement: placement)
            }
        case .list, .panel, .none:
            // Lists are drawn by their panel; panels by the router; unknown types not at all.
            EmptyView()
        }
    }
}

private struct GeneratedButton: View {
    let component: Component
    let placement: ComponentView.Placement
    let action: () -> Void

    @Environment(CanvasStore.self) private var store

    /// The symbol to draw, only if this OS actually has it. Models misremember names.
    private var symbol: String? {
        guard let icon = component.icon, UIImage(systemName: icon) != nil else { return nil }
        return icon
    }

    private var spokenLabel: String {
        if let label = component.label { return label }
        if component.action?.kind == "openPanel", let key = component.action?.panel, let title = store.panel(key)?.text {
            return title
        }
        return component.key.replacingOccurrences(of: "_", with: " ").capitalized
    }

    var body: some View {
        Button(action: action) {
            switch placement {
            case .canvas: canvasLabel
            case .panel: panelLabel
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenLabel)
    }

    @ViewBuilder private var canvasLabel: some View {
        if let label = component.label {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(label).lineLimit(1)
            }
            .font(.body.weight(.medium))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            Image(systemName: symbol ?? "circle.dashed")
                .font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: Circle())
        }
    }

    @ViewBuilder private var panelLabel: some View {
        if let symbol {
            Label(spokenLabel, systemImage: symbol)
        } else {
            Text(spokenLabel)
        }
    }
}

/// A place to type to Mote instead of speaking.
private struct MessageField: View {
    let placeholder: String?
    let placement: ComponentView.Placement

    @Environment(Conversation.self) private var conversation
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(placeholder ?? "Message", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
                .accessibilityLabel("Message to Mote")
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 26))
                    // The arrow is small; the place to tap shouldn't be.
                    .frame(width: 40, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(trimmed.isEmpty)
            .accessibilityLabel("Send")
        }
        .modifier(FieldChrome(placement: placement))
    }

    private func send() {
        guard !trimmed.isEmpty else { return }
        conversation.say(trimmed)
        draft = ""
        // Put the keyboard away: it covers the orb, and the answer is about to appear there.
        focused = false
    }
}

private struct FieldChrome: ViewModifier {
    let placement: ComponentView.Placement

    func body(content: Content) -> some View {
        switch placement {
        case .canvas:
            content
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .frame(maxWidth: 520)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        case .panel:
            content
        }
    }
}

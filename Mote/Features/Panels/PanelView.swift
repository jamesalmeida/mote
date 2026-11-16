import SwiftUI

/// A generated panel: a sheet with a title and whatever the person asked to
/// have inside it. Looked up by key on every draw, so edits the model makes
/// while it's open appear in place, and removal closes it.
struct PanelView: View {
    let panelKey: String

    @Environment(CanvasStore.self) private var store
    @Environment(PanelRouter.self) private var router

    var body: some View {
        NavigationStack {
            Group {
                if let panel = store.panel(panelKey) {
                    content(for: panel)
                        .navigationTitle(panel.text ?? "")
                } else {
                    ContentUnavailableView("This panel was removed", systemImage: "rectangle.dashed")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { router.open = nil }
                }
            }
        }
        .onChange(of: store.panel(panelKey) == nil) { _, removed in
            if removed { router.open = nil }
        }
    }

    @ViewBuilder
    private func content(for panel: Component) -> some View {
        let children = store.children(of: panel.key)
        if children.isEmpty {
            ContentUnavailableView(
                "Nothing here yet",
                systemImage: "square.dashed",
                description: Text("Ask Mote to put something in this panel.")
            )
        } else if let buttons = Self.barButtons(among: children) {
            // History on its own gets the whole sheet, so it can open at the
            // latest message; buttons asked for alongside it go in the top bar.
            HistoryList(embedded: false)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        ForEach(buttons) { button in
                            ComponentView(component: button, placement: .panel)
                        }
                    }
                }
        } else {
            List {
                ForEach(children) { child in
                    section(for: child)
                }
            }
        }
    }

    /// The buttons to put in the top bar, when a panel holds the conversation
    /// and otherwise only buttons; nil for any other panel. Pure.
    static func barButtons(among children: [Component]) -> [Component]? {
        let lists = children.filter { $0.kind == .list }
        let buttons = children.filter { $0.kind == .button }
        guard lists.count == 1, lists[0].source == "chat.history", buttons.count == children.count - 1 else { return nil }
        return buttons
    }

    @ViewBuilder
    private func section(for child: Component) -> some View {
        switch (child.kind, child.source) {
        case (.list, "chat.history"):
            Section { HistoryList(embedded: true) }
        case (.list, "settings.all"):
            Section {
                ForEach(store.state.settings) { setting in
                    SettingControl(setting: setting, placement: .panel)
                }
            }
        case (.list, "models.available"):
            Section { ModelList() }
        case (.list, "calendar.today"):
            Section("Today") { CalendarList(span: .today) }
        case (.list, "calendar.upcoming"):
            Section("Next seven days") { CalendarList(span: .upcoming) }
        case (.list, "reminders.open"):
            Section("Reminders") { RemindersList() }
        case (.list, "alarms.all"):
            Section("Timers and alarms") { AlarmsList() }
        case (.list, "memories.all"):
            Section {
                MemoriesList()
            } footer: {
                Text("Swipe one away to forget it. The same on all your devices.")
            }
        case (.list, _):
            // A data source from a newer server than this build.
            EmptyView()
        default:
            ComponentView(component: child, placement: .panel)
        }
    }
}

/// The AI models as a pick-one list. Tapping a row switches from the next reply.
private struct ModelList: View {
    @Environment(CanvasStore.self) private var store

    var body: some View {
        if let setting = store.setting("model") {
            ForEach(setting.options ?? [], id: \.self) { option in
                Button {
                    store.set("model", to: .string(option.value))
                } label: {
                    HStack {
                        Text(option.label)
                            .foregroundStyle(.primary)
                        Spacer()
                        if setting.value.stringValue == option.value {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(setting.value.stringValue == option.value ? .isSelected : [])
            }
        }
    }
}

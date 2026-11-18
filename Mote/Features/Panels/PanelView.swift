import SwiftUI

/// A generated panel: a sheet or drawer with a title and whatever the person
/// asked to have inside it. Looked up by key on every draw, so edits the model
/// makes while it's open appear in place, and removal closes it.
///
/// Its body is a system list: a section part is a section, a list part gives
/// its rows, and anything else is a row. Buttons and menus placed in the
/// toolbar sit in the top bar instead.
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
                ToolbarItemGroup(placement: .topBarLeading) {
                    ForEach(store.children(of: panelKey).filter(\.isInToolbar)) { item in
                        ComponentView(component: item, placement: .panel)
                    }
                }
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
        let body = store.children(of: panel.key).filter { !$0.isInToolbar }
        if body.isEmpty {
            ContentUnavailableView(
                "Nothing here yet",
                systemImage: "square.dashed",
                description: Text("Ask Mote to put something in this panel.")
            )
        } else if let only = Self.standaloneList(in: body, sources: store.state.sources) {
            // A conversation on its own gets the whole panel, so it can open at the latest message.
            SourceList(component: only, standalone: true)
        } else {
            List {
                ForEach(body) { child in
                    row(for: child, among: body)
                }
            }
        }
    }

    @ViewBuilder
    private func row(for child: Component, among siblings: [Component]) -> some View {
        switch child.kind {
        case .section:
            let inside = store.children(of: child.key)
            Section {
                ForEach(inside) { part in
                    if part.kind == .list {
                        SourceList(component: part)
                    } else {
                        ComponentView(component: part, placement: .panel)
                    }
                }
            } header: {
                if let title = child.text { Text(title) }
            } footer: {
                if let footer = child.footer { Text(footer) }
            }
        case .list:
            // Beside other things, a list is headed by what it shows.
            SourceList(component: child, heading: siblings.count > 1 ? child.source.flatMap { store.state.sources?[$0]?.title } : nil)
        default:
            ComponentView(component: child, placement: .panel)
        }
    }

    /// The panel's one list when that is all it holds and it is a
    /// conversation; nil otherwise. Pure.
    static func standaloneList(in body: [Component], sources: [String: SourceInfo]?) -> Component? {
        guard body.count == 1, let only = body.first, only.kind == .list else { return nil }
        let look = only.look ?? only.source.flatMap { sources?[$0]?.look }
        // A conversation opens at its latest message; a day's timeline at now.
        if look == "messages" || look == "timeline" { return only }
        if look == "calendar", (only.range?.days ?? 1) == 1 { return only }
        return nil
    }
}

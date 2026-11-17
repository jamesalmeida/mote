import SwiftUI

/// A list part: its source's rows, live, drawn in its look. One view for
/// every source; what differs between them is data (`vocabulary.ts` on the
/// server, `Sources` here).
///
/// `standalone` draws it as its own scrolling list (a panel holding only a
/// conversation, which opens at the latest message); otherwise it gives rows
/// to the panel's list, under `heading` if there is one.
struct SourceList: View {
    let component: Component
    var heading: String? = nil
    var standalone = false

    @Environment(CanvasStore.self) private var store
    @Environment(Conversation.self) private var conversation
    @Environment(PanelRouter.self) private var router

    @State private var streamed: [SourceRow] = []
    @State private var hasLoaded = false
    @State private var problem: String?

    private var source: String { component.source ?? "" }
    private var info: SourceInfo? { store.state.sources?[source] }
    private var look: String { component.look ?? info?.look ?? "rows" }

    var body: some View {
        let feed = Sources.feed(source, store: store)
        let rows: [SourceRow] = if case .observed(let read) = feed { read() } else { streamed }
        let loaded = if case .observed = feed { true } else { hasLoaded }
        Group {
            if standalone {
                ScrollViewReader { proxy in
                    List { content(rows, loaded: loaded) }
                        .onChange(of: rows.last?.id) { _, latest in
                            guard let latest, look == "messages" else { return }
                            withAnimation { proxy.scrollTo(latest, anchor: .bottom) }
                        }
                }
            } else if let heading {
                Section(heading) { content(rows, loaded: loaded) }
            } else {
                content(rows, loaded: loaded)
            }
        }
        .task(id: source) { await follow(feed) }
    }

    @ViewBuilder private func content(_ rows: [SourceRow], loaded: Bool) -> some View {
        if let problem {
            AccessProblem(message: problem)
        } else if rows.isEmpty {
            Text(loaded ? info?.empty ?? "Nothing here yet." : "Loading…")
                .foregroundStyle(.secondary)
        } else {
            ForEach(rows) { row in
                item(row)
                    .id(row.id)
            }
        }
    }

    @ViewBuilder private func item(_ row: SourceRow) -> some View {
        let actions = CanvasActions(store: store, conversation: conversation, router: router)
        let drawn = Group {
            switch look {
            case "messages": MessageRow(row: row)
            case "controls":
                if case .text(let key) = row["key"], let setting = store.setting(key) {
                    SettingControl(setting: setting, placement: .panel)
                }
            default: TemplateRow(row: row, template: component.row ?? info?.row)
            }
        }
        Group {
            let template = component.row ?? info?.row
            if look == "rows", template?.toggle != nil {
                // The switch is the control: flipping it does what tapping the row would.
                TemplateRow(row: row, template: template) {
                    if let tap = component.tap { actions.run(tap, row: row) }
                }
            } else if let tap = component.tap {
                Button { actions.run(tap, row: row) } label: { drawn.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            } else {
                drawn
            }
        }
        .swipeActions {
            ForEach(Array((component.swipe ?? []).enumerated()), id: \.offset) { _, swipe in
                Button(role: swipe.destructive == true ? .destructive : nil) {
                    actions.run(swipe.action, row: row)
                } label: {
                    if let icon = swipe.icon, UIImage(systemName: icon) != nil {
                        Label(swipe.label, systemImage: icon)
                    } else {
                        Text(swipe.label)
                    }
                }
            }
        }
    }

    /// Follows a streamed source while the list is on screen; reconnects if it drops.
    private func follow(_ feed: Sources.Feed?) async {
        guard case .streamed(let open) = feed else { return }
        while !Task.isCancelled {
            do {
                for try await rows in open() {
                    withAnimation { streamed = rows }
                    hasLoaded = true
                    problem = nil
                }
                return
            } catch {
                hasLoaded = true
                // Phone data the person hasn't allowed: say so, and don't keep asking.
                if source.hasPrefix("calendar") || source == "reminders" {
                    problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    return
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}

/// A row drawn from its template: icon, title, subtitle, a detail on the
/// trailing side (a live countdown when that is all it is), and a checkmark.
struct TemplateRow: View {
    let row: SourceRow
    let template: Component.RowTemplate?
    /// Called when the row's switch is flipped, if it has one.
    var onToggle: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let icon = Template.render(template?.icon, row), UIImage(systemName: icon) != nil {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Template.render(template?.title, row) ?? row.id)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                if let subtitle = Template.render(template?.subtitle, row) {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let field = Template.countdown(template?.detail), case .date(let date) = row[field] {
                Text(timerInterval: Date.now...max(date, .now), countsDown: true)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else if let detail = Template.render(template?.detail, row) {
                Text(detail)
                    .foregroundStyle(.secondary)
            }
            if let toggle = template?.toggle {
                let isOn = Template.render(toggle, row) == "Yes"
                Toggle(Template.render(template?.title, row) ?? "", isOn: Binding(get: { isOn }, set: { _ in onToggle?() }))
                    .labelsHidden()
            }
            if let checked = template?.checked, Template.render(checked, row) == "Yes" {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Selected")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A message: who said it, any pictures, and the words.
struct MessageRow: View {
    let row: SourceRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if case .text(let speaker) = row["speaker"] {
                Text(speaker)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if case .pictures(let images) = row["images"], !images.isEmpty {
                HStack(spacing: 6) {
                    ForEach(images, id: \.self) { address in
                        AsyncImage(url: URL(string: address)) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color(.secondarySystemFill)
                        }
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("Picture")
                    }
                }
            }
            if case .text(let words) = row["text"], !words.isEmpty {
                Text(words)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Shown in place of a list when the phone wouldn't hand over the data.
struct AccessProblem: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .foregroundStyle(.secondary)
            if let settings = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings", destination: settings)
            }
        }
    }
}

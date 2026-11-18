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
        let feed = Sources.feed(source, range: component.range, store: store)
        let rows: [SourceRow] = if case .observed(let read) = feed { read() } else { streamed }
        let loaded = if case .observed = feed { true } else { hasLoaded }
        Group {
            if standalone, look == "timeline" || look == "calendar" {
                // The timeline scrolls itself, to now.
                content(rows, loaded: loaded)
            } else if standalone {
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
        .task(id: "\(source) \(component.range?.from ?? "today") \(component.range?.days ?? 1)") { await follow(feed) }
    }

    @ViewBuilder private func content(_ rows: [SourceRow], loaded: Bool) -> some View {
        if let problem {
            AccessProblem(message: problem)
        } else if look == "timeline" || (look == "calendar" && (component.range?.days ?? 1) == 1) {
            TimelineLook(rows: rows, range: component.range ?? .init(days: 1), template: component.row ?? info?.row, standalone: standalone) { row in
                if let tap = component.tap { CanvasActions(store: store, conversation: conversation, router: router).run(tap, row: row) }
            }
        } else if look == "calendar" {
            CalendarLook(rows: rows, range: component.range ?? .init(days: 1), empty: loaded ? info?.empty ?? "Nothing then." : "Loading…") { row in
                item(row)
            }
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
            // What was shown on screen with this answer; a tap shows it again.
            if case .shown(let items) = row["shown"] {
                ForEach(items, id: \.self) { item in
                    Button {
                        Task { try? await MoteBackend().showAgain(item.id) }
                    } label: {
                        Label(item.title, systemImage: "rectangle.portrait.on.rectangle.portrait")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .accessibilityHint("Shows it again")
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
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

/// Dated rows on a calendar (the `calendar` look, issues #11 and #15). A day
/// or a few are an agenda grouped by day; more are a month grid, where
/// tapping a day shows what is on it. Any source whose rows have a `start`
/// can be drawn this way; each row is drawn by `row`, so taps and swipes
/// work as in any list.
struct CalendarLook<Row: View>: View {
    let rows: [SourceRow]
    let range: Component.DayRange
    let empty: String
    @ViewBuilder let row: (SourceRow) -> Row

    @State private var picked: Date?
    private var calendar: Calendar { .current }

    var body: some View {
        let (start, end) = range.interval()
        let byDay = Self.byDay(rows, calendar: calendar)
        if range.days > 7 {
            MonthGrid(start: start, end: end, counts: byDay.mapValues(\.count), picked: $picked)
            let day = picked ?? Self.firstDayWithEvents(byDay, from: start, to: end, calendar: calendar) ?? start
            dayRows(day, byDay[day] ?? [], showsDate: true)
        } else if range.days == 1 {
            if rows.isEmpty { Text(empty).foregroundStyle(.secondary) } else { ForEach(rows) { row($0) } }
        } else {
            ForEach(Self.days(from: start, to: end, calendar: calendar), id: \.self) { day in
                dayRows(day, byDay[day] ?? [], showsDate: true)
            }
        }
    }

    @ViewBuilder private func dayRows(_ day: Date, _ events: [SourceRow], showsDate: Bool) -> some View {
        Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(calendar.isDateInToday(day) ? Color.accentColor : .secondary)
        if events.isEmpty {
            Text("Nothing on")
                .foregroundStyle(.tertiary)
        } else {
            ForEach(events) { row($0) }
        }
    }

    /// Rows by the day they start, in order. Pure.
    static func byDay(_ rows: [SourceRow], calendar: Calendar) -> [Date: [SourceRow]] {
        var days: [Date: [SourceRow]] = [:]
        for row in rows {
            guard case .date(let start) = row["start"] else { continue }
            days[calendar.startOfDay(for: start), default: []].append(row)
        }
        return days
    }

    static func days(from start: Date, to end: Date, calendar: Calendar) -> [Date] {
        var days: [Date] = []
        var day = start
        while day < end, days.count < 62 {
            days.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end
        }
        return days
    }

    static func firstDayWithEvents(_ byDay: [Date: [SourceRow]], from start: Date, to end: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: .now)
        if today >= start, today < end { return today }
        return byDay.keys.filter { $0 >= start && $0 < end }.min()
    }
}

/// A month-style grid of the days in a range: each day's number, with a dot
/// for each thing on it (up to three). Tapping a day picks it.
private struct MonthGrid: View {
    let start: Date
    let end: Date
    let counts: [Date: Int]
    @Binding var picked: Date?

    private var calendar: Calendar { .current }

    var body: some View {
        let days = CalendarLook<EmptyView>.days(from: start, to: end, calendar: calendar)
        // Blank cells before the first day, so each day sits under its weekday.
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let symbols = Array(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1)...] + calendar.veryShortStandaloneWeekdaySymbols[..<(calendar.firstWeekday - 1)])
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 36) }
            ForEach(days, id: \.self) { day in
                let isPicked = picked.map { calendar.isDate($0, inSameDayAs: day) } ?? calendar.isDateInToday(day)
                Button {
                    picked = day
                } label: {
                    VStack(spacing: 3) {
                        Text(day.formatted(.dateTime.day()))
                            .font(.callout.weight(calendar.isDateInToday(day) ? .bold : .regular))
                            .foregroundStyle(isPicked ? Color.white : calendar.isDateInToday(day) ? Color.accentColor : Color.primary)
                            .frame(width: 30, height: 30)
                            .background(isPicked ? Circle().fill(Color.accentColor) : nil)
                        HStack(spacing: 2) {
                            ForEach(0..<min(counts[day] ?? 0, 3), id: \.self) { _ in
                                Circle().fill(Color.accentColor.opacity(0.7)).frame(width: 4, height: 4)
                            }
                        }
                        .frame(height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .accessibilityValue("\(counts[day] ?? 0) events")
            }
        }
        .padding(.vertical, 4)
    }
}

import SwiftUI

/// Rows on a timeline of the day (the `timeline` look; one day of the
/// `calendar` look). Hours down the side, each row a block from its `at` to
/// its `until`, tinted, with overlapping rows side by side; rows with no
/// time, or all day, along the top; a line marking now. Which fields give
/// the time and colour is the row template's (`at`, `until`, `tint`), so any
/// source with a date can be drawn this way.
struct TimelineLook: View {
    let rows: [SourceRow]
    let range: Component.DayRange
    let template: Component.RowTemplate?
    /// The panel holds nothing else: the timeline fills it and opens at now.
    var standalone = false
    let tap: (SourceRow) -> Void

    private var calendar: Calendar { .current }

    var body: some View {
        let (start, end) = range.interval()
        let days = CalendarLook<EmptyView>.days(from: start, to: end, calendar: calendar)
        let items = rows.compactMap { TimelineItem(row: $0, template: template) }
        if standalone {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(days, id: \.self) { day in
                            dayView(day, items: items, showsHeading: days.count > 1)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                // Open at now on today, else at the first thing on; again once the rows arrive.
                .task(id: rows.count) {
                    try? await Task.sleep(for: .milliseconds(150))
                    proxy.scrollTo(DayTimeline.anchor, anchor: UnitPoint(x: 0.5, y: 0.25))
                }
            }
        } else {
            ForEach(days, id: \.self) { day in
                dayView(day, items: items, showsHeading: days.count > 1)
            }
        }
    }

    @ViewBuilder private func dayView(_ day: Date, items: [TimelineItem], showsHeading: Bool) -> some View {
        let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let mine = items.filter { $0.start < next && ($0.end ?? $0.start) >= day }
        VStack(alignment: .leading, spacing: 8) {
            if showsHeading {
                Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.headline)
                    .foregroundStyle(calendar.isDateInToday(day) ? Color.red : .primary)
            }
            DayTimeline(day: day, items: mine, compact: !standalone, tap: tap)
        }
    }
}

/// One row placed on a timeline.
struct TimelineItem: Identifiable {
    let row: SourceRow
    let start: Date
    let end: Date?
    let allDay: Bool
    let title: String
    let subtitle: String?
    let detail: String?
    let tint: Color
    var id: String { row.id }

    init?(row: SourceRow, template: Component.RowTemplate?) {
        let at = Self.field(template?.at ?? "{start}")
        guard case .date(let start) = row[at] else { return nil }
        self.row = row
        self.start = start
        if case .date(let end) = row[Self.field(template?.until ?? "{end}")] { self.end = end } else { end = nil }
        allDay = row["allDay"] == .bool(true)
        title = Template.render(template?.title, row) ?? row.id
        subtitle = Template.render(template?.subtitle, row)
        detail = allDay ? nil : Template.render(template?.detail, row)
        tint = Self.color(Template.render(template?.tint, row)) ?? .accentColor
    }

    /// "{start}" → "start".
    static func field(_ template: String) -> String {
        template.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
    }

    /// #RRGGBB → a colour. Pure.
    static func color(_ hex: String?) -> Color? {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

/// Where each timed item sits: its column among the ones it overlaps, and how
/// many columns that group has. Pure.
enum TimelineLayout {
    struct Slot: Equatable { var column: Int; var columns: Int }

    static func place(_ items: [(id: String, start: Date, end: Date)]) -> [String: Slot] {
        let sorted = items.sorted { $0.start == $1.start ? $0.end > $1.end : $0.start < $1.start }
        var result: [String: Slot] = [:]
        var group: [(id: String, end: Date, column: Int)] = []
        var groupEnd = Date.distantPast
        func close() {
            let columns = (group.map(\.column).max() ?? 0) + 1
            for member in group { result[member.id] = Slot(column: member.column, columns: columns) }
            group = []
        }
        for item in sorted {
            if item.start >= groupEnd, !group.isEmpty { close() }
            // The first column whose last item has ended.
            var column = 0
            while group.contains(where: { $0.column == column && $0.end > item.start }) { column += 1 }
            group.append((item.id, item.end, column))
            groupEnd = max(groupEnd, item.end)
        }
        if !group.isEmpty { close() }
        return result
    }
}

/// One day: all-day items along the top, then the hours with the timed items as blocks.
private struct DayTimeline: View {
    static let anchor = "timeline-focus"

    let day: Date
    let items: [TimelineItem]
    /// Inside a list beside other things: only the hours that matter.
    let compact: Bool
    let tap: (SourceRow) -> Void

    private let hourHeight: CGFloat = 60
    private let labelWidth: CGFloat = 52
    private var calendar: Calendar { .current }

    var body: some View {
        let allDay = items.filter(\.allDay)
        let timed = items.filter { !$0.allDay }
        let hours = hourRange(timed)
        VStack(alignment: .leading, spacing: 6) {
            if !allDay.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Text("all-day").font(.caption).foregroundStyle(.secondary).frame(width: labelWidth - 8, alignment: .trailing)
                    VStack(spacing: 4) {
                        ForEach(allDay) { item in
                            Button { tap(item.row) } label: {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8).padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(item.tint.opacity(0.2)))
                                    .foregroundStyle(item.tint.mix(with: .black, by: 0.35))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            GeometryReader { geometry in
                let width = geometry.size.width - labelWidth
                let slots = TimelineLayout.place(timed.map { ($0.id, $0.start, end(of: $0)) })
                ZStack(alignment: .topLeading) {
                    ForEach(hours, id: \.self) { hour in
                        HStack(alignment: .center, spacing: 6) {
                            Text(label(hour)).font(.caption).foregroundStyle(.secondary).frame(width: labelWidth - 6, alignment: .trailing)
                            Rectangle().fill(Color.secondary.opacity(0.25)).frame(height: 0.5)
                        }
                        .offset(y: y(hour: Double(hour), first: hours.lowerBound) - 7)
                    }
                    ForEach(timed) { item in
                        let slot = slots[item.id] ?? .init(column: 0, columns: 1)
                        let top = y(of: item.start, first: hours.lowerBound)
                        let height = max(y(of: end(of: item), first: hours.lowerBound) - top, 26) - 2
                        block(item, height: height)
                            .frame(width: width / CGFloat(slot.columns) - 3, height: height)
                            .offset(x: labelWidth + width / CGFloat(slot.columns) * CGFloat(slot.column), y: top)
                    }
                    if calendar.isDateInToday(day) { nowLine(width: geometry.size.width, first: hours.lowerBound) }
                    // Where a standalone timeline opens: now, or the first thing on.
                    // A one-point view laid out at that height (an offset wouldn't
                    // move its layout frame, which is what scrolling goes by).
                    VStack(spacing: 0) {
                        Color.clear.frame(width: 1, height: max(focusY(timed, first: hours.lowerBound), 0))
                        Color.clear.frame(width: 1, height: 1).id(Self.anchor)
                    }
                }
            }
            .frame(height: CGFloat(hours.count - 1) * hourHeight + 8)
        }
    }

    private func block(_ item: TimelineItem, height: CGFloat) -> some View {
        let ink = item.tint.mix(with: .black, by: 0.35)
        return Button { tap(item.row) } label: {
            HStack(alignment: .top, spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(item.tint).frame(width: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(height > 60 ? 2 : 1)
                    if height > 44, let subtitle = item.subtitle {
                        Label(subtitle, systemImage: "mappin.circle").font(.caption).lineLimit(1)
                    }
                    if height > 62, let detail = item.detail {
                        Label(detail, systemImage: "clock").font(.caption).lineLimit(1)
                    }
                }
                .foregroundStyle(ink)
                Spacer(minLength: 0)
            }
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8).fill(item.tint.opacity(0.18)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func nowLine(width: CGFloat, first: Int) -> some View {
        let top = y(of: .now, first: first)
        return ZStack(alignment: .leading) {
            Rectangle().fill(Color.red).frame(width: width - labelWidth + 6, height: 1.5).offset(x: labelWidth - 6)
            Text(Date.now.formatted(date: .omitted, time: .shortened))
                .font(.caption2.weight(.bold)).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.red))
        }
        .offset(y: top - 8)
        .accessibilityLabel("Now")
    }

    /// The hours shown: the whole day in a panel of its own; in a list, from
    /// a little before the first thing to a little after the last.
    private func hourRange(_ timed: [TimelineItem]) -> ClosedRange<Int> {
        guard compact else { return 0...24 }
        let starts = timed.map { calendar.component(.hour, from: max($0.start, day)) }
        let ends = timed.map { hourOf(end(of: $0)).rounded(.up) }
        var first = min(starts.min() ?? 8, 8)
        var last = max(Int(ends.max() ?? 18), 18)
        if calendar.isDateInToday(day) {
            let now = calendar.component(.hour, from: .now)
            first = min(first, now)
            last = max(last, now + 1)
        }
        return max(first - 1, 0)...min(last + 1, 24)
    }

    private func end(of item: TimelineItem) -> Date {
        let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return min(item.end.map { max($0, item.start.addingTimeInterval(15 * 60)) } ?? item.start.addingTimeInterval(30 * 60), next)
    }

    private func hourOf(_ date: Date) -> Double {
        max(date.timeIntervalSince(day) / 3_600, 0)
    }

    private func y(of date: Date, first: Int) -> CGFloat { y(hour: hourOf(date), first: first) }
    private func y(hour: Double, first: Int) -> CGFloat { CGFloat(hour - Double(first)) * hourHeight + 7 }

    private func focusY(_ timed: [TimelineItem], first: Int) -> CGFloat {
        if calendar.isDateInToday(day) { return y(of: .now, first: first) }
        return y(of: timed.map(\.start).min() ?? day.addingTimeInterval(8 * 3_600), first: first)
    }

    private func label(_ hour: Int) -> String {
        if hour == 12 { return "noon" }
        let date = calendar.date(byAdding: .hour, value: hour, to: day) ?? day
        return date.formatted(.dateTime.hour())
    }
}

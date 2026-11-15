import EventKit
import SwiftUI

/// Rows for a calendar list. Read straight from the phone and refreshed when
/// the calendar changes, so this data never goes through Mote's server.
struct CalendarList: View {
    enum Span {
        case today, upcoming

        var range: (from: Date, to: Date) {
            let startOfToday = Calendar.current.startOfDay(for: .now)
            let days = self == .today ? 1 : 7
            return (startOfToday, Calendar.current.date(byAdding: .day, value: days, to: startOfToday) ?? .now)
        }
    }

    let span: Span
    @State private var events: [PhoneTools.Event] = []
    @State private var problem: String?
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if let problem {
                AccessProblem(message: problem)
            } else if events.isEmpty {
                Text(hasLoaded ? (span == .today ? "Nothing on your calendar today." : "Nothing in the next seven days.") : "Loading…")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title)
                        Text(when(event))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        do {
            let range = span.range
            events = try await PhoneTools.shared.events(from: range.from, to: range.to)
            problem = nil
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        hasLoaded = true
    }

    private func when(_ event: PhoneTools.Event) -> String {
        let day = span == .today ? nil : event.start.formatted(.dateTime.weekday(.wide).month().day())
        let time = event.allDay ? "All day" : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))"
        return [day, time, event.location].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Rows for the reminders that aren't done yet. Tapping the circle ticks one off.
struct RemindersList: View {
    @State private var reminders: [PhoneTools.Reminder] = []
    @State private var problem: String?
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if let problem {
                AccessProblem(message: problem)
            } else if reminders.isEmpty {
                Text(hasLoaded ? "No reminders to do." : "Loading…")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(reminders) { reminder in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Button {
                            complete(reminder)
                        } label: {
                            Image(systemName: "circle")
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mark \(reminder.title) as done")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.title)
                            if let due = reminder.due {
                                Text(due.formatted(.dateTime.weekday().month().day().hour().minute()))
                                    .font(.subheadline)
                                    .foregroundStyle(due < .now ? .red : .secondary)
                            }
                        }
                    }
                }
            }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            Task { await load() }
        }
    }

    private func load() async {
        do {
            reminders = try await PhoneTools.shared.openReminders()
            problem = nil
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        hasLoaded = true
    }

    private func complete(_ reminder: PhoneTools.Reminder) {
        Task {
            do {
                try await PhoneTools.shared.completeReminder(id: reminder.id)
                withAnimation { reminders.removeAll { $0.id == reminder.id } }
            } catch {
                problem = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// Shown in place of a list when the phone wouldn't hand over the data.
private struct AccessProblem: View {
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

/// Timers and alarms still to ring, each counting down or showing its time.
/// Swipe one away to cancel it.
struct AlarmsList: View {
    private var center: AlarmCenter { AlarmCenter.shared }

    var body: some View {
        if center.entries.isEmpty {
            Text("No timers or alarms")
                .foregroundStyle(.secondary)
        } else {
            ForEach(center.entries) { entry in
                HStack {
                    Label(entry.title, systemImage: entry.kind == .timer ? "timer" : "alarm")
                    Spacer()
                    if entry.kind == .timer {
                        Text(timerInterval: Date.now...max(entry.firesAt, .now), countsDown: true)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        Text(entry.firesAt, format: Self.format(for: entry.firesAt))
                            .foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button("Cancel", role: .destructive) {
                        try? center.cancel(id: entry.id)
                    }
                }
            }
        }
    }

    /// Just the time for an alarm today; the day as well for a later one.
    private static func format(for date: Date) -> Date.FormatStyle {
        Calendar.current.isDateInToday(date)
            ? .dateTime.hour().minute()
            : .dateTime.weekday(.abbreviated).hour().minute()
    }
}

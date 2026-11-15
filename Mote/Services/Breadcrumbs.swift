import Foundation
import Observation
import os

/// A short running record of what happened, kept across launches and crashes.
///
/// Some of Mote can only run on a real phone, away from a debugger: listening
/// with the app minimized, the screen broadcast. When that goes wrong there is
/// nothing to look at afterwards, so the steps are written down here and shown
/// in Safe Mode, where they can be copied out.
@MainActor
@Observable
final class Breadcrumbs {
    static let shared = Breadcrumbs()

    struct Entry: Codable, Identifiable, Equatable {
        var id = UUID()
        var at: Date
        var text: String
    }

    private(set) var entries: [Entry] = []

    nonisolated static let most = 80
    private static let storageKey = "breadcrumbs.entries"
    @ObservationIgnored private let log = Logger(subsystem: "com.gsv.mote", category: "events")

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = stored
        }
    }

    func note(_ text: String) {
        log.debug("\(text, privacy: .public)")
        entries = Self.appending(Entry(at: .now, text: String(text.prefix(200))), to: entries)
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    func clear() {
        entries = []
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
    }

    /// Everything, oldest first, one line each, for pasting somewhere.
    var transcript: String {
        Self.transcript(of: entries)
    }

    nonisolated static func appending(_ entry: Entry, to entries: [Entry]) -> [Entry] {
        Array((entries + [entry]).suffix(most))
    }

    nonisolated static func transcript(of entries: [Entry]) -> String {
        let clock = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)
        return entries.map { "\($0.at.formatted(clock))  \($0.text)" }.joined(separator: "\n")
    }
}

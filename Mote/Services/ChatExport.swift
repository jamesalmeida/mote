import UIKit

/// The conversation as a text file for the phone's share sheet: to save to
/// Files, copy, AirDrop or send. What a button with the `exportChat` action does.
@MainActor
enum ChatExport {
    /// The most the server hands over for one export.
    static let most = 1_000

    /// Fetches the conversation, writes it out and offers it. Says so on
    /// screen if there is nothing to export or it couldn't be fetched.
    static func run(store: CanvasStore) async {
        do {
            let messages = try await MoteBackend().history(limit: most)
            guard !messages.isEmpty else {
                Presenter.tell("Nothing to export yet", "Once you and Mote have said something, this will save it as a text file.")
                return
            }
            let body = text(messages, name: store.assistantName ?? "Mote", speaker: store.speaker(of:))
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName())
            try Data(body.utf8).write(to: url, options: .atomic)
            Presenter.share([url])
        } catch {
            Breadcrumbs.shared.note("export: failed, \(error.localizedDescription)")
            Presenter.tell("Couldn't export the conversation", (error as? LocalizedError)?.errorDescription ?? "Try again in a moment.")
        }
    }

    /// The file's contents: a heading, then each message under who said it and when. Pure.
    static func text(
        _ messages: [HistoryMessage],
        name: String,
        exported: Date = .now,
        zone: TimeZone = .current,
        locale: Locale = .current,
        speaker: (HistoryMessage) -> String
    ) -> String {
        var stamp = Date.FormatStyle(date: .abbreviated, time: .shortened)
        stamp.timeZone = zone
        stamp.locale = locale
        var lines = ["Conversation with \(name)", "Exported \(exported.formatted(stamp)) · \(counted(messages.count, "message"))"]
        if messages.count >= most { lines.append("The most recent \(most) messages; earlier ones are not included.") }
        for message in messages {
            let said = Date(timeIntervalSince1970: message.at / 1_000).formatted(stamp)
            lines.append("")
            lines.append("\(speaker(message)) · \(said)")
            if !message.text.isEmpty { lines.append(message.text) }
            if let pictures = message.images?.count, pictures > 0 { lines.append("(\(counted(pictures, "picture")))") }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A name that sorts by day and is safe in any file system. Pure.
    static func fileName(_ date: Date = .now, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "Mote conversation %04d-%02d-%02d.txt", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    private static func counted(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }
}

/// Shows a system sheet over whatever is in front: the canvas, or a panel
/// that is itself a sheet. Generated buttons have no view of their own to
/// present from.
@MainActor
enum Presenter {
    private static var front: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var controller = scene?.keyWindow?.rootViewController
        while let next = controller?.presentedViewController, !next.isBeingDismissed { controller = next }
        return controller
    }

    static func share(_ items: [Any]) {
        guard let front else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // On an iPad the share sheet is a popover and must be told where it comes from.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = front.view
            popover.sourceRect = CGRect(x: front.view.bounds.midX, y: front.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        front.present(sheet, animated: true)
    }

    static func tell(_ title: String, _ message: String) {
        guard let front else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        front.present(alert, animated: true)
    }
}

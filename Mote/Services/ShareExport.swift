import UIKit

/// A list's rows as a text file for the phone's share sheet: to save to
/// Files, copy, AirDrop or send. What a `share` action naming a source does.
/// The conversation reads as a transcript; any other list as one line per row.
@MainActor
enum ShareExport {
    /// The most of the conversation the server hands over for one share.
    static let most = 1_000

    /// Reads the source, writes it out and offers it. Says so on screen if
    /// there is nothing to share or it couldn't be read.
    static func run(source: String, store: CanvasStore) async {
        let info = store.state.sources?[source]
        do {
            let rows = try await Sources.snapshot(source, store: store)
            guard !rows.isEmpty else {
                Presenter.tell("Nothing to share yet", info?.empty ?? "This list is empty.")
                return
            }
            let isChat = source == "chat"
            let title = isChat ? "Conversation with \(store.assistantName ?? "Mote")" : info?.title ?? source
            let body = text(rows, title: title, look: info?.look ?? "rows", row: info?.row, capped: isChat && rows.count >= most)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName(isChat ? "conversation" : info?.title ?? source))
            try Data(body.utf8).write(to: url, options: .atomic)
            Presenter.share([url])
        } catch {
            Breadcrumbs.shared.note("share \(source): failed, \(error.localizedDescription)")
            Presenter.tell("Couldn't share that", (error as? LocalizedError)?.errorDescription ?? "Try again in a moment.")
        }
    }

    /// The file's contents: a heading, then each message under who said it
    /// and when, or each row on a line of its own. Pure.
    static func text(
        _ rows: [SourceRow],
        title: String,
        look: String,
        row template: Component.RowTemplate?,
        capped: Bool = false,
        exported: Date = .now,
        zone: TimeZone = .current,
        locale: Locale = .current
    ) -> String {
        var stamp = Date.FormatStyle(date: .abbreviated, time: .shortened)
        stamp.timeZone = zone
        stamp.locale = locale
        let isTranscript = look == "messages"
        var lines = [title, "Exported \(exported.formatted(stamp)) · \(counted(rows.count, isTranscript ? "message" : "item"))"]
        if capped { lines.append("The most recent \(most) messages; earlier ones are not included.") }
        if isTranscript {
            for row in rows {
                lines.append("")
                var said = ""
                if case .date(let at) = row["at"] { said = " · \(at.formatted(stamp))" }
                if case .text(let speaker) = row["speaker"] { lines.append("\(speaker)\(said)") }
                if case .text(let words) = row["text"], !words.isEmpty { lines.append(words) }
                if case .pictures(let pictures) = row["images"], !pictures.isEmpty { lines.append("(\(counted(pictures.count, "picture")))") }
                if case .shown(let items) = row["shown"], !items.isEmpty { lines.append("(Showed: \(items.map(\.title).joined(separator: ", ")))") }
            }
        } else {
            lines.append("")
            for row in rows {
                let parts = [template?.title, template?.subtitle, template?.detail].compactMap { Template.render($0, row, locale: locale, zone: zone) }
                lines.append("• " + (parts.isEmpty ? row.id : parts.joined(separator: " · ")))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A name that sorts by day and is safe in any file system. Pure.
    static func fileName(_ name: String, _ date: Date = .now, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return String(format: "Mote %@ %04d-%02d-%02d.txt", safe, day.year ?? 0, day.month ?? 0, day.day ?? 0)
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

    /// Asks `question` first; `then` runs only if they say yes.
    static func confirm(_ question: String, then: @escaping () -> Void) {
        guard let front else { return }
        let alert = UIAlertController(title: question, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in then() })
        front.present(alert, animated: true)
    }

    static func tell(_ title: String, _ message: String) {
        guard let front else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        front.present(alert, animated: true)
    }
}

import Observation
import SwiftUI

/// Which panel, if any, is open. Panels are generated UI, so they are opened
/// by key and looked up fresh; if the model removes one, it simply closes.
@MainActor
@Observable
final class PanelRouter {
    struct Route: Identifiable, Equatable {
        let key: String
        var id: String { key }
    }

    var open: Route?

    /// A button asked for a photo to send; the canvas shows the picker.
    struct PhotoRequest: Equatable {
        let id = UUID()
        /// Words to send with the photo, if the button has any.
        var text: String?
        /// "camera" or "library" when the button always uses one; nil to ask each time.
        var from: String?
    }

    var photoRequest: PhotoRequest?
}

/// Runs what a generated button, menu item or row does. The vocabulary of
/// actions and commands is fixed and native: the server only ever names one
/// of these, it never sends behaviour.
@MainActor
struct CanvasActions {
    let store: CanvasStore
    let conversation: Conversation
    let router: PanelRouter

    /// The commands a `run` action can name. Sent to the server as part of `Vocabulary.capability`.
    static let commands = ["listen", "screen.share", "photo.send", "memory.forget", "reminder.complete", "alarm.cancel", "permission.request"]

    /// `row` is the list row the action belongs to, whose fields fill its `{field}` references.
    func run(_ action: Component.Action?, row: SourceRow? = nil) {
        guard let action else { return }
        let filled = Template.fill(action, row)
        if let question = filled.confirm, !question.isEmpty {
            Presenter.confirm(question) { perform(filled) }
        } else {
            perform(filled)
        }
    }

    private func perform(_ action: Component.Action) {
        switch action.kind {
        case "open":
            guard let key = action.panel, store.panel(key) != nil else { return }
            router.open = .init(key: key)
        case "close":
            router.open = nil
        case "say":
            guard let text = action.text, !text.isEmpty else { return }
            conversation.say(text)
        case "set":
            guard let key = action.key, let value = action.value, let setting = store.setting(key) else { return }
            store.set(key, to: Self.value(value, for: setting))
        case "share":
            let store = store
            if let source = action.source {
                Task { @MainActor in await ShareExport.run(source: source, store: store) }
            } else if let text = action.text, !text.isEmpty {
                Presenter.share([text])
            }
        case "run":
            runCommand(action.command ?? "", args: action.args ?? [:])
        default:
            // An action from a newer server than this build: do nothing rather than guess.
            break
        }
    }

    private func runCommand(_ command: String, args: [String: String]) {
        switch command {
        case "listen":
            conversation.startListeningIfIdle()
        case "screen.share":
            // The same button starts and stops it.
            router.open = nil
            if ScreenShare.shared.isActive { ScreenShare.shared.stop() } else { ScreenShare.shared.present() }
        case "photo.send":
            // The photo picker is shown from the canvas, so a panel has to be out of the way first.
            let panelWasOpen = router.open != nil
            router.open = nil
            let router = router
            Task { @MainActor in
                if panelWasOpen { try? await Task.sleep(for: .milliseconds(450)) }
                router.photoRequest = .init(text: args["text"], from: args["from"])
            }
        case "memory.forget":
            guard let id = args["id"], !id.isEmpty else { return }
            Task { try? await MoteBackend().forgetMemory(id: id) }
        case "reminder.complete":
            guard let id = args["id"], !id.isEmpty else { return }
            Task { try? await PhoneTools.shared.completeReminder(id: id) }
        case "alarm.cancel":
            guard let id = args["id"].flatMap(UUID.init(uuidString:)) else { return }
            try? AlarmCenter.shared.cancel(id: id)
        case "permission.request":
            guard let id = args["id"], !id.isEmpty else { return }
            Task { await PermissionCenter.shared.request(id) }
        default:
            break
        }
    }

    /// A row's value arrives as text ("{value}"); give it the setting's own kind. Pure.
    static func value(_ value: SettingValue, for setting: Setting) -> SettingValue {
        guard case .string(let text) = value else { return value }
        switch setting.kind {
        case "toggle": return .bool(["true", "on", "yes", "1"].contains(text.lowercased()))
        case "number": return Double(text).map(SettingValue.number) ?? value
        default: return value
        }
    }
}

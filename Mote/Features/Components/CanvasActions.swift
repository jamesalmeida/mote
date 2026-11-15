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
}

/// Runs what a generated button does. The vocabulary of actions is fixed and
/// native: the server only ever names one of these, it never sends behaviour.
@MainActor
struct CanvasActions {
    let store: CanvasStore
    let conversation: Conversation
    let router: PanelRouter

    func run(_ action: Component.Action?) {
        guard let action else { return }
        switch action.kind {
        case "openPanel":
            guard let key = action.panel, store.panel(key) != nil else { return }
            router.open = .init(key: key)
        case "closePanel":
            router.open = nil
        case "sendMessage":
            guard let text = action.text, !text.isEmpty else { return }
            conversation.say(text)
        case "setSetting":
            guard let key = action.key, let value = action.value else { return }
            store.set(key, to: value)
        case "startListening":
            conversation.startListeningIfIdle()
        default:
            // An action from a newer server than this build: do nothing rather than guess.
            break
        }
    }
}

import Foundation

/// What this build can draw and do, sent to the server with every turn. The
/// server offers the model only these, so it never builds something this
/// build would show as nothing. Each list is what the renderer actually
/// handles: `Component.Kind`, `Sources`, `CanvasActions.commands`.
@MainActor
enum Vocabulary {
    static var capability: [String: [String]] {
        [
            "parts": Component.Kind.allCases.map(\.rawValue),
            "sources": Sources.names,
            "commands": CanvasActions.commands,
        ]
    }
}

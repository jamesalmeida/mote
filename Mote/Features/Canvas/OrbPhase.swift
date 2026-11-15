import ThinkingOrbsKit

/// What the mote is doing right now. The whole conversation loop is expressed
/// as moves between these phases; the orb is the only feedback the user gets
/// by default.
enum OrbPhase: CaseIterable {
    case idle
    /// Getting the microphone and speech model ready. On first use this can
    /// include a model download, so it must not look like listening: nothing
    /// said now is heard.
    case preparing
    case listening
    case thinking
    case speaking

    var orbState: OrbState {
        switch self {
        case .idle: return .breathing
        case .preparing: return .connecting
        case .listening: return .listening
        case .thinking: return .working
        case .speaking: return .composing
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .idle: return "Mote, idle"
        case .preparing: return "Mote, getting ready to listen"
        case .listening: return "Mote, listening"
        case .thinking: return "Mote, thinking"
        case .speaking: return "Mote, speaking"
        }
    }

    /// What a tap does in this phase.
    var accessibilityHint: String {
        switch self {
        case .idle: return "Starts listening"
        case .preparing: return "Cancels"
        case .listening: return "Sends what you said"
        case .thinking: return "Cancels"
        case .speaking: return "Interrupts and listens"
        }
    }
}

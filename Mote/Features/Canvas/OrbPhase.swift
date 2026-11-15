import ThinkingOrbsKit

/// What the mote is doing right now. The whole conversation loop is expressed
/// as moves between these four phases; the orb is the only feedback the user
/// gets by default.
enum OrbPhase: CaseIterable {
    case idle
    case listening
    case thinking
    case speaking

    var orbState: OrbState {
        switch self {
        case .idle: return .breathing
        case .listening: return .listening
        case .thinking: return .working
        case .speaking: return .composing
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .idle: return "Mote, idle"
        case .listening: return "Mote, listening"
        case .thinking: return "Mote, thinking"
        case .speaking: return "Mote, speaking"
        }
    }

    /// What a tap does in this phase.
    var accessibilityHint: String {
        switch self {
        case .idle: return "Starts listening"
        case .listening: return "Sends what you said"
        case .thinking: return "Cancels"
        case .speaking: return "Interrupts and listens"
        }
    }
}

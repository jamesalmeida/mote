import ThinkingOrbsKit

/// What the mote is doing right now. The whole conversation loop is expressed
/// as moves between these phases, and the orb is how the person sees them.
///
/// Each phase has exactly one look, and it never changes, so the looks can be
/// learned: a ring at rest, a ball of dots that swells with your voice while
/// listening, orbiting dots while thinking, a ribbon that moves with Mote's
/// voice while speaking.
enum OrbPhase: CaseIterable {
    case idle
    /// Getting the microphone and speech model ready. On first use this can
    /// include a model download. Nothing said now is heard, so it shows the
    /// listening look faded out until listening really starts.
    case preparing
    case listening
    case thinking
    case speaking

    var orbState: OrbState {
        switch self {
        case .idle: return .breathing
        case .preparing, .listening: return .listening
        case .thinking: return .working
        case .speaking: return .composing
        }
    }

    /// How solid the orb is drawn.
    var opacity: Double {
        self == .preparing ? 0.35 : 1
    }

    /// Whether the orb grows and shrinks with the sound level in this phase.
    var followsSound: Bool {
        self == .listening || self == .speaking
    }

    /// The word shown under the orb, for learning what each look means. Rest
    /// has none: a blank canvas stays blank.
    var caption: String? {
        switch self {
        case .idle: return nil
        case .preparing: return "Getting ready"
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .speaking: return "Speaking"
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

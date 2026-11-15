import SwiftUI
import ThinkingOrbsKit

/// The whole app on first launch: an empty canvas and the mote.
///
/// Everything else the user ever sees is added by asking for it. The orb is
/// the one element that can never be removed, and a long press on it always
/// opens Safe Mode, so a user can't talk themselves into a dead end.
struct CanvasView: View {
    @State private var phase: OrbPhase = .idle
    @State private var showsSafeMode = false

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            FoldAwareCenter { side in
                orb(size: Self.orbSize(for: side))
            }
        }
        .sheet(isPresented: $showsSafeMode) {
            SafeModeView()
        }
    }

    /// The orb takes about 42% of the shorter edge it sits in: 168 pt on an
    /// iPhone, larger on iPad and an open Duo, capped so it stays an orb and
    /// not a backdrop.
    static func orbSize(for side: CGFloat) -> CGFloat {
        min(max(side * 0.42, 140), 260)
    }

    private func orb(size: CGFloat) -> some View {
        ThinkingOrb(state: phase.orbState, displaySize: size)
            .contentShape(Circle())
            .onTapGesture {
                // No voice yet: a tap steps through the phases so the
                // feedback states can be judged on a real device.
                phase = phase.next
            }
            .onLongPressGesture(minimumDuration: 0.6) {
                showsSafeMode = true
            }
            .sensoryFeedback(.selection, trigger: phase)
            .accessibilityElement()
            .accessibilityLabel(phase.accessibilityLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Open Safe Mode") {
                showsSafeMode = true
            }
    }
}

#Preview {
    CanvasView()
}

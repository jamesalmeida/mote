import SwiftUI
import ThinkingOrbsKit

/// The whole app on first launch: an empty canvas and the mote.
///
/// Everything else the user ever sees is added by asking for it. The orb is
/// the one element that can never be removed, and a long press on it always
/// opens Safe Mode, so a user can't talk themselves into a dead end.
struct CanvasView: View {
    @State private var conversation = Conversation()
    @State private var showsSafeMode = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            FoldAwareCenter { side in
                orb(size: Self.orbSize(for: side))
            }
        }
        .sheet(isPresented: $showsSafeMode) {
            SafeModeView(conversation: conversation)
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Never keep the microphone open, or keep talking, in the background.
            if newPhase != .active { conversation.standDown() }
        }
        #if DEBUG
        .task {
            // Simulator hook: `-moteDebugSay "hello"` runs one turn without the mic.
            if let text = UserDefaults.standard.string(forKey: "moteDebugSay"), !text.isEmpty {
                conversation.debugSay(text)
            }
        }
        #endif
    }

    /// The orb takes about 42% of the shorter edge it sits in: 168 pt on an
    /// iPhone, larger on iPad and an open Duo, capped so it stays an orb and
    /// not a backdrop.
    static func orbSize(for side: CGFloat) -> CGFloat {
        min(max(side * 0.42, 140), 260)
    }

    private func orb(size: CGFloat) -> some View {
        ThinkingOrb(state: conversation.phase.orbState, displaySize: size)
            .contentShape(Circle())
            .onTapGesture {
                conversation.orbTapped()
            }
            .onLongPressGesture(minimumDuration: 0.6) {
                showsSafeMode = true
            }
            .sensoryFeedback(.selection, trigger: conversation.phase)
            .accessibilityElement()
            .accessibilityLabel(conversation.phase.accessibilityLabel)
            .accessibilityHint(conversation.phase.accessibilityHint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Open Safe Mode") {
                showsSafeMode = true
            }
    }
}

#Preview {
    CanvasView()
}

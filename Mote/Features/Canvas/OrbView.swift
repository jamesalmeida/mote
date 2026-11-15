import SwiftUI
import ThinkingOrbsKit

/// The mote: one look per phase, moving with whoever is talking, with a word
/// underneath saying what it is doing.
///
/// Kept as its own view because the sound level changes many times a second
/// and nothing else on the canvas should redraw with it.
struct OrbView: View {
    let size: CGFloat
    @Environment(Conversation.self) private var conversation
    @Environment(CanvasStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = conversation.phase
        ZStack {
            ThinkingOrb(state: phase.orbState, displaySize: size)
                // A new look fades in over the old one instead of snapping, so
                // it reads as the same thing changing what it is doing.
                .id(phase.orbState)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
        }
        .opacity(phase.opacity)
        .scaleEffect(scale(for: phase))
        .animation(.easeInOut(duration: 0.25), value: phase)
        .animation(.easeOut(duration: 0.12), value: conversation.level.value)
        .frame(width: size, height: size)
        .overlay(alignment: .bottom) {
            ZStack { caption(for: phase) }
                .animation(.easeInOut(duration: 0.2), value: phase)
                // Hangs below the orb without moving the orb off center.
                .alignmentGuide(.bottom) { $0[.top] - 14 }
        }
    }

    private func scale(for phase: OrbPhase) -> CGFloat {
        guard phase.followsSound, !reduceMotion else { return 1 }
        return 1 + 0.16 * conversation.level.value
    }

    @ViewBuilder
    private func caption(for phase: OrbPhase) -> some View {
        if store.flag("captions", default: true), !conversation.saying.isEmpty {
            // Mote's own words: what it is saying now, or its answer when it isn't speaking aloud.
            Text(conversation.saying)
                .font(.callout)
                .foregroundStyle(.primary.opacity(0.85))
                .multilineTextAlignment(.center)
                .lineLimit(8)
                .frame(width: Self.captionWidth(orb: size))
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: conversation.saying)
                .transition(.opacity)
                .accessibilityLabel("Mote said: \(conversation.saying)")
        } else if store.flag("statusText", default: true) {
            if let words = Self.captionText(phase: phase, heard: conversation.heardSoFar) {
                Text(words)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: max(size * 1.5, 220))
                    .transition(.opacity)
                    .id(phase.caption)
                    .accessibilityHidden(true)
            } else if let timer = AlarmCenter.shared.nextTimer {
                // At rest the canvas is blank, except that a running timer
                // nobody can see would be a timer nobody trusts.
                HStack(spacing: 6) {
                    Image(systemName: "timer")
                    if !timer.label.isEmpty { Text(timer.label) }
                    Text(timerInterval: Date.now...max(timer.firesAt, .now), countsDown: true)
                        .monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .transition(.opacity)
                .id(timer.id)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(timer.title) running")
            }
        }
    }

    /// Wide enough for a sentence to sit on two or three lines, narrow enough
    /// to clear the edges of the smallest phone.
    static func captionWidth(orb size: CGFloat) -> CGFloat {
        min(size * 2.1, 460)
    }

    /// While listening, the words heard so far replace the label: it is the
    /// only way to see that Mote understood before it answers.
    static func captionText(phase: OrbPhase, heard: String) -> String? {
        let words = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        if phase == .listening, !words.isEmpty { return latest(of: words) }
        return phase.caption
    }

    /// The end of a long dictation, cut at a word, so the newest words stay in view.
    static func latest(of words: String, limit: Int = 70) -> String {
        guard words.count > limit else { return words }
        let tail = words.suffix(limit)
        guard let space = tail.firstIndex(of: " ") else { return "…" + tail }
        return "…" + tail[tail.index(after: space)...]
    }
}

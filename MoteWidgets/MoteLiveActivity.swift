import ActivityKit
import SwiftUI
import WidgetKit

/// Draws a Mote Live Activity: a running timer, or something the person asked
/// to keep in view. Plain and monochrome like the app; the content is the point.
struct MoteLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MoteActivityAttributes.self) { context in
            LockScreenView(context: context)
                .padding(16)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let look = Look(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: look.icon)
                        .font(.title2)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    look.figure(font: .title2)
                        .padding(.trailing, 4)
                }
                // The words sit under the icon and the number, clear of the
                // camera, so the three never fight for one narrow row.
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(look.title)
                            .font(.headline)
                            .lineLimit(1)
                        if let detail = look.detail {
                            Text(detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        look.bar
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: look.icon)
            } compactTrailing: {
                look.figure(font: .caption2)
            } minimal: {
                Image(systemName: look.icon)
            }
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<MoteActivityAttributes>

    var body: some View {
        let look = Look(context: context)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: look.icon)
                    .font(.title2)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(look.title)
                        .font(.headline)
                        .lineLimit(1)
                    if let detail = look.detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                look.figure(font: .title)
            }
            look.bar
        }
    }
}

/// Everything the layouts above share, worked out once from the activity's state.
private struct Look {
    let state: MoteActivityAttributes.ContentState
    let isTimer: Bool
    /// The countdown has run out. The system marks the content stale at that moment.
    let finished: Bool

    init(context: ActivityViewContext<MoteActivityAttributes>) {
        state = context.state
        isTimer = context.attributes.isTimer
        finished = state.endsAt.map { context.isStale || $0 <= .now } ?? false
    }

    var title: String { state.title }
    var detail: String? { state.detail }
    var icon: String { state.icon ?? (isTimer || state.endsAt != nil ? "timer" : "sparkles") }

    /// The number on the right: time left, "Done", or a percentage.
    @ViewBuilder
    func figure(font: Font) -> some View {
        if let end = state.endsAt {
            if finished {
                Text("Done")
                    .font(font)
                    .lineLimit(1)
                    .fixedSize()
            } else {
                // A live countdown is as wide as its container allows unless
                // pinned to the width of the longest value it will show.
                Text(Self.widest(until: end))
                    .font(font)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .hidden()
                    .overlay(alignment: .trailing) {
                        Text(timerInterval: Date.now...end, countsDown: true)
                            .font(font)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .lineLimit(1)
                    }
            }
        } else if let progress = state.progress {
            Text(progress, format: .percent.precision(.fractionLength(0)))
                .font(font)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
    }

    /// A thin bar: filling by itself for a countdown, or set to the given progress.
    @ViewBuilder
    var bar: some View {
        if let end = state.endsAt, let start = state.startsAt, start < end {
            if finished {
                ProgressView(value: 1)
                    .tint(.primary)
            } else {
                ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .tint(.primary)
            }
        } else if let progress = state.progress {
            ProgressView(value: min(max(progress, 0), 1))
                .tint(.primary)
        }
    }

    private static func widest(until end: Date) -> String {
        end.timeIntervalSinceNow >= 3_600 ? "0:00:00" : "00:00"
    }
}

import ActivityKit
import Foundation

/// What a Mote Live Activity shows on the lock screen and in the Dynamic
/// Island. Compiled into both the app (which starts and updates activities)
/// and the widget extension (which draws them).
///
/// One shape covers everything: a running timer is a title with a countdown,
/// and an activity the person asked for is a title with whatever else they
/// wanted beside it.
struct MoteActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        /// A second line under the title.
        var detail: String?
        /// SF Symbol name. The app checks it exists before it gets here.
        var icon: String?
        /// When a countdown began, so a bar can show how far along it is.
        var startsAt: Date?
        /// The moment a countdown reaches zero.
        var endsAt: Date?
        /// How far along something is, 0 to 1, when it isn't a countdown.
        var progress: Double?
    }

    /// Stable name: `timer-<id>` for a timer, or the key the person's request was given.
    var key: String

    static let timerPrefix = "timer-"
    var isTimer: Bool { key.hasPrefix(Self.timerPrefix) }
}

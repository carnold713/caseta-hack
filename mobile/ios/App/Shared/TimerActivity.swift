import ActivityKit
import Foundation

/// A running sleep timer, as a Live Activity on the Lock Screen and in the Dynamic Island
/// (Android: TimerNotifications.java). The app starts, moves and ends them as the page's timers change (LiveTimers).
struct TimerAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endsAt: Date
    }

    /// The hub's timer key: one target ("d:5", "a:3") or several joined with "|"
    var key: String
    /// "Floor lamp fades out at 11:42 pm"
    var title: String
    /// Where a tap opens the app: "light/5/timer", "room/3/timer"
    var route: String

    var targets: [String] { key.split(separator: "|").map(String.init) }
    /// "Floor lamp", from the title the page wrote
    var name: String { title.components(separatedBy: " fades out").first ?? title }
}

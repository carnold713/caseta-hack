import ActivityKit
import Foundation

/// The running sleep timers as Live Activities, kept in step with the page's list (HubPlugin.timers): a new timer
/// starts one, a moved timer moves it, a timer that is gone ends it. Android: TimerNotifications.java.
///
/// A timer that runs out while the app is closed stays up, marked as finished, until the app or a button next
/// syncs; a timer started from a Pico while the app is closed shows the next time the app opens (as on Android).
enum LiveTimers {
    struct Item {
        var key: String
        var title: String
        var route: String
        var endsAt: Date
    }

    static var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private static func content(_ endsAt: Date) -> ActivityContent<TimerAttributes.ContentState> {
        ActivityContent(state: .init(endsAt: endsAt), staleDate: endsAt)
    }

    static func sync(_ items: [Item]) async {
        let current = Activity<TimerAttributes>.activities
        for a in current where !items.contains(where: { $0.key == a.attributes.key }) {
            await a.end(nil, dismissalPolicy: .immediate)
        }
        guard enabled else { return }
        for item in items where item.endsAt > Date() {
            if let a = current.first(where: { $0.attributes.key == item.key && $0.activityState == .active }) {
                if abs(a.content.state.endsAt.timeIntervalSince(item.endsAt)) > 1 { await a.update(content(item.endsAt)) }
            } else {
                let attrs = TimerAttributes(key: item.key, title: item.title, route: item.route)
                _ = try? Activity.request(attributes: attrs, content: content(item.endsAt), pushType: nil)
            }
        }
    }

    static func endsAt(key: String) -> Date? {
        Activity<TimerAttributes>.activities.first { $0.attributes.key == key }?.content.state.endsAt
    }

    static func move(key: String, to endsAt: Date) async {
        for a in Activity<TimerAttributes>.activities where a.attributes.key == key { await a.update(content(endsAt)) }
    }

    static func end(key: String) async {
        for a in Activity<TimerAttributes>.activities where a.attributes.key == key { await a.end(nil, dismissalPolicy: .immediate) }
    }

    static func endAll() async {
        for a in Activity<TimerAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    }
}

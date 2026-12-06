import Foundation
import UIKit
import Capacitor
import WidgetKit

/// The page's way to the iPhone side (web/ui/native.js), the same "Hub" plugin as Android's HubPlugin.java, with
/// only what the iPhone uses: the hub and the sign-in, the home and the house for the widgets and Siri, and the
/// running timers for the Live Activities. Methods it does not have (Android's widget manager, calls and texts)
/// come back rejected, which the page reads as "not on this phone".
@objc(HubPlugin)
public class HubPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "HubPlugin"
    public let jsName = "Hub"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setCredentials", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "clearCredentials", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "house", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "widgetData", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "timers", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "notifications", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "askNotifications", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "backable", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "lastCrash", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "haptic", returnType: CAPPluginReturnNone),
    ]

    private var reloadPending = false
    /// Widgets redraw at most once a second however often the page reports.
    private func reloadWidgets() {
        if reloadPending { return }
        reloadPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.reloadPending = false
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    @objc func setCredentials(_ call: CAPPluginCall) {
        guard let url = call.getString("url"), let token = call.getString("token") else { return call.reject("url and token") }
        let changed = HubStore.url != url || HubStore.token != token
        HubStore.setCredentials(url: url, token: token)
        if changed { reloadWidgets() }
        call.resolve()
    }

    @objc func clearCredentials(_ call: CAPPluginCall) {
        HubStore.clear()
        Task { await LiveTimers.endAll() }
        reloadWidgets()
        call.resolve()
    }

    /// "3 on · 60%", as Home says it
    @objc func house(_ call: CAPPluginCall) {
        var h = HubStore.house
        h.on = call.getInt("on") ?? h.on
        h.level = call.getInt("level") ?? h.level
        h.at = Date()
        HubStore.house = h
        reloadWidgets()
        call.resolve()
    }

    /// The home (rooms, lights, scenes) and the house as it is now (each light's level), as web/ui/widgetdata.js
    /// works them out. Each comes only when it has changed.
    @objc func widgetData(_ call: CAPPluginCall) {
        if let model = call.getObject("model"), let data = try? JSONSerialization.data(withJSONObject: model, options: [.sortedKeys]) {
            if HubStore.setModel(data) { CasetaShortcuts.updateAppShortcutParameters() }
        }
        if let state = call.getObject("state") {
            var h = HubStore.house
            if let levels = state["levels"] as? [String: Any] {
                h.levels = levels.compactMapValues { ($0 as? NSNumber)?.intValue }
            }
            if let house = state["house"] as? [String: Any] {
                h.on = (house["on"] as? NSNumber)?.intValue ?? h.on
                h.level = (house["level"] as? NSNumber)?.intValue ?? h.level
            }
            h.at = Date()
            HubStore.house = h
        }
        reloadWidgets()
        call.resolve()
    }

    /// The running sleep timers: [{key, title, target, endsAt (ms), route}]
    @objc func timers(_ call: CAPPluginCall) {
        let list = (call.getArray("list") as? [[String: Any]] ?? []).compactMap { t -> LiveTimers.Item? in
            guard let key = t["key"] as? String, let ends = (t["endsAt"] as? NSNumber)?.doubleValue else { return nil }
            return LiveTimers.Item(key: key, title: t["title"] as? String ?? "Sleep timer", route: t["route"] as? String ?? "home",
                                   endsAt: Date(timeIntervalSince1970: ends / 1000))
        }
        Task { await LiveTimers.sync(list) }
        call.resolve()
    }

    /// Whether running timers can show on the Lock Screen: Live Activities need no question, only that they are
    /// allowed in Settings.
    @objc func notifications(_ call: CAPPluginCall) { call.resolve(["allowed": LiveTimers.enabled]) }
    @objc func askNotifications(_ call: CAPPluginCall) { call.resolve(["allowed": LiveTimers.enabled]) }

    // the iPhone's back is the page's own swipe; nothing to hand over
    @objc func backable(_ call: CAPPluginCall) { call.resolve() }
    @objc func lastCrash(_ call: CAPPluginCall) { call.resolve([:]) }

    /// A tap felt in the hand (native.haptic): selection, light, medium, heavy, success or warning.
    @objc func haptic(_ call: CAPPluginCall) {
        let kind = call.getString("kind") ?? "light"
        DispatchQueue.main.async { Haptics.play(kind) }
        call.resolve()
    }
}

enum Haptics {
    private static let selection = UISelectionFeedbackGenerator()
    private static let notify = UINotificationFeedbackGenerator()
    private static var impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [:]

    static func play(_ kind: String) {
        switch kind {
        case "selection": selection.selectionChanged()
        case "success": notify.notificationOccurred(.success)
        case "warning": notify.notificationOccurred(.warning)
        default:
            let style: UIImpactFeedbackGenerator.FeedbackStyle = kind == "medium" ? .medium : kind == "heavy" ? .heavy : .light
            let g = impacts[style] ?? UIImpactFeedbackGenerator(style: style)
            impacts[style] = g
            g.impactOccurred()
        }
    }
}

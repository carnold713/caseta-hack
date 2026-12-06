import AppIntents
import WidgetKit
#if !WIDGET_EXTENSION
import ActivityKit
#endif

/// What Siri, Shortcuts, the widgets' buttons, the Control Center control and the Live Activity's buttons do. Each
/// is one command to the hub, as the app would send it.

private func done() { WidgetCenter.shared.reloadAllTimelines() }

struct AllOffIntent: AppIntent {
    static var title: LocalizedStringResource = "All off"
    static var description = IntentDescription("Turns every light and switch in the house off.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await HubClient.allOff()
        done()
        return .result(dialog: "Everything's off.")
    }
}

struct TurnOnRoomIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn on a room"
    static var description = IntentDescription("Turns a room's lights on.")

    @Parameter(title: "Room") var room: RoomEntity

    static var parameterSummary: some ParameterSummary { Summary("Turn on \(\.$room)") }

    init() {}
    init(room: RoomEntity) { self.room = room }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await HubClient.command(["type": "level", "target": room.target, "level": "on"])
        done()
        return .result(dialog: "\(room.name) is on.")
    }
}

struct TurnOffRoomIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn off a room"
    static var description = IntentDescription("Turns a room's lights off.")

    @Parameter(title: "Room") var room: RoomEntity

    static var parameterSummary: some ParameterSummary { Summary("Turn off \(\.$room)") }

    init() {}
    init(room: RoomEntity) { self.room = room }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await HubClient.command(["type": "level", "target": room.target, "level": "off"])
        done()
        return .result(dialog: "\(room.name) is off.")
    }
}

/// On if it is off, off if any of it is on: what a room's button on a widget does.
struct ToggleRoomIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle a room"
    static var description = IntentDescription("Turns a room's lights on, or off if any are on.")

    @Parameter(title: "Room") var room: RoomEntity

    static var parameterSummary: some ParameterSummary { Summary("Toggle \(\.$room)") }

    init() {}
    init(room: RoomEntity) { self.room = room }

    func perform() async throws -> some IntentResult {
        try await HubClient.command(["type": "level", "target": room.target, "level": "toggle"])
        _ = await HubClient.fetchHouse()
        done()
        return .result()
    }
}

struct SetRoomBrightnessIntent: AppIntent {
    static var title: LocalizedStringResource = "Set a room's brightness"
    static var description = IntentDescription("Sets every light in a room to one brightness.")

    @Parameter(title: "Room") var room: RoomEntity
    @Parameter(title: "Brightness", description: "0 to 100 percent", inclusiveRange: (0, 100)) var brightness: Int

    static var parameterSummary: some ParameterSummary { Summary("Set \(\.$room) to \(\.$brightness)%") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await HubClient.command(["type": "level", "target": room.target, "level": brightness])
        done()
        return .result(dialog: brightness == 0 ? "\(room.name) is off." : "\(room.name) is at \(brightness)%.")
    }
}

struct RunSceneIntent: AppIntent {
    static var title: LocalizedStringResource = "Set a scene"
    static var description = IntentDescription("Sets one of your scenes.")

    @Parameter(title: "Scene") var scene: SceneEntity

    static var parameterSummary: some ParameterSummary { Summary("Set \(\.$scene)") }

    init() {}
    init(scene: SceneEntity) { self.scene = scene }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let id = String(scene.id.dropFirst(2))
        try await HubClient.command(scene.id.hasPrefix("p:") ? ["type": "preset", "preset_id": id] : ["type": "scene", "scene_id": id])
        done()
        return .result(dialog: "\(scene.name) is set.")
    }
}

struct SleepTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Start a sleep timer"
    static var description = IntentDescription("Turns a room off after a while.")

    @Parameter(title: "Room") var room: RoomEntity
    @Parameter(title: "Minutes", default: 30, inclusiveRange: (1, 1440)) var minutes: Int

    static var parameterSummary: some ParameterSummary { Summary("Turn \(\.$room) off in \(\.$minutes) minutes") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await HubClient.command(["type": "timer", "target": room.target, "minutes": minutes])
        done()
        return .result(dialog: "\(room.name) turns off in \(minutes) minutes.")
    }
}

// ---------- a running sleep timer's buttons, on its Live Activity ----------
// LiveActivityIntent: these run in the app (woken in the background), which owns the Live Activities.

struct TimerOffNowIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Turn off now"
    static var isDiscoverable = false

    @Parameter(title: "Timer") var key: String

    init() {}
    init(key: String) { self.key = key }

    func perform() async throws -> some IntentResult {
        let targets = key.split(separator: "|").map(String.init)
        try? await HubClient.command(["type": "cancel_timer", "target": HubClient.target(targets)])
        try await HubClient.command(["type": "level", "target": HubClient.target(targets), "level": "off"])
        #if !WIDGET_EXTENSION
        await LiveTimers.end(key: key)
        #endif
        done()
        return .result()
    }
}

struct TimerAddIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Add 15 minutes"
    static var isDiscoverable = false

    @Parameter(title: "Timer") var key: String

    init() {}
    init(key: String) { self.key = key }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        let ends = LiveTimers.endsAt(key: key) ?? Date()
        let minutes = 15 + max(0, Int(ends.timeIntervalSinceNow / 60))
        let targets = key.split(separator: "|").map(String.init)
        try await HubClient.command(["type": "timer", "target": HubClient.target(targets), "minutes": minutes])
        await LiveTimers.move(key: key, to: Date().addingTimeInterval(Double(minutes) * 60))
        #endif
        return .result()
    }
}

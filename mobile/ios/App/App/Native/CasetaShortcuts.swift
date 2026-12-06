import AppIntents

/// What Siri knows without being set up: "Turn off the kitchen in Caseta", "Set Movie night in Caseta". The rooms
/// and scenes come from the home the page last described; HubPlugin tells Siri when they change.
struct CasetaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AllOffIntent(), phrases: [
            "Turn everything off in \(.applicationName)",
            "\(.applicationName) all off",
            "All off in \(.applicationName)",
        ], shortTitle: "All off", systemImageName: "power")
        AppShortcut(intent: TurnOffRoomIntent(), phrases: [
            "Turn off the \(\.$room) in \(.applicationName)",
            "Turn off \(\.$room) in \(.applicationName)",
            "Turn the \(\.$room) off in \(.applicationName)",
        ], shortTitle: "Turn off a room", systemImageName: "lightbulb.slash")
        AppShortcut(intent: TurnOnRoomIntent(), phrases: [
            "Turn on the \(\.$room) in \(.applicationName)",
            "Turn on \(\.$room) in \(.applicationName)",
            "Turn the \(\.$room) on in \(.applicationName)",
        ], shortTitle: "Turn on a room", systemImageName: "lightbulb")
        AppShortcut(intent: RunSceneIntent(), phrases: [
            "Set \(\.$scene) in \(.applicationName)",
            "Set the \(\.$scene) scene in \(.applicationName)",
            "\(.applicationName) \(\.$scene)",
        ], shortTitle: "Set a scene", systemImageName: "sparkles")
        AppShortcut(intent: SleepTimerIntent(), phrases: [
            "Start a sleep timer for the \(\.$room) in \(.applicationName)",
            "Start a sleep timer in \(.applicationName)",
        ], shortTitle: "Sleep timer", systemImageName: "moon.zzz")
        AppShortcut(intent: SetRoomBrightnessIntent(), phrases: [
            "Set the brightness of \(\.$room) in \(.applicationName)",
            "Dim the \(\.$room) in \(.applicationName)",
        ], shortTitle: "Set brightness", systemImageName: "slider.horizontal.3")
    }
}

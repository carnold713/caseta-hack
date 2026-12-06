import SwiftUI
import WidgetKit
import AppIntents

/// Control Center (and the Lock Screen's and the Action button's) controls: All off, as Android's quick settings
/// tile, and a room or a scene of your choosing.

struct AllOffControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.cad.personalcaseta.alloff") {
            ControlWidgetButton(action: AllOffIntent()) {
                Label("All off", systemImage: "lightbulb.slash")
            }
        }
        .displayName("All off")
        .description("Turns every light in the house off.")
    }
}

struct RoomControlConfiguration: ControlConfigurationIntent {
    static var title: LocalizedStringResource = "Room"
    @Parameter(title: "Room") var room: RoomEntity?
}

struct RoomControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "com.cad.personalcaseta.room", intent: RoomControlConfiguration.self) { config in
            ControlWidgetButton(action: ToggleRoomIntent(room: config.room ?? RoomEntity(id: "", name: "Room"))) {
                Label(config.room?.name ?? "Room", systemImage: "lightbulb")
            }
        }
        .displayName("Room")
        .description("Turns a room on, or off if any of it is on.")
        .promptsForUserConfiguration()
    }
}

struct SceneControlConfiguration: ControlConfigurationIntent {
    static var title: LocalizedStringResource = "Scene"
    @Parameter(title: "Scene") var scene: SceneEntity?
}

struct SceneControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "com.cad.personalcaseta.scene", intent: SceneControlConfiguration.self) { config in
            ControlWidgetButton(action: RunSceneIntent(scene: config.scene ?? SceneEntity(id: "", name: "Scene"))) {
                Label(config.scene?.name ?? "Scene", systemImage: "sparkles")
            }
        }
        .displayName("Scene")
        .description("Sets a scene.")
        .promptsForUserConfiguration()
    }
}

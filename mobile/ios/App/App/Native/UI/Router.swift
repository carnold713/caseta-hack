import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case home, rooms, scenes, remotes, routines, activity, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .rooms: return "Rooms"
        case .scenes: return "Scenes"
        case .remotes: return "Remotes"
        case .routines: return "Routines"
        case .activity: return "Activity"
        case .settings: return "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .home: return "house"
        case .rooms: return "square.grid.2x2"
        case .scenes: return "wand.and.stars"
        case .remotes: return "av.remote"
        case .routines: return "clock"
        case .activity: return "list.bullet.rectangle"
        case .settings: return "gearshape"
        }
    }
    /// The tabs. Home carries the house and every room; remotes, devices and activity are set-up, a level down in Settings.
    static let tabs: [AppSection] = [.home, .scenes, .routines, .settings]
}

enum Dest: Hashable {
    case room(String)
    case light(String)
    case scenes
    case remotes
    case remote(String)
    case routine(String)
    case scene(String)
    case activity
    case devices
    // setting the house up, a level below Settings
    case roomsManage, roomManage(String), deviceInfo(String)
    case lightSets, lightSet(String)
    case timing, evening, windDown, curve, followDay, whereHome
    case lutron, hue, nanoleaf, addDevice, connector, backup
}

/// Where the app is: the section, each section's stack of pages, and, when the screen is wide enough for two panes,
/// the page beside the section.
@MainActor @Observable
final class Router {
    var section: AppSection = .home
    var paths: [AppSection: [Dest]] = [:]
    var nightstand = false
    /// what Home is showing: "house", or a room's id
    var place = "house"

    func path(_ s: AppSection) -> Binding<[Dest]> {
        Binding(get: { self.paths[s] ?? [] }, set: { self.paths[s] = $0 })
    }

    func open(_ d: Dest) {
        paths[section, default: []].append(d)
    }

    func go(_ s: AppSection) {
        if s == section { paths[s] = [] }
        // the Home button always lands on the house itself, out of whatever room was open
        if s == .home { paths[.home] = []; withAnimation(.snappy) { place = "house" } }
        section = s
        Haptics.play("selection")
    }

    /// caseta://open/<route>, from a widget or a Live Activity
    func openRoute(_ route: String) {
        let parts = route.split(separator: "/").map(String.init)
        switch parts.first {
        case "scenes": section = .scenes
        case "routines": section = .routines
        case "remotes": section = .settings; paths[.settings] = [.remotes]
        case "settings": section = .settings
        case "room" where parts.count > 1: section = .home; paths[.home] = []; place = parts[1]
        case "light" where parts.count > 1: open(.light(parts[1]))
        case "remote" where parts.count > 1: section = .settings; paths[.settings] = [.remotes, .remote(parts[1])]
        case "routine" where parts.count > 1: section = .routines; open(.routine(parts[1]))
        case "activity": section = .settings; paths[.settings] = [.activity]
        case "nightstand": nightstand = true
        case "setup" where parts.count > 1:
            let pages: [String: Dest] = ["rooms": .roomsManage, "sets": .lightSets, "timing": .timing, "evening": .evening, "winddown": .windDown, "curve": .curve,
                                         "follow": .followDay, "where": .whereHome, "lutron": .lutron, "hue": .hue, "nanoleaf": .nanoleaf, "add": .addDevice,
                                         "connector": .connector, "backup": .backup, "devices": .devices]
            section = .settings
            if parts[1] == "device", parts.count > 2 { paths[.settings] = [.devices, .deviceInfo(parts[2])] }
            else if let d = pages[parts[1]] { paths[.settings] = [d] }
        default: section = .home
        }
    }
}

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
    case activity
    case devices
    case web(String, String)     // a page of the web app kept for setup: route, title
}

/// Where the app is: the section, each section's stack of pages, and, when the screen is wide enough for two panes,
/// the page beside the section.
@MainActor @Observable
final class Router {
    var section: AppSection = .home
    var paths: [AppSection: [Dest]] = [:]
    var detail: [Dest] = []
    /// two panes are showing (iPhone Duo opened); pages open beside the section instead of over it
    var split = false
    var nightstand = false
    /// what Home is showing: "house", or a room's id
    var place = "house"

    func path(_ s: AppSection) -> Binding<[Dest]> {
        Binding(get: { self.paths[s] ?? [] }, set: { self.paths[s] = $0 })
    }

    func open(_ d: Dest) {
        if split {
            switch d {
            case .light:
                if case .room = detail.first { detail = Array(detail.prefix(1)) + [d] } else { detail = [d] }
            default: detail = [d]
            }
        } else {
            paths[section, default: []].append(d)
        }
    }

    func go(_ s: AppSection) {
        if s == section { paths[s] = []; if split { detail = [] } }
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
        default: section = .home
        }
    }
}

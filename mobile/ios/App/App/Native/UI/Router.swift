import SwiftUI

/// The three tabs. Home is the house, its rooms and its lights; Scenes is every mood; Automations is what the house
/// does without the app (routines, remotes, and the record of both). Settings is a page behind Home's gear.
enum AppSection: String, CaseIterable, Identifiable {
    case home, scenes, automations
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "Home"
        case .scenes: return "Scenes"
        case .automations: return "Automations"
        }
    }
    var symbol: String {
        switch self {
        case .home: return "house"
        case .scenes: return "square.3.layers.3d"
        case .automations: return "clock"
        }
    }
    static let tabs: [AppSection] = [.home, .scenes, .automations]
}

enum Dest: Hashable {
    case room(String)
    case light(String)
    case remote(String)
    case routine(String)
    case scene(String)
    case activity
    case settings
    case devices
    // setting the house up, a level below Settings
    case roomsManage, roomManage(String), deviceInfo(String)
    case lightSets, lightSet(String)
    case timing, evening, windDown, curve, followDay, whereHome, defaults, nightstandSetup
    case lutron, hue, nanoleaf, addDevice, connector, backup
}

extension Dest {
    /// Settings and the pages under it
    var isSetup: Bool {
        switch self {
        case .room, .light, .remote, .routine, .scene, .activity: return false
        default: return true
        }
    }
}

/// Where the app is: the tab, each tab's stack of pages, and the sheets that can come up over any of them.
@MainActor @Observable
final class Router {
    var section: AppSection = .home
    var paths: [AppSection: [Dest]] = [:]
    var nightstand = false
    /// the list of what is on, from the bar above the tabs
    var whatsOn = false
    /// Automations shows routines or remotes
    var automations = "routines"
    /// Which half Devices opens on, when something asked for the remotes
    var devicesTab: String?

    func path(_ s: AppSection) -> Binding<[Dest]> {
        Binding(get: { self.paths[s] ?? [] }, set: { self.paths[s] = $0 })
    }
    var current: [Dest] { paths[section] ?? [] }

    /// All off can be taken back for a few seconds
    var undoUntil: Date?
    @ObservationIgnored private var undoTask: Task<Void, Never>?
    func armUndo() {
        undoUntil = Date().addingTimeInterval(6)
        undoTask?.cancel()
        undoTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.undoUntil = nil
        }
    }
    func disarmUndo() { undoTask?.cancel(); undoUntil = nil }

    /// Two pages side by side (the iPhone Duo, open): the page a touch landed on says how deep the next page goes,
    /// so opening something from the left page replaces the right one instead of stacking on it
    var book = false
    @ObservationIgnored var touchDepth: Int?

    func open(_ d: Dest) {
        var p = paths[section] ?? []
        if book, let t = touchDepth, t < p.count { p = Array(p.prefix(t)) }
        if p.last != d { p.append(d) }
        paths[section] = p
    }
    /// The room on the right half of the opened Duo when Home has nothing open: a pinned one, else a lit one, else the first
    func bookRoom(_ home: HomeStore) -> String? {
        let rooms = home.rooms.filter { !home.roomDevices($0.id).isEmpty }
        return rooms.first { home.isPinned("a:\($0.id)") }?.id ?? rooms.first { home.roomOnCount($0.id) > 0 }?.id ?? rooms.first?.id
    }
    /// A routine being made: nothing is saved until Save
    var routineDraft: JSON?
    func back() {
        if !(paths[section] ?? []).isEmpty { paths[section]?.removeLast() }
    }

    func go(_ s: AppSection) {
        // the tab you are on takes you back to its first page
        if s == section { paths[s] = [] }
        section = s
        Haptics.play("selection")
    }

    /// caseta://open/<route>, from a widget or a Live Activity
    func openRoute(_ route: String) {
        let parts = route.split(separator: "/").map(String.init)
        switch parts.first {
        case "scenes": section = .scenes; paths[.scenes] = []
        case "routines": section = .automations; automations = "routines"; paths[.automations] = []
        case "remotes", "devices": section = .home; devicesTab = parts.first == "remotes" ? "remotes" : nil; paths[.home] = [.settings, .devices]
        case "settings": section = .home; paths[.home] = [.settings]
        case "room" where parts.count > 1: section = .home; paths[.home] = [.room(parts[1])]
        case "light" where parts.count > 1: section = .home; paths[.home] = [.light(parts[1])]
        case "remote" where parts.count > 1: section = .automations; automations = "remotes"; paths[.automations] = [.remote(parts[1])]
        case "routine" where parts.count > 1: section = .automations; automations = "routines"; paths[.automations] = [.routine(parts[1])]
        case "scene" where parts.count > 1: section = .scenes; paths[.scenes] = [.scene(parts[1])]
        case "activity": section = .automations; paths[.automations] = [.activity]
        case "on": section = .home; whatsOn = true
        case "nightstand": nightstand = true
        case "setup" where parts.count > 1:
            let pages: [String: Dest] = ["rooms": .roomsManage, "sets": .lightSets, "timing": .timing, "evening": .evening, "winddown": .windDown, "curve": .curve,
                                         "follow": .followDay, "where": .whereHome, "lutron": .lutron, "hue": .hue, "nanoleaf": .nanoleaf, "add": .addDevice,
                                         "connector": .connector, "backup": .backup, "devices": .devices, "defaults": .defaults, "night": .nightstandSetup]
            section = .home
            if parts[1] == "device", parts.count > 2 { paths[.home] = [.settings, .devices, .deviceInfo(parts[2])] }
            else if let d = pages[parts[1]] { paths[.home] = [.settings, d] }
            else { paths[.home] = [.settings] }
        default: section = .home; paths[.home] = []
        }
    }
}

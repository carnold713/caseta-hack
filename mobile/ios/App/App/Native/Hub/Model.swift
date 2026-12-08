import Foundation

/// A device as the bridges report it (inventory.devices), with the name the app gives it.
struct Device: Identifiable, Hashable {
    let id: String
    var name: String
    var bridgeName: String
    let type: String
    let domain: String        // light, switch, fan, cover, pico, bridge
    let area: String?
    let ct: Bool              // a Hue lamp that can be set to a white
    let color: Bool           // a Hue lamp that can be set to a color
    let segments: Int         // how many colors a gradient light takes along itself (1 for any other lamp)
    let effects: [String]     // the moving looks the lamp has built in, by the bridge's names

    init?(_ j: JSON) {
        guard let id = j["device_id"].string else { return nil }
        self.id = id
        name = j["name"].string ?? "Light"
        bridgeName = name
        type = j["type"].string ?? ""
        domain = j["domain"].string ?? "light"
        area = j["area"].string
        #if DEBUG
        ct = Device.truthy(j["ct"]) || ProcessInfo.processInfo.environment["CASETA_FAKE_CT"] != nil   // the simulator rig has no lamp that changes its white
        #else
        ct = Device.truthy(j["ct"])
        #endif
        #if DEBUG
        color = Device.truthy(j["color"]) || ProcessInfo.processInfo.environment["CASETA_FAKE_COLOR"] != nil
        #else
        color = Device.truthy(j["color"])
        #endif
        var seg = max(1, j["segments"].int ?? 1), fx = j["effects"].strings
        #if DEBUG
        if ProcessInfo.processInfo.environment["CASETA_FAKE_LOOKS"] != nil { seg = 5; fx = ["candle", "fire", "prism", "sparkle", "opal", "glisten"] }
        #endif
        segments = seg; effects = fx
    }

    static func truthy(_ v: JSON) -> Bool {
        switch v { case .null: return false; case .bool(let b): return b; case .number(let n): return n != 0; case .string(let s): return !s.isEmpty; default: return true }
    }

    var isLamp: Bool { domain == "light" || domain == "switch" }
    var isDimmer: Bool { domain == "light" }
    var isHue: Bool { id.hasPrefix("hue_") }
    var isNanoleaf: Bool { id.hasPrefix("nanoleaf_") }

    var symbol: String {
        switch domain {
        case "fan": return "fan.ceiling"
        case "cover": return "blinds.vertical.closed"
        case "switch": return "lightswitch.on"
        case "pico": return "av.remote"
        default:
            if color { return "lightbulb.led.wide" }
            return "lightbulb"
        }
    }

    /// The drawing a light shows (web/ui/art.js deviceArt), by its kind
    func art(kind: String?) -> String {
        if domain == "fan" { return "light-ceiling-fan" }
        if domain == "cover" { return "lutron-rollershades" }
        if domain == "switch" { return "lutron-dimmer" }
        return Art.forKind(kind)
    }
}

/// The light (or fan, or shade) as the bridge has it now.
struct LightState: Equatable {
    var level: Int
    var fanSpeed: String?
    var kelvin: Int?
    var hex: String?
    var gradient: [String]?   // the colors along a gradient light, when it shows more than one
    var effect: String?       // the built in effect it is playing

    init(_ j: JSON) {
        level = j["level"].int ?? 0
        fanSpeed = j["fan_speed"].string
        let c = j["color"]
        kelvin = c["kelvin"].int
        hex = c["mode"].string == "xy" ? c["hex"].string : nil
        if c["mode"].string == "xy" { kelvin = nil }
        let g = c["gradient"].strings
        gradient = g.count >= 2 ? g : nil
        effect = c["effect"].string
        #if DEBUG
        if let e = ProcessInfo.processInfo.environment["CASETA_FAKE_EFFECT"] { effect = e; hex = nil; kelvin = nil }
        #endif
    }
    init(level: Int) { self.level = level }

    var isOn: Bool { level > 0 || (fanSpeed != nil && fanSpeed != "Off") }
}

struct Room: Identifiable, Hashable {
    let id: String
    var name: String
    var photo: String?
}

struct RemoteButton: Hashable {
    let deviceId: String
    let number: Int
}

/// One of the app's own scenes (config.presets).
struct Scene: Identifiable, Hashable {
    let id: String
    var name: String
    var area: String?
    var fade: Double?
    var levels: [String: JSON]
    var mood: String?

    init?(_ j: JSON) {
        guard let id = j["id"].string else { return nil }
        self.id = id
        name = j["name"].string ?? "Scene"
        area = j["area"].string
        fade = j["fade"].double
        levels = j["levels"].object
        mood = j["mood"].string
    }

    static func levelOf(_ v: JSON) -> Int {
        switch v {
        case .object: return v["level"].int ?? 0
        case .number(let n): return Int(n)
        case .string(let s): return s == "Off" ? 0 : 100
        default: return 0
        }
    }
    static func hexOf(_ v: JSON) -> String? { v["hex"].string }
    static func kelvinOf(_ v: JSON) -> Int? { v["kelvin"].int }
}

/// A scene kept in the Lutron bridge (inventory.scenes).
struct LutronScene: Identifiable, Hashable {
    let id: String
    let name: String
}

/// A routine (config.schedules).
struct Routine: Identifiable, Hashable {
    let id: String
    var raw: JSON
    var name: String { raw["name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? "Routine" }
    var enabled: Bool { raw["enabled"].bool ?? true }
    var days: [Int] { raw["days"].array.compactMap(\.int) }
    var at: JSON { raw["at"] }
    var actions: [JSON] { raw["actions"].array }
    var skipUntil: String? { raw["skip_until"].string }
}

/// A press on a remote and what it does (config.bindings).
struct PicoBinding: Identifiable, Hashable {
    let id: String
    var raw: JSON
    var deviceId: String { raw["device_id"].string ?? "" }
    var button: Int { raw["button_number"].int ?? 0 }
    var gesture: String { raw["gesture"].string ?? "single" }
    var actions: [JSON] { raw["actions"].array }
    var nightActions: [JSON]? { raw["night"].isNull ? nil : raw["night"]["actions"].array }
    var enabled: Bool { raw["enabled"].bool ?? true }
}

enum Art {
    static let byFixture: [String: String] = [
        "pendant": "light-pendant", "chandelier": "light-chandelier", "sconce": "light-wall-sconce", "picture": "light-wall-sconce",
        "downlights": "light-downlight", "flush": "light-downlight", "spots": "light-downlight", "spot": "light-downlight",
        "track": "light-track-light", "tape": "light-tape-light", "puck": "light-puck-lights", "fan": "light-ceiling-fan",
        "reading": "light-reading-lamp", "torchiere": "light-torchiere", "uplight": "light-torchiere", "accent": "light-table-lamp",
        "headboard": "light-bedside-lamp", "task": "light-desk-lamp", "monitor": "light-desk-lamp", "string": "light-tree-lamp",
        "mirror": "light-wall-sconce", "panels": "light-tape-light", "porch": "light-porch-lantern", "path": "light-porch-lantern",
        "flood": "light-downlight", "landscape": "light-downlight", "step": "light-puck-lights",
        "bars": "light-light-bars", "slim": "light-slim-lamp", "tube": "light-light-tube", "strip": "light-tv-backlight",
    ]
    static let lampByPlace: [String: String] = ["desk": "light-desk-lamp", "table": "light-table-lamp", "floor": "light-floor-lamp", "bed": "light-bedside-lamp"]
    static func forKind(_ k: String?) -> String {
        guard let k, !k.isEmpty else { return "lutron-lamps" }
        let parts = k.split(separator: "-").map(String.init)
        let place = parts.first ?? "", fixture = parts.dropFirst().joined(separator: "-")
        if place == "outside" && (fixture == "porch" || fixture == "lamp") { return "light-porch-lantern" }
        if fixture == "lamp" { return lampByPlace[place] ?? "light-table-lamp" }
        return byFixture[fixture] ?? "lutron-lamps"
    }

    static let roomWords: [(String, String)] = [
        ("living|family|den|lounge|great|media|tv", "room-living-room"), ("kitchen|pantry|breakfast", "room-kitchen"),
        ("bed|nursery|guest", "room-bedroom"), ("office|study|desk|library|work", "room-office"),
        ("dining", "room-dining-room"), ("hall|entry|foyer|mud|stairs|landing", "room-entry"),
        ("porch|patio|deck|outside|outdoor|exterior", "room-porch"), ("bath|powder|shower|laundry", "room-bathroom"),
        ("garage|shop|workshop", "room-garage"), ("garden|yard|pool", "room-garden"),
    ]
    static func forRoom(_ name: String) -> String? {
        let n = name.lowercased()
        for (re, art) in roomWords where n.range(of: re, options: .regularExpression) != nil { return art }
        return nil
    }
}

/// Words for remotes (web/data/caseta-data.js).
enum Pico {
    static let modelNames: [String: String] = [
        "Pico1Button": "1-button remote", "Pico2Button": "2-button remote", "Pico2ButtonRaiseLower": "2-button remote with dimming",
        "Pico3Button": "3-button remote", "Pico3ButtonRaiseLower": "3-button remote with dimming", "Pico4Button": "4-button remote",
        "Pico4ButtonScene": "4-button scene remote", "Pico4ButtonZone": "4-button remote", "Pico4Button2Group": "4-button remote",
        "PaddleSwitchPico": "Paddle remote",
    ]
    static let layouts: [String: [Int: String]] = [
        "Pico2Button": [0: "On", 2: "Off"], "PaddleSwitchPico": [0: "On", 2: "Off"],
        "Pico2ButtonRaiseLower": [0: "On", 2: "Off", 3: "Raise", 4: "Lower"],
        "Pico3Button": [0: "On", 1: "Round", 2: "Off"], "Pico3ButtonRaiseLower": [0: "On", 1: "Round", 2: "Off", 3: "Raise", 4: "Lower"],
        "Pico4Button": [1: "1", 2: "2", 3: "3", 4: "4"], "Pico4ButtonScene": [0: "1", 1: "2", 2: "3", 3: "4"],
        "Pico4ButtonZone": [0: "1", 1: "2", 2: "3", 3: "4"], "Pico4Button2Group": [0: "A on", 1: "A off", 2: "B on", 3: "B off"],
        "Pico1Button": [0: "Button"],
    ]
    /// The order keys sit on the remote, top to bottom
    static func order(_ type: String, _ numbers: [Int]) -> [Int] {
        let L = layouts[type] ?? [:]
        let rank: (Int) -> Int = { n in
            switch L[n] { case "On": return 0; case "Raise": return 1; case "Round": return 2; case "Lower": return 3; case "Off": return 4; default: return 10 + n }
        }
        return numbers.sorted { rank($0) < rank($1) }
    }
    static func label(_ type: String, _ n: Int) -> String { layouts[type]?[n] ?? "Button \(n + 1)" }
    static let gestures: [(String, String)] = [("single", "Press"), ("double", "Press twice"), ("hold", "Hold")]
}

enum FanSpeed: String, CaseIterable {
    case off = "Off", low = "Low", medium = "Medium", mediumHigh = "MediumHigh", high = "High"
    var label: String { self == .mediumHigh ? "Medium-high" : rawValue }
    var level: Int { [.off: 0, .low: 25, .medium: 50, .mediumHigh: 75, .high: 100][self]! }
    static func at(_ lv: Int) -> FanSpeed { lv <= 0 ? .off : lv <= 25 ? .low : lv <= 50 ? .medium : lv <= 75 ? .mediumHigh : .high }
}

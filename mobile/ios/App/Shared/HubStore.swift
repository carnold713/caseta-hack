import Foundation

/// What the app and its widgets, controls and Siri share, in the App Group: the hub and the sign-in (handed over by
/// the page through HubPlugin), the home as the page last described it (rooms, lights, scenes), and the house as it
/// was last seen. Android keeps the same things in HubStore.java and WidgetStore.java.
enum HubStore {
    static let group = "group.com.cad.personalcaseta"
    static let defaults = UserDefaults(suiteName: group) ?? .standard

    // ---------- the sign-in ----------
    static var url: String? { defaults.string(forKey: "url") }
    static var token: String? { defaults.string(forKey: "token") }
    static var signedIn: Bool { url != nil && token != nil }

    static func setCredentials(url: String, token: String) {
        defaults.set(url, forKey: "url")
        defaults.set(token, forKey: "token")
    }

    static func clear() {
        defaults.removeObject(forKey: "url")
        defaults.removeObject(forKey: "token")
    }

    // ---------- the home, as the page describes it ----------
    static var model: HomeModel? {
        guard let data = defaults.data(forKey: "model") else { return nil }
        return try? JSONDecoder().decode(HomeModel.self, from: data)
    }

    /// Saves the page's model; true when it is new (the Siri phrases that name rooms and scenes are then updated).
    @discardableResult
    static func setModel(_ data: Data) -> Bool {
        guard (try? JSONDecoder().decode(HomeModel.self, from: data)) != nil else { return false }
        if defaults.data(forKey: "model") == data { return false }
        defaults.set(data, forKey: "model")
        return true
    }

    // ---------- the house, as last seen ----------
    static var house: House {
        get {
            guard let data = defaults.data(forKey: "house"), let h = try? JSONDecoder().decode(House.self, from: data) else {
                return House(on: 0, level: 0, levels: [:], at: .distantPast)
            }
            return h
        }
        set { if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: "house") } }
    }
}

/// How many lights are on, how bright they are on average, and each light's level (for a room's state).
struct House: Codable, Equatable {
    var on: Int
    var level: Int
    var levels: [String: Int]
    var at: Date
    /// the color each light is giving off, as "#rrggbb" (its color, its white, or a warm white for a plain dimmer)
    var tints: [String: String]?

    var summary: String { on == 0 ? "All off" : "\(on) on · \(level)%" }

    func roomIsOn(_ room: HomeModel.Room) -> Bool { room.lights.contains { (levels[$0] ?? 0) > 0 } }
    /// The color a room is showing: its lit lights' colors, mixed
    func roomTint(_ room: HomeModel.Room) -> (r: Double, g: Double, b: Double)? {
        let on = room.lights.filter { (levels[$0] ?? 0) > 0 }.compactMap { tints?[$0] }.compactMap(LightTint.rgb)
        guard !on.isEmpty else { return nil }
        let n = Double(on.count)
        return (on.map(\.r).reduce(0, +) / n, on.map(\.g).reduce(0, +) / n, on.map(\.b).reduce(0, +) / n)
    }
}

/// The color a light gives off, worked out the same way in the app and in the widgets
enum LightTint {
    /// a plain dimmer has no color to report: the warm white of the bulb behind it
    static let warm = "#ffd08a"
    static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var t = hex; if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
    /// A white drawn so it can be told apart: a real 6000K is nearly plain white on a screen, so the whites above a
    /// warm 3000K are stretched toward blue. 4000K stays a soft neutral, and a cool white looks cool.
    static func hex(kelvin k0: Int) -> String {
        let k = k0 <= 3000 ? Double(k0) : 3000 + Double(k0 - 3000) * 2.3
        let t = max(1000, min(12000, k)) / 100
        var r: Double, g: Double, b: Double
        if t <= 66 { r = 255; g = 99.47 * log(t) - 161.12 } else { r = 329.7 * pow(t - 60, -0.1332); g = 288.12 * pow(t - 60, -0.0755) }
        if t >= 66 { b = 255 } else if t <= 19 { b = 0 } else { b = 138.52 * log(t - 10) - 305.04 }
        func c(_ x: Double) -> Int { Int(max(0, min(255, x))) }
        return String(format: "#%02x%02x%02x", c(r), c(g), c(b))
    }
    /// From a light's color as the hub reports it: {mode, hex, kelvin}
    static func hex(mode: String?, hex h: String?, kelvin: Int?) -> String {
        if mode == "xy", let h, rgb(h) != nil { return h }
        if let kelvin { return hex(kelvin: kelvin) }
        return warm
    }
    /// Dark words on a pale color, white on a deep one
    static func isPale(_ c: (r: Double, g: Double, b: Double)) -> Bool { 0.299 * c.r + 0.587 * c.g + 0.114 * c.b > 0.62 }
}

/// The page's widget model (web/ui/widgetdata.js): only what the native side uses.
struct HomeModel: Codable {
    var home: String?
    var rooms: [Room]
    var lights: [Light]?
    var scenes: [Scene]
    var pins: [String]?

    struct Room: Codable, Hashable {
        var id: String
        var name: String
        var lights: [String]

        enum CodingKeys: String, CodingKey { case id, name, lights }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(FlexID.self, forKey: .id).value
            name = try c.decode(String.self, forKey: .name)
            lights = (try? c.decode([FlexID].self, forKey: .lights))?.map(\.value) ?? []
        }
    }

    struct Light: Codable, Hashable {
        var id: String
        var name: String
        var roomName: String?

        enum CodingKeys: String, CodingKey { case id, name, roomName }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(FlexID.self, forKey: .id).value
            name = try c.decode(String.self, forKey: .name)
            roomName = try? c.decode(String.self, forKey: .roomName)
        }
    }

    /// key "p:<id>" is one of the app's own scenes, "s:<id>" one of Lutron's.
    struct Scene: Codable, Hashable {
        var key: String
        var name: String
        var roomName: String?

        var action: [String: Any] {
            let id = String(key.dropFirst(2))
            return key.hasPrefix("p:") ? ["type": "preset", "preset_id": id] : ["type": "scene", "scene_id": id]
        }
    }
}

/// An id the page may send as a number or as a string.
struct FlexID: Codable {
    let value: String
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else { value = String(try c.decode(Double.self)) }
    }
    func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(value) }
}

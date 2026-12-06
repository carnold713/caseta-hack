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

    var summary: String { on == 0 ? "All off" : "\(on) on · \(level)%" }

    func roomIsOn(_ room: HomeModel.Room) -> Bool { room.lights.contains { (levels[$0] ?? 0) > 0 } }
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

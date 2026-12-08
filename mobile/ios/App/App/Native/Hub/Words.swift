import Foundation

/// The app's sentences, in one place, so a thing is called the same wherever it is said.
enum Words {
    /// Rooms take "the" in a sentence ("the Kitchen"), unless the name brings its own or is somebody's
    static func the(_ room: String) -> String {
        let l = room.lowercased()
        if l.hasPrefix("the ") || l.contains("'s ") || l.contains("’s ") { return room }
        return "the \(room)"
    }
    static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { n == 1 ? "1 \(one)" : "\(n) \(many ?? one + "s")" }
    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        case 3: return "\(names[0]), \(names[1]) and \(names[2])"
        default: return "\(names[0]), \(names[1]) and \(names.count - 2) more"
        }
    }
    /// A length of time inside a sentence: "45 sec", "30 min", "1 hr 30 min"
    static func duration(seconds s: Double) -> String {
        if s < 60 { return "\(Int(s.rounded())) sec" }
        let m = Int((s / 60).rounded())
        return m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(m % 60) min"
    }
    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    static func lower(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    private static let verbs: [(String, String, String)] = [
        ("Turns", "Turn", "turned"), ("Sets", "Set", "set"), ("Fades", "Fade", "faded"), ("Puts", "Put", "put"), ("Makes", "Make", "made"),
        ("Steps", "Step", "stepped"), ("Brightens", "Brighten", "brightened"), ("Dims", "Dim", "dimmed"), ("Lowers", "Lower", "lowered"),
        ("Plays", "Play", "played"), ("Opens", "Open", "opened"), ("Closes", "Close", "closed"), ("Stops", "Stop", "stopped"),
        ("Cancels", "Cancel", "canceled"), ("Does", "Do", "did"), ("Waits", "Wait", "waited"),
    ]
    private static func reverb(_ sentence: String, _ pick: ((String, String, String)) -> String) -> String {
        sentence.components(separatedBy: ", then ").map { step in
            var words = step.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            guard let first = words.first else { return step }
            if let v = verbs.first(where: { $0.0.lowercased() == first.lowercased() }) {
                let w = pick(v)
                words[0] = first.first?.isUppercase == true ? capital(w) : lower(w)
            }
            return words.joined(separator: " ")
        }.joined(separator: ", then ")
    }
    /// "Turns the Kitchen on" as an instruction: "Turn the Kitchen on"
    static func imperative(_ sentence: String) -> String { reverb(sentence) { $0.1 } }
    /// "Turns the Kitchen on" once it has happened: "turned the Kitchen on"
    static func past(_ sentence: String) -> String { lower(reverb(sentence) { $0.2 }) }
}

extension HomeStore {
    /// Under the home's name: "4 lights on in 2 rooms", "1 light on in Kitchen", "Everything is off"
    var homeSummary: String {
        let lit = litLights
        guard !lit.isEmpty else { return "Everything is off" }
        let rooms = litRoomNames
        let n = Words.count(lit.count, "light") + " on"
        return rooms.count == 1 ? "\(n) in \(rooms[0])" : "\(n) in \(rooms.count) rooms"
    }
    /// The rooms with a light on, in the house's order
    var litRoomNames: [String] { rooms.filter { roomOnCount($0.id) > 0 }.map(\.name) }
    /// On the bar above the tabs: "3 on · Kitchen, Den +1"
    var nowLine: String {
        let n = litLights.count, names = litRoomNames
        let where_ = names.prefix(2).joined(separator: ", ") + (names.count > 2 ? " +\(names.count - 2)" : "")
        return "\(n) on · \(where_)"
    }
    /// A timer's subject at the start of a line: "Bedroom", "House"
    func timerSubject(_ key: String) -> String {
        if key == "h:all" { return "House" }
        let t: JSON = key.contains("|") ? .list(key.components(separatedBy: "|")) : .s(key)
        if key.hasPrefix("a:") { return roomName(String(key.dropFirst(2))) }
        return Words.capital(targetName(t))
    }
    /// The scene the hour suggests, if the house has one: mornings a bright one, from an hour before sunset a
    /// relaxed one, in the night hours the night one. Always under the scene's own name.
    var hourScene: Scene? {
        let house = scenes.filter { $0.area == nil }
        func pick(_ moods: [String], _ words: [String]) -> Scene? {
            house.first { moods.contains($0.mood ?? "") } ?? house.first { s in words.contains { s.name.localizedCaseInsensitiveContains($0) } }
        }
        switch DayPhase.now(self) {
        case .morning: return pick(["bright"], ["morning", "bright"])
        case .day: return nil
        case .evening: return pick(["relax", "dinner"], ["evening", "relax", "dinner"])
        case .night: return pick(["night"], ["night", "late"])
        }
    }
    /// A name to start a new scene with: "Kitchen evening", or "Evening" for the whole house
    func sceneNameSuggestion(room rid: String?) -> String {
        let h = Calendar.current.component(.hour, from: Date())
        let word = h >= 5 && h < 11 ? "morning" : h >= 11 && h < 17 ? "daytime" : h >= 17 && h < 21 ? "evening" : "late"
        let base = rid.map { "\(roomName($0)) \(word)" } ?? Words.capital(word)
        let taken = Set(scenes.map { $0.name.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        var i = 2
        while taken.contains("\(base) \(i)".lowercased()) { i += 1 }
        return "\(base) \(i)"
    }
}

/// What part of the day it is for this home
enum DayPhase {
    case morning, day, evening, night

    static func minutes(_ hm: String?) -> Int? {
        guard let p = hm?.split(separator: ":"), p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }
    @MainActor static func now(_ home: HomeStore, at date: Date = Date()) -> DayPhase {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 12) * 60 + (c.minute ?? 0)
        let sunrise = minutes(home.sun["sunrise"].string) ?? 390
        let sunset = minutes(home.sun["sunset"].string) ?? 1080
        let night = minutes(home.settings["night_start"].string) ?? 1350
        let nightEnd = minutes(home.settings["night_end"].string) ?? 390
        // night hours that start after midnight belong to the small hours
        let late = night >= 720 ? (now >= night || now < min(nightEnd, 600)) : (now >= night && now < nightEnd)
        if late { return .night }
        if now >= sunset - 60 { return .evening }
        if now < max(sunrise + 180, 600) { return .morning }
        return .day
    }
}

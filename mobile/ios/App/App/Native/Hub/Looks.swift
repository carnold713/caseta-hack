import SwiftUI

/// The kind of light a lamp is giving. A lamp has one at a time: it follows the day, or holds a white, a color, a
/// gradient, or plays an effect. A plain dimmer has none of these.
enum Look: Equatable {
    case plain
    case day
    case white(Int)
    case color(String)
    case gradient([String])
    case effect(String)

    enum Mode: String, CaseIterable, Identifiable {
        case day, white, color, effect
        var id: String { rawValue }
        var title: String { ["day": "Day", "white": "White", "color": "Color", "effect": "Effect"][rawValue]! }
        var symbol: String { ["day": "sun.max.fill", "white": "circle.lefthalf.filled", "color": "paintpalette.fill", "effect": "sparkles"][rawValue]! }
    }
    var mode: Mode? {
        switch self {
        case .plain: return nil
        case .day: return .day
        case .white: return .white
        case .color, .gradient: return .color
        case .effect: return .effect
        }
    }
}

extension Device {
    /// The looks this lamp can take, in the order they are offered
    var lookModes: [Look.Mode] {
        var m: [Look.Mode] = []
        if ct { m += [.day, .white] }
        if color { m.append(.color) }
        if !effects.isEmpty { m.append(.effect) }
        return m
    }
    var hasLooks: Bool { ct || color || !effects.isEmpty }
}

extension HomeStore {
    /// The effect a light is playing now, if it is on and playing one
    func playing(_ id: String) -> String? {
        guard isOn(id), let e = states[id]?.effect, !e.isEmpty, e != "none", e != "no_effect" else { return nil }
        return e
    }

    /// The look a lamp has now. A lamp that is off keeps the look it will come back on with.
    func look(_ id: String) -> Look {
        guard let d = dev(id), d.hasLooks else { return .plain }
        let st = states[id]
        if let e = st?.effect, !e.isEmpty, e != "none", isOn(id) { return .effect(e) }
        if let g = st?.gradient, g.count > 1 { return .gradient(g) }
        if d.ct && isFollowing(id) { return .day }
        if let h = st?.hex, d.color { return .color(h) }
        if let k = st?.kelvin, d.ct { return .white(k) }
        return .white(2700)
    }

    /// The white the day is giving now, when the home knows where it is
    var dayKelvin: Int? { Whites.now(sunrise: sun["sunrise"].string, sunset: sun["sunset"].string) }

    /// A look in words: "Following the day · 3,400 K now", "Warm white · 2,700 K", "Teal", "Sunset gradient", "Fireplace effect"
    func lookText(_ look: Look, now: Bool = true) -> String {
        switch look {
        case .plain: return ""
        case .day: return dayKelvin.map { "Following the day · \(Looks.kelvin($0))" + (now ? " now" : "") } ?? "Following the day"
        case .white(let k): return "\(Whites.name(k).map { "\($0) white" } ?? "White") · \(Looks.kelvin(k))"
        case .color(let h): return LampColors.name(h)
        case .gradient(let g): return Looks.gradientName(g)
        case .effect(let e): return "\(Looks.effectName(e)) effect"
        }
    }
    /// What a light that is off will come back as: "Comes on warm white"
    func comesOnText(_ look: Look) -> String {
        switch look {
        case .plain: return ""
        case .day: return "Comes on following the day"
        case .white(let k): return "Comes on \(Whites.name(k).map { "\($0.lowercased()) white" } ?? "\(Looks.kelvin(k)) white")"
        case .color(let h): return "Comes on \(LampColors.name(h).lowercased())"
        case .gradient(let g): return GradientBar.ready.contains { $0.hexes.map { $0.lowercased() } == g.map { $0.lowercased() } } ? "Comes on with the \(Looks.gradientName(g))" : "Comes on with a gradient"
        case .effect(let e): return "Comes on with \(Looks.effectName(e))"
        }
    }
    /// Whether several lights are all in one look
    func looksMixed(_ ids: [String]) -> Bool {
        let ls = ids.filter { dev($0)?.hasLooks == true && isOn($0) }.map { look($0) }
        guard let first = ls.first else { return false }
        return ls.contains { !QuickLooks.same($0, first) && $0 != first }
    }

    /// One look for several lamps: the first that is on, else the first
    func look(of ids: [String]) -> Look {
        let able = ids.filter { dev($0)?.hasLooks == true }
        guard let id = able.first(where: { isOn($0) }) ?? able.first else { return .plain }
        return look(id)
    }

    /// Gives lamps a look. Each lamp takes it only if it can; choosing one turns a lamp that is off on.
    func apply(_ look: Look, to ids: [String]) {
        let ds = ids.compactMap { dev($0) }
        // an effect ends when anything else is chosen
        if case .effect = look {} else {
            for d in ds where states[d.id]?.effect != nil && !(states[d.id]?.effect ?? "").isEmpty { setEffect(d.id, nil) }
        }
        switch look {
        case .plain: break
        case .day:
            let ct = ds.filter(\.ct).map(\.id)
            guard !ct.isEmpty else { return }
            let off = ct.filter { !isOn($0) }
            for id in off { turn(["type": "level", "target": .s("d:\(id)"), "level": "on"]) }
            setFollow(ct, true)
            // show the day's white at once; the hub keeps it moving from here
            if let k = dayKelvin { Task { for id in ct { _ = await run(["type": "color", "target": .s("d:\(id)"), "kelvin": .n(k), "fade": 0.4]) } } }
        case .white(let k):
            setColor(ds.filter(\.ct).map(\.id), kelvin: k)
        case .color(let h):
            setColor(ds.filter(\.color).map(\.id), hex: h)
        case .gradient(let g):
            let many = ds.filter { $0.color && $0.segments > 1 }.map(\.id)
            let one = ds.filter { $0.color && $0.segments <= 1 }.map(\.id)
            if !many.isEmpty { setGradient(many, g) }
            if !one.isEmpty, let first = g.first { setColor(one, hex: first) }
        case .effect(let e):
            // each brand names its own effects: a light without this one plays its nearest of kin
            for d in ds {
                guard let own = Looks.kin(e, in: d.effects) else { continue }
                if isFollowing(d.id) { setFollow([d.id], false) }
                setEffect(d.id, own)
            }
        }
    }
}

enum Looks {
    static func kelvin(_ k: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US")
        return (f.string(from: NSNumber(value: k)) ?? "\(k)") + " K"
    }
    static func gradientName(_ g: [String]) -> String {
        if let r = GradientBar.ready.first(where: { $0.hexes.map { $0.lowercased() } == g.map { $0.lowercased() } }) { return "\(r.name) gradient" }
        return "Gradient · \(g.count) colors"
    }
    /// Hue's effects by the names the app gives them; anything else as the light reports it
    static func effectName(_ e: String) -> String {
        let hue = ["candle": "Candlelight", "fire": "Fireplace", "prism": "Prism", "sparkle": "Sparkle", "opal": "Opal", "glisten": "Glisten", "underwater": "Underwater",
                   "cosmos": "Cosmos", "sunbeam": "Sunbeam", "enchant": "Enchant", "sunrise": "Slow sunrise", "sunset": "Slow sunset"]
        if let n = hue[e.lowercased()] { return n }
        let t = e.trimmingCharacters(in: .whitespaces)
        return t.contains("_") ? Words.capital(t.replacingOccurrences(of: "_", with: " ")) : t
    }
    /// Effects that are the same idea under different names, brand to brand
    private static let families: [[String]] = [
        ["sunset", "dusk", "twilight"],
        ["sunrise", "sunbeam", "dawn", "morning", "daylight"],
        ["candle", "fire", "flame", "ember", "lava", "hearth"],
        ["underwater", "ocean", "sea", "wave", "water", "rain", "river", "lagoon"],
        ["cosmos", "star", "galaxy", "night", "aurora", "northern", "nebula", "moon"],
        ["sparkle", "glisten", "twinkle", "snow", "firefl", "shimmer", "glitter"],
        ["prism", "rainbow", "opal", "color", "kaleido", "enchant", "party", "spectrum", "fiesta"],
    ]
    private static func family(_ e: String) -> Int? {
        let k = e.lowercased()
        return families.firstIndex { $0.contains { k.contains($0) } }
    }
    /// The effect among a light's own that answers to this name: the same one, or one of the same kind
    static func kin(_ e: String, in own: [String]) -> String? {
        if own.contains(e) { return e }
        let flat: (String) -> String = { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
        if let same = own.first(where: { flat($0) == flat(e) }) { return same }
        guard let f = family(e) else { return nil }
        return own.first { family($0) == f }
    }
    /// One color to stand for an effect, since a light playing one reports no color of its own
    static func effectHex(_ e: String) -> String {
        let byFamily = ["#FF6B4A", "#FFC46B", "#FF7A2E", "#2EA6C9", "#6B5BD6", "#BFD8FF", "#C85BE0"]
        if let f = family(e) { return byFamily[f] }
        // anything else keeps one color of its own, the same every time
        let n = e.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        let c = Color(hue: Double(n % 360) / 360, saturation: 0.62, brightness: 0.95).rgb
        return String(format: "#%02X%02X%02X", Int(c.r * 255), Int(c.g * 255), Int(c.b * 255))
    }
    static func effectSymbol(_ e: String) -> String {
        let k = e.lowercased()
        for (word, s) in [("candle", "flame.fill"), ("fireplace", "fireplace.fill"), ("fire", "flame.fill"), ("prism", "rainbow"), ("sparkle", "sparkles"), ("glisten", "sparkle"),
                          ("opal", "circle.hexagongrid.fill"), ("underwater", "water.waves"), ("cosmos", "moon.stars.fill"), ("sunbeam", "sun.max.fill"), ("sunrise", "sunrise.fill"),
                          ("sunset", "sunset.fill"), ("enchant", "wand.and.stars"), ("northern", "wind"), ("snow", "snowflake"), ("rain", "cloud.rain.fill")] where k.contains(word) { return s }
        return "wand.and.rays"
    }
    /// What a look looks like, as a fill for a swatch
    static func fill(_ look: Look, dayKelvin: Int?) -> AnyShapeStyle {
        switch look {
        case .plain: return AnyShapeStyle(Color(kelvin: 2700))
        case .day: return AnyShapeStyle(LinearGradient(colors: [Color(kelvin: 2400), Color(kelvin: 4000), Color(kelvin: 6000)], startPoint: .leading, endPoint: .trailing))
        case .white(let k): return AnyShapeStyle(Color(kelvin: k))
        case .color(let h): return AnyShapeStyle(Color(hexString: h) ?? .white)
        case .gradient(let g): return AnyShapeStyle(LinearGradient(colors: g.map { Color(hexString: $0) ?? .white }, startPoint: .leading, endPoint: .trailing))
        case .effect: return AnyShapeStyle(AngularGradient(colors: [.orange, .pink, .purple, .blue, .orange], center: .center))
        }
    }
}

/// What the app remembers on this phone: the colors used lately, and the last timer length
@MainActor @Observable
final class Recents {
    static let shared = Recents()
    private(set) var colors: [String]
    private(set) var gradients: [[String]]
    var timerMinutes: Int { didSet { UserDefaults.standard.set(timerMinutes, forKey: "recent.timer") } }
    var hints: Set<String> { didSet { UserDefaults.standard.set(Array(hints), forKey: "hints.seen") } }

    private init() {
        let d = UserDefaults.standard
        colors = d.stringArray(forKey: "recent.colors") ?? []
        gradients = (d.array(forKey: "recent.gradients") as? [[String]]) ?? []
        let m = d.integer(forKey: "recent.timer")
        timerMinutes = m > 0 ? m : 30
        hints = Set(d.stringArray(forKey: "hints.seen") ?? [])
    }
    func used(color hex: String) {
        let h = hex.lowercased()
        // a preset is not a find
        guard !LampColors.all.contains(where: { $0.hex.lowercased() == h }) else { return }
        colors = Array(([h] + colors.filter { !Recents.near($0, h) }).prefix(6))
        UserDefaults.standard.set(colors, forKey: "recent.colors")
    }
    func used(gradient g: [String]) {
        let n = g.map { $0.lowercased() }
        guard !GradientBar.ready.contains(where: { $0.hexes.map { $0.lowercased() } == n }) else { return }
        gradients = Array(([n] + gradients.filter { $0 != n }).prefix(4))
        UserDefaults.standard.set(gradients, forKey: "recent.gradients")
    }
    func forget(color hex: String) {
        colors.removeAll { $0 == hex.lowercased() }
        UserDefaults.standard.set(colors, forKey: "recent.colors")
    }
    func seen(_ hint: String) { if !hints.contains(hint) { hints.insert(hint) } }
    private static func near(_ a: String, _ b: String) -> Bool {
        guard let x = LightTint.rgb(a), let y = LightTint.rgb(b) else { return a == b }
        return abs(x.r - y.r) + abs(x.g - y.g) + abs(x.b - y.b) < 0.12
    }
}

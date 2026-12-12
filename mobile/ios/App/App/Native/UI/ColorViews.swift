import SwiftUI

// ================================================================ whites, as the time of day
/// The whites a lamp can make, laid out as a day: candlelight at dusk on the left, daylight at noon on the right.
/// They are spaced in mireds, so equal distances look like equal steps and the warm end gets room.
enum Whites {
    static let kMin = 1900.0, kMax = 6500.0
    static let named: [(name: String, kelvin: Int)] = [("Candle", 2200), ("Warm", 2700), ("Soft", 3000), ("Neutral", 4000), ("Cool", 5000), ("Daylight", 6500)]
    static func kelvin(at pos: Double) -> Int {
        let p = max(0, min(1, pos)), a = 1e6 / kMin, b = 1e6 / kMax
        return Int((1e6 / (a - p * (a - b)) / 50).rounded()) * 50
    }
    static func pos(of k: Int) -> Double {
        let kk = max(kMin, min(kMax, Double(k))), a = 1e6 / kMin, b = 1e6 / kMax
        return (a - 1e6 / kk) / (a - b)
    }
    /// A white within 60 K of a stop takes its name; anything else is just a white
    static func name(_ k: Int) -> String? { named.first { abs($0.kelvin - k) <= 60 }?.name }
    /// The white the day is giving right now, from the home's sunrise and sunset ("06:30"), or nil without them
    static func now(sunrise: String?, sunset: String?, at date: Date = Date()) -> Int? {
        func mins(_ s: String?) -> Double? {
            guard let p = s?.split(separator: ":"), p.count >= 2, let h = Double(p[0]), let m = Double(p[1]) else { return nil }
            return h * 60 + m
        }
        guard let rise = mins(sunrise), let set = mins(sunset), set > rise else { return nil }
        let noon = (rise + set) / 2, midnight = noon - 720
        var pts: [(Double, Double)] = [(midnight, 2000), (rise - 60, 2200), (rise, 2700), (rise + 90, 4000), (noon, 5200), (set - 120, 4000), (set, 2900), (set + 60, 2400)]
            .map { (($0.0.truncatingRemainder(dividingBy: 1440) + 1440).truncatingRemainder(dividingBy: 1440), $0.1) }
            .sorted { $0.0 < $1.0 }
        guard let first = pts.first, let last = pts.last else { return nil }
        pts.insert((last.0 - 1440, last.1), at: 0); pts.append((first.0 + 1440, first.1))
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let t = Double((c.hour ?? 12) * 60 + (c.minute ?? 0))
        for i in 1..<pts.count where t <= pts[i].0 {
            let (a, b) = (pts[i - 1], pts[i])
            let u = b.0 > a.0 ? (t - a.0) / (b.0 - a.0) : 0
            let m = 1e6 / a.1 + (1e6 / b.1 - 1e6 / a.1) * u
            return Int((1e6 / m / 50).rounded()) * 50
        }
        return nil
    }
}

/// A sky with the lamp's white as a sun on its path. Drag it from dusk to noon. The day's own white rides the same
/// path as a ring: bring the sun to it and it docks there, and the lamp follows the day from then on. Pull it away
/// and the lamp holds the white you leave it at. One control, one piece of state.
struct SkyWhite: View {
    /// the white showing, if any
    var kelvin: Int?
    var lit: Bool
    /// the lamp is following the day
    var following: Bool
    /// the white outside right now; nil when the home does not know where it is
    var outside: Int?
    var onPick: (Int) -> Void
    /// the sun was let go on the day's ring, or pulled off it
    var onFollow: (Bool) -> Void
    /// while the finger is down: whether the sun sits on the ring, so whatever is above can show it
    var onDockPreview: (Bool?) -> Void = { _ in }

    @State private var held = false
    @State private var dragK: Int?
    @State private var docked: Bool?
    @State private var lastTick = 0

    static let height: CGFloat = 190
    private static let inset: CGFloat = 28
    private func point(_ t: Double, _ w: CGFloat) -> CGPoint {
        CGPoint(x: Self.inset + CGFloat(t) * (w - Self.inset * 2), y: 158 - 118 * CGFloat(sin(t * .pi / 2)))
    }

    var body: some View {
        let isDocked = (docked ?? following) && outside != nil
        let k = isDocked ? (outside ?? 2700) : (dragK ?? kelvin ?? 2700)
        let t = Whites.pos(of: k)
        let noon = max(0, min(1, (t - 0.3) / 0.7))
        GeometryReader { g in
            let w = g.size.width
            let sun = point(t, w)
            ZStack(alignment: .topLeading) {
                // dusk under everything, and noon coming up over it as the sun climbs
                LinearGradient(colors: [Color(hex: 0x241B4D), Color(hex: 0x7A3F6B), Color(hex: 0xF08A4B), Color(hex: 0xFFC27A)], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [Color(hex: 0x2F7BF2), Color(hex: 0x7DB8FF), Color(hex: 0xD6ECFF)], startPoint: .top, endPoint: .bottom).opacity(noon)
                Rectangle().fill(Color.black.opacity(0.22 - 0.1 * noon)).frame(height: Self.height - 158).offset(y: 158)
                Path { p in
                    p.move(to: point(0, w))
                    for i in 1...40 { p.addLine(to: point(Double(i) / 40, w)) }
                }
                .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 6]))
                ForEach(Whites.named, id: \.kelvin) { n in
                    Circle().fill(Color.white.opacity(0.85)).frame(width: 6, height: 6).position(point(Whites.pos(of: n.kelvin), w))
                }
                if let outside {
                    let o = point(Whites.pos(of: outside), w)
                    // the day's ring: where the sun docks
                    Circle().strokeBorder(Color.white, style: StrokeStyle(lineWidth: isDocked ? 3 : 2, dash: isDocked ? [] : [3, 4]))
                        .frame(width: isDocked ? 58 : 46, height: isDocked ? 58 : 46)
                        .position(o).allowsHitTesting(false)
                    Text(isDocked ? "Following the day" : "Now outside").font(.ui(.caption2, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Color.black.opacity(0.3), in: Capsule())
                        .fixedSize()
                        .position(x: min(max(o.x, 64), w - 64), y: max(16, o.y - 44))
                        .allowsHitTesting(false)
                }
                // the sun: the white itself, with its light around it
                let c = Color(kelvin: k)
                Circle().fill(RadialGradient(colors: [c.opacity(lit ? 0.75 : 0.25), c.opacity(0)], center: .center, startRadius: 6, endRadius: 58))
                    .frame(width: 116, height: 116).position(sun).allowsHitTesting(false)
                Circle().fill(lit ? c : c.opacity(0.35))
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .frame(width: held ? 46 : 38, height: held ? 46 : 38)
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                    .position(sun).allowsHitTesting(false)
            }
            .frame(width: w, height: Self.height)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !held { held = true; Haptics.play("light") }
                    var kk = Whites.kelvin(at: Double((v.location.x - Self.inset) / max(1, w - Self.inset * 2)))
                    // near the day's ring the sun is drawn onto it
                    if let outside {
                        let o = point(Whites.pos(of: outside), w), s = point(Whites.pos(of: kk), w)
                        let near = abs(s.x - o.x) < 22
                        if near != (docked ?? following) {
                            docked = near
                            Haptics.play(near ? "success" : "light")
                            onDockPreview(near)
                        } else if docked == nil { docked = near }
                        if near { dragK = outside; return }
                    }
                    // and a named white holds it for a moment
                    if let stop = Whites.named.first(where: { abs($0.kelvin - kk) <= 80 }) { kk = stop.kelvin }
                    if kk != dragK {
                        dragK = kk; onPick(kk)
                        if abs(kk - lastTick) >= 250 { lastTick = kk; Haptics.play("selection") }
                    }
                }
                .onEnded { _ in
                    held = false
                    let was = docked
                    onDockPreview(nil)
                    if let was, was != following { onFollow(was) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if !held { dragK = nil; docked = nil } }
                })
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: held)
            .animation(.spring(response: 0.34, dampingFraction: 0.62), value: isDocked)
            .animation(held ? nil : .spring(response: 0.45, dampingFraction: 0.8), value: k)
        }
        .frame(height: Self.height)
        .accessibilityElement()
        .accessibilityLabel("White")
        .accessibilityValue(isDocked ? "Following the day" : "\(Whites.name(k).map { "\($0), " } ?? "")\(k) kelvin")
        .accessibilityHint("Swipe up or down to change it.")
        .accessibilityAdjustableAction { d in onPick(max(1900, min(6500, k + (d == .increment ? 300 : -300)))) }
        .accessibilityAction(named: following ? "Stop following the day" : "Follow the day") { onFollow(!following) }
    }
}

// ================================================================ colors, on a wheel
enum LampColors {
    static let all: [(name: String, hex: String)] = [
        ("Red", "#FF5A4E"), ("Orange", "#FF8A3D"), ("Amber", "#FFC24A"), ("Yellow", "#F5E15B"), ("Lime", "#9EE06A"), ("Green", "#4FD39A"),
        ("Teal", "#3CC6D6"), ("Blue", "#4C8DFF"), ("Indigo", "#6E6BFF"), ("Purple", "#A66BFF"), ("Magenta", "#F06BD2"), ("Pink", "#FF7AA0"),
    ]
    static func hs(_ hex: String) -> (h: Double, s: Double) {
        guard let c = LightTint.rgb(hex) else { return (0.6, 0.7) }
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.r { h = ((c.g - c.b) / d).truncatingRemainder(dividingBy: 6) } else if mx == c.g { h = (c.b - c.r) / d + 2 } else { h = (c.r - c.g) / d + 4 }
        }
        return (((h * 60 + 360).truncatingRemainder(dividingBy: 360)) / 360, mx > 0 ? d / mx : 0)
    }
    static func hex(h: Double, s: Double) -> String { Color(hue: h, saturation: s, brightness: 1).hexString }
    /// What a color is called: the lamp color nearest in hue, or White for one with almost no color in it
    static func name(_ hex: String) -> String {
        let x = hs(hex)
        if x.s < 0.12 { return "White" }
        return all.min { a, b in gap(hs(a.hex).h, x.h) < gap(hs(b.hex).h, x.h) }?.name ?? "Color"
    }
    private static func gap(_ a: Double, _ b: Double) -> Double { let d = abs(a - b); return min(d, 1 - d) }
    static func same(_ a: String?, _ b: String?) -> Bool { a != nil && a?.lowercased() == b?.lowercased() }
}

/// Every color a lamp can be: the way round is the hue, and out from the middle is how much of it. A lamp's color
/// is always at full strength here, because how bright is the dial's job.
struct ColorWheel: View {
    /// the color showing, if any
    var hex: String?
    var onPick: (String) -> Void
    var size: CGFloat = 244
    @State private var held = false
    @State private var dragHex: String?
    @State private var lastHue = 0.0

    private static let hues: [Color] = (0...6).map { Color(hue: Double($0) / 6, saturation: 1, brightness: 1) }

    var body: some View {
        let shown = dragHex ?? hex
        let x = shown.map(LampColors.hs)
        let r = size / 2
        ZStack {
            Circle().fill(AngularGradient(colors: Self.hues, center: .center))
                .overlay(Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: r)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                .shadow(color: (shown.flatMap { Color(hexString: $0) } ?? .black).opacity(shown == nil ? 0.12 : 0.35), radius: 18, y: 8)
            if let x, let shown {
                let a = x.h * 2 * .pi
                Circle().fill(Color(hexString: shown) ?? .white)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .frame(width: held ? 52 : 36, height: held ? 52 : 36)
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                    .offset(x: CGFloat(cos(a) * x.s) * r, y: CGFloat(sin(a) * x.s) * r - (held ? 34 : 0))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle().inset(by: -14))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !held { held = true; Haptics.play("light") }
                let dx = Double(v.location.x - r), dy = Double(v.location.y - r)
                let h = (atan2(dy, dx) / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1)
                let s = min(1, (dx * dx + dy * dy).squareRoot() / Double(r))
                let hx = LampColors.hex(h: h, s: s)
                if hx != dragHex { dragHex = hx; onPick(hx) }
                if abs(h - lastHue) > 1.0 / 24 { lastHue = h; Haptics.play("selection") }
            }
            .onEnded { _ in held = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if !held { dragHex = nil } } })
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: held)
        .animation(held ? nil : .spring(response: 0.45, dampingFraction: 0.8), value: shown)
        .accessibilityElement().accessibilityLabel("Color").accessibilityValue(shown.map(LampColors.name) ?? "None")
    }
}

// ================================================================ gradients
/// Several colors along a gradient light, drawn as the lamp itself. Tap a stop to choose it, and the wheel changes
/// it; tap the bar between stops to add one there; drag a stop down off the bar to take it away.
struct GradientBar: View {
    @Binding var stops: [String]
    @Binding var at: Int
    var onChange: ([String]) -> Void
    @State private var pull: (index: Int, y: CGFloat)?

    static let ready: [(name: String, hexes: [String])] = [
        ("Sunset", ["#FF5A4E", "#FF8A3D", "#F06BD2", "#6E6BFF"]), ("Ocean", ["#3CC6D6", "#4C8DFF", "#6E6BFF"]),
        ("Aurora", ["#4FD39A", "#3CC6D6", "#A66BFF"]), ("Ember", ["#FF5A4E", "#FF8A3D", "#FFC24A"]),
        ("Candy", ["#FF7AA0", "#F06BD2", "#A66BFF", "#4C8DFF"]), ("Forest", ["#F5E15B", "#9EE06A", "#4FD39A"]),
    ]

    private func x(_ i: Int, _ n: Int, _ w: CGFloat) -> CGFloat { n <= 1 ? w / 2 : 28 + (w - 56) * CGFloat(i) / CGFloat(n - 1) }

    var body: some View {
        let colors = stops.map { Color(hexString: $0) ?? .white }
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(LinearGradient(colors: colors.count > 1 ? colors : colors + colors, startPoint: .leading, endPoint: .trailing))
                    .shadow(color: (colors.first ?? .black).opacity(0.3), radius: 10, y: 4)
                    .frame(height: 56)
                    .contentShape(Capsule())
                    .onTapGesture { p in add(at: p.x, width: w) }
                ForEach(Array(stops.enumerated()), id: \.offset) { i, h in
                    let sel = at == i
                    let dy = pull?.index == i ? max(0, pull?.y ?? 0) : 0
                    let leaving = dy > 40 && stops.count > 2
                    Circle().fill(Color(hexString: h) ?? .white)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: sel ? 3.5 : 2))
                        .frame(width: sel ? 36 : 26, height: sel ? 36 : 26)
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .scaleEffect(leaving ? 0.6 : 1).opacity(leaving ? 0.5 : 1)
                        .frame(width: 48, height: 56).contentShape(Rectangle())
                        .position(x: x(i, stops.count, w), y: 28 + dy)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                if pull == nil { at = i; Haptics.play("selection") }
                                let was = (pull?.y ?? 0) > 40
                                pull = (i, v.translation.height)
                                if (v.translation.height > 40) != was && stops.count > 2 { Haptics.play("medium") }
                            }
                            .onEnded { v in
                                let gone = v.translation.height > 40 && stops.count > 2
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                    pull = nil
                                    if gone { stops.remove(at: i); at = min(at, stops.count - 1) }
                                }
                                if gone { onChange(stops) }
                            })
                        .accessibilityElement()
                        .accessibilityLabel("Color \(i + 1) of \(stops.count), \(LampColors.name(h))")
                        .accessibilityAddTraits(sel ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { at = i }
                        .accessibilityAction(named: "Remove") { if stops.count > 2 { stops.remove(at: i); at = min(at, stops.count - 1); onChange(stops) } }
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: at)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: stops.count)
        }
        .frame(height: 96)
    }

    /// A new stop where the bar was tapped, in the color that was under the finger
    private func add(at px: CGFloat, width w: CGFloat) {
        guard stops.count < 5, stops.count >= 2 else { return }
        let n = stops.count
        let f = max(0, min(1, (px - 28) / max(1, w - 56))) * CGFloat(n - 1)
        let i = min(n - 2, Int(f)), u = Double(f - CGFloat(i))
        guard let a = LightTint.rgb(stops[i]), let b = LightTint.rgb(stops[i + 1]) else { return }
        let mix = Color(.sRGB, red: a.r + (b.r - a.r) * u, green: a.g + (b.g - a.g) * u, blue: a.b + (b.b - a.b) * u).hexString
        Haptics.play("light")
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { stops.insert(mix, at: i + 1); at = i + 1 }
        onChange(stops)
    }
}

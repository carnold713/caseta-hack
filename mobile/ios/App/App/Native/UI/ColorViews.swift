import SwiftUI

// ================================================================ whites, as the time of day
/// The whites a lamp can make, laid out as a day: candlelight at dusk on the left, daylight at noon on the right.
/// They are spaced in mireds, so equal distances look like equal steps and the warm end gets room.
enum Whites {
    static let kMin = 1900.0, kMax = 6500.0
    static let named: [(name: String, kelvin: Int)] = [("Candle", 2200), ("Warm", 2700), ("Neutral", 4000), ("Cool", 5000), ("Daylight", 6500)]
    static func kelvin(at pos: Double) -> Int {
        let p = max(0, min(1, pos)), a = 1e6 / kMin, b = 1e6 / kMax
        return Int((1e6 / (a - p * (a - b)) / 50).rounded()) * 50
    }
    static func pos(of k: Int) -> Double {
        let kk = max(kMin, min(kMax, Double(k))), a = 1e6 / kMin, b = 1e6 / kMax
        return (a - 1e6 / kk) / (a - b)
    }
    static func name(_ k: Int) -> String {
        for (top, n) in [(2300, "Candle"), (3000, "Warm"), (3700, "Soft white"), (4500, "Neutral"), (5500, "Cool")] where k <= top { return n }
        return "Daylight"
    }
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

/// A sky with the lamp's white as a sun on its path. Drag it from dusk to noon; the day's own white rides the same path.
struct SkyWhite: View {
    /// the white showing, if any
    var kelvin: Int?
    var lit: Bool
    /// the white outside right now
    var outside: Int?
    var onPick: (Int) -> Void
    @State private var held = false
    @State private var dragK: Int?
    @State private var lastTick = 0

    private static let height: CGFloat = 190, inset: CGFloat = 28
    private func point(_ t: Double, _ w: CGFloat) -> CGPoint {
        CGPoint(x: Self.inset + CGFloat(t) * (w - Self.inset * 2), y: 158 - 118 * CGFloat(sin(t * .pi / 2)))
    }

    var body: some View {
        let k = dragK ?? kelvin ?? 2700
        let t = Whites.pos(of: k)
        let noon = max(0, min(1, (t - 0.3) / 0.7))
        GeometryReader { g in
            let w = g.size.width
            let sun = point(t, w)
            ZStack(alignment: .topLeading) {
                // dusk under everything, and noon coming up over it as the sun climbs
                LinearGradient(colors: [Color(hex: 0x241B4D), Color(hex: 0x7A3F6B), Color(hex: 0xF08A4B), Color(hex: 0xFFC27A)], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [Color(hex: 0x2F7BF2), Color(hex: 0x7DB8FF), Color(hex: 0xD6ECFF)], startPoint: .top, endPoint: .bottom).opacity(noon)
                // the ground, and the line where the sun comes up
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
                    Button { pick(outside); Haptics.play("selection") } label: {
                        VStack(spacing: 3) {
                            Text("Now outside").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 4).background(Color.black.opacity(0.28), in: Capsule())
                            Circle().strokeBorder(Color.white, lineWidth: 2).frame(width: 14, height: 14)
                        }
                    }
                    .buttonStyle(.plain)
                    .position(x: min(max(o.x, 52), w - 52), y: o.y - 14)
                    .accessibilityLabel("Now outside, \(outside) kelvin")
                }
                // the sun: the white itself, with its light around it
                let c = Color(kelvin: k)
                Circle().fill(RadialGradient(colors: [c.opacity(lit ? 0.75 : 0.25), c.opacity(0)], center: .center, startRadius: 6, endRadius: 58))
                    .frame(width: 116, height: 116).position(sun).allowsHitTesting(false)
                Circle().fill(lit ? c : c.mixed(with: .gray, 0.4))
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
                    let kk = Whites.kelvin(at: Double((v.location.x - Self.inset) / max(1, w - Self.inset * 2)))
                    if kk != dragK { dragK = kk; onPick(kk); if abs(kk - lastTick) >= 250 { lastTick = kk; Haptics.play("selection") } }
                }
                .onEnded { _ in held = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if !held { dragK = nil } } })
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: held)
            .animation(held ? nil : .spring(response: 0.45, dampingFraction: 0.8), value: k)
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("White").accessibilityValue("\(k) kelvin, \(Whites.name(k))")
        .accessibilityAdjustableAction { d in pick(max(1900, min(6500, k + (d == .increment ? 300 : -300)))) }
    }

    private func pick(_ k: Int) { dragK = k; onPick(k); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if !held { dragK = nil } } }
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

// ================================================================ gradients and effects
/// Several colors along a gradient light. Tap a stop on the bar and the wheel changes that stop.
struct GradientEditor: View {
    @State var stops: [String]
    @State private var at = 0
    var onChange: ([String]) -> Void
    init(start: [String], onChange: @escaping ([String]) -> Void) { _stops = State(initialValue: Array(start.prefix(5))); self.onChange = onChange }

    static let ready: [(name: String, hexes: [String])] = [
        ("Sunset", ["#FF5A4E", "#FF8A3D", "#F06BD2", "#6E6BFF"]), ("Ocean", ["#3CC6D6", "#4C8DFF", "#6E6BFF"]),
        ("Aurora", ["#4FD39A", "#3CC6D6", "#A66BFF"]), ("Ember", ["#FF5A4E", "#FF8A3D", "#FFC24A"]),
        ("Candy", ["#FF7AA0", "#F06BD2", "#A66BFF", "#4C8DFF"]), ("Forest", ["#F5E15B", "#9EE06A", "#4FD39A"]),
    ]

    var body: some View {
        let colors = stops.map { Color(hexString: $0) ?? .white }
        HStack(spacing: 10) {
            ZStack {
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .shadow(color: (colors.first ?? .black).opacity(0.3), radius: 10, y: 4)
                HStack(spacing: 0) {
                    ForEach(Array(stops.enumerated()), id: \.offset) { i, h in
                        Button { at = i; Haptics.play("selection") } label: {
                            Circle().fill(Color(hexString: h) ?? .white)
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: at == i ? 3.5 : 2))
                                .frame(width: at == i ? 34 : 24, height: at == i ? 34 : 24)
                                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                                .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Color \(i + 1) of \(stops.count)").accessibilityAddTraits(at == i ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(height: 52)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: at)
            step("minus", stops.count > 2) { stops.remove(at: at); at = min(at, stops.count - 1); onChange(stops) }
            step("plus", stops.count < 5) { stops.insert(stops[at], at: at + 1); at += 1; onChange(stops) }
        }
        ColorWheel(hex: stops.indices.contains(at) ? stops[at] : nil, onPick: { h in
            guard stops.indices.contains(at) else { return }
            stops[at] = h; onChange(stops)
        }, size: 210)
        .frame(maxWidth: .infinity)
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Self.ready, id: \.name) { r in
                    Button { withAnimation(.snappy) { stops = r.hexes; at = 0 }; onChange(r.hexes); Haptics.play("selection") } label: {
                        HStack(spacing: 8) {
                            Capsule().fill(LinearGradient(colors: r.hexes.map { Color(hexString: $0) ?? .white }, startPoint: .leading, endPoint: .trailing)).frame(width: 34, height: 18)
                            Text(r.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text1)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 40).contentShape(Capsule())
                    }
                    .buttonStyle(Pressable())
                    .glassed(Capsule(), or: Theme.surface)
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func step(_ symbol: String, _ can: Bool, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { act() }; Haptics.play("light") } label: {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(can ? Theme.text1 : Theme.text4)
                .frame(width: 40, height: 40).contentShape(Circle())
        }
        .buttonStyle(Pressable()).glassed(Circle(), or: Theme.inset).disabled(!can)
        .accessibilityLabel(symbol == "plus" ? "Add a color" : "Remove this color")
    }
}

/// The moving looks a lamp has built in: a candle, a fire, a slow drift of colors
struct EffectControls: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    let device: Device

    static func name(_ e: String) -> String { e.replacingOccurrences(of: "_", with: " ").capitalized }
    static func symbol(_ e: String) -> String {
        let k = e.lowercased()
        for (word, s) in [("candle", "flame.fill"), ("fireplace", "fireplace.fill"), ("fire", "flame.fill"), ("prism", "rainbow"), ("sparkle", "sparkles"), ("glisten", "sparkle"),
                          ("opal", "circle.hexagongrid.fill"), ("underwater", "water.waves"), ("cosmos", "moon.stars.fill"), ("sunbeam", "sun.max.fill"), ("sunrise", "sunrise.fill"),
                          ("enchant", "wand.and.stars"), ("northern", "wind"), ("snow", "snowflake"), ("rain", "cloud.rain.fill")] where k.contains(word) { return s }
        return "wand.and.rays"
    }

    var body: some View {
        let playing = home.isOn(device.id) ? home.states[device.id]?.effect : nil
        HStack(alignment: .firstTextBaseline) {
            Text("Effects").sectionTitle()
            Spacer()
            if let playing { Text(Self.name(playing)).font(.subheadline.weight(.semibold)).foregroundStyle(stage.accent) }
        }
        ScrollView {
            GlassGroup {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    tile("None", "circle.slash", playing == nil) { home.setEffect(device.id, nil) }
                    ForEach(device.effects, id: \.self) { e in
                        tile(Self.name(e), Self.symbol(e), playing == e) { home.setEffect(device.id, e) }
                    }
                }
            }
            .padding(2)
        }
        .scrollIndicators(.hidden)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: playing)
    }

    private func tile(_ name: String, _ symbol: String, _ sel: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).symbolEffect(.bounce, value: sel)
                Text(name).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(sel ? Color.white : Theme.text1)
            .frame(maxWidth: .infinity, minHeight: 76).contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(Pressable())
        .glassed(RoundedRectangle(cornerRadius: 22, style: .continuous), tint: sel ? stage.accent : nil, or: sel ? AnyShapeStyle(stage.accent) : AnyShapeStyle(Theme.surface))
        .accessibilityAddTraits(sel ? .isSelected : [])
    }
}

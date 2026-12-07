import SwiftUI

/// Brightness. Along a page it is a thick blue bar with a white knob; on a light's own page it is a tall tank that
/// fills with blue, a round handle riding on the surface. The knob follows the finger, ticks at every tenth, bumps
/// at the ends, and says the number while it moves. Sends as it moves (the store keeps one command in flight and
/// the newest value next).
struct LevelSlider: View {
    @Environment(\.stage) private var stage
    var value: Int
    var height: CGFloat = 60
    var vertical = false
    var tint: Color = Theme.blue
    var onBegin: () -> Void = {}
    var onChange: (Int) -> Void
    var onEnd: (Int) -> Void = { _ in }

    @State private var drag: Int?
    @State private var startValue = 0
    @State private var lastTick = -1

    var body: some View {
        GeometryReader { g in
            let shown = drag ?? value
            let lifted = drag != nil
            Group {
                if vertical { tank(g.size, shown: shown, lifted: lifted) } else { bar(g.size, shown: shown, lifted: lifted) }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: lifted)
            .contentShape(Rectangle())
            // the tank takes any touch; a level bar only takes a finger that sets off sideways, so one that sets off
            // up or down scrolls the page as it would anywhere else
            .gesture(vertical ? DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let run: CGFloat = max(1, g.size.height - 56)
                    // the tank moves by how far the finger travels, so a touch never jumps the light
                    if drag == nil { begin() }
                    let up: Double = Double(v.translation.height / run) * 100
                    move(Double(startValue) - up)
                }
                .onEnded { _ in finish() } : nil)
            .gesture(SidewaysPan(enabled: !vertical, onMove: { p in
                if drag == nil { begin() }
                // the bar goes where the finger is
                move(barLevel(p.x, g.size))
            }, onEnd: { finish() }))
            // a tap on a level bar sends it there
            .onTapGesture { p in
                guard !vertical else { return }
                let n = Int(max(0, min(100, barLevel(p.x, g.size))).rounded())
                onBegin(); Haptics.tick(n); onChange(n); onEnd(n)
            }
        }
        .frame(height: vertical ? nil : height)
        .accessibilityElement()
        .accessibilityLabel("Brightness")
        .accessibilityValue("\(value)%")
        .accessibilityAdjustableAction { dir in
            let n = max(0, min(100, value + (dir == .increment ? 10 : -10)))
            onChange(n); onEnd(n)
        }
    }

    private func barLevel(_ x: CGFloat, _ size: CGSize) -> Double {
        let knob: CGFloat = size.height - 10
        let run: CGFloat = max(1, size.width - 10 - knob)
        let along: CGFloat = x - 5 - knob / 2
        return Double(along / run) * 100
    }
    private func begin() { startValue = value; onBegin(); lastTick = value / 5; Haptics.play("light") }
    private func move(_ raw: Double) {
        let n = Int(max(0, min(100, raw)).rounded())
        if n / 5 != lastTick { lastTick = n / 5; if n == 0 || n == 100 { Haptics.play("medium") } else { Haptics.tick(n) } }
        if n != drag { drag = n; onChange(n) }
    }
    private func finish() {
        guard drag != nil else { return }
        let n = drag ?? value
        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { drag = nil }
        onEnd(n)
    }

    private func bar(_ size: CGSize, shown: Int, lifted: Bool) -> some View {
        let pad: CGFloat = 5
        let knob = size.height - pad * 2
        let fill = knob + (size.width - pad * 2 - knob) * CGFloat(shown) / 100
        return ZStack(alignment: .leading) {
            Capsule().fill(shown > 0 ? tint.mixed(with: .white, 0.55) : stage.soft.mixed(with: .white, 0.3))
            Capsule().fill(tint).frame(width: fill + pad * 2).opacity(shown > 0 ? 1 : 0)
            HStack {
                Image(systemName: "sun.min.fill").foregroundStyle(shown > 14 ? tint.ink.opacity(0.9) : Theme.text3)
                Spacer()
                Image(systemName: "sun.max.fill").foregroundStyle(shown > 92 ? tint.ink.opacity(0.9) : Theme.text4)
            }
            .font(.system(size: 16, weight: .semibold)).padding(.horizontal, 20).allowsHitTesting(false)
            Circle().fill(.white)
                .shadow(color: Color(hex: 0x0B1E4A).opacity(lifted ? 0.3 : 0.18), radius: lifted ? 10 : 4, y: lifted ? 5 : 2)
                .frame(width: knob, height: knob)
                .scaleEffect(lifted ? 1.08 : 1)
                .offset(x: pad + fill - knob)
            if lifted {
                Text("\(shown)%").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.text1))
                    .fixedSize().frame(width: knob)
                    .offset(x: pad + fill - knob, y: -size.height * 0.95)
                    .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
            }
        }
    }

    private func tank(_ size: CGSize, shown: Int, lifted: Bool) -> some View {
        let r: CGFloat = 22                                   // the handle
        let run = size.height - 56
        let surface = size.height - 28 - run * CGFloat(shown) / 100   // where the blue's surface sits, from the top
        let shape = RoundedRectangle(cornerRadius: 40, style: .continuous)
        return ZStack(alignment: .top) {
            shape.fill(Theme.surface)
            TankFill(surface: surface, notch: r + 8)
                .fill(shown > 0 ? tint : Theme.inset)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: shown > 0)
            ZStack {
                Circle().fill(shown > 0 ? tint : Theme.text3)
                VStack(spacing: 3) {
                    Image(systemName: "arrowtriangle.up.fill")
                    Image(systemName: "arrowtriangle.down.fill")
                }
                .font(.system(size: 7, weight: .bold)).foregroundStyle(shown > 0 ? tint.ink : .white)
            }
            .frame(width: r * 2, height: r * 2)
            .shadow(color: Color(hex: 0x0B1E4A).opacity(lifted ? 0.3 : 0.12), radius: lifted ? 10 : 4, y: lifted ? 5 : 2)
            .scaleEffect(lifted ? 1.12 : 1)
            .offset(y: surface - r)
        }
        .clipShape(shape)
        .background(shape.fill(Theme.surface).shadow(color: Color(hex: 0x1B2A4A).opacity(0.1), radius: 24, y: 12))
    }
}

/// Brightness as a dial: an arc in the lamp's own color with a knob that rides it, the number in the middle. The
/// knob goes where the finger is, ticks at every tenth and bumps at the ends; the middle is the power button.
struct LevelDial: View {
    @Environment(\.stage) private var stage
    var value: Int
    var on: Bool
    var tint: Color = Theme.blue
    var caption = "Brightness"
    var onChange: (Int) -> Void
    var onPower: () -> Void

    @State private var drag: Int?
    @State private var lastTick = -1
    @State private var breath = false
    @Environment(\.accessibilityReduceMotion) private var still
    private let width: CGFloat = 30

    /// The level a point on the ring stands for: the arc runs 270 degrees from lower left round to lower right
    static func level(at p: CGPoint, around c: CGPoint) -> Int {
        var a = atan2(p.y - c.y, p.x - c.x) * 180 / .pi
        a = (a - 135).truncatingRemainder(dividingBy: 360); if a < 0 { a += 360 }
        // the gap at the bottom belongs to whichever end is nearer
        let t = a <= 270 ? a / 270 : (a > 315 ? 0 : 1)
        return Int((t * 100).rounded())
    }

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            let r = side / 2 - width / 2 - 14
            let shown = drag ?? value
            let lifted = drag != nil
            let angle = Angle.degrees(135 + 270 * Double(shown) / 100)
            ZStack {
                // the light it gives off: a glow behind the dial, wider and fuller the brighter it is, breathing slowly
                let f = 0.25 + 0.75 * Double(shown) / 100
                Circle().fill(RadialGradient(colors: [tint.opacity(0.5 * f), tint.opacity(0.18 * f), tint.opacity(0)], center: .center, startRadius: r * 0.3, endRadius: side * 0.66))
                    .frame(width: side * 1.32, height: side * 1.32)
                    .scaleEffect((breath ? 1.05 : 0.96) * (0.9 + 0.1 * f))
                    .opacity(shown > 0 ? 1 : 0)
                    .animation(.easeOut(duration: 0.25), value: shown)
                    .allowsHitTesting(false)
                // the ticks around the outside, lit as far as the level
                ForEach(0..<28, id: \.self) { i in
                    let lit = Double(i) / 27 * 100 <= Double(shown) && shown > 0
                    Capsule().fill(lit ? tint : Theme.line)
                        .frame(width: 2.5, height: i % 9 == 0 ? 10 : 6)
                        .offset(y: -(side / 2 - 4))
                        .rotationEffect(.degrees(225 + 270 * Double(i) / 27))
                }
                Circle().trim(from: 0, to: 0.75).stroke(shown > 0 ? tint.mixed(with: .white, 0.55) : stage.soft.mixed(with: .white, 0.3), style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(135)).frame(width: r * 2, height: r * 2)
                Circle().trim(from: 0, to: max(0.0001, 0.75 * Double(shown) / 100)).stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(135)).frame(width: r * 2, height: r * 2)
                    .opacity(shown > 0 ? 1 : 0)
                    .shadow(color: tint.opacity(shown > 0 ? 0.35 : 0), radius: 14, y: 6)
                Circle().fill(.white)
                    .shadow(color: Color(hex: 0x0B1E4A).opacity(lifted ? 0.32 : 0.2), radius: lifted ? 10 : 4, y: lifted ? 5 : 2)
                    .frame(width: width + 8, height: width + 8)
                    .scaleEffect(lifted ? 1.15 : 1)
                    // only the knob drags: its reach is a little wider than it looks
                    .padding(12).contentShape(Circle())
                    .offset(x: r * cos(angle.radians), y: r * sin(angle.radians))
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("dial"))
                            .onChanged { v in
                                let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
                                if drag == nil { lastTick = value / 5; Haptics.play("light") }
                                let n = Self.level(at: v.location, around: c)
                                // the knob never leaps across the gap from one end to the other
                                if abs(n - (drag ?? value)) > 60 { if drag == nil { drag = value }; return }
                                if n / 5 != lastTick { lastTick = n / 5; if n == 0 || n == 100 { Haptics.play("medium") } else { Haptics.tick(n) } }
                                if n != drag { drag = n; onChange(n) }
                            }
                            .onEnded { _ in withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { drag = nil } }
                    )
                Button(action: onPower) {
                    VStack(spacing: 2) {
                        Text(shown > 0 ? "\(shown)%" : "Off").font(.system(size: 52, weight: .bold)).foregroundStyle(Theme.text1)
                            .contentTransition(.numericText()).animation(.snappy, value: shown)
                        Text(caption).font(.subheadline).foregroundStyle(Theme.text3)
                        Image(systemName: "power").font(.system(size: 15, weight: .bold))
                            .foregroundStyle(on ? tint.ink : Theme.text3)
                            .frame(width: 40, height: 40).background(on ? tint : Theme.inset, in: Circle())
                            .padding(.top, 10)
                    }
                    .frame(width: max(0, r * 2 - width - 24), height: max(0, r * 2 - width - 24))
                    .contentShape(Circle())
                }
                .buttonStyle(Pressable())
                .accessibilityLabel(on ? "Turn off" : "Turn on")
            }
            .frame(width: g.size.width, height: g.size.height)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: lifted)
            .onAppear { if !still { withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) { breath = true } } }
            .contentShape(Rectangle())
            .coordinateSpace(name: "dial")
            // a tap on the ring sends the knob there; a finger sliding over the ring scrolls the page as anywhere else
            .onTapGesture(coordinateSpace: .named("dial")) { p in
                let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
                let d = hypot(p.x - c.x, p.y - c.y)
                guard abs(d - r) <= width / 2 + 10 else { return }
                let n = Self.level(at: p, around: c)
                Haptics.tick(n); onChange(n)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Brightness")
        .accessibilityValue("\(value)%")
        .accessibilityAdjustableAction { dir in onChange(max(0, min(100, value + (dir == .increment ? 10 : -10)))) }
    }
}

/// Warm, Natural, Cool: the three whites a lamp is asked for most, one tap away
struct WhitePresets: View {
    @Environment(\.stage) private var stage
    @Namespace private var thumb
    /// the white showing now, if the lamps report one
    var kelvin: Int?
    var onPick: (Int) -> Void
    static let all: [(name: String, symbol: String, kelvin: Int)] = [("Warm", "flame.fill", 2700), ("Natural", "sun.max.fill", 4000), ("Cool", "snowflake", 6000)]

    var body: some View {
        // the track is a pane of glass in the light's own color, and the chosen white slides along it
        let wash = kelvin.map { Color(kelvin: $0).staged } ?? stage.color
        GlassGroup {
            HStack(spacing: 0) {
                ForEach(Self.all, id: \.kelvin) { p in
                    let sel = kelvin.map { abs($0 - p.kelvin) <= 350 } ?? false
                    let fill = Color(kelvin: p.kelvin)
                    Button { onPick(p.kelvin); Haptics.play("selection") } label: {
                        HStack(spacing: 6) {
                            Image(systemName: p.symbol).font(.footnote.weight(.semibold)).foregroundStyle(sel ? fill.ink : Theme.text2)
                            Text(p.name).font(.subheadline.weight(.semibold)).foregroundStyle(sel ? fill.ink : Theme.text1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if sel {
                                Capsule().fill(fill)
                                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                                    .shadow(color: fill.deepened.opacity(0.35), radius: 6, y: 2)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel("\(p.name) white")
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            .padding(5)
            .glassed(Capsule(), tint: wash.opacity(kelvin == nil ? 0.16 : 0.42), interactive: false, or: wash.mixed(with: .white, kelvin == nil ? 0.88 : 0.72))
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.74), value: kelvin)
    }
}

/// The switch on a tile: a small pill whose knob slides across when the light comes on
struct TileSwitch: View {
    var on: Bool
    var ink: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Capsule().fill(on ? ink.opacity(0.22) : Theme.inset)
                .frame(width: 46, height: 28)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? ink : Color.white).frame(width: 22, height: 22).padding(3)
                        .shadow(color: Color(hex: 0x0B1E4A).opacity(0.18), radius: 2, y: 1)
                }
                .animation(.spring(response: 0.34, dampingFraction: 0.52), value: on)
                .frame(width: 52, height: 44, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(trigger: on) { _, now in now ? .impact(flexibility: .rigid, intensity: 0.8) : .impact(flexibility: .soft, intensity: 0.6) }
    }
}

/// The blue in the tank: level across, dipping in a soft cup under the handle
struct TankFill: Shape {
    var surface: CGFloat
    var notch: CGFloat
    var animatableData: CGFloat { get { surface } set { surface = newValue } }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let cx = rect.midX, y = surface, n = notch, lip: CGFloat = 12
        p.move(to: CGPoint(x: rect.minX, y: y))
        p.addLine(to: CGPoint(x: cx - n - lip, y: y))
        p.addQuadCurve(to: CGPoint(x: cx - n, y: y + lip * 0.7), control: CGPoint(x: cx - n, y: y))
        p.addArc(center: CGPoint(x: cx, y: y + lip * 0.7), radius: n, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        p.addQuadCurve(to: CGPoint(x: cx + n + lip, y: y), control: CGPoint(x: cx + n, y: y))
        p.addLine(to: CGPoint(x: rect.maxX, y: y))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// A white key that turns blue when it is on. It dips under the finger with a soft tap.
struct KeyStyle<S: InsettableShape>: ButtonStyle {
    var shape: S
    var lit = false
    var litFill: AnyShapeStyle = AnyShapeStyle(Theme.blue)
    var glow: Color? = Theme.blue
    var depth: CGFloat = 1
    var flat = false

    func makeBody(configuration: Configuration) -> some View {
        let p = configuration.isPressed
        configuration.label
            .raised(shape, fill: lit ? litFill : AnyShapeStyle(flat ? Theme.inset : Theme.surface), pressed: p || flat, glow: lit ? glow : nil)
            .contentShape(shape)
            .scaleEffect(p ? 0.96 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.65), value: p)
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: lit)
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.45), trigger: p) { _, now in now }
    }
}

/// A round power button: blue when on
struct PowerButton: View {
    @Environment(\.stage) private var stage
    var on: Bool
    var size: CGFloat = 44
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "power")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(on ? stage.ink : Theme.text3)
                .frame(width: size, height: size)
        }
        .buttonStyle(KeyStyle(shape: Circle(), lit: on, litFill: AnyShapeStyle(stage.color), glow: stage.color, flat: true))
        .accessibilityLabel(on ? "Turn off" : "Turn on")
    }
}

/// The power button in a blue header: white when on, a faint ring when off
struct HeaderPower: View {
    @Environment(\.stage) private var stage
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "power").font(.system(size: 17, weight: .bold))
                .foregroundStyle(on ? stage.color : stage.ink)
                .frame(width: 44, height: 44)
                .glassed(Circle(), tint: on ? stage.ink.opacity(0.9) : nil, or: on ? AnyShapeStyle(stage.ink) : AnyShapeStyle(stage.ink.opacity(0.18)))
        }
        .buttonStyle(Pressable())
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: on)
        .accessibilityLabel(on ? "Turn off" : "Turn on")
    }
}

/// A light, fan or shade as a tile. The tile turns it on and off; its arrow opens its own page.
struct DeviceTile: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let device: Device

    var body: some View {
        let on = home.isOn(device.id)
        let st = home.states[device.id]
        // a lit lamp's tile is the color the lamp is giving off, with words that read on it
        let fill = home.tint(device.id)
        let ink = fill.ink
        // the tile opens the light's own controls; its switch turns it on and off
        Button { router.open(.light(device.id)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    ArtImage(name: device.art(kind: home.lightKind(device.id)))
                        .foregroundStyle(on ? ink : Theme.text2)
                        .frame(width: 26, height: 26)
                        .frame(width: 44, height: 44)
                        .background(on ? ink.opacity(0.14) : Theme.inset, in: Circle())
                        .keyframeAnimator(initialValue: 1.0, trigger: on) { v, k in v.scaleEffect(k) } keyframes: { _ in
                            SpringKeyframe(on ? 1.18 : 0.9, duration: 0.14)
                            SpringKeyframe(1.0, duration: 0.4, spring: .bouncy)
                        }
                    Spacer()
                    if device.domain == "cover" {
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.text3)
                            .frame(width: 36, height: 36).background(Theme.inset, in: Circle())
                    } else {
                        TileSwitch(on: on, ink: ink) { home.toggleLight(device.id) }
                            .accessibilityLabel(on ? "Turn \(device.name) off" : "Turn \(device.name) on")
                    }
                }
                Spacer(minLength: 0)
                Text(device.name).font(.subheadline.weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
                    .foregroundStyle(on ? ink : Theme.text1)
                HStack(spacing: 5) {
                    Text(sub).font(.caption).foregroundStyle(on ? ink.opacity(0.7) : Theme.text3)
                        .contentTransition(.numericText())
                    if home.timerOn(device: device.id) != nil { Image(systemName: "timer").font(.caption2).foregroundStyle(on ? ink.opacity(0.7) : Color.accentColor) }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
        }
        .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 24, style: .continuous), lit: on, litFill: AnyShapeStyle(fill), glow: fill.isPale ? Color(hex: 0x8A6A2A) : fill))
        .contextMenu {
            Button(on ? "Turn off" : "Turn on", systemImage: "power") { home.toggleLight(device.id) }
            Button(home.isPinned("d:\(device.id)") ? "Remove from favorites" : "Add to favorites", systemImage: "star") { home.togglePin("d:\(device.id)") }
        }
        .accessibilityLabel("\(device.name), \(sub)")
    }

    private var sub: String {
        switch device.domain {
        case "fan": return home.states[device.id]?.fanSpeed.flatMap { FanSpeed(rawValue: $0)?.label } ?? "Off"
        case "cover": let l = home.level(device.id); return l == 0 ? "Closed" : l >= 100 ? "Open" : "\(l)% open"
        case "switch": return home.isOn(device.id) ? "On" : "Off"
        default: let l = home.level(device.id); return l == 0 ? "Off" : "\(l)%"
        }
    }
}

/// A room as a row: its drawing, its name, what is on, and its power button. The row opens the room.
struct RoomCard: View {
    @Environment(HomeStore.self) private var home
    let room: Room
    var action: () -> Void

    var body: some View {
        let on = home.roomOnCount(room.id) > 0
        let tint = home.tint(of: home.roomLights(room.id).map(\.id))
        Button(action: action) {
            HStack(spacing: 14) {
                Group {
                    if let art = Art.forRoom(room.name) { ArtImage(name: art) } else { Image(systemName: "square.split.bottomrightquarter").resizable().scaledToFit() }
                }
                .foregroundStyle(on ? tint.ink : Theme.text3)
                .frame(width: 26, height: 26)
                .frame(width: 48, height: 48)
                .background(on ? tint : Theme.inset, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(room.name).font(.body.weight(.bold)).foregroundStyle(Theme.text1).lineLimit(1)
                    Text(home.roomSummary(room.id)).font(.footnote).foregroundStyle(on ? Color.accentColor : Theme.text3)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 8)
                if !home.roomLights(room.id).isEmpty {
                    PowerButton(on: on, size: 44) { home.toggleRoom(room.id) }
                }
            }
            .padding(12)
        }
        .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
        .contextMenu {
            Button("Turn on", systemImage: "lightbulb") { home.roomPower(room.id, on: true) }
            Button("Turn off", systemImage: "lightbulb.slash") { home.roomPower(room.id, on: false) }
        }
    }
}

struct SceneChip: View {
    let name: String
    var showing = false
    var lutron = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: lutron ? "sparkles" : "wand.and.stars").font(.footnote.weight(.semibold))
                    .foregroundStyle(showing ? Color.white : Color.accentColor)
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(showing ? Color.white : Theme.text1)
            }
            .padding(.horizontal, 18).frame(height: 48)
        }
        .buttonStyle(KeyStyle(shape: Capsule(), lit: showing))
    }
}

/// For things that draw their own surface: they dip a little under the finger and spring back.
struct Pressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let p = configuration.isPressed
        configuration.label
            .scaleEffect(p ? 0.96 : 1)
            .opacity(p ? 0.85 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.65), value: p)
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: p) { _, now in now }
    }
}

/// A wide labeled button, like the pills along the bottom of a page
struct PillButton: View {
    let title: String
    let symbol: String
    var prominent = false
    var action: () -> Void
    var body: some View {
        let label = HStack(spacing: 8) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold))
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(prominent ? Color.white : Theme.text1)
        .frame(maxWidth: .infinity, minHeight: 54)
        if #available(iOS 26, *) {
            Button(action: action) { label.contentShape(Capsule()) }
                .buttonStyle(.plain)
                .glassEffect(prominent ? .regular.tint(Color.accentColor).interactive() : .regular.interactive(), in: Capsule())
        } else {
            Button(action: action) { label }.buttonStyle(KeyStyle(shape: Capsule(), lit: prominent))
        }
    }
}

/// The dot that says whether the house is answering
struct ConnDot: View {
    @Environment(HomeStore.self) private var home
    var onBlue = false
    var body: some View {
        let (color, label): (Color, String) = {
            switch home.conn {
            case .ok: return (Color(hex: 0x3DDC97), "Connected")
            case .connecting: return (onBlue ? Color.white.opacity(0.5) : Theme.text3, "Connecting")
            case .reconnecting: return (onBlue ? Color.white.opacity(0.5) : Theme.text3, "Reconnecting")
            case .off: return (Color(hex: 0xFF5A5F), "Offline")
            }
        }()
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            if home.conn != .ok { Text(label).font(.caption.weight(.medium)).foregroundStyle(onBlue ? Color.white.opacity(0.8) : Theme.text3) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}

/// The top of a main page, on the blue: a small line, the title large, and its buttons
struct BlueHeader<Trailing: View>: View {
    let title: String
    var eyebrow: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow { Text(eyebrow).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.75)) }
                Text(title).font(.system(size: 34, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 22)
    }
}
extension BlueHeader where Trailing == EmptyView {
    init(title: String, eyebrow: String? = nil) { self.title = title; self.eyebrow = eyebrow; self.trailing = { EmptyView() } }
}

/// A round button on the blue
struct CircleIconButton: View {
    let symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).background(.white.opacity(0.18), in: Circle())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(label)
    }
}

/// A grouped list row on a card
struct Row<Trailing: View>: View {
    let symbol: String?
    let title: String
    var sub: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 14) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40).background(Color.accentColor.opacity(0.12), in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.text1)
                if let sub { Text(sub).font(.footnote).foregroundStyle(Theme.text3).lineLimit(3).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
extension Row where Trailing == EmptyView {
    init(symbol: String?, title: String, sub: String? = nil) { self.symbol = symbol; self.title = title; self.sub = sub; self.trailing = { EmptyView() } }
}

struct Chevron: View { var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.text4) } }

/// A grouped card of rows with hairlines between them
struct CardGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .card(Theme.groupRadius)
    }
}

struct Hairline: View { var body: some View { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 70) } }


/// A drag that only begins when the finger sets off sideways. One that sets off up or down is left to the page, which
/// scrolls; once this one has begun, the page stays put under it.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    var enabled = true
    var onMove: (CGPoint) -> Void
    var onEnd: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y)
        }
        // the page waits for this one to say no before it scrolls, so a drag that leans a little is still a drag
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.isEnabled = enabled
        return g
    }
    func updateUIGestureRecognizer(_ g: UIPanGestureRecognizer, context: Context) { g.isEnabled = enabled }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        switch g.state {
        case .began, .changed: onMove(context.converter.localLocation)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }
}

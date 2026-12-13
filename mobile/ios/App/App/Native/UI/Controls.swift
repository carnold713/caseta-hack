import SwiftUI

// The controls the app is built from. The rule for all of them: the thing you touch is the thing that changes, it
// moves only under a finger or once in answer to one, and its track is a shade of the light it sets.

// ================================================================ the slab
/// A bar you drag sideways to set a level. Its fill is the light's own color and runs from the left edge to the
/// level; whatever is written on it is drawn twice, once for the track and once for the fill, so the words read
/// on both. A finger that sets off up or down scrolls the page instead.
struct Slab<Label: View>: View {
    var value: Int
    var tint: Color
    var height: CGFloat = 72
    var radius: CGFloat = 24
    var draggable = true
    /// how many steps the bar has; 0 for a smooth one
    var steps = 0
    /// send while moving, or only once the finger lifts
    var live = true
    var onBegin: () -> Void = {}
    var onChange: (Int) -> Void
    var onEnd: (Int) -> Void = { _ in }
    var onTap: (() -> Void)? = nil
    /// what fills the bar up to the level, the tint unless given
    var fill: AnyShapeStyle? = nil
    /// the bar beyond the level while it is on, a wash of the tint unless given
    var track: Color? = nil
    /// words over the filled part, the tint's own ink unless given
    var fillInk: Color? = nil
    @ViewBuilder var label: (_ shown: Int, _ ink: Color, _ meta: Color) -> Label

    @State private var drag: Int?
    @State private var startValue = 0
    @State private var startX: CGFloat?
    @State private var lastTick = -1

    var body: some View {
        GeometryReader { g in
            let shown = drag ?? value
            let lifted = drag != nil
            let w = g.size.width * CGFloat(shown) / 100
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack(alignment: .leading) {
                let ink = fillInk ?? tint.ink
                shape.fill(shown > 0 ? (track ?? tint.mixed(with: .white, 0.78)) : Theme.card)
                Rectangle().fill(fill ?? AnyShapeStyle(tint)).frame(width: max(0, w))
                    .overlay(alignment: .trailing) {
                        // the edge you are holding
                        Capsule().fill(ink.opacity(lifted ? 0.9 : 0.45)).frame(width: 4, height: lifted ? height * 0.5 : height * 0.32)
                            .padding(.trailing, 7).opacity(draggable && lifted && shown > 6 && shown < 100 ? 1 : 0)
                    }
                label(shown, Theme.text1, shown > 0 ? Theme.text2 : Theme.text3)
                    .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                label(shown, ink, ink.opacity(0.9))
                    .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                    .mask(alignment: .leading) { Rectangle().frame(width: max(0, w)) }
                    .allowsHitTesting(false)
            }
            .clipShape(shape)
            .background { shape.fill(Color.white.opacity(0.6)).shadow(color: .black.opacity(lifted ? 0.12 : 0.05), radius: lifted ? 18 : 8, y: lifted ? 8 : 4) }
            .scaleEffect(lifted ? 1.015 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.72), value: lifted)
            .animation(lifted ? nil : .spring(response: 0.35, dampingFraction: 0.82), value: shown)
            .contentShape(shape)
            .onTapGesture { onTap?() }
            .gesture(SidewaysPan(enabled: draggable, onMove: { p in
                guard let x0 = startX else { startX = p.x; startValue = value; lastTick = value / 10; return }
                // a finger that wobbles a little is still a tap: the level moves only once it has really gone sideways
                if drag == nil {
                    guard abs(p.x - x0) > 14 else { return }
                    startX = p.x; onBegin(); Haptics.play("light"); drag = value
                    return
                }
                move(Double(startValue) + Double((p.x - x0) / max(1, g.size.width)) * 100)
            }, onEnd: finish))
        }
        .frame(height: height)
    }

    private func move(_ raw: Double) {
        var n = Int(max(0, min(100, raw)).rounded())
        if steps > 0 { let s = 100.0 / Double(steps); n = Int((Double(n) / s).rounded() * s) }
        guard n != drag else { return }
        if steps > 0 { Haptics.play("selection") }
        else if n / 10 != lastTick { lastTick = n / 10; if n == 0 || n == 100 { Haptics.play("medium") } else { Haptics.tick(n) } }
        drag = n
        if live { onChange(n) }
    }
    private func finish() {
        let began = startX != nil
        startX = nil
        guard let n = drag else { if began { onTap?() }; return }
        if !live { onChange(n) }
        onEnd(n)
        // hold the number where the finger left it until the lights report in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if startX == nil { drag = nil } }
    }
}

// ================================================================ the dial
/// Brightness as a dial: an arc in the lamp's own color with a knob that rides it, the number in the middle. The
/// knob goes where the finger is, ticks at every tenth and bumps at the ends. Pull it past the low end and hold,
/// and the lamp goes out. The middle is the power button.
struct LevelDial: View {
    @Environment(\.stage) private var stage
    var value: Int
    var on: Bool
    var tint: Color = Theme.blue
    var onChange: (Int) -> Void
    var onPower: () -> Void

    @State private var drag: Int?
    @State private var lastTick = -1
    @State private var pull: Double = 0          // how far past the low end the knob is being pulled, 0...1
    @State private var pullTask: Task<Void, Never>?
    @State private var spent = false             // this drag already turned the lamp off
    private let width: CGFloat = 28

    /// Where a point sits round the ring, in degrees from the low end; the arc is 270 long
    private static func sweep(at p: CGPoint, around c: CGPoint) -> Double {
        var a = atan2(p.y - c.y, p.x - c.x) * 180 / .pi
        a = (a - 135).truncatingRemainder(dividingBy: 360); if a < 0 { a += 360 }
        return a
    }
    static func level(at p: CGPoint, around c: CGPoint) -> Int {
        let a = sweep(at: p, around: c)
        let t = a <= 270 ? a / 270 : (a > 315 ? 0 : 1)
        return Int((t * 100).rounded())
    }

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            let r = side / 2 - width / 2 - 14
            let shown = drag ?? value
            let lifted = drag != nil
            let angle = Angle.degrees(135 + 270 * Double(shown) / 100 - 18 * pull)
            let center = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(135)).frame(width: r * 2, height: r * 2)
                Circle().trim(from: 0, to: max(0.0001, 0.75 * Double(shown) / 100)).stroke(Color.white, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(135)).frame(width: r * 2, height: r * 2)
                    .opacity(shown > 0 ? 1 : 0)
                HeroNumber(value: shown, on: shown > 0, size: min(130, r * 0.95))
                    .frame(width: max(0, r * 1.5))
                    .offset(y: -r * 0.06)
                    .allowsHitTesting(false)
                Circle().fill(stage.color.heroDeep)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .shadow(color: .black.opacity(lifted ? 0.3 : 0.15), radius: lifted ? 10 : 4, y: lifted ? 5 : 2)
                    .frame(width: 26, height: 26)
                    .scaleEffect(lifted ? 1.15 - 0.25 * pull : 1)
                    .padding(14).contentShape(Circle())
                    .offset(x: r * cos(angle.radians), y: r * sin(angle.radians))
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named("dial"))
                            .onChanged { v in
                                guard !spent else { return }
                                if drag == nil { lastTick = value / 5; Haptics.play("light"); drag = value }
                                let a = Self.sweep(at: v.location, around: center)
                                let cur = drag ?? value
                                // past the low end, in the gap: the knob stretches after the finger, and a held pull turns the lamp off
                                if a > 315 && cur <= 12 && on {
                                    if pull == 0 { Haptics.play("medium") }
                                    pull = min(1, (360 - a) / 30 + 0.2)
                                    if cur != 1 { drag = 1; onChange(1) }
                                    if pullTask == nil {
                                        pullTask = Task { @MainActor in
                                            try? await Task.sleep(for: .milliseconds(240))
                                            guard !Task.isCancelled else { return }
                                            spent = true; pull = 0; drag = nil; onPower()
                                        }
                                    }
                                    return
                                }
                                pullTask?.cancel(); pullTask = nil; pull = 0
                                let n = Self.level(at: v.location, around: center)
                                // the knob never leaps across the gap from one end to the other
                                if abs(n - cur) > 60 { return }
                                let m = on || n > 0 ? max(n, on ? 1 : 0) : 0
                                if m / 5 != lastTick { lastTick = m / 5; if m <= 1 || m == 100 { Haptics.play("medium") } else { Haptics.tick(m) } }
                                if m != drag { drag = m; onChange(m) }
                            }
                            .onEnded { _ in
                                pullTask?.cancel(); pullTask = nil; spent = false
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pull = 0 }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { drag = nil } }
                            }
                    )
                HeroPower(on: on, size: 64, action: onPower)
                    .offset(y: r * 0.74)
            }
            .frame(width: g.size.width, height: g.size.height)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: lifted)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pull)
            .contentShape(Rectangle())
            .coordinateSpace(name: "dial")
            // a tap on the ring sends the knob there; a finger sliding over the ring scrolls the page as anywhere else
            .onTapGesture(coordinateSpace: .named("dial")) { p in
                let d = hypot(p.x - center.x, p.y - center.y)
                guard abs(d - r) <= width / 2 + 10 else { return }
                let n = max(1, Self.level(at: p, around: center))
                Haptics.tick(n); onChange(n)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Brightness")
        .accessibilityValue(on ? "\(value)%" : "Off")
        .accessibilityHint("Swipe up or down to change it.")
        .accessibilityAdjustableAction { dir in onChange(max(0, min(100, value + (dir == .increment ? 10 : -10)))) }
    }
}

// ================================================================ glass pieces
/// A row of choices on one pane of glass; the chosen one is a pill that slides between them
struct GlassSegments<T: Hashable>: View {
    @Environment(\.stage) private var stage
    @Namespace private var thumb
    let items: [(value: T, title: String, symbol: String?)]
    var selection: T?
    /// the color of the pill; the stage's accent unless given
    var tint: Color? = nil
    var height: CGFloat = 44
    var onPick: (T) -> Void

    var body: some View {
        let fill = tint ?? Theme.ink
        GlassGroup {
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    let sel = it.value == selection
                    Button { if !sel { Haptics.play("selection"); onPick(it.value) } } label: {
                        HStack(spacing: 6) {
                            if let s = it.symbol { Image(systemName: s).font(.ui(.footnote, .semibold)) }
                            Text(it.title).font(.ui(.subheadline, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(sel ? fill.ink : Theme.text1)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background {
                            if sel {
                                Capsule().fill(fill)
                                    .shadow(color: fill.deepened.opacity(0.3), radius: 6, y: 2)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(Pressable())
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Theme.inset, in: Capsule())
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: selection)
    }
}

/// A round glass button on the stage
struct StageButton: View {
    @Environment(\.stage) private var stage
    let symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text1)
                .frame(width: 40, height: 40)
                .glassed(Circle(), tint: .white.opacity(0.5), or: Color.white.opacity(0.72))
                .shadow(color: .black.opacity(0.05), radius: 4, y: 4)
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(label)
    }
}

/// The power button on the stage: solid when something is on, a faint ring when not. Given something to do on a
/// hold, a ring fills around it while the finger stays down.
struct StagePower: View {
    @Environment(\.stage) private var stage
    var on: Bool
    var label: String? = nil
    var holdLabel: String? = nil
    var action: () -> Void
    var onHold: (() -> Void)? = nil

    @State private var progress: CGFloat = 0
    @State private var pressing = false
    @State private var fired = false
    @State private var holdTask: Task<Void, Never>?
    private let holdFor = 0.8

    var body: some View {
        Image(systemName: "power").font(.system(size: 17, weight: .semibold))
            .foregroundStyle(on ? Color.white : Theme.text1)
            .frame(width: 40, height: 40)
            .background(on ? Theme.ink : Color.white.opacity(0.72), in: Circle())
            .overlay { Circle().trim(from: 0, to: progress).stroke(Theme.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)).padding(-5) }
            .frame(width: 44, height: 44)
            .scaleEffect(pressing ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: pressing)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: on)
            .contentShape(Circle().inset(by: -6))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard !pressing, !fired else {
                        if pressing, hypot(v.translation.width, v.translation.height) > 40 { cancel() ; fired = true }
                        return
                    }
                    pressing = true
                    Haptics.play("light")
                    guard let onHold else { return }
                    withAnimation(.linear(duration: holdFor)) { progress = 1 }
                    holdTask = Task { @MainActor in
                        for wait in [0.2, 0.25, 0.25] {
                            try? await Task.sleep(for: .seconds(wait))
                            guard !Task.isCancelled else { return }
                            Haptics.tick(Int(progress * 100))
                        }
                        try? await Task.sleep(for: .seconds(0.1))
                        guard !Task.isCancelled else { return }
                        fired = true; pressing = false
                        withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
                        onHold()
                    }
                }
                .onEnded { _ in
                    let was = pressing && !fired
                    cancel(); fired = false
                    if was { action() }
                })
            .accessibilityElement()
            .accessibilityLabel(label ?? (on ? "Turn off" : "Turn on"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
            .accessibilityAction(named: holdLabel ?? "") { onHold?() }
    }
    private func cancel() {
        holdTask?.cancel(); holdTask = nil; pressing = false
        withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
    }
}

/// A small round power button on a slab or a row
struct PowerPuck: View {
    var on: Bool
    var tint: Color
    var size: CGFloat = 40
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "power").font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(on ? tint.deepened : Theme.text3)
                .frame(width: size, height: size)
                .background(on ? Color.white : Theme.inset, in: Circle())
                .shadow(color: .black.opacity(on ? 0.12 : 0), radius: 5, y: 3)
                .frame(width: max(size, 48), height: max(size, 48)).contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(on ? "Turn off" : "Turn on")
    }
}

// ================================================================ a device as a tile
/// A light, fan or shade as a tile: a white card that fills from the left with a pale wash of its light as far as it
/// is bright. Tap it to open the light, tap its icon to switch it, drag it sideways to dim it. Hold it to favorite
/// it or move it. No switches on tiles.
struct DeviceTile: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    let device: Device
    var compact = false
    var highlighted = false
    @State private var moving = false

    static func symbol(_ d: Device) -> String {
        switch d.domain {
        case "fan": return "fan"
        case "cover": return "blinds.horizontal.closed"
        case "switch": return "lightswitch.on"
        default: return "lightbulb"
        }
    }

    var body: some View {
        let d = device
        let on = home.isOn(d.id)
        let fill = d.isLamp ? home.tint(d.id) : Theme.blue
        let level = d.domain == "switch" ? (on ? 100 : 0) : home.level(d.id)
        let fav = home.isPinned("d:\(d.id)")
        let playing = d.isLamp ? home.playing(d.id) : nil
        let wash = fill.heroVivid.mixed(with: .white, 0.8)
        Slab(value: on || d.domain == "cover" ? level : 0, tint: wash, height: compact ? 72 : 80, radius: 22,
             draggable: d.domain != "switch", steps: d.domain == "fan" ? 4 : 0, live: d.domain == "light",
             onChange: { n in
                 switch d.domain {
                 case "fan": home.setFan(d.id, FanSpeed.at(n))
                 default: home.setLevel(d.id, n)
                 }
             },
             onTap: { router.open(.light(d.id)) },
             track: Theme.card, fillInk: Theme.text1) { shown, _, _ in
            let lit = shown > 0 || (d.domain == "switch" && on)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Group {
                        if let e = playing { Image(systemName: Looks.effectSymbol(e)) }
                        else { Image(systemName: Self.symbol(d)) }
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(lit ? fill.heroDeep.ink : Theme.text3)
                    .frame(width: 36, height: 36)
                    .background(lit ? fill.heroVivid : Theme.inset, in: Circle())
                    // the icon is the switch (a shade opens instead, so a tap never moves it by accident)
                    .padding(6).contentShape(Circle()).padding(-6)
                    .onTapGesture { if d.domain == "cover" { router.open(.light(d.id)) } else { home.toggleLight(d.id) } }
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        if home.timerOn(device: d.id) != nil { Image(systemName: "timer").font(.system(size: 11, weight: .semibold)) }
                        Text(DeviceTile.value(d, shown: shown, on: lit, home: home))
                            .contentTransition(.numericText())
                    }
                    .font(.ui(size: 15, .semibold, relativeTo: .subheadline)).monospacedDigit()
                    .foregroundStyle(lit ? Theme.text1 : Theme.text3).lineLimit(1)
                    .padding(.top, 6)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(d.name).lineLimit(1)
                    if fav { Image(systemName: "star.fill").font(.system(size: 10, weight: .bold)) }
                }
                .font(.ui(size: 15, .semibold, relativeTo: .subheadline))
                .foregroundStyle(lit ? Theme.text1 : Theme.text3)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
        }
        .overlay { if highlighted { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(fill.heroDeep, lineWidth: 2) } }
        .contextMenu {
            Button("Open", systemImage: "arrow.right") { router.open(.light(d.id)) }
            Button(fav ? "Remove from Favorites" : "Add to Favorites", systemImage: fav ? "star.slash" : "star") { home.togglePin("d:\(d.id)") }
            Button("Move to…", systemImage: "arrow.right.square") { moving = true }
            Button("Device settings", systemImage: "slider.horizontal.3") { router.open(.deviceInfo(d.id)) }
        }
        .sheet(isPresented: $moving) { MoveSheet(deviceId: d.id).environment(\.stage, stage) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(d.name)
        .accessibilityValue(DeviceTile.value(d, shown: level, on: on, home: home))
        .accessibilityHint(d.domain == "cover" ? "Double tap to open." : "Double tap to open. Swipe up or down to dim.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.light(d.id)) }
        .accessibilityAdjustableAction { dir in
            guard d.domain == "light" else { return }
            home.setLevel(d.id, max(0, min(100, home.level(d.id) + (dir == .increment ? 10 : -10))))
        }
        .accessibilityAction(named: on ? "Turn off" : "Turn on") { home.toggleLight(d.id) }
    }

    static func value(_ d: Device, shown: Int, on: Bool, home: HomeStore) -> String {
        switch d.domain {
        case "fan": return shown <= 0 ? "Off" : FanSpeed.at(shown).label
        case "cover": return shown == 0 ? "Closed" : shown >= 100 ? "Open" : "\(shown)% open"
        case "switch": return on ? "On" : "Off"
        default: return shown == 0 ? "Off" : "\(shown)%"
        }
    }
}

// ================================================================ scenes, small and large
/// What a scene will do, drawn: one bar per light, as tall as it is bright, in the white or color it takes
struct ScenePalette: View {
    @Environment(HomeStore.self) private var home
    let levels: [String: JSON]
    var height: CGFloat = 34
    var max = 8
    /// the bars spread to fill the width, for a moment, when the scene is set
    var poured = false

    var body: some View {
        let bars = Self.bars(levels, home: home).prefix(max)
        HStack(alignment: .bottom, spacing: poured ? 5 : 3) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, b in
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(b.level > 0 ? b.color : Theme.inset)
                    .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(Color.black.opacity(b.level > 0 ? 0.06 : 0), lineWidth: 0.5))
                    .frame(maxWidth: poured ? .infinity : 9)
                    .frame(width: poured ? nil : 9, height: Swift.max(5, height * CGFloat(b.level) / 100))
            }
        }
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }

    static func bars(_ levels: [String: JSON], home: HomeStore) -> [(level: Int, color: Color)] {
        levels.keys.compactMap { id -> (String, Int, Color)? in
            guard let d = home.dev(id), let v = levels[id] else { return nil }
            let lv = d.domain == "fan" ? (v.string == "Off" || v.string == nil ? 0 : 60) : Scene.levelOf(v)
            let c: Color = Scene.hexOf(v).flatMap { Color(hexString: $0) } ?? Scene.kelvinOf(v).map { Color(kelvin: $0) } ?? (d.isLamp ? Color(kelvin: 2900) : Theme.blue)
            return (d.name, lv, c)
        }
        .sorted { ($0.1, $0.0) > ($1.1, $1.0) }
        .map { ($0.1, $0.2) }
    }
}

/// A scene as a chip: on Home and in a room
struct SceneChip: View {
    @Environment(\.stage) private var stage
    let name: String
    var symbol: String? = nil
    var showing = false
    /// stretch to the width it is given, as in a row of three
    var fill = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.ui(.footnote, .semibold)).symbolRenderingMode(.hierarchical) }
                Text(name).font(.ui(.subheadline, .semibold)).lineLimit(1)
            }
            .foregroundStyle(showing ? Color.white : Theme.text1)
            .padding(.horizontal, 18).frame(minWidth: 96, maxWidth: fill ? .infinity : nil).frame(height: 44)
            .background(showing ? Theme.ink : Color.white.opacity(0.72), in: Capsule())
            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
            .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: showing)
        .accessibilityAddTraits(showing ? .isSelected : [])
    }
}

// ================================================================ buttons and rows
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

/// A white key that takes a color when it is on. It dips under the finger with a soft tap.
struct KeyStyle<S: InsettableShape>: ButtonStyle {
    var shape: S
    var lit = false
    var litFill: AnyShapeStyle = AnyShapeStyle(Theme.blue)
    var glow: Color? = Theme.blue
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

/// A wide labeled button of glass
struct PillButton: View {
    @Environment(\.stage) private var stage
    let title: String
    var symbol: String? = nil
    var prominent = false
    var destructive = false
    var action: () -> Void
    var body: some View {
        let ink: Color = prominent ? .white : destructive ? Theme.red : Theme.text1
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.ui(.subheadline, .semibold)) }
                Text(title).font(.ui(.subheadline, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .background(prominent ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(Theme.inset), in: Capsule())
    }
}

/// The dot that says whether the house is answering
struct ConnDot: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        let color: Color = home.conn == .ok ? Color(hex: 0x3DDC97) : home.conn == .off ? Color(hex: 0xFFB020) : Theme.text3
        Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
    }
}
extension HomeStore {
    var connText: String {
        switch conn {
        case .ok: return "Connected"
        case .connecting: return "Connecting…"
        case .reconnecting: return "Reconnecting…"
        case .off: return "Can't reach your home"
        }
    }
}

/// The top of a tab's first page, on the stage: the title large, a line under it, and its buttons
struct StageHeader<Trailing: View>: View {
    @Environment(\.stage) private var stage
    let title: String
    var sub: String? = nil
    var onSub: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.serif(44)).foregroundStyle(Theme.text1).lineLimit(1).minimumScaleFactor(0.6)
                if let sub {
                    let line = Text(sub).font(.ui(size: 14, .medium, relativeTo: .subheadline)).foregroundStyle(Theme.text3).lineLimit(1)
                    if let onSub { Button(action: onSub) { line.contentTransition(.numericText()) }.buttonStyle(.plain) } else { line }
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 22).padding(.top, 6).padding(.bottom, 14)
    }
}
extension StageHeader where Trailing == EmptyView {
    init(title: String, sub: String? = nil) { self.title = title; self.sub = sub; self.trailing = { EmptyView() } }
}

/// A row on a card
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
                Text(title).font(.ui(.body, .semibold)).foregroundStyle(Theme.text1)
                if let sub { Text(sub).font(.ui(.footnote)).foregroundStyle(Theme.text3).lineLimit(3).multilineTextAlignment(.leading) }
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

/// A symbol in the bar over a pushed page, in the stage's ink so it reads on blue and on a light's color alike
struct BarIcon: View {
    @Environment(\.stage) private var stage
    let symbol: String
    init(_ symbol: String) { self.symbol = symbol }
    var body: some View { Image(systemName: symbol).fontWeight(.semibold).foregroundStyle(stage.hero ? stage.heroInk : Theme.text1) }
}

struct Chevron: View { var body: some View { Image(systemName: "chevron.right").font(.ui(.footnote, .bold)).foregroundStyle(Theme.text4) } }

/// A grouped card of rows with hairlines between them
struct CardGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .card(Theme.groupRadius)
    }
}

struct Hairline: View {
    var inset: CGFloat = 70
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, inset) }
}

/// A small heading over a group, in capitals
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.ui(.caption, .semibold)).kerning(0.6).foregroundStyle(Theme.text3)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Said once, under the thing it is about, and gone for good after the thing is first used
struct HintLine: View {
    let key: String
    let text: String
    var body: some View {
        if !Recents.shared.hints.contains(key) {
            Text(text).font(.ui(.footnote)).foregroundStyle(Theme.text3).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
                .transition(.opacity)
        }
    }
}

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

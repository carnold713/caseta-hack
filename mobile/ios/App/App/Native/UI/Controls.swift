import SwiftUI

/// The dimmer: a glass tube set into the panel with a knob riding in it. The light fills the tube and glows onto the
/// panel around it; the knob lifts under the finger, clicks at every tenth, bumps at the ends and stretches the tube a
/// little when pushed past them. Sends as it moves (the store keeps one command in flight and the newest value next).
struct LevelSlider: View {
    var value: Int
    var height: CGFloat = 56
    var vertical = false
    var tint: AnyShapeStyle = AnyShapeStyle(Theme.amber)
    var glow: Color = Theme.copper
    var onBegin: () -> Void = {}
    var onChange: (Int) -> Void
    var onEnd: (Int) -> Void = { _ in }

    @State private var drag: Int?
    @State private var startValue = 0
    @State private var lastTick = -1
    @State private var stretch: CGFloat = 0

    private let pad: CGFloat = 5

    var body: some View {
        GeometryReader { g in
            let shown = drag ?? value
            let lifted = drag != nil
            let along = vertical ? g.size.height : g.size.width
            let across = vertical ? g.size.width : g.size.height
            let inner = along - pad * 2
            let knob = vertical ? CGFloat(14) : across - pad * 2
            let run = inner - knob
            let fill = knob + run * CGFloat(shown) / 100
            let radius = vertical ? CGFloat(30) : across / 2
            let tube = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let lightShape = RoundedRectangle(cornerRadius: radius - pad, style: .continuous)

            ZStack(alignment: vertical ? .bottom : .leading) {
                // the detents, tiny marks along the groove
                if !vertical {
                    HStack(spacing: 0) {
                        ForEach(0..<11) { i in
                            Circle().fill(.white.opacity(i == 0 || i == 10 ? 0 : 0.14)).frame(width: 3, height: 3)
                            if i < 10 { Spacer(minLength: 0) }
                        }
                    }
                    .padding(.horizontal, pad + knob / 2 - 1.5)
                }
                // the light in the tube, glowing out onto the panel by how bright it is
                lightShape.fill(tint)
                    .overlay(alignment: .top) {
                        // the curve of the glass
                        lightShape.fill(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center))
                            .padding(.horizontal, vertical ? 6 : 10).padding(.top, 2).frame(height: vertical ? nil : (across - pad * 2) * 0.55)
                            .blendMode(.plusLighter).opacity(0.55)
                    }
                    .frame(width: vertical ? nil : fill, height: vertical ? fill : nil)
                    .shadow(color: glow.opacity(0.15 + Double(shown) / 100 * 0.45), radius: 6 + CGFloat(shown) / 100 * 14)
                    .opacity(shown > 0 ? 1 : 0)
                    .padding(pad)
                // the knob
                Group {
                    if vertical {
                        Capsule().fill(LinearGradient(colors: [Surface.knobTop, Surface.knobBottom], startPoint: .top, endPoint: .bottom))
                            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                            .frame(width: min(56, across - 36), height: knob)
                            .frame(maxWidth: .infinity)
                            .offset(y: -(pad + fill - knob))
                    } else {
                        KnobView(size: knob, lifted: lifted)
                            .offset(x: pad + fill - knob)
                    }
                }
                .shadow(color: .black.opacity(lifted ? 0.45 : 0.3), radius: lifted ? 10 : 3, y: lifted ? 7 : 2)
                .scaleEffect(lifted ? 1.07 : 1)
                // how bright, said above the knob while it moves
                if lifted && !vertical {
                    Text("\(shown)%").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(Theme.tileOnInk)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Capsule().fill(Surface.lit).shadow(color: .black.opacity(0.4), radius: 6, y: 3))
                        .fixedSize()
                        .frame(width: knob)
                        .offset(x: pad + fill - knob, y: -across * 0.95)
                        .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: vertical ? .bottom : .leading)
            .well(tube)
            // pushed past an end, the tube gives a little and springs back
            .scaleEffect(x: vertical ? 1 : 1 + abs(stretch) / along, y: vertical ? 1 + abs(stretch) / along : 1,
                         anchor: vertical ? (stretch > 0 ? .bottom : .top) : (stretch > 0 ? .leading : .trailing))
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: lifted)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if drag == nil { startValue = value; onBegin(); lastTick = value / 10; Haptics.play("light") }
                        // along the bottom the knob goes where the finger is; the tall bar moves by how far the finger
                        // travels, as Control Center's does, so a touch never jumps the light
                        let pos = vertical ? CGFloat(startValue) / 100 * run - v.translation.height : v.location.x - pad - knob / 2
                        let over = pos < 0 ? pos : pos > run ? pos - run : 0
                        stretch = (over == 0 ? 0 : (over > 0 ? 1 : -1) * 14 * (1 - 1 / (abs(over) / 60 + 1)))
                        let n = Int(max(0, min(100, pos / max(1, run) * 100)).rounded())
                        if n / 10 != lastTick {
                            lastTick = n / 10
                            Haptics.play(n == 0 || n == 100 ? "medium" : "selection")
                        }
                        if n != drag { drag = n; onChange(n) }
                    }
                    .onEnded { _ in
                        let n = drag ?? value
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { stretch = 0 }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { drag = nil }
                        onEnd(n)
                    }
            )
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
}

/// A turned metal-and-porcelain knob with grip lines cut into it
struct KnobView: View {
    let size: CGFloat
    var lifted = false
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Surface.knobTop, Surface.knobBottom], startPoint: .top, endPoint: .bottom))
            Circle().fill(RadialGradient(colors: [.white.opacity(0.9), .white.opacity(0)], center: UnitPoint(x: 0.4, y: 0.25), startRadius: 0, endRadius: size * 0.45))
                .blendMode(.plusLighter).opacity(0.5)
            Circle().strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            HStack(spacing: size * 0.08) {
                ForEach(0..<3) { _ in
                    Capsule().fill(Color.black.opacity(0.16)).frame(width: 1.5, height: size * 0.3)
                        .overlay(Capsule().fill(.white.opacity(0.9)).frame(width: 1).offset(x: 1.2))
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// A key on the panel: raised and lit from above, it sinks and shades as it's pressed, and lights up when on.
struct KeyStyle<S: InsettableShape>: ButtonStyle {
    var shape: S
    var lit = false
    var litFill: AnyShapeStyle = AnyShapeStyle(Surface.lit)
    var glow: Color? = Theme.copper
    var depth: CGFloat = 1

    func makeBody(configuration: Configuration) -> some View {
        let p = configuration.isPressed
        configuration.label
            .raised(shape, fill: lit ? litFill : AnyShapeStyle(Surface.key), bevel: lit ? AnyShapeStyle(Surface.litBevel) : AnyShapeStyle(Surface.bevel),
                    pressed: p, depth: depth, glow: lit ? glow : nil)
            .overlay { shape.fill(Color.black.opacity(p ? 0.1 : 0)).allowsHitTesting(false) }
            .contentShape(shape)
            .scaleEffect(p ? 0.965 : 1)
            .offset(y: p ? 1.5 : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.65), value: p)
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: lit)
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.45), trigger: p) { _, now in now }
    }
}

/// A round power key: dark with the symbol cut into it when off, copper and glowing when on
struct PowerButton: View {
    var on: Bool
    var size: CGFloat = 44
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "power")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(on ? Theme.tileOnInk : Theme.text3)
                .shadow(color: on ? .white.opacity(0.45) : .black.opacity(0.7), radius: 0, y: on ? 1 : -1)
                .frame(width: size, height: size)
        }
        .buttonStyle(KeyStyle(shape: Circle(), lit: on, litFill: AnyShapeStyle(Surface.copperKey), glow: Theme.copper, depth: 0.6))
        .accessibilityLabel(on ? "Turn off" : "Turn on")
    }
}

/// A light, fan or shade as a tile: tap toggles, the rest opens its page.
struct DeviceTile: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let device: Device

    var body: some View {
        let on = home.isOn(device.id)
        let st = home.states[device.id]
        Button { router.open(.light(device.id)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    ArtImage(name: device.art(kind: home.lightKind(device.id)))
                        .foregroundStyle(on ? Theme.tileOnInk : Theme.text2)
                        .frame(width: 34, height: 34)
                        .background { Circle().fill(Theme.glow(level: 100, kelvin: st?.kelvin, hex: st?.hex).opacity(on ? 0.55 : 0)).blur(radius: 14).scaleEffect(1.6) }
                        // the bulb jumps a little as it comes on
                        .keyframeAnimator(initialValue: 1.0, trigger: on) { v, k in v.scaleEffect(k) } keyframes: { _ in
                            SpringKeyframe(on ? 1.22 : 0.88, duration: 0.14)
                            SpringKeyframe(1.0, duration: 0.4, spring: .bouncy)
                        }
                    Spacer()
                    PowerButton(on: on, size: 36) { home.toggleLight(device.id) }
                        .accessibilityLabel(on ? "Turn \(device.name) off" : "Turn \(device.name) on")
                }
                Spacer(minLength: 0)
                Text(device.name).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    .foregroundStyle(on ? Theme.tileOnInk : Theme.text1)
                HStack(spacing: 4) {
                    if let hex = st?.hex, on, let c = Color(hexString: hex) { Circle().fill(c).frame(width: 8, height: 8) }
                    Text(sub).font(.caption).foregroundStyle(on ? Theme.tileOnMeta : Theme.text3)
                    if home.timerOn(device: device.id) != nil { Image(systemName: "timer").font(.caption2).foregroundStyle(on ? Theme.tileOnMeta : Theme.copper) }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        }
        .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), lit: on,
                              glow: Theme.glow(level: max(1, home.level(device.id)), kelvin: st?.kelvin, hex: st?.hex)))
        .contextMenu {
            Button(home.isPinned("d:\(device.id)") ? "Unpin from Home" : "Pin to Home", systemImage: "pin") { home.togglePin("d:\(device.id)") }
            Button(on ? "Turn off" : "Turn on", systemImage: "power") { home.toggleLight(device.id) }
        }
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

/// A room as a card: its drawing lit by its own lights, the name, what is on, and its power button.
struct RoomCard: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let room: Room
    var compact = false

    var body: some View {
        let on = home.roomOnCount(room.id) > 0
        let lvl = home.roomLevel(room.id)
        Button { router.open(.room(room.id)) } label: {
            ZStack(alignment: .bottomLeading) {
                RoomBackdrop(room: room, on: on, level: lvl)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(room.name).font(compact ? .headline : .title3.weight(.semibold)).foregroundStyle(Theme.text1).lineLimit(1)
                        Text(home.roomSummary(room.id)).font(.footnote).foregroundStyle(on ? Theme.copperHi : Theme.text3)
                    }
                    Spacer()
                    if !home.roomLights(room.id).isEmpty {
                        PowerButton(on: on, size: compact ? 38 : 44) { home.toggleRoom(room.id) }
                    }
                }
                .padding(compact ? 14 : 18)
            }
            .frame(height: compact ? 132 : 168)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Surface.bevel, lineWidth: 1))
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)
                .shadow(color: on ? Theme.copper.opacity(0.12 + Double(lvl) / 600) : .black.opacity(0.5), radius: on ? 20 : 14, y: on ? 4 : 8))
            .animation(.easeInOut(duration: 0.45), value: on)
        }
        .buttonStyle(Pressable())
        .contextMenu {
            Button(home.isPinned("a:\(room.id)") ? "Unpin from Home" : "Pin to Home", systemImage: "pin") { home.togglePin("a:\(room.id)") }
            Button("Turn on", systemImage: "lightbulb") { home.roomPower(room.id, on: true) }
            Button("Turn off", systemImage: "lightbulb.slash") { home.roomPower(room.id, on: false) }
        }
    }
}

/// A room's picture: its photograph when it has one, else its drawing, with the room's light glowing from the top.
struct RoomBackdrop: View {
    @Environment(HomeStore.self) private var home
    let room: Room
    let on: Bool
    let level: Int

    var body: some View {
        ZStack {
            Theme.surface
            if let url = home.roomPhotoURL(room.id) {
                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
                    .saturation(on ? 1 : 0.2).brightness(on ? 0 : -0.25)
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            } else {
                RadialGradient(colors: [Theme.copper.opacity(on ? 0.18 + Double(level) / 260 : 0), .clear], center: .topTrailing, startRadius: 4, endRadius: 260)
                if let art = Art.forRoom(room.name) {
                    ArtImage(name: art)
                        .foregroundStyle(on ? Theme.copperHi.opacity(0.9) : Theme.text4)
                        .frame(width: 88, height: 88)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(18)
                }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: on)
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
                    .foregroundStyle(showing ? Theme.tileOnInk : (lutron ? Theme.lutron : Theme.copper))
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(showing ? Theme.tileOnInk : Theme.text1)
            }
            .padding(.horizontal, 16).frame(height: 44)
        }
        .buttonStyle(KeyStyle(shape: Capsule(), lit: showing, depth: 0.6))
    }
}

/// For things that draw their own surface: they sink a little under the finger and spring back.
struct Pressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let p = configuration.isPressed
        configuration.label
            .scaleEffect(p ? 0.97 : 1)
            .offset(y: p ? 1.5 : 0)
            .brightness(p ? -0.03 : 0)
            .animation(.spring(response: 0.22, dampingFraction: 0.65), value: p)
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.4), trigger: p) { _, now in now }
    }
}

/// A big labelled button (All off, All on)
struct PillButton: View {
    let title: String
    let symbol: String
    var prominent = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(prominent ? Theme.tileOnInk : Theme.text1)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 16, style: .continuous), lit: prominent, litFill: AnyShapeStyle(Surface.copperKey), depth: 0.7))
    }
}

/// The dot that says whether the house is answering
struct ConnDot: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        let (color, label): (Color, String) = {
            switch home.conn {
            case .ok: return (Theme.teal, "Connected")
            case .connecting: return (Theme.text3, "Connecting")
            case .reconnecting: return (Theme.text3, "Reconnecting")
            case .off: return (.red, "Offline")
            }
        }()
        HStack(spacing: 6) {
            // a little LED: a lit lens with its own glow
            Circle().fill(RadialGradient(colors: [.white.opacity(0.85), color], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 5))
                .frame(width: 8, height: 8)
                .shadow(color: color.opacity(0.9), radius: 4)
            if home.conn != .ok { Text(label).font(.caption).foregroundStyle(Theme.text3) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}

/// A page's heading, large, with optional trailing content
struct PageHeader<Trailing: View>: View {
    let title: String
    var eyebrow: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow { Text(eyebrow).font(.subheadline).foregroundStyle(Theme.text3) }
                Text(title).font(.system(size: 34, weight: .bold)).foregroundStyle(Theme.text1).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            trailing()
        }
        .padding(.top, 8)
    }
}
extension PageHeader where Trailing == EmptyView {
    init(title: String, eyebrow: String? = nil) { self.title = title; self.eyebrow = eyebrow; self.trailing = { EmptyView() } }
}

struct CircleIconButton: View {
    let symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.text1)
                .frame(width: 48, height: 48)
        }
        .buttonStyle(KeyStyle(shape: Circle(), depth: 0.6))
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
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.text2)
                    .frame(width: 36, height: 36).well(Circle(), fill: Theme.inset)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(Theme.text1)
                if let sub { Text(sub).font(.footnote).foregroundStyle(Theme.text3).lineLimit(3) }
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

struct Chevron: View { var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.text4) } }

/// A grouped card of rows with hairlines between them
struct CardGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .card(Theme.groupRadius)
    }
}

/// A seam between rows: a dark cut with light catching its lower edge
struct Hairline: View {
    var body: some View {
        VStack(spacing: 0) { Rectangle().fill(Color.black.opacity(0.35)).frame(height: 1); Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1) }
            .padding(.leading, 66)
    }
}

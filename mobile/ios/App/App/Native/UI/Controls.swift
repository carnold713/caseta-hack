import SwiftUI

/// The brightness bar: a pill the finger drags anywhere along, filled in copper to the level. Sends as it moves
/// (the store keeps one command in flight and the newest value next), with a tick felt at every tenth.
struct LevelSlider: View {
    var value: Int
    var height: CGFloat = 56
    var vertical = false
    var tint: AnyShapeStyle = AnyShapeStyle(Theme.amber)
    var onBegin: () -> Void = {}
    var onChange: (Int) -> Void
    var onEnd: (Int) -> Void = { _ in }

    @State private var drag: Int?
    @State private var startValue = 0
    @State private var lastTick = -1

    var body: some View {
        GeometryReader { g in
            let shown = drag ?? value
            let len = vertical ? g.size.height : g.size.width
            let thumb = vertical ? g.size.width - 12 : g.size.height - 12
            let fill = max(thumb + 12, CGFloat(shown) / 100 * len)
            ZStack(alignment: vertical ? .bottom : .leading) {
                if vertical {
                    // Control Center's bar: the light fills it from the bottom, a short line marks the top
                    RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Theme.inset)
                    Rectangle().fill(shown > 0 ? tint : AnyShapeStyle(Color.clear))
                        .frame(height: CGFloat(shown) / 100 * len)
                    Capsule().fill(.white.opacity(shown > 0 ? 0.9 : 0.35)).frame(width: 36, height: 5)
                        .offset(y: -max(10, CGFloat(shown) / 100 * len - 12))
                        .frame(maxWidth: .infinity)
                } else {
                    Capsule().fill(Theme.inset)
                    Capsule().fill(shown > 0 ? tint : AnyShapeStyle(Theme.inset))
                        .frame(width: fill)
                    Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 4, y: 1)
                        .frame(width: thumb, height: thumb)
                        .offset(x: fill - thumb - 6)
                        .padding(.vertical, 6)
                    HStack {
                        Image(systemName: "sun.min").foregroundStyle(shown > 12 ? Theme.tileOnInk.opacity(0.7) : Theme.text3)
                        Spacer()
                        Image(systemName: "sun.max").foregroundStyle(Theme.text3)
                    }
                    .font(.system(size: 17, weight: .medium))
                    .padding(.horizontal, 18)
                    .allowsHitTesting(false)
                }
            }
            .clipShape(vertical ? AnyShape(RoundedRectangle(cornerRadius: 32, style: .continuous)) : AnyShape(Capsule()))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if drag == nil { startValue = value; onBegin(); lastTick = value / 10 }
                        // the bar along the bottom goes where the finger is; the tall bar moves by how far it travels, as
                        // Control Center's does, so a touch never jumps the light
                        let raw = vertical ? Double(startValue) + Double(-v.translation.height / len * 100) : Double(v.location.x / len * 100)
                        let n = Int(max(0, min(100, raw)).rounded())
                        if n / 10 != lastTick { lastTick = n / 10; Haptics.play("selection") }
                        if n != drag { drag = n; onChange(n) }
                    }
                    .onEnded { _ in
                        let n = drag ?? value
                        drag = nil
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

/// A round power button
struct PowerButton: View {
    var on: Bool
    var size: CGFloat = 44
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "power")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(on ? Theme.tileOnInk : Theme.text1)
                .frame(width: size, height: size)
                .background(on ? AnyShapeStyle(Theme.copper) : AnyShapeStyle(Color.white.opacity(0.12)), in: Circle())
        }
        .buttonStyle(.plain)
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
                    Spacer()
                    Button { home.toggleLight(device.id) } label: {
                        Image(systemName: "power").font(.system(size: 15, weight: .bold))
                            .foregroundStyle(on ? Theme.tileOnInk : Theme.text1)
                            .frame(width: 36, height: 36)
                            .background(on ? Theme.copper.opacity(0.35) : Theme.inset, in: Circle())
                    }
                    .buttonStyle(.plain)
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
            .background(on ? AnyShapeStyle(Theme.tileOn) : AnyShapeStyle(Theme.surface), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(Pressable())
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
            .background(showing ? AnyShapeStyle(Theme.tileOn) : AnyShapeStyle(Theme.surface), in: Capsule())
            .overlay(Capsule().strokeBorder(showing ? .clear : Theme.line))
        }
        .buttonStyle(Pressable())
    }
}

struct Pressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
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
                .background(prominent ? AnyShapeStyle(Theme.copper) : AnyShapeStyle(Theme.surface), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(prominent ? .clear : Theme.line))
        }
        .buttonStyle(Pressable())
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
            Circle().fill(color).frame(width: 8, height: 8)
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
                .frame(width: 48, height: 48).background(Theme.surface, in: Circle())
                .overlay(Circle().strokeBorder(Theme.line))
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
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.text2)
                    .frame(width: 36, height: 36).background(Theme.inset, in: Circle())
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

struct Hairline: View { var body: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, 66) } }

import SwiftUI

/// A light's own page: how bright, and the tank that sets it. Its white, its color and a sleep timer are one tap
/// down, on the pills under it. A fan shows its speeds; a shade, how open it is.
struct LightView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let deviceId: String
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        if let d = home.dev(deviceId) {
            let on = home.isOn(d.id)
            GeometryReader { g in
                let wide = g.size.width >= 700
                ScrollView {
                    Group {
                        switch d.domain {
                        case "fan": FanControls(device: d)
                        case "cover": ShadeControls(device: d, wide: wide)
                        default: LampControls(device: d, wide: wide)
                        }
                    }
                    .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 40)
                    .frame(maxWidth: wide ? 760 : 520).frame(maxWidth: .infinity)
                    .frame(minHeight: wide ? g.size.height : nil)
                }
                .scrollIndicators(.hidden)
            }
            .pushedSheet(d.name)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button(home.isPinned("d:\(d.id)") ? "Remove from favorites" : "Add to favorites", systemImage: "star") { home.togglePin("d:\(d.id)") }
                        Button("Rename", systemImage: "pencil") { newName = d.name; renaming = true }
                        RoomMoveMenu(deviceId: d.id) { Label("Move to room", systemImage: "arrow.right.square") }
                        Button("About this \(d.domain == "fan" ? "fan" : d.domain == "cover" ? "shade" : "light")", systemImage: "info.circle") { router.open(.deviceInfo(d.id)) }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("More").tint(.white)
                    if d.domain != "cover" && !d.isDimmer {
                        Button { home.toggleLight(d.id) } label: { Image(systemName: on ? "power.circle.fill" : "power") }
                            .accessibilityLabel(on ? "Turn off" : "Turn on").tint(.white)
                    }
                }
            }
            .alert("Rename", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Save") { home.renameDevice(d.id, newName) }
                Button("Use the bridge's name") { home.renameDevice(d.id, "") }
                Button("Cancel", role: .cancel) {}
            }
        } else {
            ContentUnavailableView("This light is gone", systemImage: "lightbulb.slash", description: Text("It was removed or hidden."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .pushedSheet("")
        }
    }
}

/// The big number at the top of a control page
struct BigValue: View {
    let value: String
    let caption: String
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 56, weight: .bold)).foregroundStyle(Theme.text1)
                .contentTransition(.numericText()).animation(.snappy, value: value)
            Text(caption).font(.body).foregroundStyle(Theme.text3)
        }
    }
}

struct LampControls: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    let device: Device
    var wide = false
    @State private var sheet: Extra?

    enum Extra: String, Identifiable { case white, color, effects, timer; var id: String { rawValue } }

    var body: some View {
        let on = home.isOn(device.id)
        let level = home.level(device.id)
        // on a wide page the dial stands on the left, the whites and the pills to its right
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 56)) : AnyLayout(VStackLayout(spacing: 28))
        let dial = LevelDial(value: level, on: on, tint: home.tint(device.id).staged, caption: home.roomName(home.roomId(of: device)),
                             onChange: { home.setLevel(device.id, $0) }, onPower: { home.toggleLight(device.id) })
            .frame(maxWidth: 320)
        layout {
          if wide && device.isDimmer { dial.frame(width: 320) }
          VStack(spacing: 24) {
            if device.isDimmer {
                if !wide { dial.padding(.top, 4) }
            } else {
                BigValue(value: on ? "On" : "Off", caption: home.roomName(home.roomId(of: device)))
                Button { home.toggleLight(device.id) } label: {
                    Image(systemName: "power").font(.system(size: 54, weight: .bold)).foregroundStyle(on ? home.tint(device.id).ink : Theme.text3)
                        .frame(width: 172, height: 172)
                }
                .buttonStyle(KeyStyle(shape: Circle(), lit: on, litFill: AnyShapeStyle(home.tint(device.id)), glow: home.tint(device.id).isPale ? Color(hex: 0x8A6A2A) : home.tint(device.id)))
                .padding(.vertical, 40)
            }
            if device.ct {
                // the lamp's white follows the sun by itself: cool at midday, warm in the evening
                let following = home.isFollowing(device.id)
                Button { home.setFollow([device.id], !following); Haptics.play("success") } label: {
                    HStack(spacing: 12) {
                        Image(systemName: following ? "sun.max.fill" : "sun.max").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(following ? stage.accent : Theme.text3)
                            .frame(width: 40, height: 40).background(following ? stage.soft : Theme.inset, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Follow the day").font(.body.weight(.semibold)).foregroundStyle(Theme.text1)
                            Text(following ? "Its white follows the sun" : "Cool at midday, warm in the evening").font(.footnote).foregroundStyle(Theme.text3)
                        }
                        Spacer(minLength: 8)
                        TileSwitch(on: following, ink: stage.accent) { home.setFollow([device.id], !following); Haptics.play("success") }.frame(height: 28)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
                WhitePresets(kelvin: on && !following ? home.states[device.id]?.kelvin : nil) { home.setColor(device.id, kelvin: $0) }
            }
            // the looks a lamp has, then its timer; four of them stand two by two
            let many = device.ct && device.color && !device.effects.isEmpty
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: many ? 2 : [device.ct, device.color, !device.effects.isEmpty].filter { $0 }.count + 1), spacing: 10) {
                if device.ct { PillButton(title: "Whites", symbol: "sun.max") { sheet = .white } }
                if device.color { PillButton(title: device.segments > 1 ? "Colors" : "Color", symbol: "paintpalette") { sheet = .color } }
                if !device.effects.isEmpty { PillButton(title: "Effects", symbol: "sparkles", prominent: home.states[device.id]?.effect != nil && on) { sheet = .effects } }
                TimerPill(device: device) { sheet = .timer }
            }
          }
          .frame(maxWidth: wide ? 360 : nil)
        }
        .sheet(item: $sheet) { which in
            VStack(alignment: .leading, spacing: 18) {
                switch which {
                case .white: WhiteControls(device: device)
                case .color: ColorControls(ids: [device.id])
                case .effects: EffectControls(device: device)
                case .timer: SleepTimerControls(device: device)
                }
                Spacer(minLength: 0)
            }
            .padding(24).padding(.top, 8)
            .presentationDetents([.height(which == .color ? (device.segments > 1 ? 520 : 440) : which == .white ? 370 : which == .effects ? 366 : 260)])
            .presentationDragIndicator(.visible)
            .presentationBackground(stage.sheet)
            .presentationCornerRadius(Theme.sheetRadius)
        }
    }
}

/// The timer pill: says "Timer", or counts down while one is running
struct TimerPill: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    var action: () -> Void
    var body: some View {
        if let ends = home.timerOn(device: device.id), ends > Date() {
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                    Text(timerInterval: Date()...ends, countsDown: true).monospacedDigit()
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(KeyStyle(shape: Capsule(), lit: true))
        } else {
            PillButton(title: "Timer", symbol: "moon.zzz", action: action)
        }
    }
}

struct WhiteControls: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    @State private var picked: Int?
    var body: some View {
        let on = home.isOn(device.id)
        let k = picked ?? home.states[device.id]?.kelvin
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("White").sectionTitle()
            Spacer()
            if let k {
                Circle().fill(Color(kelvin: k)).frame(width: 12, height: 12).overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                Text(Whites.name(k)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
                Text(verbatim: "\(k)K").font(.subheadline).foregroundStyle(Theme.text3).monospacedDigit()
            }
        }
        SkyWhite(kelvin: k, lit: on, outside: Whites.now(sunrise: home.sun["sunrise"].string, sunset: home.sun["sunset"].string)) { kk in
            picked = kk; home.setColor(device.id, kelvin: kk)
        }
        GlassGroup {
            HStack(spacing: 6) {
                ForEach(Whites.named, id: \.kelvin) { n in
                    let sel = !home.isFollowing(device.id) && (k.map { abs($0 - n.kelvin) <= 60 } ?? false)
                    let fill = Color(kelvin: n.kelvin)
                    Button { picked = n.kelvin; home.setColor(device.id, kelvin: n.kelvin); Haptics.play("selection") } label: {
                        Text(n.name).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(sel ? fill.ink : Theme.text1)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(Pressable())
                    .glassed(Capsule(), tint: sel ? fill : nil, or: sel ? AnyShapeStyle(fill) : AnyShapeStyle(Theme.surface))
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: k)
        .onChange(of: home.states[device.id]?.kelvin) { _, _ in picked = nil }
    }
}

struct ColorControls: View {
    @Environment(HomeStore.self) private var home
    /// one lamp, or a room's lamps taking a color together
    let ids: [String]
    @State private var picked: String?
    @State private var blend = false
    @Namespace private var mode
    var body: some View {
        let hex = picked ?? ids.first { home.isOn($0) && home.states[$0]?.hex != nil }.flatMap { home.states[$0]?.hex }
        // a gradient light among them takes several colors along itself
        let canBlend = ids.contains { (home.dev($0)?.segments ?? 1) > 1 }
        if canBlend {
            GlassGroup {
                HStack(spacing: 0) {
                    ForEach([false, true], id: \.self) { b in
                        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { blend = b }; Haptics.play("selection") } label: {
                            Text(b ? "Gradient" : "One color").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background { if blend == b { Capsule().fill(Theme.surface).shadow(color: .black.opacity(0.08), radius: 4, y: 1).matchedGeometryEffect(id: "mode", in: mode) } }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(Pressable()).accessibilityAddTraits(blend == b ? .isSelected : [])
                    }
                }
                .padding(4)
                .glassed(Capsule(), tint: hex.flatMap { Color(hexString: $0) }?.opacity(0.3), interactive: false, or: Theme.inset)
            }
            .onAppear { blend = ids.contains { home.states[$0]?.gradient != nil } }
        }
        if canBlend && blend {
            GradientEditor(start: ids.compactMap { home.states[$0]?.gradient }.first ?? [hex ?? "#FF8A3D", "#F06BD2", "#4C8DFF"]) { home.setGradient(ids, $0) }
        } else {
            single(hex)
        }
    }

    @ViewBuilder private func single(_ hex: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Color").sectionTitle()
            Spacer()
            if let hex {
                Circle().fill(Color(hexString: hex) ?? .white).frame(width: 12, height: 12)
                Text(LampColors.name(hex)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
                Text(hex.uppercased()).font(.subheadline).foregroundStyle(Theme.text3).monospaced()
            }
        }
        ColorWheel(hex: hex) { h in picked = h; home.setColor(ids, hex: h) }
            .frame(maxWidth: .infinity).padding(.vertical, 6)
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(LampColors.all, id: \.hex) { c in
                    let sel = LampColors.same(hex, c.hex)
                    Button { picked = c.hex; home.setColor(ids, hex: c.hex); Haptics.play("selection") } label: {
                        Circle().fill(Color(hexString: c.hex) ?? .white).frame(width: 36, height: 36)
                            .padding(4)
                            .overlay(Circle().strokeBorder(Color(hexString: c.hex) ?? .white, lineWidth: sel ? 2.5 : 0))
                            .scaleEffect(sel ? 1.06 : 1).animation(.spring(response: 0.3, dampingFraction: 0.6), value: sel)
                    }
                    .buttonStyle(.plain).accessibilityLabel(c.name).accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            .padding(.horizontal, 2).padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .onChange(of: ids.first.flatMap { home.states[$0]?.hex }) { _, _ in picked = nil }
    }
}

struct SleepTimerControls: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    let device: Device
    var body: some View {
        let on = home.isOn(device.id)
        HStack {
            Text("Turn off in").sectionTitle()
            Spacer()
            if let ends = home.timerOn(device: device.id), ends > Date() {
                Text(timerInterval: Date()...ends, countsDown: true).monospacedDigit().font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
            }
        }
        if let ends = home.timerOn(device: device.id), ends > Date() {
            HStack(spacing: 10) {
                PillButton(title: "Add 15 min", symbol: "plus") { home.startTimer("d:\(device.id)", minutes: max(1, Int(ends.timeIntervalSinceNow / 60) + 15)) }
                PillButton(title: "Cancel timer", symbol: "xmark") { home.cancelTimer("d:\(device.id)"); dismiss() }
            }
        } else {
            HStack(spacing: 8) {
                ForEach([15, 30, 60, 90], id: \.self) { m in
                    Button { home.startTimer("d:\(device.id)", minutes: m); Haptics.play("success"); dismiss() } label: {
                        Text(m == 60 ? "1 hr" : "\(m) min").font(.subheadline.weight(.semibold)).foregroundStyle(on ? Theme.text1 : Theme.text4)
                            .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(KeyStyle(shape: Capsule()))
                    .disabled(!on)
                }
            }
            if !on { Text("Turn it on to start a timer.").font(.footnote).foregroundStyle(Theme.text3) }
        }
    }
}

struct FanControls: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    var body: some View {
        let cur = FanSpeed(rawValue: home.states[device.id]?.fanSpeed ?? "Off") ?? .off
        VStack(spacing: 28) {
            BigValue(value: cur == .off ? "Off" : cur.label, caption: "Fan speed")
            VStack(spacing: 10) {
                ForEach(FanSpeed.allCases.reversed(), id: \.self) { s in
                    Button { home.setFan(device.id, s) } label: {
                        HStack {
                            Image(systemName: s == .off ? "fan.slash" : "fan")
                            Text(s == .off ? "Off" : s.label).font(.body.weight(.semibold))
                            Spacer()
                            if cur == s { Image(systemName: "checkmark").font(.body.weight(.bold)) }
                        }
                        .foregroundStyle(cur == s ? Color.white : Theme.text1)
                        .padding(.horizontal, 22).frame(height: 58)
                    }
                    .buttonStyle(KeyStyle(shape: Capsule(), lit: cur == s))
                }
            }
        }
    }
}

struct ShadeControls: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    var wide = false
    var body: some View {
        let l = home.level(device.id)
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 56)) : AnyLayout(VStackLayout(spacing: 28))
        layout {
          if wide { LevelSlider(value: l, vertical: true, onChange: { home.setLevel(device.id, $0) }).frame(width: 172, height: 340) }
          VStack(spacing: 28) {
            BigValue(value: l == 0 ? "Closed" : l >= 100 ? "Open" : "\(l)%", caption: l == 0 || l >= 100 ? "Shade" : "Open")
            if !wide { LevelSlider(value: l, vertical: true, onChange: { home.setLevel(device.id, $0) }).frame(width: 172, height: 340) }
            HStack(spacing: 10) {
                PillButton(title: "Open", symbol: "arrow.up") { home.shade(device.id, "raise") }
                PillButton(title: "Stop", symbol: "stop.fill") { home.shade(device.id, "stop") }
                PillButton(title: "Close", symbol: "arrow.down") { home.shade(device.id, "lower") }
            }
          }
          .frame(maxWidth: wide ? 360 : nil)
        }
    }
}

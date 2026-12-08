import SwiftUI

/// A light's own page: how bright, on a dial. Under it, the one line that says what kind of light it is giving and
/// the looks reached for most. Everything else about its look is in the sheet behind that line. A switch is one
/// large key, a fan a lever, a shade a window.
struct LightView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    let deviceId: String
    @State private var renaming = false
    @State private var newName = ""
    @State private var sheet: Extra?

    enum Extra: String, Identifiable { case look, timer; var id: String { rawValue } }

    var body: some View {
        if let d = home.dev(deviceId) {
            let fav = home.isPinned("d:\(d.id)")
            ScrollView {
                VStack(spacing: 22) {
                    switch d.domain {
                    case "fan": FanLever(device: d) { sheet = .timer }
                    case "cover": ShadeWindow(device: d)
                    default: lamp(d)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 32)
                .frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .pushedSheet(d.name)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(fav ? "Remove from Favorites" : "Add to Favorites", systemImage: fav ? "star.slash" : "star") { home.togglePin("d:\(d.id)") }
                        Button("Rename", systemImage: "pencil") { newName = d.name; renaming = true }
                        RoomMoveMenu(deviceId: d.id) { Label("Move to", systemImage: "arrow.right.square") }
                        Button("Device settings", systemImage: "slider.horizontal.3") { router.open(.deviceInfo(d.id)) }
                    } label: { BarIcon("ellipsis") }
                    .accessibilityLabel("More")
                }
            }
            .sheet(item: $sheet) { which in
                Group {
                    switch which {
                    case .look: LookSheet(ids: [d.id])
                    case .timer: TimerSheet(target: "d:\(d.id)", name: d.name)
                    }
                }
                .environment(\.stage, stage)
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

    @ViewBuilder private func lamp(_ d: Device) -> some View {
        let on = home.isOn(d.id)
        let tint = home.tint(d.id).staged
        if d.isDimmer {
            // the dial steps back while the look sheet is up, so the light it describes stays in view above it
            LevelDial(value: home.level(d.id), on: on, tint: tint, onChange: { home.setLevel(d.id, $0) }, onPower: { home.toggleLight(d.id) })
                .frame(maxWidth: sheet == .look ? 200 : 300)
                .animation(.spring(response: 0.34, dampingFraction: 0.74), value: sheet)
        } else {
            VStack(spacing: 18) {
                Text(on ? "On" : "Off").font(.system(size: 56, weight: .bold, design: .rounded)).foregroundStyle(Theme.text1).contentTransition(.opacity)
                Button { home.toggleLight(d.id) } label: {
                    Image(systemName: "power").font(.system(size: 54, weight: .bold)).foregroundStyle(on ? tint.ink : tint.deepened.opacity(0.55))
                        .frame(width: 172, height: 172)
                }
                .buttonStyle(KeyStyle(shape: Circle(), lit: on, litFill: AnyShapeStyle(tint), glow: tint.deepened))
                .accessibilityLabel(on ? "Turn off" : "Turn on")
            }
            .padding(.vertical, 24)
        }
        Text(home.roomName(home.roomId(of: d))).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text3).padding(.top, -10)
        if d.hasLooks {
            let look = home.look(d.id)
            LookStrip(look: look, lit: on, text: on ? nil : home.comesOnText(look)) { sheet = .look }
            QuickLooks(ids: [d.id])
        }
        TimerRow(target: "d:\(d.id)", ends: home.timerOn(device: d.id)) { sheet = .timer }
    }
}

/// "Turn off in…", or the time left while a timer runs
struct TimerRow: View {
    @Environment(\.stage) private var stage
    let target: String
    let ends: Date?
    var action: () -> Void
    var body: some View {
        let running = ends.map { $0 > Date() } ?? false
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "timer").font(.system(size: 15, weight: .semibold)).foregroundStyle(running ? stage.accent.ink : stage.accent)
                    .frame(width: 30, height: 30).background(running ? stage.accent : stage.accent.opacity(0.12), in: Circle())
                if let ends, running {
                    (Text("Off in ") + Text(timerInterval: Date()...ends, countsDown: true)).monospacedDigit()
                } else {
                    Text("Turn off in…")
                }
                Spacer(minLength: 6)
                Chevron()
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1)
            .padding(.leading, 12).padding(.trailing, 18).frame(minHeight: 54)
            .contentShape(Capsule())
        }
        .buttonStyle(KeyStyle(shape: Capsule()))
    }
}

/// A fan's speeds as a lever: slide the handle up through the stops, or tap one
struct FanLever: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    let device: Device
    var onTimer: () -> Void = {}
    @State private var drag: Int?
    private let speeds = FanSpeed.allCases     // off at the bottom, high at the top

    var body: some View {
        let cur = FanSpeed(rawValue: home.states[device.id]?.fanSpeed ?? "Off") ?? .off
        let idx = drag ?? (speeds.firstIndex(of: cur) ?? 0)
        let tint = stage.accent
        VStack(spacing: 22) {
            VStack(spacing: 4) {
                Text(speeds[idx].label).font(.system(size: 48, weight: .bold, design: .rounded)).foregroundStyle(Theme.text1).contentTransition(.opacity).animation(.snappy, value: idx)
                Text(home.roomName(home.roomId(of: device))).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text3)
            }
            GeometryReader { g in
                let h = g.size.height, n = speeds.count
                let stepH = h / CGFloat(n)
                let shape = RoundedRectangle(cornerRadius: 40, style: .continuous)
                ZStack(alignment: .bottom) {
                    shape.fill(tint.mixed(with: .white, 0.78))
                    Rectangle().fill(tint).frame(height: stepH * CGFloat(idx + 1)).opacity(idx == 0 ? 0 : 1)
                    VStack(spacing: 0) {
                        ForEach(Array(speeds.enumerated().reversed()), id: \.offset) { i, s in
                            HStack {
                                Text(s.label).font(.subheadline.weight(.semibold))
                                Spacer()
                                if i == idx { Capsule().fill(i == 0 ? Theme.text3 : tint.ink).frame(width: 34, height: 5) }
                            }
                            .foregroundStyle(i <= idx && idx > 0 ? tint.ink : Theme.text2)
                            .padding(.horizontal, 24).frame(height: stepH)
                            .contentShape(Rectangle())
                            .onTapGesture { home.setFan(device.id, s) }
                        }
                    }
                }
                .clipShape(shape)
                .contentShape(shape)
                .gesture(DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        let i = max(0, min(n - 1, Int((h - v.location.y) / stepH)))
                        if i != drag { drag = i; Haptics.play("selection") }
                    }
                    .onEnded { _ in
                        if let i = drag { home.setFan(device.id, speeds[i]) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { drag = nil }
                    })
                .animation(.spring(response: 0.3, dampingFraction: 0.75), value: idx)
            }
            .frame(width: 220, height: 330)
            .shadow(color: Color(hex: 0x1B2A4A).opacity(0.08), radius: 14, y: 6)
            TimerRow(target: "d:\(device.id)", ends: home.timerOn(device: device.id)) { onTimer() }
                .opacity(cur == .off ? 0.5 : 1).disabled(cur == .off)
        }
        .accessibilityElement(children: .contain)
    }
}

/// A shade as a window: pull the shade's edge down or push it up, and let go where you want it
struct ShadeWindow: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    let device: Device
    @State private var drag: Int?

    var body: some View {
        let level = drag ?? home.level(device.id)
        VStack(spacing: 22) {
            VStack(spacing: 4) {
                Text(level == 0 ? "Closed" : level >= 100 ? "Open" : "\(level)% open").font(.system(size: 48, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Theme.text1).contentTransition(.numericText()).animation(.snappy, value: level)
                Text(home.roomName(home.roomId(of: device))).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text3)
            }
            GeometryReader { g in
                let h = g.size.height
                let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
                let cover = h * CGFloat(100 - level) / 100
                ZStack(alignment: .top) {
                    // the day outside
                    LinearGradient(colors: [Color(hex: 0x8FC7FF), Color(hex: 0xD9EEFF), Color(hex: 0xFFF3D6)], startPoint: .top, endPoint: .bottom)
                    Rectangle().fill(Color.white.opacity(0.5)).frame(width: 4)
                    Rectangle().fill(Color.white.opacity(0.5)).frame(height: 4).frame(maxHeight: .infinity, alignment: .center)
                    // the shade itself
                    Rectangle().fill(LinearGradient(colors: [Color(hex: 0xF4F1EA), Color(hex: 0xE6E1D6)], startPoint: .top, endPoint: .bottom))
                        .frame(height: max(14, cover))
                        .overlay(alignment: .bottom) {
                            Capsule().fill(Color(hex: 0x9A9488)).frame(width: 64, height: 6).padding(.bottom, 5)
                        }
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white, lineWidth: 6))
                .contentShape(shape)
                .gesture(DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        let n = max(0, min(100, Int((100 - v.location.y / h * 100).rounded())))
                        let snapped = n < 4 ? 0 : n > 96 ? 100 : n
                        if snapped != drag { if snapped / 10 != (drag ?? -1) / 10 { Haptics.tick(snapped) }; drag = snapped }
                    }
                    .onEnded { _ in
                        if let n = drag { home.setLevel(device.id, n) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { drag = nil }
                    })
                .animation(drag == nil ? .spring(response: 0.4, dampingFraction: 0.85) : nil, value: level)
            }
            .frame(width: 230, height: 300)
            .shadow(color: Color(hex: 0x1B2A4A).opacity(0.12), radius: 14, y: 6)
            .accessibilityElement()
            .accessibilityLabel("Shade").accessibilityValue(level == 0 ? "Closed" : level >= 100 ? "Open" : "\(level)% open")
            .accessibilityAdjustableAction { dir in home.setLevel(device.id, max(0, min(100, home.level(device.id) + (dir == .increment ? 10 : -10)))) }
            HStack(spacing: 10) {
                PillButton(title: "Open", symbol: "arrow.up") { home.shade(device.id, "raise") }
                PillButton(title: "Stop", symbol: "stop.fill") { home.shade(device.id, "stop") }
                PillButton(title: "Close", symbol: "arrow.down") { home.shade(device.id, "lower") }
            }
        }
    }
}

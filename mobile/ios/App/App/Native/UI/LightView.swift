import SwiftUI

/// A light's own page: On and Off, its brightness as one tall bar, its white and colour (a Hue lamp), a fan's
/// speeds, a shade's open and close, and a sleep timer.
struct LightView: View {
    @Environment(HomeStore.self) private var home
    let deviceId: String
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        if let d = home.dev(deviceId) {
            let on = home.isOn(d.id)
            let st = home.states[d.id]
            ScrollView {
                VStack(spacing: 24) {
                    hero(d, on: on, st: st)
                    switch d.domain {
                    case "fan": FanControls(device: d)
                    case "cover": ShadeControls(device: d)
                    default: LampControls(device: d)
                    }
                    if d.domain != "cover" { SleepTimerCard(device: d) }
                    if d.isHue || d.isNanoleaf || d.domain == "light" || d.domain == "switch" {
                        Text(d.bridgeName != d.name ? "\(d.bridgeName) in the bridge · \(kindName(d))" : kindName(d))
                            .font(.footnote).foregroundStyle(Theme.text4)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 32)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(alignment: .top) {
                RadialGradient(colors: [Theme.glow(level: home.level(d.id), kelvin: st?.kelvin, hex: st?.hex).opacity(on ? 0.16 + Double(home.level(d.id)) / 400 : 0), .clear],
                               center: .top, startRadius: 4, endRadius: 380)
                    .frame(height: 420).ignoresSafeArea().animation(.easeInOut(duration: 0.4), value: home.level(d.id))
            }
            .background(Theme.bg)
            .navigationTitle(d.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(home.isPinned("d:\(d.id)") ? "Unpin from Home" : "Pin to Home", systemImage: "pin") { home.togglePin("d:\(d.id)") }
                        Button("Rename", systemImage: "pencil") { newName = d.name; renaming = true }
                    } label: { Image(systemName: "ellipsis.circle") }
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
                .background(Theme.bg)
        }
    }

    private func kindName(_ d: Device) -> String {
        if d.isHue { return "Philips Hue" }
        if d.isNanoleaf { return "Nanoleaf" }
        return Pico.modelNames[d.type] ?? d.type.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
    }

    private func hero(_ d: Device, on: Bool, st: LightState?) -> some View {
        VStack(spacing: 10) {
            ArtImage(name: d.art(kind: home.lightKind(d.id)))
                .foregroundStyle(on ? Theme.glow(level: home.level(d.id), kelvin: st?.kelvin, hex: st?.hex) : Theme.text3)
                .frame(width: 96, height: 96)
                .shadow(color: on ? Theme.copper.opacity(0.5) : .clear, radius: 24)
                .padding(.top, 8)
            Text(home.roomName(home.roomId(of: d))).font(.subheadline).foregroundStyle(Theme.text3)
            Text(d.name).font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.text1).multilineTextAlignment(.center)
        }
    }
}

struct LampControls: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    @State private var kelvin: Double = 2700
    @State private var color: Color = Theme.copper

    var body: some View {
        let on = home.isOn(device.id)
        let st = home.states[device.id]
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                PillButton(title: "On", symbol: "lightbulb.fill", prominent: on) { if !on { home.toggleLight(device.id) } }
                PillButton(title: "Off", symbol: "power") { if on { home.toggleLight(device.id) } }
            }
            if device.isDimmer {
                HStack(alignment: .center, spacing: 22) {
                    LevelSlider(value: home.level(device.id), vertical: true, tint: AnyShapeStyle(LinearGradient(colors: [Theme.copper, Theme.glow(level: 100, kelvin: st?.kelvin, hex: st?.hex)], startPoint: .bottom, endPoint: .top)),
                                onChange: { home.setLevel(device.id, $0) })
                        .frame(width: 112, height: 300)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(home.level(device.id))%").font(.system(size: 48, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text1)
                            .contentTransition(.numericText()).animation(.snappy, value: home.level(device.id))
                        Text(on ? "Brightness" : "Off").foregroundStyle(Theme.text3)
                        HStack(spacing: 8) {
                            ForEach([10, 50, 100], id: \.self) { v in
                                Button { Haptics.play("selection"); home.setLevel(device.id, v) } label: {
                                    Text("\(v)%").font(.footnote.weight(.semibold)).foregroundStyle(home.level(device.id) == v && on ? Theme.tileOnInk : Theme.text1)
                                        .frame(width: 52, height: 36)
                                }
                                    .buttonStyle(KeyStyle(shape: Capsule(), lit: home.level(device.id) == v && on, depth: 0.5))
                            }
                        }
                        .padding(.top, 8)
                    }
                    Spacer(minLength: 0)
                }
            }
            if device.ct {
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text("White").sectionTitle(); Spacer(); Text("\(Int(kelvin))K").font(.footnote).foregroundStyle(Theme.text3) }
                    Slider(value: $kelvin, in: 2200...6500, step: 100) { editing in if !editing { home.setColor(device.id, kelvin: Int(kelvin)) } }
                        .tint(Color(kelvin: Int(kelvin)))
                    HStack(spacing: 8) {
                        ForEach([("Candle", 2200), ("Warm", 2700), ("Soft", 3500), ("Day", 5000), ("Cool", 6500)], id: \.1) { name, k in
                            Button { kelvin = Double(k); home.setColor(device.id, kelvin: k); Haptics.play("selection") } label: {
                                VStack(spacing: 4) {
                                    Circle().fill(Color(kelvin: k)).frame(width: 28, height: 28)
                                        .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.6), .clear], startPoint: .top, endPoint: .center)).padding(3))
                                        .overlay(Circle().strokeBorder(.white, lineWidth: abs(Int(kelvin) - k) < 100 ? 2.5 : 0))
                                        .shadow(color: Color(kelvin: k).opacity(0.5), radius: abs(Int(kelvin) - k) < 100 ? 8 : 2)
                                        .scaleEffect(abs(Int(kelvin) - k) < 100 ? 1.12 : 1)
                                        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: kelvin)
                                    Text(name).font(.caption2).foregroundStyle(Theme.text3)
                                }
                            }.buttonStyle(.plain).frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(16).card(18)
                .onAppear { if let k = st?.kelvin { kelvin = Double(k) } }
            }
            if device.color {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Colour").sectionTitle()
                        Spacer()
                        ColorPicker("", selection: $color, supportsOpacity: false).labelsHidden()
                            .onChange(of: color) { _, c in home.setColor(device.id, hex: c.hexString) }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                        ForEach(["#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#30b0c7", "#007aff", "#5856d6", "#af52de", "#ff2d55", "#ff6b9a", "#ffd6a5"], id: \.self) { h in
                            Button { home.setColor(device.id, hex: h); Haptics.play("selection") } label: {
                                // little glass lenses, lit in their colour
                                Circle().fill(Color(hexString: h)!).frame(height: 36)
                                    .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.55), .clear], startPoint: .top, endPoint: .center)).padding(4))
                                    .overlay(Circle().strokeBorder(.white, lineWidth: st?.hex == h ? 3 : 0))
                                    .shadow(color: Color(hexString: h)!.opacity(st?.hex == h ? 0.8 : 0.3), radius: st?.hex == h ? 10 : 3)
                                    .scaleEffect(st?.hex == h ? 1.08 : 1)
                                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: st?.hex)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                .padding(16).card(18)
            }
        }
    }
}

struct FanControls: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    var body: some View {
        let cur = FanSpeed(rawValue: home.states[device.id]?.fanSpeed ?? "Off") ?? .off
        VStack(spacing: 10) {
            ForEach(FanSpeed.allCases.reversed(), id: \.self) { s in
                Button { home.setFan(device.id, s) } label: {
                    HStack {
                        Image(systemName: s == .off ? "fan.slash" : "fan").foregroundStyle(cur == s ? Theme.tileOnInk : Theme.text2)
                        Text(s == .off ? "Off" : s.label).font(.body.weight(.semibold)).foregroundStyle(cur == s ? Theme.tileOnInk : Theme.text1)
                        Spacer()
                        if cur == s { Image(systemName: "checkmark").foregroundStyle(Theme.tileOnInk) }
                    }
                    .padding(.horizontal, 18).frame(height: 54)
                }
                .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 16, style: .continuous), lit: cur == s, depth: 0.7))
            }
        }
    }
}

struct ShadeControls: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    var body: some View {
        VStack(spacing: 14) {
            Text(home.level(device.id) == 0 ? "Closed" : home.level(device.id) >= 100 ? "Open" : "\(home.level(device.id))% open")
                .font(.title2.weight(.semibold)).foregroundStyle(Theme.text1)
            HStack(spacing: 12) {
                PillButton(title: "Open", symbol: "arrow.up") { home.shade(device.id, "raise") }
                PillButton(title: "Stop", symbol: "stop.fill") { home.shade(device.id, "stop") }
                PillButton(title: "Close", symbol: "arrow.down") { home.shade(device.id, "lower") }
            }
            LevelSlider(value: home.level(device.id), onChange: { home.setLevel(device.id, $0) })
        }
    }
}

struct SleepTimerCard: View {
    @Environment(HomeStore.self) private var home
    let device: Device
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Sleep timer", systemImage: "moon.zzz").font(.body.weight(.semibold)).foregroundStyle(Theme.text1)
                Spacer()
                if let ends = home.timerOn(device: device.id), ends > Date() {
                    Text(timerInterval: Date()...ends, countsDown: true).monospacedDigit().foregroundStyle(Theme.copperHi)
                }
            }
            if let ends = home.timerOn(device: device.id), ends > Date() {
                HStack(spacing: 10) {
                    PillButton(title: "Add 15 min", symbol: "plus") { home.startTimer("d:\(device.id)", minutes: max(1, Int(ends.timeIntervalSinceNow / 60) + 15)) }
                    PillButton(title: "Cancel", symbol: "xmark") { home.cancelTimer("d:\(device.id)") }
                }
            } else {
                HStack(spacing: 8) {
                    ForEach([15, 30, 60, 90], id: \.self) { m in
                        Button { home.startTimer("d:\(device.id)", minutes: m) } label: {
                            Text(m == 60 ? "1 hr" : "\(m) min").font(.subheadline.weight(.semibold)).foregroundStyle(home.isOn(device.id) ? Theme.text1 : Theme.text4)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                            .buttonStyle(KeyStyle(shape: Capsule(), depth: 0.5))
                            .disabled(!home.isOn(device.id))
                    }
                }
                if !home.isOn(device.id) { Text("Turn it on to start a timer.").font(.footnote).foregroundStyle(Theme.text3) }
            }
        }
        .padding(16).card(18)
    }
}

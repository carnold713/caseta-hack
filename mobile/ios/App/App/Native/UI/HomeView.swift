import SwiftUI

/// Home: the whole house, what is pinned, the rooms, the scenes, and what is coming up.
struct HomeView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                PageHeader(title: home.homeName, eyebrow: greeting) {
                    HStack(spacing: 10) {
                        ConnDot()
                        CircleIconButton(symbol: "moon.stars", label: "Nightstand") { router.nightstand = true }
                    }
                }
                if !home.ready {
                    ProgressView().tint(Theme.text3).frame(maxWidth: .infinity).padding(.top, 60)
                } else {
                    HouseStage(compact: false)
                    TimersStrip()
                    PinnedSection()
                    RoomsStrip()
                    ScenesStrip()
                    UpNext()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { HouseGlow() }
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { home.connect(); try? await Task.sleep(for: .milliseconds(700)) }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 5 ? "Good night" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
    }
}

/// The house's own light: one soft glow from the top of the screen in the colour of what is on.
struct HouseGlow: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        let lvl = home.houseLevel, on = !home.litLights.isEmpty
        RadialGradient(colors: [Theme.copper.opacity(on ? 0.12 + Double(lvl) / 600 : 0), .clear], center: .top, startRadius: 10, endRadius: 420)
            .frame(height: 460)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.6), value: lvl)
            .allowsHitTesting(false)
    }
}

/// The whole house: how many lights are on, one bar for all of them, All off and All on, and Goodnight (held).
struct HouseStage: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var compact: Bool
    @State private var start: [String: Int] = [:]
    @State private var held = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            Text("Whole house").sectionTitle()
            Text(home.houseSummary)
                .font(.system(size: compact ? 28 : 36, weight: .semibold)).foregroundStyle(Theme.text1)
                .contentTransition(.numericText())
                .animation(.snappy, value: home.houseSummary)
            LevelSlider(value: home.houseLevel, height: compact ? 52 : 60, onBegin: {
                start = Dictionary(uniqueKeysWithValues: home.houseLevelTargets.map { ($0, home.level($0)) })
            }, onChange: { v in
                home.setLevels(key: "house", start: start, to: v)
            })
            HStack(spacing: 12) {
                PillButton(title: "All off", symbol: "power") { home.allOff() }
                PillButton(title: home.houseOnLabel, symbol: "lightbulb") { home.allOn() }
            }
            GoodnightButton()
        }
        .padding(compact ? 16 : 20)
        .card()
    }
}

/// Goodnight: hold it, and the house goes out, the shades close and the fans stop; the app goes to the nightstand.
struct GoodnightButton: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var progress: CGFloat = 0
    @State private var holding = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Surface.well).well(Circle())
                Circle().trim(from: 0, to: progress).stroke(Theme.copper, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: "moon.fill").foregroundStyle(holding ? Theme.copperHi : Theme.text2)
                    .shadow(color: holding ? Theme.copper.opacity(0.8) : .clear, radius: 6)
                    .scaleEffect(holding ? 1.15 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.6), value: holding)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text("Goodnight").font(.body.weight(.semibold)).foregroundStyle(Theme.text1)
                Text(holding ? "Keep holding" : "Hold to turn everything off").font(.footnote).foregroundStyle(Theme.text3)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .scaleEffect(holding ? 0.98 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: holding)
        .onLongPressGesture(minimumDuration: 0.9, maximumDistance: 30) {
            home.goodnight()
            withAnimation { progress = 0; holding = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { router.nightstand = true }
        } onPressingChanged: { pressing in
            holding = pressing
            if pressing { Haptics.play("light"); withAnimation(.linear(duration: 0.9)) { progress = 1 } }
            else { withAnimation(.easeOut(duration: 0.2)) { progress = 0 } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { home.goodnight() }
    }
}

struct TimersStrip: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        let ts = home.runningTimers
        if !ts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Sleep timers").sectionTitle()
                ForEach(ts, id: \.key) { t in
                    HStack(spacing: 12) {
                        Image(systemName: "moon.zzz.fill").foregroundStyle(Theme.copper).shadow(color: Theme.copper.opacity(0.6), radius: 5)
                            .frame(width: 36, height: 36).well(Circle(), fill: Theme.inset)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.name.prefix(1).uppercased() + t.name.dropFirst()).foregroundStyle(Theme.text1)
                            Text("Off at \(t.ends.formatted(date: .omitted, time: .shortened))").font(.footnote).foregroundStyle(Theme.text3)
                        }
                        Spacer()
                        Text(timerInterval: Date()...max(Date(), t.ends), countsDown: true).monospacedDigit().foregroundStyle(Theme.copperHi)
                        Button { home.cancelTimer(t.key) } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.text2).frame(width: 32, height: 32) }
                            .buttonStyle(KeyStyle(shape: Circle(), depth: 0.5)).accessibilityLabel("Cancel timer")
                    }
                    .padding(12).card(18)
                }
            }
        }
    }
}

struct PinnedSection: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        let keys = home.favorites
        let rooms = keys.compactMap { k -> Room? in k.hasPrefix("a:") ? home.room(String(k.dropFirst(2))) : nil }
        let lights = keys.compactMap { k -> Device? in k.hasPrefix("d:") ? home.dev(String(k.dropFirst(2))) : nil }.filter { $0.domain != "pico" }
        let scenes = keys.compactMap { k -> Scene? in k.hasPrefix("p:") ? home.scenes.first { $0.id == String(k.dropFirst(2)) } : nil }
        VStack(alignment: .leading, spacing: 12) {
            Text("Pinned").sectionTitle()
            if rooms.isEmpty && lights.isEmpty && scenes.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "pin").foregroundStyle(Theme.text3)
                    Text("Touch and hold a room, a light or a scene to pin it here.").font(.subheadline).foregroundStyle(Theme.text3)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).card(18)
            } else {
                ForEach(rooms) { r in RoomCard(room: r, compact: true) }
                if !lights.isEmpty {
                    LazyVGrid(columns: cols, spacing: 12) { ForEach(lights) { DeviceTile(device: $0) } }
                }
                if !scenes.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(scenes) { p in SceneChip(name: p.name) { home.runScene(p) } }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }
}

struct RoomsStrip: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var body: some View {
        let rooms = home.rooms.filter { !home.roomDevices($0.id).isEmpty }
        if !rooms.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Rooms").sectionTitle()
                    Spacer()
                    Button("See all") { router.go(.rooms) }.font(.subheadline.weight(.medium))
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(rooms) { r in RoomCard(room: r, compact: true).frame(width: 220) }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
                .padding(.horizontal, -20).contentMargins(.horizontal, 20, for: .scrollContent)
            }
        }
    }
}

struct ScenesStrip: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var body: some View {
        let all = home.scenes
        if !all.isEmpty || !home.lutronScenes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Scenes").sectionTitle()
                    Spacer()
                    Button("All scenes") { router.open(.scenes) }.font(.subheadline.weight(.medium))
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(all) { p in SceneChip(name: p.name, showing: p.area.map { home.sceneShowing($0) == p.id } ?? false) { home.runScene(p) } }
                        ForEach(home.lutronScenes) { s in SceneChip(name: s.name, lutron: true) { home.runLutronScene(s) } }
                    }
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -20).contentMargins(.horizontal, 20, for: .scrollContent)
            }
        }
    }
}

/// The next routine due, within the day
struct UpNext: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var body: some View {
        let next = home.routines.filter(\.enabled).compactMap { r in home.nextRun(r.id).map { (r, $0) } }
            .filter { $0.1 > Date() && $0.1 < Date().addingTimeInterval(24 * 3600) }.min { $0.1 < $1.1 }
        if let (r, at) = next {
            Button { router.open(.routine(r.id)) } label: {
                Row(symbol: "clock", title: r.name, sub: "\(at.formatted(date: .omitted, time: .shortened)) · \(home.describe(r.actions))") { Chevron() }
                    .card(18)
            }
            .buttonStyle(Pressable())
        }
    }
}

/// The top half of a half-open iPhone Duo: a display of the house, read from across the room.
struct LaptopDisplay: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            ZStack {
                HouseGlow()
                HStack(alignment: .center, spacing: 28) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ctx.date.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 64, weight: .thin, design: .rounded)).foregroundStyle(Theme.text1)
                            .minimumScaleFactor(0.5).lineLimit(1)
                        Text(home.homeName + " · " + home.houseSummary).font(.title3).foregroundStyle(Theme.text2)
                        if let t = home.runningTimers.first {
                            Label { Text(timerInterval: Date()...max(Date(), t.ends), countsDown: true).monospacedDigit() } icon: { Image(systemName: "moon.zzz.fill") }
                                .foregroundStyle(Theme.copperHi)
                        }
                    }
                    Spacer(minLength: 0)
                    // every room as a column of light: tall and copper when it is bright
                    HStack(alignment: .bottom, spacing: 10) {
                        ForEach(home.rooms.filter { !home.roomLights($0.id).isEmpty }.prefix(8)) { r in
                            let on = home.roomOnCount(r.id) > 0, lv = home.roomLevel(r.id)
                            Button { router.open(.room(r.id)) } label: {
                                VStack(spacing: 6) {
                                    GeometryReader { g in
                                        VStack { Spacer(minLength: 0)
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(on ? AnyShapeStyle(LinearGradient(colors: [Theme.copperHi, Theme.copper], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.clear))
                                                .frame(height: max(10, g.size.height * CGFloat(on ? lv : 0) / 100))
                                                .shadow(color: Theme.copper.opacity(on ? 0.2 + Double(lv) / 250 : 0), radius: 10)
                                                .padding(4)
                                        }
                                    }
                                    .frame(width: 34)
                                    .well(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    Text(r.name).font(.caption2).foregroundStyle(Theme.text3).lineLimit(1).frame(width: 52)
                                }
                            }
                            .buttonStyle(.plain)
                            .animation(.snappy, value: lv)
                        }
                    }
                    .frame(maxHeight: 240)
                }
                .padding(.horizontal, 32).padding(.vertical, 20)
            }
        }
        .background(Theme.bg)
    }
}

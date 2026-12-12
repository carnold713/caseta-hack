import SwiftUI

/// The app's frame, chosen by the screen and how the phone is held:
///  · an iPhone: three tabs along the bottom, and above them a bar that says what is on
///  · iPhone Duo closed: the same
///  · iPhone Duo open like a book: two pages, where you came from on the left and where you are on the right
///  · iPhone Duo half open like a laptop: the top half shows what the page is about, the bottom half controls it
struct RootView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.scenePhase) private var phase
    @State private var router = Router()
    @State private var posture = Posture()

    var body: some View {
        let stage = self.stage
        ZStack {
            stage.fade.ignoresSafeArea()
            if home.signedIn {
                Shell()
            } else {
                SignInView()
            }
        }
        .background(PostureProbe(posture: posture).ignoresSafeArea())
        .environment(router)
        .environment(posture)
        .environment(\.stage, stage)
        .overlay { if home.lull == "night" { GoodnightSweep().transition(.move(edge: .top)) } }
        .animation(.easeInOut(duration: 0.7), value: home.lull == "night")
        .animation(.easeInOut(duration: home.lull != nil ? 0.7 : 0.4), value: stage)
        .preferredColorScheme(.light)
        .tint(Theme.ink)
        .font(.ui(.body))
        .onChange(of: stage.hero && stage.heroInk == .white || stage.dark, initial: true) { _, light in CasetaHostingController.paleStage = !light }
        .onChange(of: phase) { _, p in if p == .active { home.wake() } }
        .onReceive(NotificationCenter.default.publisher(for: .casetaOpenRoute)) { n in
            if let r = n.object as? String { router.openRoute(r) }
        }
        .fullScreenCover(isPresented: Bindable(router).nightstand) { NightstandView() }
        #if DEBUG
        .task { if let r = ProcessInfo.processInfo.environment["CASETA_ROUTE"] { try? await Task.sleep(for: .seconds(1.5)); router.openRoute(r) } }
        #endif
    }
}

extension RootView {
    /// A lit light's own page, and a lit room's, take the colors of the light they show and put them in a hero.
    /// Home takes a wash of whatever is on; Automations a pale blue; everything else a cool gray.
    var stage: Stage {
        guard home.signedIn else { return Stage() }
        let lull = home.lull
        if lull == "night" { return .night }
        if home.conn == .off { return .offline }
        let path = router.paths[router.section] ?? []
        // on the opened Duo the right half shows a room even with nothing pushed
        let last = path.last ?? (router.book && router.section == .home ? router.bookRoom(home).map { Dest.room($0) } : nil)
        if let last {
            if case .light(let id) = last, let d = home.dev(id) {
                if d.isLamp {
                    if lull == "d:\(id)" { return .night }
                    if home.isOn(id) { return Stage(light: home.tint(id), level: home.level(id), hero: true) }
                    return Stage.unlit
                }
                if d.domain == "fan" || d.domain == "cover" { return Stage(light: Theme.blue, level: 100, hero: true) }
                return Stage.unlit
            }
            if case .room(let id) = last {
                if lull == id || lull == "house" { return .night }
                let lit = home.roomLights(id).filter { home.isOn($0.id) }
                if !lit.isEmpty {
                    return Stage(light: home.tint(of: lit.map(\.id)), level: home.roomLevel(id), colors: Self.distinct(lit.map { home.tint($0.id) }), hero: true)
                }
                return Stage.unlit
            }
            if case .scene = last { return Stage(light: Color(hex: 0xFF8C36), hero: true) }
            if router.section == .automations { return Stage(wash: Color(hex: 0xDCE6FB)) }
            return Stage()
        }
        switch router.section {
        case .home:
            if lull == "house" { return .night }
            let lit = home.litLights
            return lit.isEmpty ? Stage() : Stage(light: home.tint(of: lit.map(\.id)), level: home.houseLevel)
        case .scenes:
            let lit = home.litLights
            return lit.isEmpty ? Stage() : Stage(light: home.tint(of: lit.map(\.id)), level: home.houseLevel)
        case .automations: return Stage(wash: Color(hex: 0xDCE6FB))
        }
    }

    /// The colors of a room's lit lights, with near twins dropped, for its mesh
    static func distinct(_ cs: [Color]) -> [Color] {
        var out: [Color] = []
        for c in cs where !out.contains(where: { o in let a = o.rgb, b = c.rgb; return abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b) < 0.18 }) { out.append(c) }
        return out
    }
}

extension Stage {
    /// The home is not answering: the color drains out of the page
    static let offline: Stage = {
        var s = Stage()
        s.sheet = Color(hex: 0xE4E4E6)
        s.color = Color(hex: 0x8A8780)
        return s
    }()
    /// A room or lamp that is off: its hero goes a quiet warm gray
    static let unlit: Stage = {
        var s = Stage()
        s.color = Color(hex: 0xD9D5CF)
        s.sheet = Color(hex: 0xF1EFEC)
        s.heroInk = Theme.text1
        s.hero = true
        return s
    }()
}

extension Notification.Name { static let casetaOpenRoute = Notification.Name("casetaOpenRoute") }

struct Shell: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(Posture.self) private var posture
    @Environment(\.stage) private var stage
    @State private var canopy = Canopy()

    var body: some View {
        @Bindable var router = router
        GeometryReader { g in
            let laptop = isLaptop(g.size)
            let book = !laptop && g.size.width >= 700
            ZStack(alignment: .top) {
                if laptop { SectionTabs { LaptopLayout(section: $0) } }
                else if book { SectionTabs { BookLayout(section: $0) } }
                else {
                    // one canopy behind the tabs and every page: it reshapes and recolors as you move, instead of
                    // each page bringing a top of its own
                    SectionTabs { SectionStack(section: $0) }.environment(\.canopy, canopy)
                }
                ErrorBanner()
            }
            .onChange(of: book, initial: true) { _, b in router.book = b; if !b { router.touchDepth = nil } }
        }
        .task { if !home.ready { home.connect() } }
        .sheet(isPresented: $router.whatsOn) { WhatsOnSheet().environment(\.stage, stage) }
    }

    /// half open with the fold across the screen
    private func isLaptop(_ size: CGSize) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["CASETA_FORCE_MODE"] == "laptop" { return true }
        #endif
        guard let f = posture.horizontalFold else { return false }
        return posture.status == .partlyOpen || f.minY > size.height * 0.25
    }
}

// ================================================================ tabs
/// The three tabs as the system's own. On an iPhone they are the bar along the bottom; on the iPhone Duo the system
/// moves them into its bar down the side. Only the chosen tab's page is built.
struct SectionTabs<Content: View>: View {
    @Environment(Router.self) private var router
    @ViewBuilder var content: (AppSection) -> Content
    var body: some View {
        TabView(selection: Binding(get: { router.section }, set: { router.go($0) })) {
            ForEach(AppSection.tabs) { s in
                Tab(s.title, systemImage: s.symbol, value: s) {
                    if router.section == s { content(s) } else { Color.clear }
                }
            }
        }
        .environment(\.symbolVariants, .none)
    }
}

/// One tab with its own stack of pages, and the bar of what is on resting above the tab bar
struct SectionStack: View {
    @Environment(Router.self) private var router
    @Environment(\.canopy) private var canopy
    let section: AppSection
    /// with no tab bar below it, the bar takes a strip of its own under the page instead of floating over it
    var docked = false
    var body: some View {
        let stack = NavigationStack(path: router.path(section)) {
            SectionRoot(section: section)
                .navigationDestination(for: Dest.self) { DestView(dest: $0) }
        }
        if docked { VStack(spacing: 0) { stack; DockedNowBar() } }
        else {
            ZStack {
                if let canopy { CanopyLayer(canopy: canopy) }
                stack.safeAreaInset(edge: .bottom, spacing: 0) { NowBar() }
            }
        }
    }
}

struct SectionRoot: View {
    @Environment(\.stage) private var stage
    @Environment(\.canopy) private var canopy
    let section: AppSection
    var body: some View {
        Group {
            switch section {
            case .home: HomeView()
            case .scenes: ScenesView()
            case .automations: AutomationsView()
            }
        }
        .environment(\.canopyKey, "root:\(section)")
        .background { if canopy == nil { stage.fade.ignoresSafeArea() } }
        .containerBackground(canopy == nil ? AnyShapeStyle(stage.fade) : AnyShapeStyle(Color.clear), for: .navigation)
    }
}

struct DestView: View {
    @Environment(\.canopy) private var canopy
    let dest: Dest
    var body: some View {
        page
            .environment(\.canopyKey, "\(dest)")
            .containerBackground(canopy == nil ? AnyShapeStyle(.clear) : AnyShapeStyle(Color.clear), for: .navigation)
    }
    @ViewBuilder private var page: some View {
        switch dest {
        case .room(let id): RoomView(roomId: id)
        case .light(let id): LightView(deviceId: id)
        case .remote(let id): RemoteView(remoteId: id)
        case .routine(let id): RoutineView(routineId: id)
        case .scene(let id): SceneEditView(sceneId: id)
        case .activity: ActivityView()
        case .settings: SettingsView()
        case .devices: DevicesView()
        case .roomsManage: RoomsManageView()
        case .roomManage(let id): RoomManageView(roomId: id)
        case .deviceInfo(let id): DeviceInfoView(deviceId: id)
        case .lightSets: LightSetsView()
        case .lightSet(let id): LightSetView(setId: id)
        case .timing: TimingView()
        case .evening: EveningView()
        case .windDown: WindDownView()
        case .curve: CurveView()
        case .followDay: FollowDayView()
        case .whereHome: WhereView()
        case .defaults: DefaultsView()
        case .nightstandSetup: NightstandSetupView()
        case .lutron: LutronBridgeView()
        case .hue: HueView()
        case .nanoleaf: NanoleafView()
        case .addDevice: AddDeviceView()
        case .connector: ConnectorView()
        case .backup: BackupView()
        }
    }
}

/// The bar of what is on, docked under a page on the page's own color, so nothing on the page sits beneath it
struct DockedNowBar: View {
    @Environment(\.stage) private var stage
    var body: some View {
        NowBar().frame(maxWidth: .infinity).background(stage.sheet.ignoresSafeArea(edges: .bottom))
    }
}

// ================================================================ the bar of what is on
/// One line of glass above the tabs: what is on, a timer counting down, All off to take back, or that the home
/// cannot be reached. Tap it for the list. It is not there when there is nothing to say.
struct NowBar: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage

    private enum Say: Equatable { case offline, reconnecting, undo, timer(String, String, Date), on(String) }
    private var say: Say? {
        if home.conn == .off { return .offline }
        if home.conn == .reconnecting { return .reconnecting }
        if router.undoUntil != nil { return .undo }
        // what is on is said on Home, under its title; this bar only speaks up when something needs a hand
        return nil
    }

    var body: some View {
        let say = self.say
        Group {
            if let say {
                HStack(spacing: 10) {
                    switch say {
                    case .offline:
                        Circle().fill(Theme.amber).frame(width: 9, height: 9)
                        Text("Can't reach your home").lineLimit(1)
                        Spacer(minLength: 6)
                        Button("Try again") { Haptics.play("light"); home.connect() }.font(.ui(.subheadline, .bold)).foregroundStyle(stage.accent)
                    case .reconnecting:
                        ProgressView().controlSize(.small)
                        Text("Reconnecting…")
                        Spacer(minLength: 6)
                    case .undo:
                        Image(systemName: "moon.fill").font(.ui(.footnote, .bold)).foregroundStyle(Theme.text3)
                        Text("Everything is off")
                        Spacer(minLength: 6)
                        Button("Undo") {
                            Haptics.play("medium"); router.disarmUndo()
                            home.turn(["type": "restore", "target": "h:all"])
                        }
                        .font(.ui(.subheadline, .bold)).foregroundStyle(stage.accent)
                    case .timer(_, let name, let ends):
                        Image(systemName: "timer").font(.ui(.footnote, .bold)).foregroundStyle(stage.accent)
                        (Text("\(name) off in ") + Text(timerInterval: Date()...max(Date(), ends), countsDown: true)).monospacedDigit().lineLimit(1)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.up").font(.ui(.caption, .bold)).foregroundStyle(Theme.text3)
                    case .on(let line):
                        Circle().fill(home.tint(of: home.litLights.map(\.id))).frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(Color.black.opacity(0.08), lineWidth: 1))
                        Text(line).lineLimit(1).contentTransition(.numericText())
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.up").font(.ui(.caption, .bold)).foregroundStyle(Theme.text3)
                    }
                }
                .font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.text1)
                .padding(.horizontal, 18).frame(height: 48)
                .contentShape(Capsule())
                .onTapGesture { if say != .offline && say != .reconnecting { Haptics.play("light"); router.whatsOn = true } }
                .glassed(Capsule(), or: Theme.surface)
                .frame(maxWidth: 560)
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Shows what's on")
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: say)
    }
}

/// Everything that is on, by room, with the timers above it. The quickest way to turn off the one thing left on.
struct WhatsOnSheet: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let lit = home.litLights
        let rooms = home.rooms.filter { home.roomOnCount($0.id) > 0 }
        let timers = home.runningTimers
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(lit.isEmpty ? "Everything is off" : Words.count(lit.count, "light") + " on")
                    .font(.ui(.title2, .bold)).foregroundStyle(Theme.text1).contentTransition(.numericText())
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !timers.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Timers").sectionTitle()
                        ForEach(timers, id: \.key) { t in
                            HStack(spacing: 12) {
                                Image(systemName: "timer").font(.ui(.body, .semibold)).foregroundStyle(stage.accent)
                                    .frame(width: 40, height: 40).background(stage.accent.opacity(0.12), in: Circle())
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(home.timerSubject(t.key)).font(.ui(.body, .semibold)).foregroundStyle(Theme.text1).lineLimit(1)
                                    (Text("Off in ") + Text(timerInterval: Date()...max(Date(), t.ends), countsDown: true)).font(.ui(.footnote)).monospacedDigit().foregroundStyle(Theme.text3)
                                }
                                Spacer(minLength: 4)
                                Button("+15 min") { home.startTimer(t.key, minutes: max(1, Int(t.ends.timeIntervalSinceNow / 60) + 15)) }
                                    .font(.ui(.footnote, .bold)).foregroundStyle(stage.accent).padding(.horizontal, 12).frame(height: 36).background(stage.accent.opacity(0.12), in: Capsule())
                                Button { home.cancelTimer(t.key) } label: { Image(systemName: "xmark").font(.ui(.footnote, .bold)).foregroundStyle(Theme.text2).frame(width: 36, height: 36).background(Theme.inset, in: Circle()) }
                                    .accessibilityLabel("Cancel timer")
                            }
                            .buttonStyle(Pressable())
                            .padding(12).card(24)
                        }
                    }
                }
                if lit.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "moon.stars.fill").font(.system(size: 40)).foregroundStyle(Theme.text4)
                        PillButton(title: "Turn on what was on", symbol: "arrow.uturn.backward") { home.turn(["type": "restore", "target": "h:all"]); Haptics.play("medium") }
                    }
                    .frame(maxWidth: .infinity).padding(.top, 18)
                }
                ForEach(rooms) { r in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Button { dismiss(); router.section = .home; router.paths[.home] = [.room(r.id)] } label: {
                                HStack(spacing: 6) { Text(r.name).sectionTitle(); Chevron() }
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button("Turn off") { home.roomPower(r.id, on: false) }.font(.ui(.subheadline, .semibold)).foregroundStyle(stage.accent)
                        }
                        ForEach(home.roomLights(r.id).filter { home.isOn($0.id) }) { d in
                            Slab(value: d.isDimmer ? home.level(d.id) : 100, tint: home.tint(d.id), height: 56, radius: 20, draggable: d.isDimmer,
                                 onChange: { home.setLevel(d.id, $0) }, onTap: { home.toggleLight(d.id) }) { shown, ink, meta in
                                HStack {
                                    Text(d.name).font(.ui(.subheadline, .bold)).foregroundStyle(ink).lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(d.isDimmer ? "\(shown)%" : "On").font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(meta).contentTransition(.numericText())
                                }
                                .padding(.horizontal, 18)
                            }
                            .accessibilityElement(children: .ignore).accessibilityLabel(d.name).accessibilityValue("\(home.level(d.id))%")
                            .accessibilityAddTraits(.isButton).accessibilityAction { home.toggleLight(d.id) }
                        }
                    }
                }
                if !lit.isEmpty {
                    HStack(spacing: 10) {
                        PillButton(title: "All off", symbol: "power") { home.allOff(); router.armUndo(); dismiss() }
                        HoldButton(title: "Goodnight", symbol: "moon.fill") { dismiss(); sayGoodnight(home, router) }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 20).padding(.top, 30).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .houseSheet([.medium, .large], stage: stage)
    }
}

/// Goodnight, and then the Nightstand if that is how the phone is set
@MainActor func sayGoodnight(_ home: HomeStore, _ router: Router) {
    home.goodnight()
    router.disarmUndo()
    if UserDefaults.standard.object(forKey: "nightstand.afterGoodnight") as? Bool ?? true {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { router.nightstand = true }
    }
}

/// A button that has to be held: it fills from the left while the finger stays down, and acts when it is full
struct HoldButton: View {
    @Environment(\.stage) private var stage
    let title: String
    var symbol: String? = nil
    var caption: String? = nil
    var dark = false
    var height: CGFloat = 52
    var action: () -> Void

    @State private var progress: CGFloat = 0
    @State private var holding = false
    private let holdFor = 0.8

    var body: some View {
        let ink: Color = dark ? .white : Theme.text1
        let shape = RoundedRectangle(cornerRadius: height > 56 ? 26 : height / 2, style: .continuous)
        HStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).font(.ui(.subheadline, .semibold)).scaleEffect(holding ? 1.15 : 1) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(caption == nil ? .subheadline.weight(.semibold) : .body.weight(.bold)).lineLimit(1)
                if caption != nil { Text(holding ? "Keep holding" : (caption ?? "")).font(.ui(.footnote)).opacity(0.7) }
            }
            if caption != nil { Spacer(minLength: 0) } else if holding { Text("Keep holding").font(.ui(.footnote)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, caption == nil ? 14 : 20)
        .frame(maxWidth: .infinity, minHeight: height)
        .background {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    shape.fill(dark ? Theme.nightWell : Theme.surface)
                    Rectangle().fill((dark ? Color.white : stage.accent).opacity(dark ? 0.2 : 0.18)).frame(width: g.size.width * progress)
                }
                .clipShape(shape)
            }
            .shadow(color: Color(hex: 0x1B2A4A).opacity(0.08), radius: 10, y: 4)
        }
        .contentShape(shape)
        .scaleEffect(holding ? 0.97 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: holding)
        .onLongPressGesture(minimumDuration: holdFor, maximumDistance: 40) {
            withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
            holding = false
            action()
        } onPressingChanged: { pressing in
            holding = pressing
            if pressing { Haptics.play("light"); withAnimation(.linear(duration: holdFor)) { progress = 1 } }
            else { withAnimation(.easeOut(duration: 0.2)) { progress = 0 } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("Turns off the lights, closes the shades and stops the fans")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

// ================================================================ iPhone Duo, open like a book
/// Two pages. The left is where you came from and the right is where you are, so a room keeps its lights in view
/// while one of them is open beside it. With nothing open, the right page shows the house.
struct BookLayout: View {
    @Environment(Router.self) private var router
    @Environment(Posture.self) private var posture
    @Environment(\.stage) private var stage
    let section: AppSection

    var body: some View {
        let path = router.paths[section] ?? []
        GeometryReader { g in
            let fold = posture.verticalFold
            let x0 = g.frame(in: .global).minX
            // with no fold reported, the hinge is still the middle of the whole screen, not of what the side bar leaves
            let left = fold.map { max(280, $0.minX - x0) } ?? (g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing) / 2 - g.safeAreaInsets.leading
            let gap = fold.map(\.width) ?? 0
            HStack(spacing: 0) {
                page(path.count >= 2 ? path[path.count - 2] : nil, depth: max(0, path.count - 1), back: false)
                    .frame(width: left)
                Color.clear.frame(width: gap)
                Group {
                    if let d = path.last { page(d, depth: path.count, back: true) }
                    else { StageDisplay(section: section).frame(maxWidth: .infinity, maxHeight: .infinity).background(stage.color.ignoresSafeArea()) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// One page in its own bar, so its title and buttons sit above it. It never pushes: whatever it opens goes to
    /// the router, which lays the two pages out again.
    private func page(_ dest: Dest?, depth: Int, back: Bool) -> some View {
        NavigationStack(path: Binding<[Dest]>(get: { [] }, set: { new in if let d = new.last { router.touchDepth = depth; router.open(d) } })) {
            Group {
                if let dest {
                    DestView(dest: dest)
                        .navigationBarBackButtonHidden()
                        .toolbar {
                            if back {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button { router.touchDepth = nil; router.back() } label: { BarIcon("chevron.left") }
                                        .accessibilityLabel("Back")
                                }
                            }
                        }
                } else {
                    SectionRoot(section: section)
                }
            }
            // the side bar's inset belongs to the right page; the left page is nowhere near it, so it pads evenly
            .ignoresSafeArea(.container, edges: back ? [] : .trailing)
            .environment(\.heroInset, 12)
            // the left page carries the bar of what is on, in a strip of its own under the page
            .safeAreaInset(edge: .bottom, spacing: 0) { if !back { DockedNowBar() } }
            .navigationDestination(for: Dest.self) { _ in EmptyView() }
        }
        .id(dest)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in if router.touchDepth != depth { router.touchDepth = depth } })
        .transition(.opacity)
    }
}

// ================================================================ iPhone Duo, half open like a laptop
/// The page's subject on the top half as a display, and the page itself on the bottom half.
struct LaptopLayout: View {
    @Environment(\.stage) private var stage
    @Environment(Posture.self) private var posture
    let section: AppSection

    var body: some View {
        GeometryReader { g in
            let fold = posture.horizontalFold
            let top = fold.map { max(160, $0.minY - g.frame(in: .global).minY) } ?? g.size.height / 2
            let gap = fold.map(\.height) ?? 0
            VStack(spacing: 0) {
                StageDisplay(section: section).frame(height: top)
                Color.clear.frame(height: gap)
                SectionStack(section: section, docked: true).frame(maxHeight: .infinity)
                    .environment(\.heroHidden, true)
                    .environment(\.stage, { var s = stage; s.hero = false; return s }())
            }
        }
    }
}

/// What the open page is about, read from across the room: the house, a room, a light, the scene showing, or the
/// next routine.
struct StageDisplay: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let section: AppSection

    var body: some View {
        let last = (router.paths[section] ?? []).last
        Group {
            switch (section, last) {
            case (_, .light(let id)?):
                if let d = home.dev(id) {
                    LaptopHero(ids: [id], roomKey: nil, title: d.name, sub: home.roomName(home.roomId(of: d)),
                               line: d.hasLooks ? home.lookText(home.look(id), now: false) : nil,
                               dims: d.domain == "light")
                }
            case (_, .room(let id)?):
                LaptopHero(ids: home.roomLights(id).map(\.id), roomKey: id, title: home.roomName(id),
                           sub: "\(home.roomOnCount(id)) of \(home.roomLights(id).count) on", line: nil, dims: true)
            case (.scenes, _):
                let showing = home.scenes.first { home.levelsMatch($0.levels) }
                big(showing == nil ? "No scene showing" : "Showing now", value: showing.map { home.sceneShortName($0) } ?? "", line: showing == nil ? "Pick a scene" : nil)
            case (.automations, _):
                let next = home.routines.filter(\.enabled).compactMap { r in home.nextRun(r.id).map { (r, $0) } }.filter { $0.1 > Date() }.min { $0.1 < $1.1 }
                big(next == nil ? "Nothing coming up" : "Next", value: next?.0.name ?? "", line: next.map { HomeStore.clock($0.1) } ?? (router.automations == "remotes" ? "Pick a remote" : "Pick a routine"))
            default:
                HouseDisplay()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.stage, inkStage)
        .background {
            // a lit page hangs its hero as a card in the top half, clear of the edges and the fold; the rest sit on their wash
            if stage.hero {
                HeroBackground(stage: stage)
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous))
                    .padding(.horizontal, 12).padding(.bottom, 12)
                    .ignoresSafeArea(edges: .top)
            } else {
                stage.fade.ignoresSafeArea()
            }
        }
    }

    /// Text on the display: white on a lit hero, the page's dark ink on a wash
    private var inkStage: Stage { var s = stage; s.ink = stage.hero ? stage.heroInk : Theme.text1; return s }

    private func big(_ title: String, value: String, line: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let ink = stage.hero ? stage.heroInk : Theme.text1
            Text(title).font(.ui(size: 15, .medium)).foregroundStyle(ink.opacity(0.85)).lineLimit(1)
            if !value.isEmpty {
                Text(value).font(.serif(120)).foregroundStyle(ink).monospacedDigit()
                    .contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.4)
            }
            if let line, !line.isEmpty { Text(line).font(.ui(size: 15, .medium)).foregroundStyle(ink.opacity(0.85)).lineLimit(2) }
        }
        .padding(.horizontal, 44).padding(.vertical, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(.snappy, value: value)
    }
}

/// The house at a glance: the time, how much is on, and every room as a column as tall as it is bright
struct HouseDisplay: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router

    var body: some View {
        GeometryReader { g in
            let layout = g.size.width < 520 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 24)) : AnyLayout(HStackLayout(alignment: .center, spacing: 28))
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    TimelineView(.everyMinute) { ctx in
                        Text(ctx.date.formatted(date: .omitted, time: .shortened))
                            .font(.serif(64)).foregroundStyle(stage.ink).minimumScaleFactor(0.5).lineLimit(1)
                    }
                    Text(home.homeName).font(.ui(.title3, .semibold)).foregroundStyle(stage.ink)
                    Text(home.homeSummary).font(.ui(.title3, .medium)).foregroundStyle(stage.ink.opacity(0.8)).contentTransition(.numericText())
                    ForEach(home.runningTimers.prefix(2), id: \.key) { t in
                        (Text("\(home.timerSubject(t.key)) off in ") + Text(timerInterval: Date()...max(Date(), t.ends), countsDown: true)).monospacedDigit()
                            .font(.ui(.subheadline, .medium)).foregroundStyle(stage.ink.opacity(0.8))
                    }
                }
                if g.size.width >= 520 { Spacer(minLength: 0) }
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(home.rooms.filter { !home.roomLights($0.id).isEmpty }.prefix(8)) { r in
                        let on = home.roomOnCount(r.id) > 0, lv = home.roomLevel(r.id)
                        let fill = on ? home.tint(of: home.roomLights(r.id).map(\.id)).mixed(with: .white, 0.35) : Color.white
                        Button { router.touchDepth = 0; router.section = .home; router.paths[.home] = [.room(r.id)] } label: {
                            VStack(spacing: 6) {
                                GeometryReader { c in
                                    VStack { Spacer(minLength: 0)
                                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill)
                                            .frame(height: max(0, c.size.height * CGFloat(on ? max(lv, 8) : 0) / 100))
                                    }
                                }
                                .frame(width: 34)
                                .background(stage.ink.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Text(r.name).font(.ui(.caption2, .medium)).foregroundStyle(stage.ink.opacity(0.8)).lineLimit(1).frame(width: 52)
                            }
                        }
                        .buttonStyle(.plain)
                        .animation(.snappy, value: lv)
                        .accessibilityLabel("\(r.name), \(home.roomSummary(r.id))").accessibilityHint("Opens \(r.name)")
                    }
                }
                .frame(maxHeight: 240)
            }
            .padding(.horizontal, 32).padding(.vertical, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Something that did not go through, said once along the top and gone after a few seconds
struct ErrorBanner: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        if let e = home.lastError {
            Text(e)
                .font(.ui(.subheadline, .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Theme.red, in: Capsule())
                .padding(.top, 8).padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: e) { try? await Task.sleep(for: .seconds(4)); withAnimation { home.clearError() } }
                .onTapGesture { withAnimation { home.clearError() } }
        }
    }
}

/// The top half of a half-open Duo: the page's hero, big enough to read from across the room, and still the place to
/// turn the light on or off and drag it brighter or dimmer.
struct LaptopHero: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    let ids: [String]
    let roomKey: String?
    let title: String
    let sub: String
    let line: String?
    let dims: Bool
    @State private var live: Int?
    @State private var start: [String: Int] = [:]

    var body: some View {
        let on = ids.contains { home.isOn($0) }
        let level = roomKey.map { home.roomLevel($0) } ?? ids.first.map { home.level($0) } ?? 0
        let ink = stage.hero ? stage.heroInk : Theme.text1
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.ui(size: 17, .semibold)).foregroundStyle(ink)
                Text(sub).font(.ui(size: 14, .medium)).foregroundStyle(ink.opacity(0.85))
                Spacer(minLength: 0)
                if on { HeroNumber(value: live ?? level, size: 150) } else { Text("Off").font(.serif(120)).foregroundStyle(ink) }
                HStack(spacing: 12) {
                    HeroPower(on: on, size: 60) { if let r = roomKey { home.toggleRoom(r) } else if let id = ids.first { home.toggleLight(id) } }
                    if let line { Text(line).font(.ui(size: 15, .medium)).foregroundStyle(ink.opacity(0.9)).lineLimit(2) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if dims {
                HeroLevel(value: on ? level : 0, live: $live,
                          onBegin: {
                              let lit = ids.filter { home.isOn($0) }
                              start = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? ids : lit).map { ($0, home.level($0)) })
                          },
                          onChange: { v in
                              if let r = roomKey { home.setLevels(key: "a:\(r)", start: start, to: v) }
                              else if let id = ids.first { home.setLevel(id, v) }
                          })
                    .frame(width: 72)
                    .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 40).padding(.top, 56).padding(.bottom, 40)
    }
}

import SwiftUI

/// The app's frame, chosen by the screen and how the phone is held:
///  · an iPhone: a tab bar along the bottom
///  · iPhone Duo: the same tabs, which the system puts in its vertical bar beside the time and signal
///  · iPhone Duo opened flat: two pages side by side, the section and what was opened from it
///  · iPhone Duo half open like a laptop (the fold across the screen): the top half is a display of the house, the
///    bottom half its controls
struct RootView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.scenePhase) private var phase
    @State private var router = Router()
    @State private var posture = Posture()

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if home.signedIn {
                Shell()
            } else {
                SignInView()
            }
        }
        .background(PostureProbe(posture: posture).ignoresSafeArea())
        .environment(router)
        .environment(posture)
        .preferredColorScheme(.dark)
        .tint(Theme.copper)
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

extension Notification.Name { static let casetaOpenRoute = Notification.Name("casetaOpenRoute") }

struct Shell: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(Posture.self) private var posture

    enum Mode { case phone, rail, book, laptop }

    var body: some View {
        GeometryReader { g in
            let mode = mode(g.size)
            ZStack(alignment: .top) {
                switch mode {
                case .phone, .rail: SectionTabs { SectionStack(section: $0) }
                case .book: SectionTabs { _ in BookLayout(size: g.size) }
                case .laptop: SectionTabs { _ in LaptopLayout(size: g.size) }
                }
                ErrorBanner()
            }
            .onAppear { router.split = mode == .book }
            .onChange(of: mode) { _, m in
                withAnimation(.snappy) { router.split = m == .book }
                if m != .book, !router.detail.isEmpty {
                    // folding up: what was open beside the section goes on top of it
                    router.paths[router.section, default: []] += router.detail
                    router.detail = []
                }
            }
        }
        .task { if !home.ready { home.connect() } }
    }

    private func mode(_ size: CGSize) -> Mode {
        #if DEBUG
        switch ProcessInfo.processInfo.environment["CASETA_FORCE_MODE"] {
        case "rail": return .rail
        case "book": return .book
        case "laptop": return .laptop
        case "phone": return .phone
        default: break
        }
        #endif
        if posture.hinge || size.width >= 600 {
            if let f = posture.horizontalFold, posture.status == .partlyOpen || f.minY > size.height * 0.25 { return .laptop }
            if size.width >= 600 || posture.verticalFold != nil { return .book }
            return posture.hinge ? .rail : .phone
        }
        return .phone
    }
}

// ---------------------------------------------------------------- Sections
/// The sections as system tabs. On an iPhone they're the tab bar along the bottom; on the iPhone Duo the system
/// moves them into its vertical bar, the column down the right edge with the time and the signal, so the app's
/// navigation sits in the same strip as the status. Only the chosen section's page is built.
struct SectionTabs<Content: View>: View {
    @Environment(Router.self) private var router
    @ViewBuilder var content: (AppSection) -> Content
    var body: some View {
        TabView(selection: Binding(get: { router.section.isTab ? router.section : .home }, set: { router.go($0) })) {
            ForEach(AppSection.tabs) { s in
                Tab(s.title, systemImage: s.symbol, value: s) {
                    if router.section == s || (!router.section.isTab && s == .home) { content(s) } else { Theme.bg }
                }
            }
        }
    }
}

extension AppSection { var isTab: Bool { AppSection.tabs.contains(self) } }

/// One section with its own stack of pages
struct SectionStack: View {
    @Environment(Router.self) private var router
    let section: AppSection
    var body: some View {
        NavigationStack(path: router.path(section)) {
            SectionRoot(section: section)
                .navigationDestination(for: Dest.self) { DestView(dest: $0) }
        }
    }
}

struct SectionRoot: View {
    let section: AppSection
    var body: some View {
        switch section {
        case .home: HomeView()
        case .rooms: RoomsView()
        case .scenes: ScenesView()
        case .remotes: RemotesView()
        case .routines: RoutinesView()
        case .activity: ActivityView()
        case .settings: SettingsView()
        }
    }
}

struct DestView: View {
    let dest: Dest
    var body: some View {
        switch dest {
        case .room(let id): RoomView(roomId: id)
        case .light(let id): LightView(deviceId: id)
        case .scenes: ScenesView()
        case .remote(let id): RemoteView(remoteId: id)
        case .routine(let id): RoutineView(routineId: id)
        case .activity: ActivityView()
        case .devices: DevicesView()
        case .web(let route, let title): WebPage(route: route, title: title).ignoresSafeArea(edges: .bottom).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        }
    }
}

// ---------------------------------------------------------------- iPhone Duo
/// Opened flat: the section on the left, what was opened from it on the right, split at the fold.
struct BookLayout: View {
    @Environment(Router.self) private var router
    @Environment(Posture.self) private var posture
    let size: CGSize

    var body: some View {
        @Bindable var router = router
        GeometryReader { g in
            let fold = posture.verticalFold
            let leftW = fold.map { max(280, $0.minX - g.frame(in: .global).minX) } ?? max(300, g.size.width * 0.46)
            let gap = fold.map { max(0, $0.width) } ?? 1
            HStack(spacing: 0) {
                SectionStack(section: router.section)
                    .frame(width: leftW)
                Rectangle().fill(Theme.line).frame(width: gap)
                NavigationStack(path: $router.detail) {
                    DetailPlaceholder()
                        .navigationDestination(for: Dest.self) { DestView(dest: $0) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct DetailPlaceholder: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var body: some View {
        // with nothing opened yet, the other page is what the section leads to: the rooms beside Home, the house beside
        // everything else
        ScrollView {
            if router.section == .home {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Rooms").font(.title2.weight(.bold)).foregroundStyle(Theme.text1)
                    ForEach(home.rooms) { RoomCard(room: $0, compact: true) }
                }
                .padding(20)
            } else {
                HouseStage(compact: false).padding(20)
            }
        }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Half open, like a laptop: the house on the top half as a display, the controls on the bottom half.
struct LaptopLayout: View {
    @Environment(Router.self) private var router
    @Environment(Posture.self) private var posture
    let size: CGSize

    var body: some View {
        GeometryReader { g in
            let fold = posture.horizontalFold
            let top = fold.map { max(160, $0.minY - g.frame(in: .global).minY) } ?? g.size.height / 2
            let gap = fold.map(\.height) ?? 0
            VStack(spacing: 0) {
                LaptopDisplay()
                    .frame(height: top)
                Color.black.frame(height: gap)
                SectionStack(section: router.section)
                    .frame(maxHeight: .infinity)
            }
        }
    }
}

/// An error from the hub, said once along the top and gone after a few seconds
struct ErrorBanner: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        if let e = home.lastError {
            Text(e)
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.text1)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(.red.opacity(0.85), in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: e) { try? await Task.sleep(for: .seconds(4)); withAnimation { home.clearError() } }
                .onTapGesture { withAnimation { home.clearError() } }
        }
    }
}

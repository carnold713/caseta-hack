import SwiftUI

/// The app's frame, chosen by the screen and how the phone is held:
///  · an iPhone: a tab bar along the bottom
///  · iPhone Duo: the same tabs, which the system puts in its vertical bar beside the time and signal
///  · iPhone Duo opened flat: pages lay themselves out wide (Home puts the rooms down the left, the room on the right)
///  · iPhone Duo half open like a laptop (the fold across the screen): the top half is a display of the house, the
///    bottom half its controls
struct RootView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.scenePhase) private var phase
    @State private var router = Router()
    @State private var posture = Posture()

    var body: some View {
        ZStack {
            Theme.blue.ignoresSafeArea()
            if home.signedIn {
                Shell()
            } else {
                SignInView()
            }
        }
        .background(PostureProbe(posture: posture).ignoresSafeArea())
        .environment(router)
        .environment(posture)
        .preferredColorScheme(.light)
        .tint(Theme.blue)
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

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .top) {
                if laptop(g.size) { SectionTabs { _ in LaptopLayout(size: g.size) } }
                else { SectionTabs { SectionStack(section: $0) } }
                ErrorBanner()
            }
        }
        .task { if !home.ready { home.connect() } }
    }

    /// half open with the fold across the screen
    private func laptop(_ size: CGSize) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["CASETA_FORCE_MODE"] == "laptop" { return true }
        #endif
        guard let f = posture.horizontalFold else { return false }
        return posture.status == .partlyOpen || f.minY > size.height * 0.25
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
                    if router.section == s || (!router.section.isTab && s == .home) { content(s) } else { Theme.blue.ignoresSafeArea() }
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
        case .rooms: HomeView()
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
        case .remotes: RemotesView()
        case .remote(let id): RemoteView(remoteId: id)
        case .routine(let id): RoutineView(routineId: id)
        case .scene(let id): SceneEditView(sceneId: id)
        case .activity: ActivityView()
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
        case .lutron: LutronBridgeView()
        case .hue: HueView()
        case .nanoleaf: NanoleafView()
        case .addDevice: AddDeviceView()
        case .connector: ConnectorView()
        case .backup: BackupView()
        }
    }
}

// ---------------------------------------------------------------- iPhone Duo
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
                Theme.blue.frame(height: gap)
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
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color(hex: 0xFF5A5F), in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: e) { try? await Task.sleep(for: .seconds(4)); withAnimation { home.clearError() } }
                .onTapGesture { withAnimation { home.clearError() } }
        }
    }
}

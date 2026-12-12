import SwiftUI

/// A room's own page. First the whole room as one bar, then the look its color lights share, then its scenes and
/// its lights. Timers, naming and setup are in the ⋯ menu.
struct RoomView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    let roomId: String
    @State private var start: [String: Int] = [:]
    @State private var sheet: Extra?
    @State private var renaming = false
    @State private var newName = ""
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    enum Extra: String, Identifiable { case look, timer, capture; var id: String { rawValue } }

    @State private var live: Int?

    var body: some View {
        let lights = home.roomLights(roomId)
        let devices = home.roomDevices(roomId)
        let lookIds = lights.filter(\.hasLooks).map(\.id)
        let remotes = home.remotes.filter { home.roomId(of: $0) == roomId }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !lights.isEmpty { hero(lights, lookIds: lookIds) }
                VStack(alignment: .leading, spacing: 14) {
                    if devices.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("No lights here yet").font(.serif(32)).foregroundStyle(Theme.text1)
                            Text("Move a light in from another room, or add a new one.").font(.ui(.subheadline)).foregroundStyle(Theme.text3)
                            PillButton(title: "Move a light in", prominent: true) { router.open(.roomManage(roomId)) }.padding(.top, 6)
                        }
                        .padding(22).frame(maxWidth: .infinity, alignment: .leading).card(26)
                    }
                    if !lookIds.isEmpty { WhitePresetBar(ids: lookIds, room: true).padding(.bottom, 4) }
                    let scenes = home.roomScenes(roomId)
                    if !lights.isEmpty {
                        SectionHead(title: "Scenes") { NewButton { sheet = .capture } }
                        if scenes.isEmpty {
                            Text("Set the lights how you like them, then tap New to keep it.").font(.ui(.footnote)).foregroundStyle(Theme.text3).padding(.horizontal, 2)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                                ForEach(scenes) { p in
                                    SceneChip(name: home.sceneShortName(p), showing: home.sceneShowing(roomId) == p.id, fill: true) { home.runScene(p) }
                                        .contextMenu {
                                            Button("Edit", systemImage: "pencil") { router.section = .scenes; router.paths[.scenes] = [.scene(p.id)] }
                                            Button("Delete", systemImage: "trash", role: .destructive) { home.deleteScene(p.id) }
                                        }
                                }
                            }
                        }
                    }
                    if !devices.isEmpty {
                        SectionHead(devices.count == lights.count ? "Lights" : "Lights and devices").padding(.top, 6)
                        LazyVGrid(columns: cols, spacing: 10) { ForEach(devices) { DeviceTile(device: $0) } }
                    }
                    if !remotes.isEmpty {
                        SectionHead("Remotes").padding(.top, 6)
                        VStack(spacing: 0) {
                            ForEach(Array(remotes.enumerated()), id: \.element.id) { i, r in
                                if i > 0 { Hairline(inset: 64) }
                                Button { router.open(.remote(r.id)) } label: { RemoteRow(remote: r) }.buttonStyle(.plain)
                            }
                        }
                        .card(22)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 32)
            }
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .heroPage(home.roomName(roomId))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !lights.isEmpty {
                        Button("Turn off in…", systemImage: "timer") { sheet = .timer }
                        if !lookIds.isEmpty { Button("Look", systemImage: "paintpalette") { sheet = .look } }
                        Button("Save as a scene", systemImage: "plus.square.on.square") { sheet = .capture }
                    }
                    if home.appRooms.contains(where: { $0["id"].string == roomId }) {
                        Button("Rename", systemImage: "pencil") { newName = home.roomName(roomId); renaming = true }
                        Button("Room setup", systemImage: "square.grid.2x2") { router.open(.roomManage(roomId)) }
                    }
                } label: { BarIcon("ellipsis") }
                .accessibilityLabel("More")
            }
        }
        .sheet(item: $sheet) { which in
            Group {
                switch which {
                case .look: LookSheet(ids: lookIds, roomId: roomId)
                case .timer: TimerSheet(target: "a:\(roomId)", name: Words.the(home.roomName(roomId)))
                case .capture: CaptureSheet(roomId: roomId)
                }
            }
            .environment(\.stage, stage)
        }
        .alert("Rename", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { if !newName.trimmingCharacters(in: .whitespaces).isEmpty { home.renameRoom(roomId, newName) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

extension RoomView {
    /// The room's hero: how many are on, how bright in the serif, the power and the look, and the tall capsule to
    /// drag the whole room brighter or dimmer
    @ViewBuilder func hero(_ lights: [Device], lookIds: [String]) -> some View {
        let onCount = home.roomOnCount(roomId)
        let on = onCount > 0
        let level = live ?? (on ? home.roomLevel(roomId) : 0)
        let dims = lights.contains(where: \.isDimmer)
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(onCount == 0 ? "Off" : lights.count == 1 ? "On" : onCount == lights.count ? "All on" : "\(onCount) of \(lights.count) on")
                    .font(.ui(size: 15, .semibold, relativeTo: .subheadline)).foregroundStyle(stage.heroInk.opacity(0.92))
                    .contentTransition(.opacity)
                HeroNumber(value: level, on: level > 0, size: 150)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, -10)
                HStack(spacing: 10) {
                    HeroPower(on: on) { home.toggleRoom(roomId) }
                    if !lookIds.isEmpty {
                        let look = home.look(of: lookIds)
                        let lit = lookIds.contains { home.isOn($0) }
                        HeroLook(look: look, text: !lit ? home.comesOnText(look) : home.looksMixed(lookIds) ? "Mixed looks" : nil) { sheet = .look }
                    }
                }
            }
            if dims {
                HeroLevel(value: on ? home.roomLevel(roomId) : 0, live: $live,
                          onBegin: {
                              let lit = lights.filter { home.isOn($0.id) }
                              start = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
                          },
                          onChange: { home.setLevels(key: "a:\(roomId)", start: start, to: $0) })
                    .frame(width: 68, height: 270)
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
        .onHero(stage)
    }
}

/// A remote as a row: its drawing, its name and where it is
struct RemoteRow: View {
    @Environment(HomeStore.self) private var home
    let remote: Device
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "av.remote").font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text1)
                .frame(width: 36, height: 36).background(Theme.inset, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(remote.name).font(.ui(size: 16, .medium)).foregroundStyle(Theme.text1).lineLimit(1)
                Text(home.remoteLine(remote)).font(.ui(.footnote)).foregroundStyle(Theme.text3).lineLimit(1)
            }
            Spacer(minLength: 6)
            Chevron()
        }
        .padding(.horizontal, 14).padding(.vertical, 12).contentShape(Rectangle())
    }
}

/// The whites reached for most, as one row: Natural (follows the day) and a few whites, the chosen one black; then
/// the colors used lately as round swatches
struct WhitePresetBar: View {
    @Environment(HomeStore.self) private var home
    let ids: [String]
    var room = false
    var body: some View {
        let ds = ids.compactMap { home.dev($0) }
        let current = home.look(of: ids)
        let lit = ids.contains { home.isOn($0) }
        let whites: [(Look, String)] = ds.contains(where: \.ct)
            ? (room ? [(.day, "Natural"), (.white(2700), "Warm"), (.white(5000), "Cool")] : [(.day, "Natural"), (.white(2700), "2700 K"), (.white(4000), "4000 K"), (.white(5000), "5000 K")])
            : []
        let colors: [String] = ds.contains(where: \.color) ? Array((Recents.shared.colors.isEmpty ? ["#FF5E57", "#7B5CFF"] : Recents.shared.colors).prefix(room ? 2 : 0)) : []
        HStack(spacing: 10) {
            if !whites.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(whites.enumerated()), id: \.offset) { _, w in
                        let sel = lit && QuickLooks.same(w.0, current)
                        Button { Haptics.play("selection"); home.apply(w.0, to: ids) } label: {
                            HStack(spacing: 6) {
                                if w.0 == .day { Image(systemName: "sun.max").font(.system(size: 13, weight: .medium)) }
                                else { Circle().fill(Looks.fill(w.0, dayKelvin: home.dayKelvin)).frame(width: 10, height: 10) }
                                Text(w.1).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .font(.ui(size: 14, .medium, relativeTo: .subheadline))
                            .foregroundStyle(sel ? Color.white : Theme.text1)
                            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 40)
                            .background { if sel { Capsule().fill(Theme.ink) } }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(Pressable())
                        .accessibilityAddTraits(sel ? .isSelected : [])
                    }
                }
                .padding(4).card(26)
            }
            ForEach(colors, id: \.self) { h in
                let sel = lit && QuickLooks.same(.color(h), current)
                Button { Haptics.play("selection"); home.apply(.color(h), to: ids) } label: {
                    Circle().fill(Color(hexString: h) ?? .orange).frame(width: 44, height: 44)
                        .overlay(Circle().strokeBorder(Theme.ink.opacity(sel ? 0.9 : 0), lineWidth: 2.5).padding(-4))
                        .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
                }
                .buttonStyle(Pressable())
                .accessibilityLabel(LampColors.name(h))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: current)
    }
}

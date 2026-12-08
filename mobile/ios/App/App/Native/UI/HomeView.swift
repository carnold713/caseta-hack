import SwiftUI

/// Home: the house in one screen. On the blue, its name, what is on, and the power button. On the sheet, only what
/// you reach for: the lights you use most, a few scenes, and every room as a bar you can drag. Anything rarer is one
/// level down: a room's own page, a light's own page, or Settings behind the gear.
struct HomeView: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var allFavorites = false
    @State private var picking = false
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        let lit = !home.litLights.isEmpty
        VStack(spacing: 0) {
            StageHeader(title: home.homeName, sub: home.ready ? home.homeSummary : home.connText, onSub: { router.whatsOn = true }) {
                StageButton(symbol: "gearshape.fill", label: "Settings") { router.open(.settings) }
                StagePower(on: lit, label: lit ? "All off" : "All on", holdLabel: "Goodnight",
                           action: {
                               Recents.shared.seen("goodnight")
                               if lit { home.allOff(); router.armUndo() } else { router.disarmUndo(); home.allOn() }
                           },
                           onHold: { Recents.shared.seen("goodnight"); sayGoodnight(home, router) })
            }
            ScrollView {
                Group {
                    if !home.ready { waiting } else { content }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 32)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { home.connect(); try? await Task.sleep(for: .milliseconds(700)) }
            .sheetBody()
        }
        .background(stage.color.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $picking) { FavoritesPicker().environment(\.stage, stage) }
    }

    @ViewBuilder private var waiting: some View {
        VStack(spacing: 14) {
            if home.conn == .off {
                Image(systemName: "wifi.exclamationmark").font(.system(size: 36)).foregroundStyle(Theme.text4)
                Text("Can't reach your home").font(.headline).foregroundStyle(Theme.text1)
                PillButton(title: "Try again") { home.connect() }.frame(maxWidth: 220)
            } else {
                ProgressView().tint(Theme.text3)
            }
        }
        .frame(maxWidth: .infinity).padding(.top, 80)
    }

    @ViewBuilder private var content: some View {
        let favs = home.favorites.compactMap { k -> Device? in k.hasPrefix("d:") ? home.dev(String(k.dropFirst(2))) : nil }.filter { $0.domain != "pico" }
        let rooms = home.rooms.filter { !home.roomDevices($0.id).isEmpty }
        VStack(alignment: .leading, spacing: 24) {
            // the hour leads: once the night hours start and something is still on, Goodnight is first
            if DayPhase.now(home) == .night && !home.litLights.isEmpty {
                HoldButton(title: "Goodnight", symbol: "moon.fill", caption: "Hold to turn everything off", dark: true, height: 64) { sayGoodnight(home, router) }
            }
            if home.controllable.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "lightbulb.slash").font(.system(size: 36)).foregroundStyle(Theme.text4)
                    Text("No devices yet").font(.headline).foregroundStyle(Theme.text1)
                    PillButton(title: "Open Connections") { router.open(.settings) }.frame(maxWidth: 240)
                }
                .frame(maxWidth: .infinity).padding(.top, 40)
            }
            // favorites: no heading, they are simply first
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(allFavorites ? favs : Array(favs.prefix(6))) { DeviceTile(device: $0) }
                    if favs.isEmpty && !home.controllable.isEmpty {
                        Button { picking = true } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Image(systemName: "star").font(.title3.weight(.semibold)).foregroundStyle(stage.accent)
                                Spacer(minLength: 0)
                                Text("Add favorites").font(.subheadline.weight(.bold)).foregroundStyle(Theme.text1)
                                Text("Lights you use most go here.").font(.caption).foregroundStyle(Theme.text3).multilineTextAlignment(.leading)
                            }
                            .padding(14).frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.text4, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        }
                        .buttonStyle(Pressable())
                    }
                }
                if !favs.isEmpty {
                    HStack {
                        HintLine(key: "tile", text: "Tap to turn on or off. Drag to dim.")
                        Spacer(minLength: 0)
                        if favs.count > 6 {
                            Button(allFavorites ? "Show fewer" : "Show all") { withAnimation(.snappy) { allFavorites.toggle() } }
                                .font(.footnote.weight(.semibold)).foregroundStyle(stage.accent)
                        }
                    }
                }
            }
            HomeScenes()
            if !rooms.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Rooms").sectionTitle().accessibilityAddTraits(.isHeader)
                    ForEach(rooms) { RoomSlab(room: $0) }
                    HintLine(key: "slab", text: "Drag a room to dim it")
                }
            }
        }
    }
}

/// One row of scenes on Home: the one the hour suggests, the ones you added, and the way to the rest
struct HomeScenes: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router

    var body: some View {
        let hour = home.hourScene
        let added = home.favorites.compactMap { k -> Scene? in k.hasPrefix("p:") ? home.scenes.first { $0.id == String(k.dropFirst(2)) } : nil }.filter { $0.id != hour?.id }
        let lutron = home.favorites.compactMap { k -> LutronScene? in k.hasPrefix("s:") ? home.lutronScenes.first { $0.id == String(k.dropFirst(2)) } : nil }
        if !(home.scenes.isEmpty && home.lutronScenes.isEmpty) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    if let hour {
                        SceneChip(name: home.sceneShortName(hour), symbol: symbol, showing: home.levelsMatch(hour.levels)) { home.runScene(hour) }
                    }
                    ForEach(added) { p in
                        SceneChip(name: p.name, showing: home.levelsMatch(p.levels)) { home.runScene(p) }
                            .contextMenu { Button("Remove from Home", systemImage: "minus.circle") { home.togglePin("p:\(p.id)") } }
                    }
                    ForEach(lutron) { s in
                        SceneChip(name: s.name) { home.runLutronScene(s) }
                            .contextMenu { Button("Remove from Home", systemImage: "minus.circle") { home.togglePin("s:\(s.id)") } }
                    }
                    Button { router.go(.scenes) } label: {
                        HStack(spacing: 6) { Text("All scenes"); Image(systemName: "chevron.right").font(.caption.weight(.bold)) }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text2)
                            .padding(.horizontal, 16).frame(height: 44).background(Theme.inset, in: Capsule())
                    }
                    .buttonStyle(Pressable())
                }
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -20).contentMargins(.horizontal, 20, for: .scrollContent).padding(.vertical, -10)
        }
    }
    private var symbol: String {
        switch DayPhase.now(home) { case .morning: return "sunrise.fill"; case .evening: return "sunset.fill"; case .night: return "moon.fill"; case .day: return "sun.max.fill" }
    }
}

/// A room as a bar on Home. Tap it to open the room. Drag it sideways and the whole room dims or brightens
/// together, each light keeping its share; drag an off room up from nothing and it comes on.
struct RoomSlab: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let room: Room
    @State private var start: [String: Int] = [:]

    var body: some View {
        let lights = home.roomLights(room.id)
        let onCount = home.roomOnCount(room.id)
        let on = onCount > 0
        let ids = lights.map(\.id)
        Slab(value: on ? home.roomLevel(room.id) : 0, tint: on ? home.tint(of: ids) : Theme.blue, height: 76, radius: 26,
             draggable: lights.contains(where: \.isDimmer),
             onBegin: {
                 Recents.shared.seen("slab")
                 let lit = lights.filter { home.isOn($0.id) }
                 start = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
             },
             onChange: { home.setLevels(key: "a:\(room.id)", start: start, to: $0) },
             onTap: { router.open(.room(room.id)) }) { shown, ink, meta in
            HStack(spacing: 12) {
                ArtImage(name: Art.forRoom(room.name) ?? "lutron-lamps").foregroundStyle(ink)
                    .frame(width: 26, height: 26).frame(width: 40, height: 40).background(ink.opacity(0.1), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(room.name).font(.body.weight(.bold)).foregroundStyle(ink).lineLimit(1)
                    HStack(spacing: 5) {
                        Text(line(lights.count, onCount, shown)).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(meta).lineLimit(1)
                            .contentTransition(.numericText())
                        if home.timerEnds("a:\(room.id)").map({ $0 > Date() }) == true { Image(systemName: "timer").font(.caption2.weight(.semibold)).foregroundStyle(meta) }
                    }
                }
                Spacer(minLength: 6)
                if lights.isEmpty { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(meta).padding(.trailing, 6) }
                else { PowerPuck(on: on, tint: home.tint(of: ids), size: 40) { home.toggleRoom(room.id) } }
            }
            .padding(.leading, 14).padding(.trailing, 10)
        }
        .contextMenu {
            Button("Open", systemImage: "arrow.up.right") { router.open(.room(room.id)) }
            if !lights.isEmpty { Button(on ? "Turn off" : "Turn on", systemImage: "power") { home.toggleRoom(room.id) } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(room.name).accessibilityValue(home.roomSummary(room.id))
        .accessibilityHint("Double tap to open. Swipe up or down to dim.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.room(room.id)) }
        .accessibilityAction(named: on ? "Turn off" : "Turn on") { home.toggleRoom(room.id) }
        .accessibilityAdjustableAction { dir in
            let lit = lights.filter { home.isOn($0.id) }
            let s = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
            home.setLevels(key: "a:\(room.id)", start: s, to: max(0, min(100, home.roomLevel(room.id) + (dir == .increment ? 10 : -10))))
        }
    }

    /// The room in a few words, with the number under the finger while it is dragged
    private func line(_ total: Int, _ on: Int, _ shown: Int) -> String {
        if total == 0 { return home.roomSummary(room.id) }
        if shown == 0 { return "Off" }
        if on == 0 || total == 1 { return "On · \(shown)%" }
        return on == total ? "All on · \(shown)%" : "\(on) of \(total) on · \(shown)%"
    }
}

/// Choose the lights that sit first on Home
struct FavoritesPicker: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(home.rooms.filter { !home.roomDevices($0.id).isEmpty }) { r in
                    Section(r.name) {
                        ForEach(home.roomDevices(r.id)) { d in
                            let fav = home.isPinned("d:\(d.id)")
                            Button { home.togglePin("d:\(d.id)") } label: {
                                HStack {
                                    Text(d.name).foregroundStyle(Theme.text1)
                                    Spacer()
                                    Image(systemName: fav ? "star.fill" : "star").foregroundStyle(fav ? stage.accent : Theme.text4)
                                }
                            }
                            .accessibilityAddTraits(fav ? .isSelected : [])
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Add to Favorites").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .houseSheet([.medium, .large], stage: stage)
    }
}

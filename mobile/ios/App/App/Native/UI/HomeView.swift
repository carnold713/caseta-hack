import SwiftUI

/// Home: the house's rooms and nothing else. The name in the serif, a line saying what is on (tap it for the list),
/// and three buttons: add, settings, and the power (tap for all off, hold for Goodnight). Pinned rooms come first.
/// Every room is a bar: tap it to open the room, tap its power to switch it, drag it sideways to dim it.
struct HomeView: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var adding = false
    @State private var editing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                Group {
                    if !home.ready { waiting } else { content }
                }
                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 32)
            }
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .refreshable { home.connect(); try? await Task.sleep(for: .milliseconds(700)) }
        .scrollContentBackground(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .stageBar(home.homeName)
        .sheet(isPresented: $adding) { AddSheet().environment(\.stage, stage) }
        .sheet(isPresented: $editing) { EditHomeSheet().environment(\.stage, stage) }
        .onReceive(NotificationCenter.default.publisher(for: .casetaEditHome)) { _ in editing = true }
    }

    private var header: some View {
        let lit = !home.litLights.isEmpty
        return StageHeader(title: home.homeName, sub: home.ready ? home.homeLine : home.connText, onSub: { router.whatsOn = true }) {
            HStack(spacing: 4) {
                StageButton(symbol: "plus", label: "Add") { adding = true }
                StageButton(symbol: "slider.vertical.3", label: "Settings") { router.open(.settings) }
                StagePower(on: true, label: lit ? "All off" : "All on", holdLabel: "Goodnight",
                           action: {
                               Recents.shared.seen("goodnight")
                               if lit { home.allOff(); router.armUndo() } else { router.disarmUndo(); home.allOn() }
                           },
                           onHold: { Recents.shared.seen("goodnight"); sayGoodnight(home, router) })
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var waiting: some View {
        VStack(spacing: 14) {
            if home.conn == .off {
                OfflineCard()
            } else {
                ProgressView().tint(Theme.text3).padding(.top, 80)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var content: some View {
        let rooms = home.rooms.filter { !home.roomDevices($0.id).isEmpty }
        let pinned = rooms.filter { home.isPinned("a:\($0.id)") }
        let rest = rooms.filter { !home.isPinned("a:\($0.id)") }
        VStack(alignment: .leading, spacing: 12) {
            // once the night hours start and something is still on, Goodnight comes first
            if DayPhase.now(home) == .night && !home.litLights.isEmpty {
                HoldButton(title: "Goodnight", symbol: "moon.fill", caption: "Hold to turn everything off", dark: true, height: 64) { sayGoodnight(home, router) }
                    .padding(.bottom, 8)
            }
            if home.controllable.isEmpty {
                EmptyHome { adding = true }
            }
            if !pinned.isEmpty {
                SectionHead("Pinned").padding(.top, 2)
                ForEach(pinned) { RoomBar(room: $0) }
            }
            if !rest.isEmpty {
                SectionHead("Rooms").padding(.top, pinned.isEmpty ? 2 : 4)
                ForEach(rest) { RoomBar(room: $0) }
            }
            if !rooms.isEmpty { HintLine(key: "slab", text: "Tap a room to open it. Drag it sideways to dim.").padding(.top, 4) }
        }
        .animation(.snappy, value: pinned.map(\.id))
    }
}

extension Notification.Name {
    static let casetaEditHome = Notification.Name("casetaEditHome")
    static let casetaNewScene = Notification.Name("casetaNewScene")
    static let casetaNewRoutine = Notification.Name("casetaNewRoutine")
}

extension HomeStore {
    /// Under Home's title: what is on, and the first timer counting down
    var homeLine: String {
        let lit = litLights
        var bits = [lit.isEmpty ? "Everything is off" : Words.count(lit.count, "light") + " on"]
        if let t = runningTimers.first, t.ends > Date() {
            bits.append("\(timerSubject(t.key)) off at \(HomeStore.clock(t.ends))")
        }
        return bits.joined(separator: " · ")
    }
}

/// The home can't be reached: said plainly, with a way to try again
struct OfflineCard: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 30, weight: .regular)).foregroundStyle(Theme.text3)
            Text("Can't reach your home").font(.serif(30)).foregroundStyle(Theme.text1).multilineTextAlignment(.center)
            Text("Your phone is online, but the home connector isn't answering. Lights still work from the wall.")
                .font(.ui(.subheadline)).foregroundStyle(Theme.text3).multilineTextAlignment(.center)
            PillButton(title: "Try again", prominent: true) { home.connect() }.frame(maxWidth: 220).padding(.top, 4)
        }
        .padding(24).frame(maxWidth: .infinity).card(26).padding(.top, 40)
    }
}

/// Nothing is set up yet
struct EmptyHome: View {
    var onAdd: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nothing here yet").font(.serif(34)).foregroundStyle(Theme.text1)
            Text("Connect your Lutron bridge or Philips Hue and your rooms show up here.").font(.ui(.subheadline)).foregroundStyle(Theme.text3)
            PillButton(title: "Add a device", symbol: "plus", prominent: true, action: onAdd).padding(.top, 6)
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading).card(26).padding(.top, 20)
    }
}

/// A room as a bar on Home. Its fill is the room's light, deep at the left and soft at the level, and runs as far as
/// the room is bright. Tap the bar to open the room, tap the power to switch it, drag sideways to dim it together.
struct RoomBar: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    let room: Room
    @State private var start: [String: Int] = [:]
    @State private var timing = false

    var body: some View {
        let lights = home.roomLights(room.id)
        let onCount = home.roomOnCount(room.id)
        let on = onCount > 0
        let tint = on ? home.tint(of: lights.filter { home.isOn($0.id) }.map(\.id)) : Theme.blue
        let pinned = home.isPinned("a:\(room.id)")
        Slab(value: on ? home.roomLevel(room.id) : 0, tint: tint, height: 76, radius: 26,
             draggable: lights.contains(where: \.isDimmer),
             onBegin: {
                 Recents.shared.seen("slab")
                 let lit = lights.filter { home.isOn($0.id) }
                 start = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
             },
             onChange: { home.setLevels(key: "a:\(room.id)", start: start, to: $0) },
             onTap: { router.open(.room(room.id)) },
             fill: AnyShapeStyle(tint.barFill), track: Theme.card, fillInk: .white) { shown, ink, meta in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(room.name).font(.ui(size: 17, .semibold, relativeTo: .body)).foregroundStyle(ink).lineLimit(1)
                    Text(line(lights.count, onCount, shown)).font(.ui(size: 13, .medium, relativeTo: .footnote)).monospacedDigit().foregroundStyle(meta).lineLimit(1)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 6)
                if lights.isEmpty { Chevron().padding(.trailing, 8) }
                else { PowerPuck(on: on, tint: tint, size: 48) { home.toggleRoom(room.id) } }
            }
            .padding(.leading, 18).padding(.trailing, 10)
        }
        .contextMenu {
            Button("Open", systemImage: "arrow.right") { router.open(.room(room.id)) }
            if !lights.isEmpty {
                Button(on ? "Turn off" : "Turn on", systemImage: "power") { home.toggleRoom(room.id) }
                Button("Turn off in…", systemImage: "timer") { timing = true }
                let scenes = home.roomScenes(room.id)
                if !scenes.isEmpty {
                    Menu {
                        ForEach(scenes) { p in Button(home.sceneShortName(p)) { home.runScene(p) } }
                    } label: { Label("Set a scene", systemImage: "square.3.layers.3d") }
                }
            }
            Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") { home.togglePin("a:\(room.id)") }
            Button("Edit Home", systemImage: "pencil") { NotificationCenter.default.post(name: .casetaEditHome, object: nil) }
        }
        .sheet(isPresented: $timing) { TimerSheet(target: "a:\(room.id)", name: Words.the(room.name)).environment(\.stage, stage) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(room.name).accessibilityValue(home.roomSummary(room.id))
        .accessibilityHint("Double tap to open. Swipe up or down to dim.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { router.open(.room(room.id)) }
        .accessibilityAction(named: on ? "Turn off" : "Turn on") { home.toggleRoom(room.id) }
        .accessibilityAction(named: pinned ? "Unpin" : "Pin") { home.togglePin("a:\(room.id)") }
        .accessibilityAdjustableAction { dir in
            let lit = lights.filter { home.isOn($0.id) }
            let s = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
            home.setLevels(key: "a:\(room.id)", start: s, to: max(0, min(100, home.roomLevel(room.id) + (dir == .increment ? 10 : -10))))
        }
    }

    /// The room in a few words, with the number under the finger while it is dragged
    private func line(_ total: Int, _ on: Int, _ shown: Int) -> String {
        if total == 0 { return home.roomSummary(room.id) }
        var s: String
        if shown == 0 { s = "Off" }
        else if on == 0 || total == 1 { s = "On · \(shown)%" }
        else { s = on == total ? "All on · \(shown)%" : "\(on) of \(total) on · \(shown)%" }
        if shown > 0, let ends = home.timerEnds("a:\(room.id)"), ends > Date() { s += " · off at \(HomeStore.clock(ends))" }
        return s
    }
}

// ================================================================ add
/// What can be added, from Home's +
struct AddSheet: View {
    @Environment(Router.self) private var router
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Add").font(.serif(36)).foregroundStyle(Theme.text1).padding(.horizontal, 2)
                CardGroup {
                    row("lightbulb", "Lutron device", sub: "Dimmer, switch, Pico…") { go { router.section = .home; router.paths[.home] = [.settings, .addDevice] } }
                    Hairline(inset: 64)
                    row("link", "Philips Hue") { go { router.section = .home; router.paths[.home] = [.settings, .hue] } }
                    Hairline(inset: 64)
                    row("link", "Nanoleaf") { go { router.section = .home; router.paths[.home] = [.settings, .nanoleaf] } }
                    Hairline(inset: 64)
                    row("house", "Room") { newName = ""; naming = true }
                    Hairline(inset: 64)
                    row("square.3.layers.3d", "Scene") { go { router.section = .scenes; router.paths[.scenes] = []; NotificationCenter.default.post(name: .casetaNewScene, object: nil) } }
                    Hairline(inset: 64)
                    row("clock", "Routine") { go { router.section = .automations; router.paths[.automations] = []; NotificationCenter.default.post(name: .casetaNewRoutine, object: nil) } }
                }
            }
            .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .houseSheet([.medium, .large], stage: stage)
        .alert("New room", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Add") {
                let id = home.createRoom(newName)
                go { router.section = .home; router.paths[.home] = [.settings, .roomsManage, .roomManage(id)] }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Then move lights into it.") }
    }

    private func go(_ f: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { f() }
    }
    private func row(_ symbol: String, _ title: String, sub: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text1)
                    .frame(width: 36, height: 36).background(Theme.inset, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.ui(size: 16, .medium, relativeTo: .body)).foregroundStyle(Theme.text1)
                    if let sub { Text(sub).font(.ui(.footnote)).foregroundStyle(Theme.text3) }
                }
                Spacer()
                Chevron()
            }
            .padding(.horizontal, 14).padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// ================================================================ edit home
/// Put the rooms in order and choose which are pinned to the top
struct EditHomeSheet: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(home.filingRooms) { r in
                        let pinned = home.isPinned("a:\(r.id)")
                        HStack {
                            Text(r.name).font(.ui(size: 16, .medium)).foregroundStyle(Theme.text1)
                            Spacer()
                            Button(pinned ? "Pinned" : "Pin") { home.togglePin("a:\(r.id)") }
                                .font(.ui(size: 13, pinned ? .semibold : .medium)).foregroundStyle(pinned ? Theme.text1 : Theme.text3)
                                .buttonStyle(.borderless)
                        }
                        .listRowBackground(Theme.card)
                    }
                    .onMove { from, to in
                        var ids = home.filingRooms.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        home.orderRooms(ids)
                    }
                } header: {
                    Text("Drag to reorder. Pin keeps a room on top. Open a room to move its lights to another room.")
                        .font(.ui(.footnote)).foregroundStyle(Theme.text3).textCase(nil)
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(stage.fade.ignoresSafeArea())
            .navigationTitle("Edit Home").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.font(.ui(.body, .semibold)) } }
        }
        .houseSheet([.large], stage: stage)
    }
}

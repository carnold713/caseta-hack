import SwiftUI

/// Home: the house and every room, one swipe apart. The name on the blue is where you are; swipe it (or tap the
/// next one) to move. Under it is only what you'd reach for there: the brightness, the scenes, and the lights.
/// Naming, pinning, timers and saving a scene are a level down, in the ⋯ menu.
struct HomeView: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(Posture.self) private var posture

    private var places: [(id: String, name: String)] {
        [("house", home.homeName)] + home.rooms.filter { !home.roomDevices($0.id).isEmpty }.map { ($0.id, $0.name) }
    }

    var body: some View {
        GeometryReader { g in
            if g.size.width >= 700 { wide(g.size) } else { tall }
        }
        .background(stage.color.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: router.place)
    }

    /// A wide screen (the iPhone Duo opened): the house and its rooms down the left on the blue, and the one you
    /// picked on a white page to the right, its lights in a grid.
    private func wide(_ size: CGSize) -> some View {
        let place = places.contains { $0.id == router.place } ? router.place : "house"
        let on = place == "house" ? !home.litLights.isEmpty : home.roomOnCount(place) > 0
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(places, id: \.id) { p in
                            let sel = p.id == place
                            let lit = p.id == "house" ? !home.litLights.isEmpty : home.roomOnCount(p.id) > 0
                            Button { withAnimation(.snappy) { router.place = p.id } } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).font(.system(size: 24, weight: .bold)).foregroundStyle(stage.ink.opacity(sel ? 1 : 0.6)).lineLimit(1).minimumScaleFactor(0.7)
                                        Text(p.id == "house" ? home.houseSummary : home.roomSummary(p.id)).font(.footnote.weight(.medium))
                                            .foregroundStyle(stage.ink.opacity(sel ? 0.85 : 0.5)).contentTransition(.numericText())
                                    }
                                    Spacer(minLength: 4)
                                    Circle().fill(stage.ink).frame(width: 8, height: 8).opacity(lit ? (sel ? 1 : 0.6) : 0)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .background(stage.ink.opacity(sel ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(Pressable())
                            .accessibilityAddTraits(sel ? .isSelected : [])
                        }
                    }
                    .padding(.bottom, 20)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.top, 16).padding(.leading, 12).padding(.trailing, 8)
            // partly open like a book, the rooms take the left page and the room the right, nothing across the fold
            .frame(width: posture.verticalFold.map { max(240, $0.midX - 5) } ?? min(320, size.width * 0.34))

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(places.first { $0.id == place }?.name ?? "").font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.text1).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    PlaceMenu(place: place, onSheet: true)
                    if place == "house" || !home.roomLights(place).isEmpty {
                        PowerButton(on: on, size: 44) {
                            if place == "house" { if on { home.allOff() } else { home.allOn() } } else { home.toggleRoom(place) }
                        }
                    }
                }
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 8)
                ScrollView {
                    Group {
                        if !home.ready { ProgressView().tint(Theme.text3).frame(maxWidth: .infinity).padding(.top, 80) }
                        else if place == "house" { HousePane(showRooms: false) }
                        else { RoomPane(roomId: place) }
                    }
                    .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 32)
                    .id(place)
                    .transition(.opacity.combined(with: .offset(x: 12)))
                }
                .scrollIndicators(.hidden)
                .animation(.snappy(duration: 0.3), value: place)
            }
            .background(stage.sheet, in: RoundedRectangle(cornerRadius: Theme.sheetRadius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Theme.sheetRadius, style: .continuous))
            .padding(.vertical, 10).padding(.trailing, 10)
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private var tall: some View {
        @Bindable var router = router
        let place = places.contains { $0.id == router.place } ? router.place : "house"
        let on = place == "house" ? !home.litLights.isEmpty : home.roomOnCount(place) > 0
        return VStack(spacing: 0) {
            PlacePicker(places: places, place: $router.place) {
                PlaceMenu(place: place)
                if place == "house" || !home.roomLights(place).isEmpty {
                    HeaderPower(on: on) {
                        if place == "house" { if on { home.allOff() } else { home.allOn() } } else { home.toggleRoom(place) }
                    }
                }
            }
            .padding(.top, 10).padding(.bottom, 18)

            ScrollView {
                Group {
                    if !home.ready {
                        ProgressView().tint(Theme.text3).frame(maxWidth: .infinity).padding(.top, 80)
                    } else if place == "house" {
                        HousePane()
                    } else {
                        RoomPane(roomId: place)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 40)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
                .id(place)
                .transition(.opacity.combined(with: .offset(y: 12)))
            }
            .scrollIndicators(.hidden)
            .refreshable { home.connect(); try? await Task.sleep(for: .milliseconds(700)) }
            .sheetBody()
            .animation(.snappy(duration: 0.3), value: place)
        }
    }

}

/// Where you are, in large type on the blue. Tap the name and the other places drop down beneath it to pick from.
struct PlacePicker<Trailing: View>: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    let places: [(id: String, name: String)]
    @Binding var place: String
    /// the buttons that share the name's row
    @ViewBuilder var trailing: Trailing
    @State private var open = false

    var body: some View {
        let current = places.first { $0.id == place } ?? places.first
        let others = places.filter { $0.id != current?.id }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
            Button {
                Haptics.play("selection")
                withAnimation(.snappy(duration: 0.3)) { open.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Text(current?.name ?? "").font(.system(size: 34, weight: .bold)).foregroundStyle(stage.ink).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down").font(.system(size: 15, weight: .bold)).foregroundStyle(stage.ink)
                        .frame(width: 30, height: 30).background(stage.ink.opacity(0.18), in: Circle())
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            .accessibilityLabel("\(current?.name ?? ""), choose a room")
            .accessibilityValue(open ? "Open" : "Closed")
            Spacer(minLength: 8)
            trailing
            }

            if open {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(others, id: \.id) { p in
                            let lit = p.id == "house" ? !home.litLights.isEmpty : home.roomOnCount(p.id) > 0
                            Button {
                                withAnimation(.snappy(duration: 0.3)) { place = p.id; open = false }
                            } label: {
                                HStack(spacing: 10) {
                                    Text(p.name).font(.system(size: 24, weight: .bold)).foregroundStyle(stage.ink.opacity(0.7)).lineLimit(1)
                                    Circle().fill(stage.ink).frame(width: 7, height: 7).opacity(lit ? 0.7 : 0)
                                    Spacer(minLength: 8)
                                    Text(p.id == "house" ? home.houseSummary : home.roomSummary(p.id)).font(.footnote.weight(.medium)).foregroundStyle(stage.ink.opacity(0.55)).lineLimit(1)
                                }
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(Pressable())
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .frame(height: min(CGFloat(others.count) * 49, 250))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 24)
        .clipped()
    }
}

/// The ⋯ on the blue: what you do now and then, kept off the page
struct PlaceMenu: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let place: String
    var toolbar = false
    var onSheet = false
    @State private var naming = false
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        let house = place == "house"
        Menu {
            Button("Save as a scene", systemImage: "wand.and.stars") { newName = ""; naming = true }
            if house {
                Button("Nightstand", systemImage: "moon.stars") { router.nightstand = true }
            } else {
                Menu("Turn off in…", systemImage: "moon.zzz") {
                    ForEach([15, 30, 60], id: \.self) { m in Button(m == 60 ? "1 hour" : "\(m) minutes") { home.startTimer("a:\(place)", minutes: m) } }
                }
                let ct = home.roomLights(place).filter(\.ct).map(\.id)
                if !ct.isEmpty {
                    let all = ct.allSatisfy { home.isFollowing($0) }
                    Button(all ? "Stop following the day" : "Follow the day", systemImage: all ? "sun.max.fill" : "sun.max") { home.setFollow(ct, !all); Haptics.play("success") }
                }
                if home.appRooms.contains(where: { $0["id"].string == place }) {
                    Button("Rename", systemImage: "pencil") { newName = home.roomName(place); renaming = true }
                }
            }
        } label: {
            if toolbar { Image(systemName: "ellipsis") }
            else if onSheet {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text2)
                    .frame(width: 44, height: 44).background(Theme.inset, in: Circle())
            } else {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold)).foregroundStyle(stage.ink)
                    .frame(width: 44, height: 44).glassed(Circle(), or: stage.ink.opacity(0.18))
            }
        }
        .accessibilityLabel("More")
        .alert("New scene", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { if !newName.trimmingCharacters(in: .whitespaces).isEmpty { home.saveSceneFromNow(name: newName, room: house ? nil : place); Haptics.play("success") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text(house ? "Saves how every light in the house is right now." : "Saves how \(home.roomName(place))'s lights are right now.") }
        .alert("Rename room", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { if !newName.trimmingCharacters(in: .whitespaces).isEmpty { home.renameRoom(place, newName) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// The number, what it means, and the bar that moves it
struct LevelCard: View {
    let level: Int
    let on: Bool
    let caption: String
    var dimmable = true
    var tint: Color = Theme.blue
    /// when some of the lamps can change their white: the white showing, and what a preset does
    var kelvin: Int? = nil
    var onWhite: ((Int) -> Void)? = nil
    var onBegin: () -> Void = {}
    var onChange: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(on ? (dimmable ? "\(level)%" : "On") : "Off")
                    .font(.system(size: 44, weight: .bold)).foregroundStyle(Theme.text1)
                    .contentTransition(.numericText()).animation(.snappy, value: level).animation(.snappy, value: on)
                Text(caption).font(.subheadline).foregroundStyle(Theme.text3)
            }
            if dimmable { LevelSlider(value: on ? level : 0, height: 64, tint: tint, onBegin: onBegin, onChange: onChange) }
            if let onWhite { WhitePresets(kelvin: on ? kelvin : nil, onPick: onWhite) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(28)
    }
}

/// The whole house: one bar for everything that is on, Goodnight, then each room at a glance.
struct HousePane: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var showRooms = true
    @State private var start: [String: Int] = [:]
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        let lit = home.litLights.count
        let late = NowCard.phase(home) == .night
        VStack(alignment: .leading, spacing: 26) {
            VStack(spacing: 12) {
                // the hour leads: Goodnight comes first once the house's quiet hours start
                if late && lit > 0 { GoodnightButton() } else { NowCard() }
                LevelCard(level: home.houseLevel, on: lit > 0, caption: lit == 0 ? "Every light is off" : lit == 1 ? "1 light on" : "\(lit) lights on",
                          tint: home.tint(of: home.lamps.map(\.id)),
                          onBegin: { start = Dictionary(uniqueKeysWithValues: home.houseLevelTargets.map { ($0, home.level($0)) }) },
                          onChange: { home.setLevels(key: "house", start: start, to: $0) })
                if !(late && lit > 0) { GoodnightButton() }
            }
            TimersStrip()
            if !showRooms { ScenesRow() }
            let favs = home.favorites.compactMap { k -> Device? in k.hasPrefix("d:") ? home.dev(String(k.dropFirst(2))) : nil }.filter { $0.domain != "pico" }
            if !favs.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Favorites").sectionTitle()
                    LazyVGrid(columns: cols, spacing: 12) { ForEach(favs) { DeviceTile(device: $0) } }
                }
            }
            let rooms = home.rooms.filter { !home.roomDevices($0.id).isEmpty }
            if showRooms && !rooms.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Rooms").sectionTitle()
                    ForEach(rooms) { r in RoomCard(room: r) { withAnimation(.snappy) { router.place = r.id } } }
                }
            }
        }
    }
}

/// A room: its brightness, its scenes, its lights. Nothing else.
struct RoomPane: View {
    @Environment(HomeStore.self) private var home
    let roomId: String
    @State private var start: [String: Int] = [:]
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        let lights = home.roomLights(roomId)
        let devices = home.roomDevices(roomId)
        let onCount = home.roomOnCount(roomId)
        VStack(alignment: .leading, spacing: 26) {
            if !lights.isEmpty {
                LevelCard(level: home.roomLevel(roomId), on: onCount > 0,
                          caption: onCount == 0 ? "Lights off" : onCount == lights.count ? (lights.count == 1 ? "Light on" : "All \(lights.count) lights on") : "\(onCount) of \(lights.count) lights on",
                          dimmable: lights.contains(where: \.isDimmer),
                          tint: home.tint(of: lights.map(\.id)).staged,
                          kelvin: lights.first { $0.ct && home.isOn($0.id) && !home.isFollowing($0.id) }.flatMap { home.states[$0.id]?.kelvin },
                          onWhite: lights.contains(where: \.ct) ? { k in
                              let lit = lights.filter { $0.ct && home.isOn($0.id) }
                              home.setColor((lit.isEmpty ? lights.filter(\.ct) : lit).map(\.id), kelvin: k)
                          } : nil,
                          onBegin: {
                              let lit = lights.filter { home.isOn($0.id) }
                              start = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
                          },
                          onChange: { home.setLevels(key: "a:\(roomId)", start: start, to: $0) })
                RoomLightKeys(lights: lights).padding(.top, -14)
            }
            let scenes = home.roomScenes(roomId)
            if !scenes.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Scenes").sectionTitle()
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(scenes) { p in
                                SceneChip(name: home.sceneShortName(p), showing: home.sceneShowing(roomId) == p.id) { home.runScene(p) }
                                    .contextMenu { SceneMenu(scene: p) }
                            }
                        }
                        .padding(.vertical, 12)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -20).contentMargins(.horizontal, 20, for: .scrollContent).padding(.vertical, -12)
                }
            }
            if !devices.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text(devices.count == lights.count ? "Lights" : "Devices").sectionTitle()
                    LazyVGrid(columns: cols, spacing: 12) { ForEach(devices) { DeviceTile(device: $0) } }
                }
            }
        }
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
                Circle().fill(Color.accentColor.opacity(0.12))
                Circle().trim(from: 0, to: progress).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)).padding(1.5)
                Image(systemName: "moon.fill").foregroundStyle(Color.accentColor)
                    .scaleEffect(holding ? 1.15 : 1).animation(.spring(response: 0.3, dampingFraction: 0.6), value: holding)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text("Goodnight").font(.body.weight(.bold)).foregroundStyle(Theme.text1)
                Text(holding ? "Keep holding" : "Hold to turn everything off").font(.footnote).foregroundStyle(Theme.text3)
            }
            Spacer()
        }
        .padding(12)
        .card(24)
        .contentShape(Rectangle())
        .scaleEffect(holding ? 0.97 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: holding)
        .onLongPressGesture(minimumDuration: 0.9, maximumDistance: 30) {
            home.goodnight()
            withAnimation { progress = 0; holding = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { router.nightstand = true }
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

/// Sleep timers that are counting down. Shown only while one is.
struct TimersStrip: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        let ts = home.runningTimers
        if !ts.isEmpty {
            VStack(spacing: 10) {
                ForEach(ts, id: \.key) { t in
                    HStack(spacing: 12) {
                        Image(systemName: "moon.zzz.fill").foregroundStyle(Color.accentColor)
                            .frame(width: 40, height: 40).background(Color.accentColor.opacity(0.12), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.name.prefix(1).uppercased() + t.name.dropFirst()).font(.body.weight(.semibold)).foregroundStyle(Theme.text1)
                            Text("Off at \(t.ends.formatted(date: .omitted, time: .shortened))").font(.footnote).foregroundStyle(Theme.text3)
                        }
                        Spacer()
                        Text(timerInterval: Date()...max(Date(), t.ends), countsDown: true).monospacedDigit().font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                        Button { home.cancelTimer(t.key) } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.text2).frame(width: 32, height: 32) }
                            .buttonStyle(KeyStyle(shape: Circle(), flat: true)).accessibilityLabel("Cancel timer")
                    }
                    .padding(12).card(24)
                }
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
                Row(symbol: "clock", title: "Next: \(r.name)", sub: "\(at.formatted(date: .omitted, time: .shortened)) · \(home.describe(r.actions))") { Chevron() }
            }
            .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
        }
    }
}

/// A display of the house, read from across the room: the top half of a half-open iPhone Duo, and the second page of
/// an open one before anything is opened.
struct LaptopDisplay: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router

    var body: some View {
        GeometryReader { g in
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            // side by side when there is room, stacked on a narrow page
            let layout = g.size.width < 440 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 28)) : AnyLayout(HStackLayout(alignment: .center, spacing: 28))
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    Text(ctx.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 64, weight: .bold)).foregroundStyle(stage.ink)
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(home.homeName + " · " + home.houseSummary).font(.title3.weight(.medium)).foregroundStyle(stage.ink.opacity(0.8))
                    if let t = home.runningTimers.first {
                        Label { Text(timerInterval: Date()...max(Date(), t.ends), countsDown: true).monospacedDigit() } icon: { Image(systemName: "moon.zzz.fill") }
                            .foregroundStyle(stage.ink)
                    }
                }
                if g.size.width >= 440 { Spacer(minLength: 0) }
                // every room as a column: tall and white when it is bright
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(home.rooms.filter { !home.roomLights($0.id).isEmpty }.prefix(8)) { r in
                        let on = home.roomOnCount(r.id) > 0, lv = home.roomLevel(r.id)
                        Button { router.section = .home; router.place = r.id } label: {
                            VStack(spacing: 6) {
                                GeometryReader { g in
                                    VStack { Spacer(minLength: 0)
                                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white)
                                            .frame(height: max(0, g.size.height * CGFloat(on ? lv : 0) / 100))
                                    }
                                }
                                .frame(width: 34)
                                .background(stage.ink.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Text(r.name).font(.caption2.weight(.medium)).foregroundStyle(stage.ink.opacity(0.8)).lineLimit(1).frame(width: 52)
                            }
                        }
                        .buttonStyle(.plain)
                        .animation(.snappy, value: lv)
                    }
                }
                .frame(maxHeight: 240)
            }
            .padding(.horizontal, 32).padding(.vertical, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        }
        .background(stage.color)
    }
}

/// The house's scenes in a row, where there is room for them
struct ScenesRow: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        let all = home.scenes
        if !all.isEmpty || !home.lutronScenes.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Scenes").sectionTitle()
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(all) { p in SceneChip(name: p.name, showing: p.area.map { home.sceneShowing($0) == p.id } ?? false) { home.runScene(p) } }
                        ForEach(home.lutronScenes) { s in SceneChip(name: s.name, lutron: true) { home.runLutronScene(s) } }
                    }
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -24).contentMargins(.horizontal, 24, for: .scrollContent).padding(.vertical, -12)
            }
        }
    }
}


/// Under a room's brightness: its lamps follow the day, and the whole room takes one color
struct RoomLightKeys: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    let lights: [Device]
    @State private var picking = false

    var body: some View {
        let ct = lights.filter(\.ct).map(\.id)
        let color = lights.filter(\.color).map(\.id)
        if !ct.isEmpty || !color.isEmpty {
            HStack(spacing: 10) {
                if !ct.isEmpty {
                    let all = ct.allSatisfy { home.isFollowing($0) }
                    Button { home.setFollow(ct, !all); Haptics.play("success") } label: {
                        HStack(spacing: 8) {
                            Image(systemName: all ? "sun.max.fill" : "sun.max").font(.subheadline.weight(.semibold)).foregroundStyle(all ? stage.accent : Theme.text2)
                            Text("Follow the day").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 4)
                            TileSwitch(on: all, ink: stage.accent) { home.setFollow(ct, !all); Haptics.play("success") }.frame(height: 28)
                        }
                        .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(KeyStyle(shape: Capsule()))
                    .accessibilityLabel("Follow the day").accessibilityValue(all ? "On" : "Off")
                }
                if !color.isEmpty {
                    PillButton(title: "Color", symbol: "paintpalette") { picking = true }
                        .frame(maxWidth: ct.isEmpty ? .infinity : 120)
                }
            }
            .sheet(isPresented: $picking) {
                VStack(alignment: .leading, spacing: 18) {
                    let lit = color.filter { home.isOn($0) }
                    ColorControls(ids: lit.isEmpty ? color : lit)
                    Spacer(minLength: 0)
                }
                .padding(24).padding(.top, 8)
                .presentationDetents([.height(440)])
                .presentationDragIndicator(.visible)
                .presentationBackground(stage.sheet)
                .presentationCornerRadius(Theme.sheetRadius)
            }
        }
    }
}


/// What fits the hour, first on Home: the morning's scene, lights left on in daylight, the evening's scene.
/// Nothing shows when the hour has nothing to offer.
struct NowCard: View {
    @Environment(HomeStore.self) private var home
    enum Phase { case morning, day, evening, night }

    static func minutes(_ hm: String?) -> Int? {
        guard let p = hm?.split(separator: ":"), p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }
    static func phase(_ home: HomeStore, at date: Date = Date()) -> Phase {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 12) * 60 + (c.minute ?? 0)
        let sunrise = minutes(home.sun["sunrise"].string) ?? 390
        let sunset = minutes(home.sun["sunset"].string) ?? 1080
        let night = minutes(home.settings["night_start"].string) ?? 1350
        // quiet hours that start after midnight belong to the small hours
        let late = night >= 720 ? (now >= night || now < 240) : (now >= night && now < 240)
        if late { return .night }
        if now >= sunset - 30 { return .evening }
        if now < max(sunrise + 180, 600) && now >= 240 { return .morning }
        return .day
    }

    private func scene(_ moods: [String], _ words: [String]) -> Scene? {
        let house = home.scenes.filter { $0.area == nil }
        return house.first { moods.contains($0.mood ?? "") } ?? house.first { s in words.contains { s.name.localizedCaseInsensitiveContains($0) } }
    }

    var body: some View {
        TimelineView(.everyMinute) { t in
            let phase = NowCard.phase(home, at: t.date)
            let lit = home.litLights.count
            switch phase {
            case .morning:
                if let s = scene(["bright"], ["morning", "bright", "day"]) {
                    row("sunrise.fill", "Morning", home.sun["sunrise"].string.map { "Sunrise at \(ClockRow.words($0))" } ?? "Start the day", s.name) { home.runScene(s) }
                }
            case .day:
                if lit > 0 {
                    row("sun.max.fill", "Daylight", lit == 1 ? "1 light is on" : "\(lit) lights are on", "Turn off") { home.allOff() }
                }
            case .evening:
                if let s = scene(["relax", "dinner", "movie"], ["evening", "relax", "wind", "dinner", "cozy"]) {
                    row("sunset.fill", "Evening", home.sun["sunset"].string.map { "Sunset at \(ClockRow.words($0))" } ?? "The sun is down", s.name) { home.runScene(s) }
                }
            case .night:
                EmptyView()
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ sub: String, _ action: String, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).symbolRenderingMode(.multicolor).font(.system(size: 18))
                .frame(width: 44, height: 44).background(Color.accentColor.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.bold)).foregroundStyle(Theme.text1)
                Text(sub).font(.footnote).foregroundStyle(Theme.text3).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: run) {
                Text(action).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    .padding(.horizontal, 16).frame(minHeight: 40)
                    .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(Pressable())
        }
        .padding(12)
        .card(24)
    }
}

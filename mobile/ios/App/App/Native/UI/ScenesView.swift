import SwiftUI

/// Every scene, by where it applies. A scene shows what it will do before you tap it: one bar per light, as tall as
/// it is bright, in the white or color it takes. Tap to set it; the ⋯ on a tile opens it for editing.
struct ScenesView: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var capturing = false
    @State private var deleting: Scene?
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        let byRoom = Dictionary(grouping: home.scenes) { $0.area ?? "" }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StageHeader(title: "Scenes", sub: nil) {
                    StageButton(symbol: "plus", label: "New scene") { capturing = true }
                }
                .padding(.top, 8)
                VStack(alignment: .leading, spacing: 12) {
                    if home.scenes.isEmpty && home.lutronScenes.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("No scenes yet").font(.serif(34)).foregroundStyle(Theme.text1)
                            Text("Set the lights how you like them, then tap + to keep it as a scene.").font(.ui(.subheadline)).foregroundStyle(Theme.text3)
                            PillButton(title: "New scene", symbol: "plus", prominent: true) { capturing = true }.padding(.top, 6)
                        }
                        .padding(22).frame(maxWidth: .infinity, alignment: .leading).card(26)
                    }
                    if let p = home.hourScene { ForRightNow(scene: p).padding(.bottom, 8) }
                    if let house = byRoom[""], !house.isEmpty { group("Whole house", house) }
                    ForEach(home.rooms.filter { byRoom[$0.id] != nil }) { r in group(r.name, home.roomScenes(r.id)) }
                    if !home.lutronScenes.isEmpty {
                        SectionHead("From the Lutron app").padding(.top, 8)
                        LazyVGrid(columns: cols, spacing: 10) {
                            ForEach(home.lutronScenes) { s in
                                SceneTile(name: s.name, sub: "Lutron", levels: [:], showing: false) { home.runLutronScene(s) }
                            }
                        }
                        Text("Edit these in the Lutron app.").font(.ui(.footnote)).foregroundStyle(Theme.text3).padding(.leading, 2)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 32)
            }
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .stageBar("Scenes")
        .sheet(isPresented: $capturing) { CaptureSheet(roomId: nil).environment(\.stage, stage) }
        .onReceive(NotificationCenter.default.publisher(for: .casetaNewScene)) { _ in capturing = true }
        .confirmationDialog("Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete scene", role: .destructive) { if let s = deleting { home.deleteScene(s.id) } }
        } message: { Text("The lights stay as they are.") }
    }

    @ViewBuilder private func group(_ title: String, _ scenes: [Scene]) -> some View {
        SectionHead(title).padding(.top, 8)
        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(scenes) { p in
                SceneTile(name: home.sceneShortName(p), sub: p.levels.isEmpty ? "No lights" : Words.count(p.levels.count, "light"), levels: p.levels,
                          showing: home.levelsMatch(p.levels)) { home.runScene(p) }
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { router.open(.scene(p.id)) }
                        if let a = p.area { Button("Show in its room", systemImage: "house") { router.section = .home; router.paths[.home] = [.room(a)] } }
                        Button("Duplicate", systemImage: "plus.square.on.square") { home.duplicateScene(p) }
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = p }
                    }
            }
        }
    }
}

/// The scene the hour suggests, large, in its own colors, with a play button
struct ForRightNow: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let scene: Scene
    var body: some View {
        let colors = ScenePalette.bars(scene.levels, home: home).filter { $0.level > 0 }.map(\.color)
        let c = colors.first ?? Color(hex: 0xFF8C36)
        let stage = Stage(light: c, colors: RootView.distinct(colors).count > 1 ? Array(RootView.distinct(colors).prefix(3)) : [])
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("For right now · \(DayPhase.now(home).title)").font(.ui(size: 13, .medium)).opacity(0.9)
                Text(home.sceneShortName(scene)).font(.serif(52)).lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 8)
            Button { Haptics.play("success"); home.runScene(scene) } label: {
                Image(systemName: "play.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(c.heroDeep)
                    .frame(width: 48, height: 48).background(Color.white, in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            }
            .buttonStyle(Pressable())
            .accessibilityLabel("Set \(scene.name)")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 20)
        .background { HeroBackground(stage: stage).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)) }
        .shadow(color: c.heroDeep.opacity(0.2), radius: 14, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .onTapGesture { router.open(.scene(scene.id)) }
        .accessibilityElement(children: .combine)
    }
}

extension DayPhase {
    var title: String {
        switch self { case .morning: return "Morning"; case .day: return "Daytime"; case .evening: return "Evening"; case .night: return "Night" }
    }
}

extension HomeStore {
    func duplicateScene(_ p: Scene) {
        guard var raw = config["presets"].array.first(where: { $0["id"].string == p.id }) else { return }
        let taken = Set(scenes.map { $0.name.lowercased() })
        var i = 2
        while taken.contains("\(p.name) \(i)".lowercased()) { i += 1 }
        raw["id"] = .s(Self.uid()); raw["name"] = .s("\(p.name) \(i)"); raw["edited"] = true
        editConfig { c in c["presets"] = .array(c["presets"].array + [raw]) }
        Haptics.play("success")
    }
}

/// A scene as a tile: a round swatch of its colors, its name and how many lights. Black while it is showing.
struct SceneTile: View {
    @Environment(HomeStore.self) private var home
    let name: String
    let sub: String
    let levels: [String: JSON]
    let showing: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let colors = ScenePalette.bars(levels, home: home).filter { $0.level > 0 }.map(\.color)
        Button { Haptics.play("success"); action() } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(colors.count > 1 ? AnyShapeStyle(LinearGradient(colors: Array(RootView.distinct(colors).prefix(3)).map(\.heroVivid) + [colors[0].heroVivid.mixed(with: .white, 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(LinearGradient(colors: [(colors.first ?? Color(hex: 0xD9D5CF)).heroVivid, (colors.first ?? Color(hex: 0xEDEAE6)).mixed(with: .white, 0.6)], startPoint: .leading, endPoint: .trailing)))
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.05), lineWidth: 1))
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.ui(size: 16, .semibold, relativeTo: .body)).lineLimit(1)
                    Text(showing ? sub + " · on now" : sub).font(.ui(size: 13, .medium, relativeTo: .footnote)).opacity(0.7).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(showing ? Color.white : Theme.text1)
            .padding(.horizontal, 14).frame(height: 70)
            .background(showing ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(Theme.card), in: shape)
            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
            .contentShape(shape)
        }
        .buttonStyle(Pressable())
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: showing)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(showing ? [.isButton, .isSelected] : .isButton)
    }
}

/// Keeping the lights as they are now as a new scene: a name, how much it holds, and whether it goes on Home
struct CaptureSheet: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    let roomId: String?
    @State private var name = ""
    @State private var onHome = false
    @State private var skipOff = false
    @FocusState private var typing: Bool

    var body: some View {
        let ids = (roomId.map { home.roomDevices($0) } ?? home.lamps).filter { $0.domain != "cover" }.map(\.id)
        let kept = skipOff ? ids.filter { home.isOn($0) } : ids
        let levels: [String: JSON] = Dictionary(uniqueKeysWithValues: kept.compactMap { id in home.sceneLevelNow(id).map { (id, $0) } })
        VStack(alignment: .leading, spacing: 16) {
            Text("New scene").font(.ui(.title2, .bold)).foregroundStyle(Theme.text1)
            ZStack(alignment: .bottomLeading) {
                Theme.nightWell
                ScenePalette(levels: levels, height: 44, max: 14, poured: true).padding(14)
            }
            .frame(height: 74).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            TextField("Name", text: $name).font(.ui(.body, .semibold)).focused($typing).submitLabel(.done)
                .padding(.horizontal, 16).frame(height: 52).card(20)
            Text("Saves \(Words.count(kept.count, "light")) as \(kept.count == 1 ? "it is" : "they are") now" + (roomId.map { " in \(Words.the(home.roomName($0)))" } ?? ""))
                .font(.ui(.footnote)).foregroundStyle(Theme.text3).padding(.leading, 4)
            VStack(spacing: 0) {
                Toggle(isOn: $skipOff) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Leave out lights that are off").font(.ui(.subheadline, .medium)).foregroundStyle(Theme.text1)
                        Text(skipOff ? "Lights that are off are left out." : "Lights that are off are saved as off.").font(.ui(.caption)).foregroundStyle(Theme.text3)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                Hairline(inset: 16)
                Toggle(isOn: $onHome) { Text("Add to Home").font(.ui(.subheadline, .medium)).foregroundStyle(Theme.text1) }
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .tint(stage.accent).card(22)
            Spacer(minLength: 0)
            PillButton(title: "Save", prominent: true) {
                let n = name.trimmingCharacters(in: .whitespaces)
                let id = home.saveScene(name: n.isEmpty ? home.sceneNameSuggestion(room: roomId) : n, room: roomId, levels: levels)
                if onHome { home.togglePin("p:\(id)") }
                Haptics.play("success"); dismiss()
            }
            .disabled(kept.isEmpty).opacity(kept.isEmpty ? 0.5 : 1)
        }
        .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 12)
        .onAppear { name = home.sceneNameSuggestion(room: roomId) }
        .houseSheet([.height(470), .large], stage: stage)
    }
}

extension HomeStore {
    @discardableResult
    func saveScene(name: String, room rid: String?, levels: [String: JSON]) -> String {
        let id = Self.uid()
        let p: JSON = ["id": .s(id), "name": .s(name), "levels": .object(levels), "area": rid.map { .s($0) } ?? .null, "edited": true]
        editConfig { c in c["presets"] = .array(c["presets"].array + [p]) }
        return id
    }
    /// The look a scene keeps for a light
    func sceneLook(_ v: JSON, device d: Device) -> Look {
        guard d.hasLooks else { return .plain }
        if v["follow"].bool == true { return .day }
        if let h = v["hex"].string { return .color(h) }
        if let k = v["kelvin"].int { return .white(k) }
        return .plain
    }
    func setSceneLook(_ id: String, device: String, look: Look) {
        updateScene(id) { p in
            var lv = p["levels"]
            var o: JSON = ["level": .n(Swift.max(1, Scene.levelOf(lv[device])))]
            switch look {
            case .day: o["follow"] = true
            case .white(let k): o["kelvin"] = .n(k)
            case .color(let h): o["hex"] = .s(h)
            case .gradient(let g): if let h = g.first { o["hex"] = .s(h) }
            default: break
            }
            lv[device] = o
            p["levels"] = lv
        }
    }
}

/// One scene, opened: set it, bring it up to date from the lights, and change what it keeps for each light.
/// Changes here change the scene only; the lights move when the scene is set.
struct SceneEditView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    let sceneId: String
    @State private var name = ""
    @State private var confirmDelete = false
    @State private var looking: String?

    var body: some View {
        if let p = home.scenes.first(where: { $0.id == sceneId }) {
            let ids = p.levels.keys.filter { home.dev($0) != nil }.sorted { (home.dev($0)?.name ?? "") < (home.dev($1)?.name ?? "") }
            let pool = (p.area.map { home.roomDevices($0) } ?? home.controllable).filter { p.levels[$0.id] == nil && $0.domain != "cover" }
            let pinned = home.isPinned("p:\(p.id)")
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    TextField("Name", text: $name).font(.ui(.title3, .bold)).submitLabel(.done).onSubmit { save(p) }
                        .padding(.horizontal, 18).frame(height: 56).card(22)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            PillButton(title: "Set it now", symbol: "play.fill", prominent: true) { home.runScene(p) }
                            PillButton(title: "Update from now", symbol: "arrow.triangle.2.circlepath") { home.recaptureScene(p.id); Haptics.play("success") }
                        }
                        Text("Set the scene, adjust the real lights, then update.").font(.ui(.footnote)).foregroundStyle(Theme.text3).padding(.leading, 4)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Lights").sectionTitle().accessibilityAddTraits(.isHeader)
                        if ids.isEmpty { Text("This scene has no lights").font(.ui(.subheadline)).foregroundStyle(Theme.text3).padding(.leading, 4) }
                        ForEach(ids, id: \.self) { id in
                            if let d = home.dev(id) { SceneLightSlab(scene: p, device: d, value: p.levels[id] ?? .null) { looking = id } }
                        }
                        if !pool.isEmpty {
                            Menu {
                                ForEach(pool) { d in
                                    Button(p.area == nil ? "\(d.name) · \(home.roomName(home.roomId(of: d)))" : d.name) {
                                        home.updateScene(p.id) { s in var lv = s["levels"]; lv[d.id] = home.sceneLevelNow(d.id) ?? .n(0); s["levels"] = lv }
                                    }
                                }
                            } label: {
                                Label("Add a light", systemImage: "plus").font(.ui(.subheadline, .semibold)).foregroundStyle(stage.accent)
                                    .frame(maxWidth: .infinity, minHeight: 52).background(stage.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            }
                        }
                        Text("Changes here don't touch the lights until you set the scene.").font(.ui(.footnote)).foregroundStyle(Theme.text3).padding(.leading, 4)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 32)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .pushedSheet(home.sceneShortName(p))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(pinned ? "Remove from Home" : "Add to Home", systemImage: pinned ? "minus.circle" : "house") { home.togglePin("p:\(p.id)") }
                        Button("Duplicate", systemImage: "plus.square.on.square") { home.duplicateScene(p) }
                        Menu("Move to", systemImage: "arrow.right.square") {
                            Button("Whole house") { home.updateScene(p.id) { $0["area"] = .null } }
                            ForEach(home.filingRooms) { r in Button(r.name) { home.updateScene(p.id) { $0["area"] = .s(r.id) } } }
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: { BarIcon("ellipsis") }
                    .accessibilityLabel("More")
                }
            }
            .onAppear { name = p.name }
            .onDisappear { save(p) }
            .confirmationDialog("Delete \(p.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { home.deleteScene(p.id); dismiss() }
            }
            .sheet(isPresented: Binding(get: { looking != nil }, set: { if !$0 { looking = nil } })) {
                if let id = looking, let d = home.dev(id) {
                    LookEditor(modes: d.lookModes.filter { $0 != .effect }, look: home.sceneLook(p.levels[id] ?? .null, device: d), lit: true,
                               header: "\(d.name) in \(home.sceneShortName(p))",
                               leftOut: { _ in "This changes the scene, not the light." },
                               apply: { home.setSceneLook(p.id, device: id, look: $0) })
                    .environment(\.stage, stage)
                }
            }
        } else {
            ContentUnavailableView("This scene is gone", systemImage: "swatchpalette").frame(maxWidth: .infinity, maxHeight: .infinity).pushedSheet("")
        }
    }

    private func save(_ p: Scene) {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty && n != p.name { home.renameScene(p.id, n) }
    }
}

/// A light in a scene, as the same bar it is everywhere else: drag for how bright the scene sets it
private struct SceneLightSlab: View {
    @Environment(HomeStore.self) private var home
    let scene: Scene
    let device: Device
    let value: JSON
    var onLook: () -> Void

    var body: some View {
        let d = device
        let level = d.domain == "fan" ? FanSpeed(rawValue: value.string ?? "Off")?.level ?? 0 : Scene.levelOf(value)
        let look = home.sceneLook(value, device: d)
        let tint: Color = Scene.hexOf(value).flatMap { Color(hexString: $0) } ?? Scene.kelvinOf(value).map { Color(kelvin: $0) } ?? (look == .day ? Color(kelvin: home.dayKelvin ?? 3500) : d.isLamp ? Color(kelvin: 2900) : Theme.blue)
        HStack(spacing: 10) {
            Slab(value: level, tint: tint, height: 56, radius: 20, draggable: d.domain != "switch", steps: d.domain == "fan" ? 4 : 0, live: false,
                 onChange: { n in
                     if d.domain == "fan" { home.updateScene(scene.id) { s in var lv = s["levels"]; lv[d.id] = .s(FanSpeed.at(n).rawValue); s["levels"] = lv } }
                     else { home.setSceneLevel(scene.id, device: d.id, level: n) }
                 },
                 onTap: { if d.domain == "switch" { home.setSceneLevel(scene.id, device: d.id, level: level > 0 ? 0 : 100) } }) { shown, ink, meta in
                HStack {
                    Text(d.name).font(.ui(.subheadline, .bold)).foregroundStyle(ink).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(DeviceTile.value(d, shown: shown, on: shown > 0, home: home)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(meta)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 18)
            }
            if d.hasLooks {
                Button(action: onLook) { LookSwatch(look: look == .plain ? .white(2700) : look, size: 38).padding(5) }
                    .buttonStyle(Pressable())
                    .accessibilityLabel("Look").accessibilityValue(home.lookText(look, now: false))
            }
        }
        .contextMenu {
            Button("Remove from the scene", systemImage: "minus.circle", role: .destructive) {
                home.updateScene(scene.id) { s in var lv = s["levels"]; lv[d.id] = .null; s["levels"] = lv }
            }
        }
    }
}

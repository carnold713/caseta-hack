import SwiftUI

/// Every scene, by room: tap to set it, hold for more.
struct ScenesView: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var naming = false
    @State private var newName = ""
    @State private var renameScene: Scene?
    private let cols = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        GeometryReader { g in page(wide: g.size.width >= 700) }
    }

    /// One block per room that has scenes
    private var sections: [AnyView] {
        let byRoom = Dictionary(grouping: home.scenes) { $0.area ?? "" }
        var out: [AnyView] = []
        if let house = byRoom[""], !house.isEmpty { out.append(AnyView(group("Whole house", house))) }
        for rid in home.rooms.map(\.id) where byRoom[rid] != nil { out.append(AnyView(group(home.roomName(rid), byRoom[rid] ?? [], room: rid))) }
        if !home.lutronScenes.isEmpty {
            out.append(AnyView(VStack(alignment: .leading, spacing: 12) {
                Text("In the Lutron app").sectionTitle()
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(home.lutronScenes) { s in
                        SceneTile(name: s.name, sub: "Lutron", lutron: true, showing: false) { home.runLutronScene(s) }
                            .contextMenu { Button(home.isPinned("s:\(s.id)") ? "Unpin" : "Pin to Home", systemImage: "pin") { home.togglePin("s:\(s.id)") } }
                    }
                }
            }))
        }
        return out
    }

    private func page(wide: Bool) -> some View {
        VStack(spacing: 0) {
          BlueHeader(title: "Scenes") {
              CircleIconButton(symbol: "plus", label: "New scene from now") { newName = ""; naming = true }
          }
          ScrollView {
            let blocks = sections
            Group {
                if home.scenes.isEmpty && home.lutronScenes.isEmpty {
                    ContentUnavailableView("No scenes yet", systemImage: "wand.and.stars", description: Text("Set the lights how you like them, then tap + to keep it as a scene."))
                } else if wide {
                    // two columns of rooms, so an opened screen is filled rather than left blank
                    HStack(alignment: .top, spacing: 28) {
                        ForEach(0..<2, id: \.self) { c in
                            VStack(alignment: .leading, spacing: 26) {
                                ForEach(Array(blocks.enumerated()).filter { $0.offset % 2 == c }, id: \.offset) { $0.element }
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(Array(blocks.enumerated()), id: \.offset) { $0.element }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 40)
          }
          .scrollIndicators(.hidden)
          .sheetBody()
        }
        .background(stage.color.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert("New scene", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { if !newName.trimmingCharacters(in: .whitespaces).isEmpty { home.saveSceneFromNow(name: newName, room: nil); Haptics.play("success") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Saves how every light in the house is right now.") }
        .alert("Rename scene", isPresented: Binding(get: { renameScene != nil }, set: { if !$0 { renameScene = nil } })) {
            TextField("Name", text: $newName)
            Button("Save") { if let s = renameScene { home.renameScene(s.id, newName) }; renameScene = nil }
            Button("Cancel", role: .cancel) { renameScene = nil }
        }
    }

    private func group(_ title: String, _ scenes: [Scene], room: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).sectionTitle()
            LazyVGrid(columns: cols, spacing: 12) {
                ForEach(scenes) { p in
                    SceneTile(name: home.sceneShortName(p), sub: p.levels.count == 1 ? "1 light" : "\(p.levels.count) lights", lutron: false, showing: room.map { home.sceneShowing($0) == p.id } ?? false,
                              more: { router.open(.scene(p.id)) }) { home.runScene(p) }
                        .contextMenu {
                            Button("Set it", systemImage: "play") { home.runScene(p) }
                            Button("Edit", systemImage: "slider.horizontal.3") { router.open(.scene(p.id)) }
                            Button(home.isPinned("p:\(p.id)") ? "Unpin from Home" : "Pin to Home", systemImage: "pin") { home.togglePin("p:\(p.id)") }
                            Button("Rename", systemImage: "pencil") { newName = p.name; renameScene = p }
                            Button("Delete", systemImage: "trash", role: .destructive) { home.deleteScene(p.id) }
                        }
                }
            }
        }
    }
}

struct SceneTile: View {
    let name: String
    let sub: String
    let lutron: Bool
    let showing: Bool
    /// opens the scene's own page, where it is edited; nil for a scene the app cannot change
    var more: (() -> Void)? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: lutron ? "sparkles" : "wand.and.stars").font(.title3)
                    .foregroundStyle(showing ? Theme.tileOnInk : (lutron ? Theme.lutron : Theme.copper))
                Spacer(minLength: 0)
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(showing ? Theme.tileOnInk : Theme.text1).lineLimit(2).multilineTextAlignment(.leading)
                Text(showing ? "Showing now" : sub).font(.caption).foregroundStyle(showing ? Theme.tileOnMeta : Theme.text3)
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        }
        .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), lit: showing))
        .overlay(alignment: .topTrailing) {
            if let more {
                Button(action: more) {
                    Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold))
                        .foregroundStyle(showing ? Theme.tileOnInk : Theme.text2)
                        .frame(width: 32, height: 32)
                        .background(showing ? Color.white.opacity(0.2) : Theme.inset, in: Circle())
                        .padding(6).contentShape(Rectangle())
                }
                .buttonStyle(Pressable())
                .padding(4)
                .accessibilityLabel("Edit \(name)")
            }
        }
    }
}

/// One scene: its name and how bright it sets each light. Every change saves as it is made.
struct SceneEditView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    let sceneId: String
    @State private var name = ""
    @State private var confirmDelete = false

    var body: some View {
        if let p = home.scenes.first(where: { $0.id == sceneId }) {
            let ids = p.levels.keys.filter { home.dev($0) != nil }.sorted { (home.dev($0)?.name ?? "") < (home.dev($1)?.name ?? "") }
            let pool = (p.area.map { home.roomDevices($0) } ?? home.lamps).filter { p.levels[$0.id] == nil && $0.domain != "cover" }
            Form {
                Section {
                    TextField("Name", text: $name).onSubmit { save(p) }
                    Button("Set it now", systemImage: "play.fill") { home.runScene(p) }
                }
                Section {
                    ForEach(ids, id: \.self) { id in
                        SceneLightRow(sceneId: p.id, deviceId: id, value: p.levels[id] ?? .null)
                    }
                    .onDelete { at in
                        let gone = at.map { ids[$0] }
                        home.updateScene(p.id) { s in var lv = s["levels"]; for g in gone { lv[g] = .null }; s["levels"] = lv }
                    }
                    if !pool.isEmpty {
                        Menu {
                            ForEach(pool) { d in
                                Button(d.name) { home.updateScene(p.id) { s in var lv = s["levels"]; lv[d.id] = home.sceneLevelNow(d.id) ?? .n(0); s["levels"] = lv } }
                            }
                        } label: { Label("Add a light", systemImage: "plus") }
                    }
                } header: { Text("Lights") } footer: { Text("Swipe a light left to take it out of the scene.") }
                Section {
                    Button("Use how the lights are now", systemImage: "camera.metering.center.weighted") { home.recaptureScene(p.id); Haptics.play("success") }
                } footer: { Text("Set the lights the way you want them, then tap this to keep it.") }
                Section {
                    Button(home.isPinned("p:\(p.id)") ? "Unpin from Home" : "Pin to Home", systemImage: "pin") { home.togglePin("p:\(p.id)") }
                    Button("Delete scene", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
            .besideBar()
            .pushedSheet(home.sceneShortName(p))
            .onAppear { name = p.name }
            .onDisappear { save(p) }
            .confirmationDialog("Delete \(p.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { home.deleteScene(p.id); dismiss() }
            }
        } else {
            ContentUnavailableView("This scene is gone", systemImage: "wand.and.stars").frame(maxWidth: .infinity, maxHeight: .infinity).pushedSheet("")
        }
    }

    private func save(_ p: Scene) {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty && n != p.name { home.renameScene(p.id, n) }
    }
}

/// A light in a scene: its name, and a slider for how bright the scene sets it
private struct SceneLightRow: View {
    @Environment(HomeStore.self) private var home
    let sceneId: String
    let deviceId: String
    let value: JSON
    @State private var level: Double = 0
    @State private var dragging = false

    var body: some View {
        let d = home.dev(deviceId)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(d?.name ?? "Light").foregroundStyle(Theme.text1)
                Spacer()
                Text(label).foregroundStyle(Theme.text3).monospacedDigit().contentTransition(.numericText())
            }
            if d?.domain == "light" {
                Slider(value: $level, in: 0...100, step: 1) { editing in
                    dragging = editing
                    if !editing { home.setSceneLevel(sceneId, device: deviceId, level: Int(level)) }
                }
                if d?.ct == true {
                    Toggle(isOn: Binding(get: { value["follow"].bool == true }, set: { on in
                        home.updateScene(sceneId) { p in
                            var lv = p["levels"]
                            lv[deviceId] = on ? .object(["level": .number(level), "follow": .bool(true)]) : .number(level)
                            p["levels"] = lv
                        }
                        Haptics.play("selection")
                    })) {
                        Label("Follow the day", systemImage: "sun.max").font(.subheadline)
                    }
                }
            } else if d?.domain == "switch" {
                Toggle("On in this scene", isOn: Binding(get: { level > 0 }, set: { v in level = v ? 100 : 0; home.setSceneLevel(sceneId, device: deviceId, level: v ? 100 : 0) }))
                    .font(.subheadline)
            }
        }
        .padding(.vertical, 4)
        .onAppear { level = Double(Scene.levelOf(value)) }
        .onChange(of: value) { _, v in if !dragging { level = Double(Scene.levelOf(v)) } }
    }

    private var label: String {
        if case .string(let s) = value { return s }
        return level > 0 ? "\(Int(level))%" : "Off"
    }
}

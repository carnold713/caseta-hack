import SwiftUI

/// Every scene, by room: tap to set it, hold for more.
struct ScenesView: View {
    @Environment(HomeStore.self) private var home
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
        .background(Theme.blue.ignoresSafeArea())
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
                    SceneTile(name: home.sceneShortName(p), sub: p.levels.count == 1 ? "1 light" : "\(p.levels.count) lights", lutron: false, showing: room.map { home.sceneShowing($0) == p.id } ?? false) { home.runScene(p) }
                        .contextMenu {
                            Button("Set it", systemImage: "play") { home.runScene(p) }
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
    }
}

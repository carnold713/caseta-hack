import SwiftUI

struct RoomsView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    private let cols = [GridItem(.adaptive(minimum: 260), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(title: "Rooms")
                Button { router.open(.scenes) } label: {
                    Row(symbol: "wand.and.stars", title: "All scenes", sub: "\(home.scenes.count + home.lutronScenes.count) scenes") { Chevron() }
                        .card(18)
                }
                .buttonStyle(Pressable())
                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(home.rooms) { r in RoomCard(room: r) }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// A room: its light, On and Off, one bar for the room, its scenes, and every light in it.
struct RoomView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let roomId: String
    @State private var start: [String: Int] = [:]
    @State private var naming = false
    @State private var newName = ""
    @State private var renaming = false
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        let room = home.room(roomId) ?? Room(id: roomId, name: home.roomName(roomId))
        let on = home.roomOnCount(roomId) > 0
        let lights = home.roomLights(roomId)
        let devices = home.roomDevices(roomId)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ZStack(alignment: .bottomLeading) {
                    RoomBackdrop(room: room, on: on, level: home.roomLevel(roomId))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(room.name).font(.system(size: 32, weight: .bold)).foregroundStyle(Theme.text1)
                        Text(home.roomSummary(roomId)).font(.subheadline).foregroundStyle(on ? Theme.copperHi : Theme.text3)
                            .contentTransition(.numericText())
                    }
                    .padding(20)
                }
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))

                if !lights.isEmpty {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            PillButton(title: "On", symbol: "lightbulb.fill", prominent: on) { home.roomPower(roomId, on: true) }
                            PillButton(title: "Off", symbol: "power", prominent: false) { home.roomPower(roomId, on: false) }
                        }
                        if lights.contains(where: \.isDimmer) {
                            LevelSlider(value: home.roomLevel(roomId), onBegin: {
                                let lit = lights.filter { home.isOn($0.id) }
                                start = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
                            }, onChange: { home.setLevels(key: "a:\(roomId)", start: start, to: $0) })
                        }
                    }
                }

                let scenes = home.roomScenes(roomId)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Scenes").sectionTitle()
                        Spacer()
                        Button { newName = ""; naming = true } label: { Label("Save as scene", systemImage: "plus") }.font(.subheadline.weight(.medium))
                    }
                    if scenes.isEmpty {
                        Text("Set the lights how you like them, then save it as a scene.").font(.subheadline).foregroundStyle(Theme.text3)
                    } else {
                        ScrollView(.horizontal) {
                            HStack(spacing: 10) {
                                ForEach(scenes) { p in
                                    SceneChip(name: home.sceneShortName(p), showing: home.sceneShowing(roomId) == p.id) { home.runScene(p) }
                                        .contextMenu { SceneMenu(scene: p) }
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text(devices.count == 1 ? "1 device" : "\(devices.count) devices").sectionTitle()
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(devices) { DeviceTile(device: $0) }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
            .frame(maxWidth: 680).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.bg)
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(home.isPinned("a:\(roomId)") ? "Unpin from Home" : "Pin to Home", systemImage: "pin") { home.togglePin("a:\(roomId)") }
                    Button("Sleep timer, 30 min", systemImage: "moon.zzz") { home.startTimer("a:\(roomId)", minutes: 30) }
                    if home.appRooms.contains(where: { $0["id"].string == roomId }) {
                        Button("Rename", systemImage: "pencil") { newName = room.name; renaming = true }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .alert("New scene", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { if !newName.trimmingCharacters(in: .whitespaces).isEmpty { home.saveSceneFromNow(name: newName, room: roomId); Haptics.play("success") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Saves how \(room.name)'s lights are right now.") }
        .alert("Rename room", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { if !newName.trimmingCharacters(in: .whitespaces).isEmpty { home.renameRoom(roomId, newName) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct SceneMenu: View {
    @Environment(HomeStore.self) private var home
    let scene: Scene
    @State private var renaming = false
    var body: some View {
        Button("Set it", systemImage: "play") { home.runScene(scene) }
        Button(home.isPinned("p:\(scene.id)") ? "Unpin from Home" : "Pin to Home", systemImage: "pin") { home.togglePin("p:\(scene.id)") }
        Button("Delete", systemImage: "trash", role: .destructive) { home.deleteScene(scene.id) }
    }
}

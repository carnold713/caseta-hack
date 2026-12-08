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
    private let cols = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    enum Extra: String, Identifiable { case look, timer, capture; var id: String { rawValue } }

    var body: some View {
        let lights = home.roomLights(roomId)
        let devices = home.roomDevices(roomId)
        let onCount = home.roomOnCount(roomId)
        let on = onCount > 0
        let ids = lights.map(\.id)
        let lookIds = lights.filter(\.hasLooks).map(\.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if devices.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "square.dashed").font(.system(size: 36)).foregroundStyle(Theme.text4)
                        Text("Nothing in this room yet").font(.headline).foregroundStyle(Theme.text1)
                        PillButton(title: "Move a light in") { router.open(.roomManage(roomId)) }.frame(maxWidth: 240)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 60)
                }
                if !lights.isEmpty {
                    VStack(spacing: 12) {
                        Slab(value: on ? home.roomLevel(roomId) : 0, tint: on ? home.tint(of: ids) : stage.accent, height: 72, radius: 26,
                             draggable: lights.contains(where: \.isDimmer),
                             onBegin: {
                                 let lit = lights.filter { home.isOn($0.id) }
                                 start = Dictionary(uniqueKeysWithValues: (lit.isEmpty ? lights : lit).map { ($0.id, home.level($0.id)) })
                             },
                             onChange: { home.setLevels(key: "a:\(roomId)", start: start, to: $0) },
                             onTap: { home.toggleRoom(roomId) }) { shown, ink, meta in
                            HStack(spacing: 10) {
                                Text(shown > 0 ? "\(shown)%" : "Off").font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(ink)
                                    .contentTransition(.numericText())
                                Text(shown == 0 ? (lights.contains(where: \.isDimmer) ? "Drag to turn on" : "Tap to turn on") : lights.count == 1 ? "On" : onCount == lights.count || onCount == 0 ? "All on" : "\(onCount) of \(lights.count) on")
                                    .font(.subheadline.weight(.medium)).foregroundStyle(meta).lineLimit(1)
                                Spacer(minLength: 6)
                                if let ends = home.timerEnds("a:\(roomId)"), ends > Date() {
                                    Label { Text(timerInterval: Date()...ends, countsDown: true).monospacedDigit() } icon: { Image(systemName: "timer") }
                                        .font(.footnote.weight(.semibold)).foregroundStyle(meta).labelStyle(.titleAndIcon)
                                }
                                PowerPuck(on: on, tint: home.tint(of: ids), size: 40) { home.toggleRoom(roomId) }
                            }
                            .padding(.leading, 20).padding(.trailing, 10)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Brightness").accessibilityValue(home.roomSummary(roomId))
                        .accessibilityAddTraits(.isButton).accessibilityAction { home.toggleRoom(roomId) }
                        if !lookIds.isEmpty {
                            let look = home.look(of: lookIds)
                            let lit = lookIds.contains { home.isOn($0) }
                            LookStrip(look: look, lit: lit, text: !lit ? home.comesOnText(look) : home.looksMixed(lookIds) ? "Mixed looks" : nil) { sheet = .look }
                        }
                    }
                }
                let scenes = home.roomScenes(roomId)
                if !lights.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(scenes) { p in
                                SceneChip(name: home.sceneShortName(p), showing: home.sceneShowing(roomId) == p.id) { home.runScene(p) }
                                    .contextMenu {
                                        Button("Edit", systemImage: "slider.horizontal.3") { router.section = .scenes; router.paths[.scenes] = [.scene(p.id)] }
                                        Button("Delete", systemImage: "trash", role: .destructive) { home.deleteScene(p.id) }
                                    }
                            }
                            Button { sheet = .capture } label: {
                                HStack(spacing: 6) { Image(systemName: "plus").font(.footnote.weight(.bold)); Text(scenes.isEmpty ? "Save as a scene" : "New") }
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text2)
                                    .padding(.horizontal, 16).frame(height: 44).background(Theme.inset, in: Capsule())
                            }
                            .buttonStyle(Pressable())
                            .accessibilityLabel("Save as a scene")
                        }
                        .padding(.vertical, 10)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -20).contentMargins(.horizontal, 20, for: .scrollContent).padding(.vertical, -10)
                }
                if !devices.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(devices.count == lights.count ? "Lights" : "Lights & devices").sectionTitle().accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: cols, spacing: 12) { ForEach(devices) { DeviceTile(device: $0) } }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 32)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .pushedSheet(home.roomName(roomId))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if !lights.isEmpty {
                        Button("Turn off in…", systemImage: "timer") { sheet = .timer }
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

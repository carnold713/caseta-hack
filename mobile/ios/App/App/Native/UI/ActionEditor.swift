import SwiftUI

/// What a press or a routine does, picked rather than typed: a room, a light or the whole house, and what happens
/// to it; or a scene. Anything more involved (a different way at night, steps one after another) is kept as it was
/// and can still be changed in the web app's editor.
struct ActionEditor: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    let title: String
    var allowHold = false
    var current: [JSON]
    var onSave: ([JSON]?) -> Void

    enum What: String, CaseIterable, Identifiable {
        case on, off, toggle, level, brighten, dim, scene, timer, nothing
        var id: String { rawValue }
        var label: String {
            switch self {
            case .on: return "Turn on"
            case .off: return "Turn off"
            case .toggle: return "Turn on or off"
            case .level: return "Set brightness"
            case .brighten: return "Brighten while held"
            case .dim: return "Dim while held"
            case .scene: return "Set a scene"
            case .timer: return "Sleep timer"
            case .nothing: return "Nothing"
            }
        }
    }

    @State private var what: What = .toggle
    @State private var target = "h:all"
    @State private var level = 50.0
    @State private var minutes = 30
    @State private var scene = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("What", selection: $what) {
                        ForEach(What.allCases.filter { allowHold || ($0 != .brighten && $0 != .dim) }) { Text($0.label).tag($0) }
                    }
                }
                if what == .scene {
                    Section("Scene") {
                        Picker("Scene", selection: $scene) {
                            ForEach(home.scenes) { Text($0.name).tag("p:\($0.id)") }
                            ForEach(home.lutronScenes) { Text($0.name + " (Lutron)").tag("s:\($0.id)") }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                } else if what != .nothing {
                    Section("Which lights") {
                        Picker("Lights", selection: $target) {
                            Text("Everything").tag("h:all")
                            ForEach(home.rooms) { r in Text(r.name).tag("a:\(r.id)") }
                            ForEach(home.controllable) { d in Text("\(d.name) · \(home.roomName(home.roomId(of: d)))").tag("d:\(d.id)") }
                        }
                        .pickerStyle(.navigationLink)
                    }
                    if what == .level {
                        Section("Brightness") {
                            HStack { Slider(value: $level, in: 1...100, step: 1); Text("\(Int(level))%").monospacedDigit().frame(width: 48) }
                        }
                    }
                    if what == .timer {
                        Section("After") {
                            Stepper("\(minutes) min", value: $minutes, in: 5...240, step: 5)
                        }
                    }
                }
                if !current.isEmpty {
                    Section("Now") { Text(home.describe(current)).foregroundStyle(.secondary) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(build()); Haptics.play("success"); dismiss() }.disabled(what == .scene && scene.isEmpty) }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.large])
    }

    private func build() -> [JSON]? {
        let t = JSON.s(target)
        switch what {
        case .nothing: return nil
        case .on: return [["type": "level", "target": t, "level": "on"]]
        case .off: return [["type": "level", "target": t, "level": "off"]]
        case .toggle: return [["type": "level", "target": t, "level": "toggle"]]
        case .level: return [["type": "level", "target": t, "level": .n(Int(level))]]
        case .brighten: return [["type": "raise", "target": t]]
        case .dim: return [["type": "lower", "target": t, "floor": 1]]
        case .timer: return [["type": "timer", "target": t, "minutes": .n(minutes)]]
        case .scene:
            let id = String(scene.dropFirst(2))
            return scene.hasPrefix("p:") ? [["type": "preset", "preset_id": .s(id)]] : [["type": "scene", "scene_id": .s(id)]]
        }
    }

    private func load() {
        scene = home.scenes.first.map { "p:\($0.id)" } ?? home.lutronScenes.first.map { "s:\($0.id)" } ?? ""
        guard let a = current.first else { what = .nothing; return }
        if let t = a["target"].string { target = t }
        switch a["type"].string {
        case "level":
            switch a["level"] { case .string("on"): what = .on; case .string("off"): what = .off; case .string("toggle"): what = .toggle; default: what = .level; level = a["level"].double ?? 50 }
        case "raise": what = .brighten
        case "lower": what = .dim
        case "timer": what = .timer; minutes = a["minutes"].int ?? 30
        case "preset": what = .scene; scene = "p:" + (a["preset_id"].string ?? "")
        case "scene": what = .scene; scene = "s:" + (a["scene_id"].string ?? "")
        default: what = .toggle
        }
    }
}

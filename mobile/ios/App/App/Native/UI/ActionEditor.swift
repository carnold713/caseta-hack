import SwiftUI

/// What a remote button or a routine does, chosen rather than typed: what happens, to which lights, and how much.
/// A remote button can do something else in the night hours. The sentence at the bottom is what will be saved.
struct ActionEditor: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    let title: String
    var remote = false
    var allowHold = false
    /// a remote button with nothing of its own yet
    var unset = false
    var current: [JSON]
    var night: [JSON]? = nil
    /// day actions (nil: as set in the Lutron app; empty: nothing), and night actions when they differ
    var onSave: ([JSON]?, [JSON]?) -> Void

    enum What: String, CaseIterable, Identifiable {
        case on, off, toggle, level, up, down, look, scene, timer, fan, shade, brighten, dim, nothing, lutron
        var id: String { rawValue }
        var label: String {
            switch self {
            case .on: return "Turn on"
            case .off: return "Turn off"
            case .toggle: return "Turn on or off"
            case .level: return "Set brightness"
            case .look: return "Set a look"
            case .scene: return "Set a scene"
            case .timer: return "Turn off in…"
            case .up: return "A little brighter"
            case .down: return "A little dimmer"
            case .fan: return "Set fan speed"
            case .shade: return "Move a shade"
            case .brighten: return "Brighten while held"
            case .dim: return "Dim while held"
            case .nothing: return "Do nothing"
            case .lutron: return "As set in the Lutron app"
            }
        }
        var needsTarget: Bool { ![.scene, .nothing, .lutron].contains(self) }
    }

    struct Draft: Equatable {
        var what: What = .toggle
        /// one or more: the whole house, rooms, light sets or single lights
        var targets: [String] = ["h:all"]
        var level = 60
        var minutes = 30
        /// how far a little brighter or dimmer goes on each press, in percent
        var step = 10
        var scene = ""
        var look: Look = .white(2700)
        var fan: FanSpeed = .medium
        var shade = "raise"
        /// more steps than this editor shows: kept as they are until replaced
        var kept: [JSON]? = nil
    }

    @State private var day = Draft()
    @State private var dark = Draft()
    @State private var sameAtNight = true
    @State private var side = "day"
    @State private var pickingLook = false
    /// The form shows again each time "Which" comes back from the list of lights. Read the saved button once,
    /// or the choice just made is thrown away and an unset button goes back to the Lutron app.
    @State private var loaded = false

    private var draft: Binding<Draft> { side == "night" ? $dark : $day }

    var body: some View {
        let d = draft.wrappedValue
        let nightOff = side == "night" && sameAtNight
        NavigationStack {
            Form {
                if remote {
                    Section {
                        Picker("When", selection: $side) { Text("Day").tag("day"); Text("Night").tag("night") }.pickerStyle(.segmented)
                        if side == "night" { Toggle("Same as day", isOn: $sameAtNight) }
                    } footer: {
                        if side == "night" { Text("Night is \(HomeStore.clock(home.settings["night_start"].string ?? "22:30")) to \(HomeStore.clock(home.settings["night_end"].string ?? "06:30")).") }
                    }
                    .listRowBackground(Theme.surface)
                }
                if let kept = d.kept, !nightOff {
                    Section {
                        Text(home.describe(kept)).foregroundStyle(Theme.text1)
                        Button("Replace") { draft.wrappedValue.kept = nil }
                    } footer: { Text("This has \(kept.count) steps. Replace it to edit here.") }
                    .listRowBackground(Theme.surface)
                } else if !nightOff {
                    Section("What") {
                        Picker("What", selection: draft.what) {
                            ForEach(options) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.menu).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .listRowBackground(Theme.surface)
                    if d.what == .scene {
                        Section("Scene") {
                            if home.scenes.isEmpty && home.lutronScenes.isEmpty { Text("No scenes yet").foregroundStyle(Theme.text3) }
                            Picker("Scene", selection: draft.scene) {
                                ForEach(home.scenes) { Text($0.name).tag("p:\($0.id)") }
                                ForEach(home.lutronScenes) { Text("\($0.name) · Lutron").tag("s:\($0.id)") }
                            }
                            .pickerStyle(.inline).labelsHidden()
                        }
                        .listRowBackground(Theme.surface)
                    } else if d.what.needsTarget {
                        Section("Which") {
                            NavigationLink {
                                TargetPicker(what: d.what, picked: draft.targets)
                            } label: {
                                Text(fits(d) ? Words.list(d.targets.map(label)) : "Choose").foregroundStyle(Theme.text1).lineLimit(2)
                            }
                        }
                        .listRowBackground(Theme.surface)
                        switch d.what {
                        case .level:
                            Section("Brightness") {
                                Slab(value: d.level, tint: stage.accent, height: 52, radius: 18, onChange: { draft.wrappedValue.level = max(1, $0) }) { shown, ink, _ in
                                    Text("\(max(1, shown))%").font(.body.weight(.bold)).monospacedDigit().foregroundStyle(ink).padding(.horizontal, 18)
                                }
                                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                            }
                            .listRowBackground(Theme.surface)
                        case .look:
                            Section("Look") {
                                Button { pickingLook = true } label: {
                                    HStack(spacing: 12) {
                                        LookSwatch(look: d.look, size: 30)
                                        Text(home.lookText(d.look, now: false)).foregroundStyle(Theme.text1)
                                        Spacer(); Chevron()
                                    }
                                }
                            }
                            .listRowBackground(Theme.surface)
                        case .up, .down:
                            Section {
                                Stepper("\(d.step)% each press", value: draft.step, in: 5...25, step: 5)
                            } header: { Text("Step") } footer: { Text("Only lights that are already on change. Dimming stops at 1% and never turns a light off.") }
                            .listRowBackground(Theme.surface)
                        case .timer:
                            Section("After") {
                                Stepper(MinuteRing.words(d.minutes), value: draft.minutes, in: 5...240, step: 5)
                            }
                            .listRowBackground(Theme.surface)
                        case .fan:
                            Section("Speed") {
                                Picker("Speed", selection: draft.fan) { ForEach(FanSpeed.allCases, id: \.self) { Text($0.label).tag($0) } }
                                    .pickerStyle(.menu).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .listRowBackground(Theme.surface)
                        case .shade:
                            Section("Position") {
                                Picker("Position", selection: draft.shade) { Text("Open").tag("raise"); Text("Stop").tag("stop"); Text("Close").tag("lower") }.pickerStyle(.segmented)
                            }
                            .listRowBackground(Theme.surface)
                        default: EmptyView()
                        }
                    }
                }
                Section {
                    let acts = nightOff ? build(day) : build(d)
                    Text(acts.map { $0.isEmpty ? "do nothing" : Words.lower(Words.imperative(home.describe($0))) } ?? "do what the Lutron app set")
                        .font(.body.weight(.semibold)).foregroundStyle(Theme.text1)
                    if let why = invalid { Text(why).font(.footnote).foregroundStyle(Theme.red) }
                } header: { Text("It will") }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(stage.sheet.ignoresSafeArea())
            .tint(stage.accent)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(build(day), remote && !sameAtNight ? build(dark) : nil)
                        Haptics.play("success"); dismiss()
                    }
                    .fontWeight(.semibold).disabled(invalid != nil)
                }
            }
            .onAppear(perform: load)
            .onChange(of: draft.wrappedValue.what) { _, w in
                // a kind of action that the chosen lights cannot do: start from the first that can
                let ok = targets(w)
                if w.needsTarget {
                    let kept = draft.wrappedValue.targets.filter(ok.contains)
                    draft.wrappedValue.targets = kept.isEmpty ? Array(ok.prefix(1)) : kept
                }
                if w == .scene, draft.wrappedValue.scene.isEmpty { draft.wrappedValue.scene = home.scenes.first.map { "p:\($0.id)" } ?? home.lutronScenes.first.map { "s:\($0.id)" } ?? "" }
            }
            .onChange(of: sameAtNight) { _, same in if !same { dark = day } }
            .sheet(isPresented: $pickingLook) {
                LookEditor(modes: [.day, .white, .color], look: d.look, lit: true, apply: { draft.wrappedValue.look = $0 })
                    .environment(\.stage, stage)
            }
        }
        .presentationDetents([.large])
        .presentationBackground(stage.sheet)
        .presentationCornerRadius(Theme.sheetRadius)
    }

    private var options: [What] {
        What.allCases.filter { w in
            switch w {
            case .brighten, .dim: return allowHold
            case .lutron: return remote
            case .fan: return home.controllable.contains { $0.domain == "fan" }
            case .shade: return home.controllable.contains { $0.domain == "cover" }
            case .look: return home.lamps.contains(where: \.hasLooks)
            default: return true
            }
        }
    }

    private var invalid: String? {
        func check(_ d: Draft) -> String? {
            if d.kept != nil { return nil }
            if d.what == .scene && d.scene.isEmpty { return "Choose a scene" }
            if d.what.needsTarget && !fits(d) { return "Choose which lights" }
            return nil
        }
        return check(day) ?? (remote && !sameAtNight ? check(dark) : nil)
    }

    // ---------------------------------------------------------------- targets
    private func fits(_ d: Draft) -> Bool { let ok = targets(d.what); return !d.targets.isEmpty && d.targets.allSatisfy(ok.contains) }
    /// Everything this kind of action can be pointed at, in the order the list shows it
    func targets(_ w: What) -> [String] { targetGroups(w, home).flatMap(\.items) }
    private func label(_ t: String) -> String { ActionEditor.label(t, home) }

    static func label(_ t: String, _ home: HomeStore) -> String {
        switch t {
        case "h:all": return "Whole house"
        case "h:fans": return "All fans"
        case "h:shades": return "All shades"
        default:
            let id = String(t.dropFirst(2))
            if t.hasPrefix("a:") { return home.roomName(id) }
            if t.hasPrefix("g:") { return home.lightSets.first { $0["id"].string == id }?["name"].string ?? "Light set" }
            return home.dev(id)?.name ?? "A light that's gone"
        }
    }

    // ---------------------------------------------------------------- to and from the hub's actions
    private func build(_ d: Draft) -> [JSON]? {
        if let kept = d.kept { return kept }
        let t: JSON = d.targets.count == 1 ? .s(d.targets[0]) : .list(d.targets)
        switch d.what {
        case .lutron: return nil
        case .nothing: return []
        case .on: return [["type": "level", "target": t, "level": "on"]]
        case .off: return [["type": "level", "target": t, "level": "off"]]
        case .toggle: return [["type": "level", "target": t, "level": "toggle"]]
        case .level: return [["type": "level", "target": t, "level": .n(d.level)]]
        case .up: return [["type": "step", "target": t, "delta": .n(d.step)]]
        case .down: return [["type": "step", "target": t, "delta": .n(-d.step)]]
        case .brighten: return [["type": "raise", "target": t]]
        case .dim: return [["type": "lower", "target": t, "floor": 1]]
        case .timer: return [["type": "timer", "target": t, "minutes": .n(d.minutes)]]
        case .fan: return [["type": "fan", "target": t, "speed": .s(d.fan.rawValue)]]
        case .shade: return [["type": .s(d.shade), "target": t]]
        case .look:
            switch d.look {
            case .day: return [["type": "color", "target": t, "follow": true]]
            case .color(let h): return [["type": "color", "target": t, "hex": .s(h)]]
            case .gradient(let g): return [["type": "color", "target": t, "hex": .s(g.first ?? "#FF8A3D")]]
            case .white(let k): return [["type": "color", "target": t, "kelvin": .n(k)]]
            default: return [["type": "color", "target": t, "kelvin": 2700]]
            }
        case .scene:
            let id = String(d.scene.dropFirst(2))
            return d.scene.hasPrefix("p:") ? [["type": "preset", "preset_id": .s(id)]] : [["type": "scene", "scene_id": .s(id)]]
        }
    }

    private func read(_ actions: [JSON]?, fallback: What) -> Draft {
        var d = Draft()
        d.scene = home.scenes.first.map { "p:\($0.id)" } ?? home.lutronScenes.first.map { "s:\($0.id)" } ?? ""
        guard let actions else { d.what = fallback; return d }
        if actions.isEmpty { d.what = .nothing; return d }
        if actions.count > 1 { d.kept = actions; return d }
        let a = actions[0]
        if let t = a["target"].string { d.targets = [t] } else if case .array = a["target"] { d.targets = a["target"].strings }
        let shade = !home.targetDevices(a["target"]).isEmpty && home.targetDevices(a["target"]).allSatisfy { home.dev($0)?.domain == "cover" }
        switch a["type"].string {
        case "level":
            switch a["level"] { case .string("on"): d.what = .on; case .string("off"): d.what = .off; case .string("toggle"): d.what = .toggle; default: d.what = .level; d.level = a["level"].int ?? 60 }
        case "raise": if shade { d.what = .shade; d.shade = "raise" } else { d.what = .brighten }
        case "lower": if shade { d.what = .shade; d.shade = "lower" } else { d.what = .dim }
        case "stop": d.what = .shade; d.shade = "stop"
        case "step":
            let delta = a["delta"].int ?? 10
            let ds = home.targetDevices(a["target"])
            if !ds.isEmpty && ds.allSatisfy({ home.dev($0)?.domain == "fan" }) { d.kept = actions } else { d.what = delta > 0 ? .up : .down; d.step = max(5, min(25, abs(delta))) }
        case "timer": d.what = .timer; d.minutes = a["minutes"].int ?? 30
        case "fan": d.what = .fan; d.fan = FanSpeed(rawValue: a["speed"].string ?? "") ?? .medium
        case "preset": d.what = .scene; d.scene = "p:" + (a["preset_id"].string ?? "")
        case "scene": d.what = .scene; d.scene = "s:" + (a["scene_id"].string ?? "")
        case "color":
            d.what = .look
            if a["follow"].bool == true { d.look = .day } else if let h = a["hex"].string { d.look = .color(h) } else { d.look = .white(a["kelvin"].int ?? 2700) }
        default: d.kept = actions
        }
        if (d.what == .brighten || d.what == .dim) && !allowHold { d.kept = actions }
        return d
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        day = read(unset ? nil : current, fallback: remote ? .lutron : .on)
        if let night { dark = read(night, fallback: .nothing); sameAtNight = false } else { dark = day }
    }
}

/// What an action can be pointed at, in groups: the house, rooms, light sets, then single lights by room
@MainActor func targetGroups(_ w: ActionEditor.What, _ home: HomeStore) -> [(title: String?, items: [String])] {
    func fits(_ d: Device) -> Bool {
        switch w {
        case .fan: return d.domain == "fan"
        case .shade: return d.domain == "cover"
        case .look: return d.hasLooks
        case .level, .up, .down, .brighten, .dim: return d.isDimmer
        default: return d.isLamp
        }
    }
    var out: [(String?, [String])] = []
    switch w {
    case .fan: out.append((nil, ["h:fans"]))
    case .shade: out.append((nil, ["h:shades"]))
    default:
        out.append((nil, ["h:all"]))
        let rooms = home.rooms.filter { home.roomDevices($0.id).contains(where: fits) }.map { "a:\($0.id)" }
        if !rooms.isEmpty { out.append(("Rooms", rooms)) }
        let sets = home.lightSets.compactMap { $0["id"].string }.map { "g:\($0)" }
        if !sets.isEmpty && w != .look { out.append(("Light sets", sets)) }
    }
    for r in home.rooms {
        let ds = home.roomDevices(r.id).filter(fits).map { "d:\($0.id)" }
        if !ds.isEmpty { out.append((r.name, ds)) }
    }
    return out.map { (title: $0.0, items: $0.1) }
}

/// The list an action's lights are picked from
struct TargetPicker: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    let what: ActionEditor.What
    /// several can be picked; the whole house (or all fans, all shades) stands alone
    @Binding var picked: [String]
    @State private var query = ""

    private func toggle(_ t: String) {
        if t.hasPrefix("h:") { picked = [t] }
        else if picked.contains(t) { if picked.count > 1 { picked.removeAll { $0 == t } } }
        else { picked = picked.filter { !$0.hasPrefix("h:") } + [t] }
        Haptics.play("selection")
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let groups = targetGroups(what, home).map { g in (title: g.title, items: g.items.filter { q.isEmpty || ActionEditor.label($0, home).lowercased().contains(q) }) }.filter { !$0.items.isEmpty }
        List {
            if groups.isEmpty { Text("Nothing here can do that").foregroundStyle(Theme.text3).listRowBackground(Theme.surface) }
            else if q.isEmpty {
                Section { EmptyView() } footer: { Text("Pick as many lights and rooms as you like. They all do the same thing.") }
            }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                Section {
                    ForEach(g.items, id: \.self) { t in
                        Button { toggle(t) } label: {
                            HStack {
                                Text(ActionEditor.label(t, home)).foregroundStyle(Theme.text1)
                                Spacer()
                                if picked.contains(t) { Image(systemName: "checkmark").font(.body.weight(.bold)).foregroundStyle(stage.accent) }
                            }
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: { if let t = g.title { Text(t) } }
            }
        }
        .scrollContentBackground(.hidden)
        .background(stage.sheet.ignoresSafeArea())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search lights and rooms")
        .navigationTitle(picked.count > 1 ? "\(picked.count) chosen" : "Which").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) } }
    }
}

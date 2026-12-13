import SwiftUI
import UniformTypeIdentifiers

// Setting the house up, a level below Settings: its rooms, what each light is, light sets, the evening, where the
// home is, and press timing. Each page is a grouped form on the sheet.

extension View {
    func setupPage(_ title: String, scrolled: String? = nil) -> some View {
        besideBar().pushedSheet(title, scrolled: scrolled)
            .font(.ui(size: 15, relativeTo: .body))
            .environment(\.defaultMinListRowHeight, 54)
            .listSectionSpacing(18)
    }
}

/// A time of day kept as "HH:mm", the way the hub keeps it
struct ClockRow: View {
    let title: String
    let hm: String
    let set: (String) -> Void
    var body: some View {
        DatePicker(title, selection: Binding(get: { ClockRow.date(hm) }, set: { set(ClockRow.hm($0)) }), displayedComponents: .hourAndMinute)
    }
    static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 0, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func words(_ hm: String) -> String { date(hm).formatted(date: .omitted, time: .shortened) }
}

/// A number picked from a few, as a menu on the row
struct ChoiceRow<T: Hashable>: View {
    let title: String
    let value: T
    let options: [(T, String)]
    let set: (T) -> Void
    var body: some View {
        Picker(title, selection: Binding(get: { value }, set: set)) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
    }
}

// ================================================================ rooms
/// Every room: add one, open one to rename it and move lights in and out
struct RoomsManageView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var adding = false
    @State private var newName = ""
    @State private var deleting: Room?

    var body: some View {
        List {
            Section {
                ForEach(home.filingRooms) { r in
                    NavigationLink(value: Dest.roomManage(r.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).foregroundStyle(Theme.text1)
                            Text(contents(r.id)).font(.ui(.footnote)).foregroundStyle(Theme.text3)
                        }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { deleting = r }.tint(.red) }
                }
                .onMove { from, to in
                    var ids = home.filingRooms.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    home.orderRooms(ids)
                }
            } footer: { Text("This is the order on Home. Drag to change it.") }
            Section {
                Button { newName = ""; adding = true } label: { Label("Add a room", systemImage: "plus") }
            }
        }
        .setupPage("Rooms")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton().tint(.white) } }
        .alert("New room", isPresented: $adding) {
            TextField("Name", text: $newName)
            Button("Add") { let id = home.createRoom(newName); router.open(.roomManage(id)) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(deleting?.name ?? "this room")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete room", role: .destructive) { if let r = deleting { home.deleteRoom(r.id) } }
        } message: { Text("Its lights stay in your home. Move them to another room afterwards.") }
    }

    private func contents(_ rid: String) -> String {
        let ds = home.roomDevices(rid)
        let lights = ds.filter(\.isLamp).count, fans = ds.filter { $0.domain == "fan" }.count, shades = ds.filter { $0.domain == "cover" }.count
        var bits: [String] = []
        if lights > 0 { bits.append("\(lights) light\(lights == 1 ? "" : "s")") }
        if fans > 0 { bits.append("\(fans) fan\(fans == 1 ? "" : "s")") }
        if shades > 0 { bits.append("\(shades) shade\(shades == 1 ? "" : "s")") }
        return bits.isEmpty ? "Nothing yet" : bits.joined(separator: " · ")
    }
}

/// One room: its name, what is in it, and everything that could be moved into it
struct RoomManageView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    let roomId: String
    @State private var name = ""
    @State private var confirmDelete = false

    var body: some View {
        let mine = home.roomDevices(roomId) + home.remotes.filter { home.roomId(of: $0) == roomId }
        let others = (home.controllable + home.remotes).filter { home.roomId(of: $0) != roomId }
        Form {
            Section("Name") {
                TextField("Room", text: $name).onSubmit { home.renameRoom(roomId, name) }
            }
            Section {
                if mine.isEmpty { Text("Nothing in this room yet.").foregroundStyle(Theme.text3) }
                ForEach(mine) { d in
                    HStack {
                        Image(systemName: d.symbol).foregroundStyle(Theme.text2).frame(width: 28)
                        Text(d.name).foregroundStyle(Theme.text1)
                        Spacer()
                        RoomMoveMenu(deviceId: d.id) { Text("Move").font(.ui(.subheadline, .semibold)) }
                    }
                }
            } header: { Text("In this room") }
            if !others.isEmpty {
                Section {
                    DisclosureGroup("Move something here") {
                        ForEach(others) { d in
                            Button { home.moveDevice(d.id, to: roomId) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(d.name).foregroundStyle(Theme.text1)
                                        Text(home.roomName(home.roomId(of: d))).font(.ui(.footnote)).foregroundStyle(Theme.text3)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.down.left.circle").foregroundStyle(Theme.blue)
                                }
                            }
                        }
                    }
                }
            }
            Section {
                Button("Delete room", role: .destructive) { confirmDelete = true }
            }
        }
        .setupPage(home.roomName(roomId))
        .onAppear { name = home.roomName(roomId) }
        .onDisappear { if name != home.roomName(roomId) { home.renameRoom(roomId, name) } }
        .confirmationDialog("Delete \(home.roomName(roomId))?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete room", role: .destructive) { name = ""; home.deleteRoom(roomId); dismiss() }
        } message: { Text("Its lights stay in your home. Move them to another room afterwards.") }
    }
}

/// "Move to…": every room, and a new one
struct RoomMoveMenu<L: View>: View {
    @Environment(HomeStore.self) private var home
    let deviceId: String
    @ViewBuilder var label: () -> L
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        let current = (home.anyDevice(deviceId)).map { home.roomId(of: $0) }
        Menu {
            ForEach(home.filingRooms) { r in
                Button { if r.id != current { home.moveDevice(deviceId, to: r.id) } } label: {
                    if r.id == current { Label(r.name, systemImage: "checkmark") } else { Text(r.name) }
                }
            }
            Divider()
            Button("New room…", systemImage: "plus") { newName = ""; naming = true }
        } label: { label() }
        .alert("New room", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Move there") { let id = home.createRoom(newName); home.moveDevice(deviceId, to: id) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

// ================================================================ a light, a fan, a shade or a remote
/// About a device: its name and room, what it is for, hiding it, removing it
struct DeviceInfoView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let deviceId: String
    @State private var name = ""
    @State private var place: String?
    @State private var confirmRemove = false
    @State private var removing = false
    @State private var refused: String?

    var body: some View {
        if let d = home.anyDevice(deviceId) {
            let noun = d.domain == "fan" ? "fan" : d.domain == "cover" ? "shade" : d.domain == "pico" ? "remote" : "light"
            Form {
                Section {
                    LabeledContent("Name") {
                        TextField(home.devicesById[d.id]?.name ?? "Name", text: $name).multilineTextAlignment(.trailing)
                            .onSubmit { home.renameDevice(d.id, name) }
                    }
                    LabeledContent("Room") {
                        RoomMoveMenu(deviceId: d.id) {
                            HStack(spacing: 4) { Text(home.roomName(home.roomId(of: d))); Image(systemName: "chevron.up.chevron.down").font(.ui(.caption)) }
                        }
                    }
                    if let p = home.rawDevices[d.id]?["product"]["name"].string ?? home.rawDevices[d.id]?["model"].string, !p.isEmpty {
                        LabeledContent("Product", value: p)
                    }
                }
                if d.isLamp {
                    Section {
                        let role = home.role(d.id)
                        ForEach(Kinds.roles, id: \.id) { r in
                            Button { home.setRole(d.id, role == r.id ? nil : r.id) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.title).foregroundStyle(Theme.text1)
                                        Text(r.sub).font(.ui(.footnote)).foregroundStyle(Theme.text3)
                                    }
                                    Spacer()
                                    if role == r.id { Image(systemName: "checkmark").font(.ui(.body, .semibold)).foregroundStyle(Theme.blue) }
                                }
                            }
                        }
                    } header: { Text("What it's for") } footer: { Text("The suggested scenes use this to decide how bright it should be.") }

                    Section("What it is") {
                        let kind = home.lightKind(d.id)
                        Picker("Where", selection: Binding(get: { place ?? Kinds.place(of: kind)?.id ?? "" }, set: { place = $0 })) {
                            Text("Not set").tag("")
                            ForEach(Kinds.places) { Text($0.name).tag($0.id) }
                        }
                        if let p = Kinds.places.first(where: { $0.id == (place ?? Kinds.place(of: kind)?.id) }) {
                            Picker("Fixture", selection: Binding(get: { kind ?? "" }, set: { home.setKind(d.id, $0.isEmpty ? nil : $0) })) {
                                Text("Not set").tag("")
                                ForEach(p.fixtures) { Text($0.name).tag($0.id) }
                            }
                        }
                    }
                    if d.ct {
                        Section {
                            Toggle("Follow the day", isOn: Binding(get: { home.isFollowing(d.id) }, set: { home.setFollow([d.id], $0) }))
                        } footer: { Text("Its white follows the sun: cool at midday, warm in the evening.") }
                    }
                }
                Section {
                    Toggle("Hide from the app", isOn: Binding(get: { home.isHiddenSet.contains(d.id) }, set: { home.setHidden(d.id, $0) }))
                    if home.canRemove(d.id) {
                        Button(role: .destructive) { confirmRemove = true } label: {
                            HStack { Text("Remove from home"); Spacer(); if removing { ProgressView() } }
                        }
                        .disabled(removing)
                    }
                } footer: {
                    Text(home.canRemove(d.id) ? "A hidden \(noun) still works from its remotes." : d.isHue ? "A Hue light leaves through the Hue app." : "A Nanoleaf leaves through its own app.")
                }
            }
            .setupPage("About this \(noun)")
            .onAppear { name = d.name }
            .onDisappear { if !name.isEmpty, name != d.name { home.renameDevice(d.id, name) } }
            .confirmationDialog("Remove \(d.name) from home?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { remove(d) }
            } message: { Text("It leaves your Lutron bridge and stops working until it is added again. Remotes and routines that used it forget it.") }
            .alert("The bridge would not let it go", isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } })) {
                Button("Try again") { remove(d) }
                Button("Remove from this app only", role: .destructive) { name = ""; home.removeFromAppOnly(d.id); leave() }
                Button("Keep it", role: .cancel) {}
            } message: { Text("\(refused ?? "") You can take it out of this app only: it stays paired to the bridge, and the Lutron app can remove it from there.") }
        } else {
            ContentUnavailableView("This device is gone", systemImage: "lightbulb.slash").frame(maxWidth: .infinity, maxHeight: .infinity).pushedSheet("")
        }
    }

    private func remove(_ d: Device) {
        removing = true
        Task {
            do { try await home.removeDevice(d.id); name = ""; removing = false; leave() }
            catch { removing = false; refused = error.localizedDescription }
        }
    }
    /// Its pages are gone with it: back to the list they were opened from
    private func leave() {
        var p = router.paths[router.section] ?? []
        p.removeAll { $0 == .deviceInfo(deviceId) || $0 == .light(deviceId) || $0 == .remote(deviceId) }
        router.paths[router.section] = p
    }
}

// ================================================================ light sets
/// Lights that go together wherever they are: a set can be a button's or a routine's target
struct LightSetsView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var adding = false
    @State private var newName = ""

    var body: some View {
        List {
            Section {
                if home.lightSets.isEmpty { Text("No light sets yet.").foregroundStyle(Theme.text3) }
                ForEach(home.lightSets, id: \.self) { g in
                    NavigationLink(value: Dest.lightSet(g["id"].string ?? "")) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g["name"].string ?? "Set").foregroundStyle(Theme.text1)
                            let n = g["device_ids"].strings.filter { home.dev($0) != nil }.count
                            Text("\(n) light\(n == 1 ? "" : "s")").font(.ui(.footnote)).foregroundStyle(Theme.text3)
                        }
                    }
                }
            } footer: { Text("A set is a few lights from any rooms that a remote button or a routine can turn on together, like every light downstairs.") }
            Section { Button { newName = ""; adding = true } label: { Label("New light set", systemImage: "plus") } }
        }
        .setupPage("Light sets")
        .alert("New light set", isPresented: $adding) {
            TextField("Name", text: $newName)
            Button("Add") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { router.open(.lightSet(home.createLightSet(n))) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct LightSetView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    let setId: String
    @State private var name = ""
    @State private var confirmDelete = false

    var body: some View {
        if let g = home.lightSets.first(where: { $0["id"].string == setId }) {
            let ids = Set(g["device_ids"].strings)
            Form {
                Section("Name") {
                    TextField("Set", text: $name).onSubmit { rename() }
                }
                Section {
                    Picker("Comes on at", selection: Binding(get: { g["on_level"].int ?? 0 }, set: { v in home.updateLightSet(setId) { $0["on_level"] = v == 0 ? .null : .n(v) } })) {
                        Text("The usual level").tag(0)
                        ForEach([25, 50, 75, 100], id: \.self) { Text("\($0)%").tag($0) }
                    }
                }
                ForEach(home.rooms) { r in
                    let ls = home.roomDevices(r.id).filter { $0.domain != "cover" }
                    if !ls.isEmpty {
                        Section(r.name) {
                            ForEach(ls) { d in
                                Toggle(d.name, isOn: Binding(get: { ids.contains(d.id) }, set: { on in
                                    home.updateLightSet(setId) { g in
                                        var list = g["device_ids"].strings.filter { $0 != d.id }
                                        if on { list.append(d.id) }
                                        g["device_ids"] = .list(list)
                                    }
                                }))
                            }
                        }
                    }
                }
                Section { Button("Delete light set", role: .destructive) { confirmDelete = true } }
            }
            .setupPage(g["name"].string ?? "Light set")
            .onAppear { name = g["name"].string ?? "" }
            .onDisappear { rename() }
            .confirmationDialog("Delete this light set?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { name = ""; home.deleteLightSet(setId); dismiss() }
            } message: {
                let n = home.lightSetUses(setId)
                Text(n == 0 ? "The lights themselves are not touched." : "\(n) button\(n == 1 ? "" : "s") or routine\(n == 1 ? "" : "s") that use\(n == 1 ? "s" : "") it will stop doing so.")
            }
        } else {
            ContentUnavailableView("This set is gone", systemImage: "square.stack.3d.up.slash").frame(maxWidth: .infinity, maxHeight: .infinity).pushedSheet("")
        }
    }
    private func rename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != home.lightSets.first(where: { $0["id"].string == setId })?["name"].string else { return }
        home.updateLightSet(setId) { $0["name"] = .s(String(n.prefix(60))) }
    }
}

// ================================================================ press timing
/// How long the app waits to tell a press from a double press, and how long a finger stays down to be a hold
struct TimingView: View {
    @Environment(HomeStore.self) private var home
    @State private var double = 350.0
    @State private var hold = 500.0
    @State private var heard: String?

    var body: some View {
        Form {
            Section {
                slider("Press twice within", $double, 150...1500, key: "double_ms")
                slider("Hold after", $hold, 250...3000, key: "hold_ms")
            } footer: { Text("Shorter feels quicker but is easier to miss. Press a remote to check: the last press it heard shows below.") }
            Section("Heard") {
                Text(heard ?? "Press a remote").foregroundStyle(heard == nil ? Theme.text3 : Theme.text1)
            }
        }
        .setupPage("Press timing")
        .onAppear { double = Double(home.settings["double_ms"].int ?? 350); hold = Double(home.settings["hold_ms"].int ?? 500) }
        .onChange(of: home.live) { old, now in
            guard let (key, _) = now.max(by: { $0.value < $1.value }), now[key] != old[key] else { return }
            let parts = key.split(separator: "/").map(String.init)
            heard = "\(home.dev(parts[0])?.name ?? "A remote") · button \(parts.count > 1 ? parts[1] : "")"
        }
    }

    private func slider(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, key: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(title); Spacer(); Text(String(format: "%.2f s", v.wrappedValue / 1000)).foregroundStyle(Theme.text3).monospacedDigit() }
            Slider(value: v, in: range, step: 10) { editing in if !editing { home.setSetting(key, .n(Int(v.wrappedValue))) } }
        }
        .padding(.vertical, 4)
    }
}

// ================================================================ the evening
/// When night starts and ends
struct EveningView: View {
    @Environment(HomeStore.self) private var home

    var body: some View {
        let s = home.settings
        Form {
            Section {
                ClockRow(title: "Night starts", hm: s["night_start"].string ?? "22:30") { home.setNight("night_start", $0) }
                ClockRow(title: "Night ends", hm: s["night_end"].string ?? "06:30") { home.setNight("night_end", $0) }
            } footer: { Text("Goodnight shows on Home after night starts. Remote buttons can do something different at night, and the wind-down ends here.") }
        }
        .setupPage("Night hours")
    }
}

/// "On" gets lower through the evening: full until a while after sunset, down to a level by the quiet hours
struct WindDownView: View {
    @Environment(HomeStore.self) private var home

    var body: some View {
        let s = home.settings, ad = s["adaptive"], w = ad["winddown"]
        let on = ad["enabled"].bool == true
        Form {
            Section {
                Toggle("Evening wind-down", isOn: Binding(get: { on }, set: { v in home.setAdaptive { $0["enabled"] = .bool(v) } }))
            } footer: {
                Text(on ? today(s, w) : "When it is on, lights that are switched on in the evening come on lower as the night goes on.")
            }
            if on {
                Section("The levels") {
                    ChoiceRow(title: "Early morning", value: w["morning_level"].int ?? 100, options: opts(w["morning_level"].int ?? 100, [40, 60, 100])) { home.setWindDown("morning_level", .n($0)) }
                    ChoiceRow(title: "Start dimming", value: w["sunset_offset_min"].int ?? 30, options: [(0, "At sunset"), (30, "30 min after"), (60, "1 hour after")] + (([0, 30, 60].contains(w["sunset_offset_min"].int ?? 30)) ? [] : [(w["sunset_offset_min"].int ?? 30, "\(w["sunset_offset_min"].int ?? 30) min after")])) { home.setWindDown("sunset_offset_min", .n($0)) }
                    ChoiceRow(title: "Down to, by \(ClockRow.words(s["night_start"].string ?? "22:30"))", value: w["to_level"].int ?? 50, options: opts(w["to_level"].int ?? 50, [60, 50, 40])) { home.setWindDown("to_level", .n($0)) }
                    ChoiceRow(title: "At night", value: s["night_level"].int ?? 30, options: opts(s["night_level"].int ?? 30, [35, 25, 15])) { home.setSetting("night_level", .n($0)) }
                }
                Section {
                    Toggle(isOn: Binding(get: { w["nudge"].bool == true }, set: { home.setWindDown("nudge", .bool($0)) })) {
                        VStack(alignment: .leading, spacing: 2) { Text("Lower lights left alone"); Text("After 20 minutes").font(.ui(.footnote)).foregroundStyle(Theme.text3) }
                    }
                    NavigationLink(value: Dest.curve) {
                        LabeledContent("Curve by the hour", value: ad["mode"].string == "points" ? "On" : "Off")
                    }
                }
                Section {
                    NavigationLink(value: Dest.whereHome) {
                        LabeledContent("Where the home is", value: s["location"]["name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? (s["location"].isNull ? "Not set" : "Saved"))
                    }
                } footer: { Text("Sunset comes from where the home is.") }
            }
        }
        .setupPage("Evening wind-down")
    }

    private func opts(_ cur: Int, _ list: [Int]) -> [(Int, String)] {
        (list.contains(cur) ? list : (list + [cur]).sorted(by: >)).map { ($0, "\($0)%") }
    }
    private func today(_ s: JSON, _ w: JSON) -> String {
        let ml = w["morning_level"].int ?? 100
        let soft = ml < 100 ? "soft until \(ClockRow.words(w["morning_until"].string ?? "07:30")), " : ""
        return "Today: \(soft)full into the evening, down to \(w["to_level"].int ?? 50)% by \(ClockRow.words(s["night_start"].string ?? "22:30")), then \(s["night_level"].int ?? 30)% until \(ClockRow.words(s["night_end"].string ?? "06:30"))."
    }
}

/// The curve drawn by hand: a level at each time, sliding between them
struct CurveView: View {
    @Environment(HomeStore.self) private var home
    private let levels = [100, 90, 80, 70, 60, 50, 40, 35, 30, 25, 20, 15, 10, 5]

    var body: some View {
        let ad = home.settings["adaptive"]
        let pts = ad["points"].array
        Form {
            Section {
                Picker("Follow", selection: Binding(get: { ad["mode"].string ?? "winddown" }, set: { v in home.setAdaptive { $0["mode"] = .s(v) } })) {
                    Text("The sun").tag("winddown"); Text("By the hour").tag("points")
                }
                .pickerStyle(.segmented)
            } footer: { Text("By the hour, what \"on\" means slides from one time's level to the next.") }
            Section {
                ForEach(Array(pts.enumerated()), id: \.offset) { i, p in
                    HStack {
                        DatePicker("Time", selection: Binding(get: { ClockRow.date(p["time"].string ?? "20:00") }, set: { d in setPoint(i) { $0["time"] = .s(ClockRow.hm(d)) } }), displayedComponents: .hourAndMinute).labelsHidden()
                        Spacer()
                        Picker("Level", selection: Binding(get: { p["level"].int ?? 50 }, set: { v in setPoint(i) { $0["level"] = .n(v) } })) {
                            ForEach(levels.contains(p["level"].int ?? 50) ? levels : (levels + [p["level"].int ?? 50]).sorted(by: >), id: \.self) { Text("\($0)%").tag($0) }
                        }
                        .labelsHidden()
                    }
                    .swipeActions { if pts.count > 2 { Button("Remove", role: .destructive) { home.setAdaptive { ad in var a = ad["points"].array; a.remove(at: i); ad["points"] = .array(a) } } } }
                }
                Button { add(pts) } label: { Label("Add a time", systemImage: "plus") }
            } footer: { Text("Swipe a time to remove it. At least two stay.") }
        }
        .setupPage("Curve by the hour")
    }

    private func setPoint(_ i: Int, _ change: @escaping (inout JSON) -> Void) {
        home.setAdaptive { ad in
            var a = ad["points"].array
            guard a.indices.contains(i) else { return }
            change(&a[i])
            ad["points"] = .array(a.sorted { ($0["time"].string ?? "") < ($1["time"].string ?? "") })
        }
    }
    private func add(_ pts: [JSON]) {
        let last = pts.last
        let t = Calendar.current.date(byAdding: .minute, value: 60, to: ClockRow.date(last?["time"].string ?? "20:00")) ?? Date()
        let p: JSON = ["time": .s(ClockRow.hm(t)), "level": .n(last?["level"].int ?? 50)]
        home.setAdaptive { ad in ad["points"] = .array((ad["points"].array + [p]).sorted { ($0["time"].string ?? "") < ($1["time"].string ?? "") }) }
    }
}

/// Lamps whose white follows the sun by itself
struct FollowDayView: View {
    @Environment(HomeStore.self) private var home

    var body: some View {
        let can = home.lamps.filter(\.ct)
        Form {
            if can.isEmpty {
                Section { Text("No light here can change its white. Hue lights that can will show up on this page.").foregroundStyle(Theme.text3) }
            } else {
                Section {
                    Toggle("Every light that can", isOn: Binding(get: { can.allSatisfy { home.isFollowing($0.id) } }, set: { home.setFollow(can.map(\.id), $0) }))
                    Toggle(isOn: Binding(get: { home.settings["follow_day"]["brightness"].bool == true }, set: { home.setFollowBrightness($0) })) {
                        VStack(alignment: .leading, spacing: 2) { Text("Dim through the evening"); Text("Using the evening wind-down's levels").font(.ui(.footnote)).foregroundStyle(Theme.text3) }
                    }
                } footer: { Text("A following light is cool white at midday and warm in the evening. Setting its color by hand pauses it until it is next turned on.") }
                ForEach(home.rooms) { r in
                    let ls = can.filter { home.roomId(of: $0) == r.id }
                    if !ls.isEmpty {
                        Section(r.name) {
                            ForEach(ls) { d in Toggle(d.name, isOn: Binding(get: { home.isFollowing(d.id) }, set: { home.setFollow([d.id], $0) })) }
                        }
                    }
                }
            }
        }
        .setupPage("Follow the day")
    }
}

// ================================================================ where the home is
/// Sunrise and sunset need to know where the home is, and nothing else does. It is kept on the home's own hub.
struct WhereView: View {
    @Environment(HomeStore.self) private var home
    @State private var query = ""
    @State private var finding = false
    @State private var denied = false
    @State private var ask = WhereAsk()

    var body: some View {
        let loc = home.settings["location"]
        let zone = home.settings["timezone"].string
        List {
            Section {
                if !loc.isNull {
                    LabeledContent("Near", value: loc["name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? "Saved")
                    if let t = home.sun["sunset"].string { LabeledContent("Sunset today", value: ClockRow.words(t)) }
                }
                Button { useMine() } label: {
                    HStack { Label("Use my location", systemImage: "location"); Spacer(); if finding { ProgressView() } }
                }
                .disabled(finding)
            } footer: { Text(denied ? "This phone didn't share its location. Pick the nearest city instead." : "For sunrise and sunset. No service is ever called with it.") }

            Section {
                LabeledContent("Time zone", value: zone ?? "The hub's own")
                if zone != TimeZone.current.identifier {
                    Button("Use this phone's (\(TimeZone.current.identifier))") { home.setSetting("timezone", .s(TimeZone.current.identifier)) }
                }
            }

            Section("Or pick the nearest city") {
                TextField("Type a city", text: $query).autocorrectionDisabled()
                ForEach(matches, id: \.self) { c in
                    Button {
                        home.setLocation(lat: c[2].double ?? 0, lng: c[3].double ?? 0, name: c[0].string)
                        Haptics.play("success"); query = ""
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c[0].string ?? "").foregroundStyle(Theme.text1)
                            Text(c[1].string ?? "").font(.ui(.footnote)).foregroundStyle(Theme.text3)
                        }
                    }
                }
                if matches.isEmpty { Text("No city by that name. Try a bigger one nearby.").foregroundStyle(Theme.text3) }
            }
        }
        .setupPage("Where the home is")
    }

    private var matches: [JSON] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return Array(HomeStore.cities.prefix(8)) }
        let starts = HomeStore.cities.filter { ($0[0].string ?? "").lowercased().hasPrefix(q) }
        let contains = HomeStore.cities.filter { c in
            let n = (c[0].string ?? "").lowercased(), r = (c[1].string ?? "").lowercased()
            return !n.hasPrefix(q) && (n.contains(q) || r.contains(q))
        }
        return Array((starts + contains).prefix(12))
    }
    private func useMine() {
        finding = true
        Task {
            let l = await ask.find()
            finding = false
            if let l { denied = false; home.setLocation(lat: l.coordinate.latitude, lng: l.coordinate.longitude, name: nil); Haptics.play("success") }
            else { denied = true }
        }
    }
}

/// "Move … to": every room as a list to pick from, and a new one
struct MoveSheet: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    let deviceId: String
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        let d = home.anyDevice(deviceId)
        let current = d.map { home.roomId(of: $0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Move \(d?.name ?? "this light") to").font(.serif(32)).foregroundStyle(Theme.text1).lineLimit(2).padding(.horizontal, 2)
                VStack(spacing: 0) {
                    ForEach(Array(home.filingRooms.enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Hairline(inset: 16) }
                        Button {
                            if r.id != current { Haptics.play("success"); home.moveDevice(deviceId, to: r.id) }
                            dismiss()
                        } label: {
                            HStack {
                                Text(r.name).font(.ui(size: 16, .medium)).foregroundStyle(Theme.text1)
                                Spacer()
                                CheckDot(on: r.id == current)
                            }
                            .padding(.horizontal, 16).frame(minHeight: 56).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Hairline(inset: 16)
                    Button { newName = ""; naming = true } label: {
                        HStack(spacing: 10) { Image(systemName: "plus"); Text("New room") }
                            .font(.ui(size: 16, .medium)).foregroundStyle(Theme.text1)
                            .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 24)
        }
        .houseSheet([.medium, .large], stage: stage)
        .alert("New room", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Move there") { let id = home.createRoom(newName); home.moveDevice(deviceId, to: id); dismiss() }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// A round check: filled black with a tick when chosen, an empty ring when not
struct CheckDot: View {
    var on: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(Theme.text4, lineWidth: 1.5).opacity(on ? 0 : 1)
            if on { Circle().fill(Theme.ink); Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

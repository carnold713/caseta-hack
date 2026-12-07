import SwiftUI

/// What the house does on its own: the next thing due, any timer running, and each routine with its switch.
struct RoutinesView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeader(title: "Routines") {
                    CircleIconButton(symbol: "plus", label: "New routine") {
                        let id = HomeStore.uid()
                        home.addRoutine(["id": .s(id), "name": "Evening", "enabled": true, "at": ["type": "sunset", "offset_min": 0],
                                         "days": [0, 1, 2, 3, 4, 5, 6], "actions": [["type": "level", "target": "h:all", "level": "on"]]])
                        router.open(.routine(id))
                    }
                }
                TimersStrip()
                let rs = home.routines
                if rs.isEmpty {
                    ContentUnavailableView("No routines yet", systemImage: "clock", description: Text("Tap + to have the lights do something on their own at a time, or at sunrise or sunset."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                    ForEach(rs) { r in RoutineCard(routine: r) }
                }
                Button { router.open(.activity) } label: {
                    Row(symbol: "list.bullet.rectangle", title: "Activity", sub: "What the house did, and who did it") { Chevron() }.card(18)
                }
                .buttonStyle(Pressable())
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct RoutineCard: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let routine: Routine

    var body: some View {
        Button { router.open(.routine(routine.id)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(home.whenText(routine.at)).font(.title2.weight(.semibold)).foregroundStyle(routine.enabled ? Theme.text1 : Theme.text3)
                        Text(routine.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text2)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { routine.enabled }, set: { v in Haptics.play("selection"); home.updateRoutine(routine.id) { $0["enabled"] = .bool(v) } }))
                        .labelsHidden().tint(Theme.teal)
                }
                Text(home.describe(routine.actions)).font(.footnote).foregroundStyle(Theme.text3).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(HomeStore.daysText(routine.days))
                    if let n = home.nextRun(routine.id), routine.enabled { Text("· next \(n.formatted(.relative(presentation: .named)))") }
                    if routine.skipUntil != nil { Text("· skipping") }
                }
                .font(.caption).foregroundStyle(Theme.text4)
            }
            .padding(16).card(20)
        }
        .buttonStyle(Pressable())
    }
}

/// One routine: when, which days, what it does, and on what condition. Every change saves as it is made.
struct RoutineView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    let routineId: String
    @State private var editingWhat = false
    @State private var name = ""

    var body: some View {
        if let r = home.routines.first(where: { $0.id == routineId }) {
            Form {
                Section {
                    TextField("Name", text: $name).onSubmit { home.updateRoutine(r.id) { $0["name"] = .s(name) } }
                    Toggle("On", isOn: Binding(get: { r.enabled }, set: { v in home.updateRoutine(r.id) { $0["enabled"] = .bool(v) } })).tint(Theme.teal)
                }
                Section("When") {
                    Picker("At", selection: Binding(get: { r.at["type"].string ?? "time" }, set: { v in
                        home.updateRoutine(r.id) { $0["at"] = v == "time" ? ["type": "time", "time": "07:00", "offset_min": 0] : ["type": .s(v), "offset_min": 0] }
                    })) {
                        Text("A time").tag("time"); Text("Sunrise").tag("sunrise"); Text("Sunset").tag("sunset")
                    }
                    .pickerStyle(.segmented)
                    if r.at["type"].string == "time" {
                        DatePicker("Time", selection: Binding(get: { timeDate(r.at["time"].string) }, set: { d in
                            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                            home.updateRoutine(r.id) { $0["at"]["time"] = .s(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)) }
                        }), displayedComponents: .hourAndMinute)
                    } else {
                        Stepper(value: Binding(get: { r.at["offset_min"].int ?? 0 }, set: { v in home.updateRoutine(r.id) { $0["at"]["offset_min"] = .n(v) } }), in: -180...180, step: 15) {
                            Text(home.whenText(r.at))
                        }
                    }
                    DaysPicker(days: r.days) { d in home.updateRoutine(r.id) { $0["days"] = .array(d.sorted().map { .n($0) }) } }
                }
                Section("What it does") {
                    Button { editingWhat = true } label: {
                        HStack { Text(home.describe(r.actions)).foregroundStyle(Theme.text1).multilineTextAlignment(.leading); Spacer(); Chevron() }
                    }
                    Picker("Only if", selection: Binding(get: { r.raw["only_if"].string ?? "" }, set: { v in home.updateRoutine(r.id) { $0["only_if"] = v.isEmpty ? .null : .s(v) } })) {
                        Text("Always").tag(""); Text("Something is on").tag("any_on"); Text("Everything is off").tag("all_off")
                    }
                }
                Section {
                    if r.skipUntil != nil {
                        Button("Stop skipping") { home.updateRoutine(r.id) { $0["skip_until"] = .null } }
                    } else {
                        Button("Skip the next time") {
                            let next = home.nextRun(r.id) ?? Date()
                            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
                            home.updateRoutine(r.id) { $0["skip_until"] = .s(f.string(from: next)) }
                        }
                    }
                    Button("Delete routine", role: .destructive) { home.deleteRoutine(r.id); dismiss() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(r.name)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { name = r.name }
            .onDisappear { if name != r.name && !name.isEmpty { home.updateRoutine(r.id) { $0["name"] = .s(name) } } }
            .sheet(isPresented: $editingWhat) {
                ActionEditor(title: "What it does", current: r.actions) { acts in
                    if let acts { home.updateRoutine(r.id) { $0["actions"] = .array(acts) } }
                }
            }
        } else {
            ContentUnavailableView("This routine is gone", systemImage: "clock").background(Theme.bg)
        }
    }

    private func timeDate(_ hm: String?) -> Date {
        let p = (hm ?? "07:00").split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 7, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
}

struct DaysPicker: View {
    let days: [Int]
    let onChange: ([Int]) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                let on = days.contains(d)
                Button {
                    var s = Set(days); if on { s.remove(d) } else { s.insert(d) }
                    if !s.isEmpty { Haptics.play("selection"); onChange(Array(s)) }
                } label: {
                    Text(["S", "M", "T", "W", "T", "F", "S"][d]).font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? Theme.tileOnInk : Theme.text2)
                        .frame(maxWidth: .infinity, minHeight: 38)
                }
                .buttonStyle(KeyStyle(shape: Circle(), lit: on, litFill: AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x5CCFC4), Theme.teal], startPoint: .top, endPoint: .bottom)), glow: Theme.teal, depth: 0.5))
                .accessibilityLabel(Calendar.current.weekdaySymbols[d])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// What happened, newest first, by day
struct ActivityView: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        let items = home.activity.enumerated().compactMap { i, e -> (Int, Date, JSON)? in
            guard let s = e["at"].string, let d = HomeStore.isoFrac.date(from: s) ?? ISO8601DateFormatter().date(from: s) else { return nil }
            return (i, d, e)
        }
        let days = Dictionary(grouping: items) { Calendar.current.startOfDay(for: $0.1) }.sorted { $0.key > $1.key }
        List {
            if items.isEmpty { Text("Nothing yet.").foregroundStyle(Theme.text3).listRowBackground(Theme.surface) }
            ForEach(days, id: \.key) { day, list in
                SwiftUI.Section(Calendar.current.isDateInToday(day) ? "Today" : Calendar.current.isDateInYesterday(day) ? "Yesterday" : day.formatted(date: .complete, time: .omitted)) {
                    ForEach(list, id: \.0) { _, at, e in
                        let t = home.activityText(e)
                        HStack(spacing: 12) {
                            Image(systemName: t.icon).foregroundStyle(Theme.text2).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).foregroundStyle(Theme.text1)
                                if let s = t.sub { Text(s).font(.footnote).foregroundStyle(Theme.text3) }
                            }
                            Spacer()
                            Text(at.formatted(date: .omitted, time: .shortened)).font(.footnote).foregroundStyle(Theme.text3)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg)
        .navigationTitle("Activity")
    }
}

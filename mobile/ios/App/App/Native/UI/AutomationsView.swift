import SwiftUI

/// What the house does without the app: today as a ribbon, the routines, and ready-made ones to start from.
/// Remotes live in Settings and on each room. The record of it all is Activity.
struct AutomationsView: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var drafting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StageHeader(title: "Automations", sub: nil) {
                    Button { router.open(.activity) } label: {
                        Text("Activity").font(.ui(size: 14, .semibold)).foregroundStyle(Theme.text1)
                            .padding(.horizontal, 16).frame(height: 40).glassed(Capsule(), or: Color.white)
                    }
                    .buttonStyle(Pressable())
                    StageButton(symbol: "plus", label: "New routine") { newDraft(nil) }
                }
                .padding(.top, 8)
                VStack(alignment: .leading, spacing: 12) {
                    RoutinesList(onNew: newDraft)
                }
                .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 32)
            }
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .stageBar("Automations")
        .sheet(isPresented: $drafting) { NavigationStack { RoutineView(routineId: router.routineDraft?["id"].string ?? "") }.environment(\.stage, stage) }
        .onReceive(NotificationCenter.default.publisher(for: .casetaNewRoutine)) { _ in newDraft(nil) }
    }

    /// A new routine starts as a draft (a ready-made one, or sunset, every day, the house on). Nothing is saved until Save.
    private func newDraft(_ ready: ReadyRoutine?) {
        let sun = !home.sun["sunset"].isNull
        var d: JSON = ready?.draft(home) ?? ["name": "", "enabled": true,
                               "at": sun ? ["type": "sunset", "offset_min": 0] : ["type": "time", "time": "19:00", "offset_min": 0],
                               "days": [0, 1, 2, 3, 4, 5, 6], "actions": [["type": "level", "target": "h:all", "level": "on"]]]
        d["id"] = .s(HomeStore.uid())
        router.routineDraft = d
        drafting = true
    }
}

/// Ready-made routines: a sensible start that opens as a draft to adjust before saving
struct ReadyRoutine: Identifiable {
    let id: String, name: String, sub: String, symbol: String
    static let all: [ReadyRoutine] = [
        .init(id: "porch", name: "Lights on at sunset", sub: "The outside lights come on as it gets dark", symbol: "sunset"),
        .init(id: "welcome", name: "Welcome lights", sub: "On before you get home", symbol: "house"),
        .init(id: "wakeup", name: "Wake-up light", sub: "A lamp rises before your alarm", symbol: "sun.max"),
        .init(id: "alloff", name: "All off at bedtime", sub: "Everything off late at night", symbol: "moon"),
    ]
    @MainActor func draft(_ home: HomeStore) -> JSON {
        let every: JSON = [0, 1, 2, 3, 4, 5, 6], weekdays: JSON = [1, 2, 3, 4, 5]
        let sun = !home.sun["sunset"].isNull
        switch id {
        case "porch":
            let outside = home.rooms.first { $0.name.lowercased().contains("out") || $0.name.lowercased().contains("porch") }
            return ["name": .s(name), "enabled": true, "kind": "porch", "days": every,
                    "at": sun ? ["type": "sunset", "offset_min": 0] : ["type": "time", "time": "18:30", "offset_min": 0],
                    "actions": [["type": "level", "target": .s(outside.map { "a:\($0.id)" } ?? "h:all"), "level": "on"]]]
        case "welcome":
            let first = home.rooms.first
            return ["name": .s(name), "enabled": true, "kind": "welcome", "days": weekdays,
                    "at": ["type": "time", "time": "17:30", "offset_min": 0],
                    "actions": [["type": "level", "target": .s(first.map { "a:\($0.id)" } ?? "h:all"), "level": 70, "fade": 60]]]
        case "wakeup":
            let lamp = home.rooms.first { $0.name.lowercased().contains("bed") }
            return ["name": .s(name), "enabled": true, "kind": "wakeup", "days": weekdays,
                    "at": ["type": "time", "time": "06:30", "offset_min": 0],
                    "actions": [["type": "level", "target": .s(lamp.map { "a:\($0.id)" } ?? "h:all"), "level": 80, "fade": 900]]]
        default:
            return ["name": .s(name), "enabled": true, "kind": "alloff", "days": every,
                    "at": ["type": "time", "time": "23:30", "offset_min": 0],
                    "actions": [["type": "level", "target": "h:all", "level": "off"]]]
        }
    }
}

// ================================================================ routines
struct RoutinesList: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var onNew: (ReadyRoutine?) -> Void
    @State private var deleting: Routine?

    var body: some View {
        let rs = home.routines.sorted { (minutes($0) ?? 0) < (minutes($1) ?? 0) }
        let ready = ReadyRoutine.all.filter { !taken.contains($0.id) }
        DayRibbon(routines: rs).padding(.bottom, 8)
        if home.sun["sunset"].isNull {
            Button { router.section = .home; router.paths[.home] = [.settings, .whereHome] } label: {
                Row(symbol: "location", title: "Set where your home is for sunrise and sunset") { Chevron() }
            }
            .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
        }
        if rs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Nothing scheduled").font(.serif(34)).foregroundStyle(Theme.text1)
                Text("Start from one below, or tap + to make your own.").font(.ui(.subheadline)).foregroundStyle(Theme.text3)
            }
            .padding(22).frame(maxWidth: .infinity, alignment: .leading).card(26)
        } else {
            SectionHead("Routines")
            GroupCard {
                ForEach(rs) { r in
                    RoutineRow(routine: r)
                        .contextMenu {
                            Button(r.enabled ? "Turn off" : "Turn on", systemImage: "power") { Haptics.play("selection"); home.updateRoutine(r.id) { $0["enabled"] = .bool(!r.enabled) } }
                            Button(r.skipUntil == nil ? "Skip next run" : "Stop skipping", systemImage: "forward.end") { home.skipNext(r, r.skipUntil == nil) }
                            Button("Duplicate", systemImage: "plus.square.on.square") { home.duplicateRoutine(r) }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = r }
                        }
                    if r.id != rs.last?.id { GroupDivider() }
                }
            }
            .confirmationDialog("Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) { if let r = deleting { home.deleteRoutine(r.id) } }
            }
        }
        if !ready.isEmpty {
            SectionHead("Ready-made").padding(.top, 8)
            GroupCard {
                ForEach(ready) { t in
                    Button { onNew(t) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: t.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text2)
                                .frame(width: 32, height: 32).background(Theme.inset, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name).font(.ui(size: 16, .medium, relativeTo: .body)).foregroundStyle(Theme.text1)
                                Text(t.sub).font(.ui(size: 13, relativeTo: .footnote)).foregroundStyle(Theme.text3)
                            }
                            Spacer(minLength: 8)
                            Chevron()
                        }
                        .padding(.horizontal, 16).padding(.vertical, 14).contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                    if t.id != ready.last?.id { GroupDivider() }
                }
            }
        }
    }
    private var taken: Set<String> {
        var kinds = Set(home.routines.compactMap { $0.raw["kind"].string })
        if home.routines.contains(where: { $0.at["type"].string == "sunset" }) { kinds.insert("porch") }
        if home.routines.contains(where: { r in r.actions.contains { $0["target"].string == "h:all" && $0["level"].string == "off" } }) { kinds.insert("alloff") }
        if home.routines.contains(where: { $0.name.lowercased().contains("wake") }) { kinds.insert("wakeup") }
        return kinds
    }
    private func minutes(_ r: Routine) -> Int? { home.whenToday(r.at).map { Int($0.timeIntervalSince(Calendar.current.startOfDay(for: Date())) / 60) } }
}

/// Rows stacked in one white card, with hairlines between them
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
    }
}
struct GroupDivider: View { var body: some View { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 16) } }

/// A routine as a row: a round mark for when it runs, its name, its days and time, and whether it is on
struct RoutineRow: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let routine: Routine

    var body: some View {
        let r = routine
        let (symbol, fill, ink) = mark(r)
        Button { router.open(.routine(r.id)) } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink)
                    .frame(width: 32, height: 32).background(fill, in: Circle())
                    .opacity(r.enabled ? 1 : 0.45)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.ui(size: 16, .medium, relativeTo: .body)).foregroundStyle(r.enabled ? Theme.text1 : Theme.text3).lineLimit(1)
                    Text(sub(r)).font(.ui(size: 13, relativeTo: .footnote)).foregroundStyle(Theme.text3).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(r.enabled ? (r.skipUntil != nil ? "Skipping" : "On") : "Off").font(.ui(size: 14)).foregroundStyle(Theme.text3)
                Chevron()
            }
            .padding(.horizontal, 16).padding(.vertical, 14).contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .accessibilityHint("Opens this routine")
    }

    private func sub(_ r: Routine) -> String {
        let days = HomeStore.daysText(r.days)
        let t = r.at["type"].string
        if t == "time" { return "\(days) · \(home.whenText(r.at))" }
        if (r.at["offset_min"].int ?? 0) != 0 { return "\(days) · \(home.whenText(r.at))" }
        return days
    }

    private func mark(_ r: Routine) -> (String, Color, Color) {
        let t = r.at["type"].string
        if t == "sunset" || t == "sunrise" { return (t == "sunset" ? "sunset.fill" : "sunrise.fill", Color(hex: 0xFF8A3D), .white) }
        let off = r.actions.contains { $0["level"].string == "off" }
        let m = Int(home.whenToday(r.at).map { $0.timeIntervalSince(Calendar.current.startOfDay(for: $0)) / 60 } ?? 720)
        if off || m >= 21 * 60 || m < 4 * 60 { return ("moon.fill", Theme.ink, .white) }
        return ("lightbulb.fill", Color(hex: 0xFFC94A), .white)
    }
}

/// Today as a ribbon: night deep blue, dawn and dusk warm, day pale blue; a white dot for every routine; a line for now
struct DayRibbon: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    let routines: [Routine]

    var body: some View {
        let rise = DayPhase.minutes(home.sun["sunrise"].string) ?? 420, set = DayPhase.minutes(home.sun["sunset"].string) ?? 1140
        let start = Calendar.current.startOfDay(for: Date())
        let f: (Int) -> Double = { Double(max(0, min(1440, $0))) / 1440 }
        let night = Color(hex: 0x272A6B), dusk = Color(hex: 0xFF8A3D), sky = Color(hex: 0xBFE1FF)
        VStack(spacing: 6) {
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(stops: [
                        .init(color: night, location: 0),
                        .init(color: night.mixed(with: dusk, 0.4), location: max(0, f(rise - 90))),
                        .init(color: dusk, location: f(rise)),
                        .init(color: sky, location: min(1, f(rise + 60))),
                        .init(color: sky, location: max(0, f(set - 60))),
                        .init(color: dusk, location: f(set)),
                        .init(color: night.mixed(with: dusk, 0.3), location: min(1, f(set + 90))),
                        .init(color: night, location: 1),
                    ], startPoint: .leading, endPoint: .trailing))
                    ForEach(routines) { r in
                        if let at = home.whenToday(r.at) {
                            let m = Int(at.timeIntervalSince(start) / 60)
                            Button { router.open(.routine(r.id)) } label: {
                                Circle().fill(.white).frame(width: 14, height: 14)
                                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 1.5))
                                    .opacity(r.enabled ? 1 : 0.45)
                                    .frame(width: 30, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .offset(x: w * f(m) - 15)
                            .accessibilityLabel("\(r.name), \(home.whenText(r.at))").accessibilityHint("Opens this routine")
                        }
                    }
                    TimelineView(.everyMinute) { ctx in
                        let now = Int(ctx.date.timeIntervalSince(start) / 60)
                        Capsule().fill(Theme.ink).frame(width: 2, height: 40).offset(x: w * f(now) - 1)
                            .accessibilityLabel("Now, \(HomeStore.clock(ctx.date))")
                    }
                }
                .frame(height: 28).frame(maxHeight: .infinity)
            }
            .frame(height: 42)
            HStack {
                Text("12 AM"); Spacer(); Text("Noon"); Spacer(); Text("12 AM")
            }
            .font(.ui(size: 11)).foregroundStyle(Theme.text3)
            if let r = home.sun["sunrise"].string, let s = home.sun["sunset"].string {
                Text("Sunrise \(HomeStore.clock(r)) · Sunset \(HomeStore.clock(s))").font(.ui(size: 12)).foregroundStyle(Theme.text2)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 14)
        .card(24)
        .accessibilityElement(children: .contain)
    }
}

extension HomeStore {
    func skipNext(_ r: Routine, _ on: Bool) {
        Haptics.play("selection")
        if !on { updateRoutine(r.id) { $0["skip_until"] = .null }; return }
        let next = nextRun(r.id) ?? Date()
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let day = f.string(from: next)
        updateRoutine(r.id) { $0["skip_until"] = .s(day) }
    }
    func duplicateRoutine(_ r: Routine) {
        var raw = r.raw
        raw["id"] = .s(Self.uid()); raw["name"] = .s("\(r.name) 2"); raw["skip_until"] = .null
        addRoutine(raw); Haptics.play("success")
    }
    /// A routine in one line: "Turns the house on · every day"
    func routineLine(_ r: Routine) -> String {
        var bits = [r.actions.isEmpty ? "Does nothing yet" : describe(r.actions)]
        if !r.enabled { bits.append("off"); return bits.joined(separator: " · ") }
        let days = HomeStore.daysText(r.days)
        bits.append(days.hasPrefix("Every") || days.hasPrefix("Week") ? Words.lower(days) : days)
        if r.raw["only_if"].string == "any_on" { bits.append("if something is on") }
        if r.raw["only_if"].string == "all_off" { bits.append("if everything is off") }
        if r.skipUntil != nil { bits.append("skipping next run") }
        return bits.joined(separator: " · ")
    }
}

/// One routine, read as a sentence down the page: when, then what it does, then whether. An existing routine
/// saves as it is changed; a new one is a draft until Save.
struct RoutineView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    let routineId: String
    @State private var draft: JSON = .null
    @State private var changed = false
    @State private var editingWhat = false
    @State private var confirmDelete = false
    @State private var confirmDiscard = false
    @State private var name = ""

    private var saved: Routine? { home.routines.first { $0.id == routineId } }
    private var isDraft: Bool { saved == nil && router.routineDraft?["id"].string == routineId }

    var body: some View {
        if let r = saved ?? (isDraft ? Routine(id: routineId, raw: draft.isNull ? (router.routineDraft ?? .null) : draft) : nil) {
            let type = r.at["type"].string ?? "time"
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    TextField(isDraft ? suggestedName(r) : "Name", text: $name, axis: .vertical).font(.serif(36)).foregroundStyle(Theme.text1).submitLabel(.done)
                        .onSubmit { change { $0["name"] = .s(name) } }
                        .padding(.horizontal, 2)

                    section("When") {
                        VStack(spacing: 12) {
                            GlassSegments(items: [("time", "Time", "clock"), ("sunrise", "Sunrise", "sunrise.fill"), ("sunset", "Sunset", "sunset.fill")], selection: type) { v in
                                change { $0["at"] = v == "time" ? ["type": "time", "time": "07:00", "offset_min": 0] : ["type": .s(v), "offset_min": 0] }
                            }
                            if type == "time" {
                                DatePicker("Time", selection: Binding(get: { ClockRow.date(r.at["time"].string ?? "07:00") }, set: { d in change { $0["at"]["time"] = .s(ClockRow.hm(d)) } }), displayedComponents: .hourAndMinute)
                                    .datePickerStyle(.wheel).labelsHidden().frame(height: 120).clipped()
                                    .frame(maxWidth: .infinity).card(22)
                            } else if home.sun[type].isNull {
                                Button { dismissAll(); router.section = .home; router.paths[.home] = [.settings, .whereHome] } label: {
                                    Label("Set where your home is to use sunrise and sunset", systemImage: "location").font(.ui(.subheadline, .semibold)).multilineTextAlignment(.leading)
                                }
                            } else {
                                let off = r.at["offset_min"].int ?? 0
                                HStack(spacing: 8) {
                                    stepButton("minus", "Earlier") { change { $0["at"]["offset_min"] = .n(max(-180, off - 15)) } }
                                    VStack(spacing: 2) {
                                        Text(off == 0 ? "At \(type)" : Words.capital(home.whenText(r.at))).font(.ui(size: 15, .semibold)).foregroundStyle(Theme.text1)
                                            .contentTransition(.numericText()).animation(.snappy, value: off).lineLimit(1).minimumScaleFactor(0.8)
                                        if let t = home.whenToday(r.at) { Text("Today \(HomeStore.clock(t))").font(.ui(size: 12)).foregroundStyle(Theme.text3) }
                                    }
                                    .frame(maxWidth: .infinity)
                                    stepButton("plus", "Later") { change { $0["at"]["offset_min"] = .n(min(180, off + 15)) } }
                                }
                                .padding(8).card(22)
                            }
                            DaysPicker(days: r.days) { d in change { $0["days"] = .array(d.sorted().map { .n($0) }) } }
                            if r.days.isEmpty { Text("Pick at least 1 day").font(.ui(.footnote)).foregroundStyle(Theme.red) }
                        }
                    }

                    section("What") {
                        Button { editingWhat = true } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "lightbulb.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                    .frame(width: 32, height: 32).background(Color(hex: 0xFF8A3D), in: Circle())
                                Text(r.actions.isEmpty ? "Choose what happens" : Words.imperative(home.describe(r.actions))).font(.ui(size: 16, .medium, relativeTo: .body))
                                    .foregroundStyle(r.actions.isEmpty ? Theme.text3 : Theme.text1).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Chevron()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 60)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
                            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(Pressable())
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Whether").sectionTitle().accessibilityAddTraits(.isHeader)
                        CardGroup {
                            Toggle(isOn: Binding(get: { r.enabled }, set: { v in change { $0["enabled"] = .bool(v) } })) { Text("On").font(.ui(.body, .semibold)).foregroundStyle(Theme.text1) }
                                .padding(.horizontal, 16).padding(.vertical, 10)
                            Hairline(inset: 16)
                            HStack {
                                Text("Only if").font(.ui(.body, .semibold)).foregroundStyle(Theme.text1)
                                Spacer()
                                Picker("Only if", selection: Binding(get: { r.raw["only_if"].string ?? "" }, set: { v in change { $0["only_if"] = v.isEmpty ? .null : .s(v) } })) {
                                    Text("Always").tag(""); Text("Something is on").tag("any_on"); Text("Everything is off").tag("all_off")
                                }
                                .labelsHidden()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 6)
                        }
                        .tint(stage.accent)
                        if r.raw["only_if"].string == "any_on" { Text("Skips the run when every light is off.").font(.ui(.footnote)).foregroundStyle(Theme.text3).padding(.leading, 4) }
                        if r.raw["only_if"].string == "all_off" { Text("Skips the run when any light is on.").font(.ui(.footnote)).foregroundStyle(Theme.text3).padding(.leading, 4) }
                        if !isDraft {
                            Button { home.skipNext(r, r.skipUntil == nil) } label: {
                                VStack(spacing: 2) {
                                    Text(r.skipUntil == nil ? "Skip next run" : "Stop skipping").font(.ui(size: 15, .semibold)).foregroundStyle(Theme.text1)
                                    if r.skipUntil != nil, let next = home.nextRun(r.id) {
                                        Text("Back on \(next.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))").font(.ui(.footnote)).foregroundStyle(Theme.text3)
                                    }
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 12).contentShape(Rectangle())
                            }
                            .buttonStyle(Pressable())
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 32)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .modifier(RoutineChrome(title: isDraft ? "New routine" : "Routine", draft: isDraft))
            .toolbar {
                if isDraft {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if changed { confirmDiscard = true } else { router.routineDraft = nil; dismiss() } } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            var raw = r.raw
                            let n = name.trimmingCharacters(in: .whitespaces)
                            raw["name"] = .s(n.isEmpty ? suggestedName(r) : n)
                            home.addRoutine(raw); router.routineDraft = nil
                            Haptics.play("success"); dismiss()
                        }
                        .fontWeight(.semibold).disabled(r.days.isEmpty || r.actions.isEmpty)
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Duplicate", systemImage: "plus.square.on.square") { home.duplicateRoutine(r) }
                            Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        } label: { BarIcon("ellipsis") }
                        .accessibilityLabel("More")
                    }
                }
            }
            .interactiveDismissDisabled(isDraft && changed)
            .onAppear { if draft.isNull { draft = r.raw }; if name.isEmpty { name = r.raw["name"].string ?? "" } }
            .onDisappear { if !isDraft, let s = saved, !name.trimmingCharacters(in: .whitespaces).isEmpty, name != s.name { home.updateRoutine(s.id) { $0["name"] = .s(name) } } }
            .sheet(isPresented: $editingWhat) {
                ActionEditor(title: "What happens", current: r.actions) { acts, _ in change { $0["actions"] = .array(acts ?? []) } }
                    .environment(\.stage, stage)
            }
            .confirmationDialog("Delete \(r.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { home.deleteRoutine(r.id); dismiss() }
            }
            .confirmationDialog("Discard this routine?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { router.routineDraft = nil; dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        } else {
            ContentUnavailableView("This routine is gone", systemImage: "clock").frame(maxWidth: .infinity, maxHeight: .infinity).pushedSheet("")
        }
    }

    private func dismissAll() { if isDraft { router.routineDraft = nil; dismiss() } }

    /// A saved routine changes at once; a draft changes only here
    private func change(_ edit: @escaping (inout JSON) -> Void) {
        Haptics.play("selection")
        if isDraft {
            var d = draft.isNull ? (router.routineDraft ?? .null) : draft
            edit(&d); draft = d; router.routineDraft = d; changed = true
        } else {
            home.updateRoutine(routineId, edit)
        }
    }

    private func suggestedName(_ r: Routine) -> String {
        switch r.at["type"].string {
        case "sunrise": return "Sunrise"
        case "sunset": return "Sunset"
        default:
            let h = DayPhase.minutes(r.at["time"].string).map { $0 / 60 } ?? 7
            return h < 12 ? "Morning" : h < 21 ? "Evening" : "Night"
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).sectionTitle().accessibilityAddTraits(.isHeader)
            content()
        }
    }
    private func stepButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol == "minus" ? "− 15 min" : "+ 15 min").font(.ui(size: 13, .semibold)).foregroundStyle(Theme.text1)
                .padding(.horizontal, 14).frame(height: 40).background(Color.white, in: Capsule())
        }
        .buttonStyle(Pressable()).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
}

/// A saved routine is a pushed page on the stage; a draft is a sheet with its own bar
private struct RoutineChrome: ViewModifier {
    @Environment(\.stage) private var stage
    let title: String
    let draft: Bool
    func body(content: Content) -> some View {
        if draft {
            content.background(stage.sheet.ignoresSafeArea()).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        } else {
            content.pushedSheet(title)
        }
    }
}

struct DaysPicker: View {
    @Environment(\.stage) private var stage
    let days: [Int]
    let onChange: ([Int]) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in
                let on = days.contains(d)
                Button {
                    var s = Set(days); if on { s.remove(d) } else { s.insert(d) }
                    onChange(Array(s))
                } label: {
                    Text(["S", "M", "T", "W", "T", "F", "S"][d]).font(.ui(.subheadline, .bold))
                        .foregroundStyle(on ? stage.accent.ink : Theme.text2)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(KeyStyle(shape: Circle(), lit: on, litFill: AnyShapeStyle(stage.accent), glow: nil, flat: true))
                .accessibilityLabel(Calendar.current.weekdaySymbols[d])
                .accessibilityValue(on ? "On" : "Off")
            }
        }
    }
}

// ================================================================ remotes
/// Every remote. A press on a real one lights its card for a moment.
struct RemotesList: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    @State private var pressed: String?
    private let cols = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        if home.remotes.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "av.remote").font(.system(size: 36)).foregroundStyle(Theme.text4)
                Text("No remotes").font(.ui(.headline)).foregroundStyle(Theme.text1)
                Text("Pico remotes paired with your bridge show up here.").font(.ui(.subheadline)).foregroundStyle(Theme.text3).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.top, 50)
        }
        LazyVGrid(columns: cols, spacing: 12) {
            ForEach(home.remotes) { r in
                Button { router.open(.remote(r.id)) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        PicoDrawing(remote: r, small: true).frame(height: 96).frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.ui(.subheadline, .bold)).foregroundStyle(Theme.text1).lineLimit(1)
                            Text(home.roomName(home.roomId(of: r))).font(.ui(.caption)).foregroundStyle(Theme.text3).lineLimit(1)
                            Text(home.remoteLine(r)).font(.ui(.caption)).foregroundStyle(Theme.text3).lineLimit(1)
                        }
                    }
                    .padding(14)
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(stage.accent, lineWidth: pressed == r.id ? 2.5 : 0))
                }
                .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: pressed)
        .onChange(of: home.live) { _, live in
            guard let last = live.max(by: { $0.value < $1.value }), Date().timeIntervalSince(last.value) < 1.5 else { return }
            let id = String(last.key.split(separator: "/").first ?? "")
            pressed = id
            Task { try? await Task.sleep(for: .seconds(1.4)); if pressed == id { pressed = nil } }
        }
    }
}

extension HomeStore {
    func remoteLine(_ r: Device) -> String {
        let keys = buttons(of: r.id)
        let set = keys.filter { k in Pico.gestures.contains { binding(r.id, k, $0.0) != nil } }.count
        return set == 0 ? "As set in the Lutron app" : "\(set) of \(keys.count) buttons set"
    }
    /// What one press does, as a row says it
    func pressLine(_ remote: String, _ button: Int, _ gesture: String) -> (text: String, set: Bool) {
        guard let b = binding(remote, button, gesture) else { return ("As set in the Lutron app", false) }
        if b.actions.isEmpty { return ("Does nothing", true) }
        return (describe(b.actions) + (b.nightActions != nil ? " · different at night" : ""), true)
    }
}

/// A Pico drawn as the remote it is. The button last pressed on the real one glows for a moment.
struct PicoDrawing: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    let remote: Device
    var small = false
    var selected: Int? = nil
    var lit: Int? = nil
    var onKey: ((Int) -> Void)? = nil

    var body: some View {
        let keys = home.buttons(of: remote.id)
        VStack(spacing: small ? 5 : 10) {
            ForEach(keys, id: \.self) { k in
                let label = Pico.label(remote.type, k)
                let isLit = lit == k
                let round = label == "Round"
                let raise = label == "Raise" || label == "Lower"
                Button { onKey?(k) } label: {
                    ZStack {
                        let keyFill = isLit ? AnyShapeStyle(stage.accent) : selected == k ? AnyShapeStyle(stage.soft)
                            : AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xE2E4E0)], startPoint: .top, endPoint: .bottom))
                        Group {
                            if round { Circle().fill(keyFill).overlay(Circle().strokeBorder(selected == k ? stage.accent : Color.black.opacity(0.12), lineWidth: selected == k ? 2 : 1)) }
                            else { Capsule().fill(keyFill).overlay(Capsule().strokeBorder(selected == k ? stage.accent : Color.black.opacity(0.12), lineWidth: selected == k ? 2 : 1)) }
                        }
                        .shadow(color: isLit ? stage.accent.opacity(0.8) : .black.opacity(0.25), radius: isLit ? 8 : 1.5, y: isLit ? 0 : 1.5)
                        if !small {
                            if raise { Image(systemName: label == "Raise" ? "chevron.up" : "chevron.down").font(.ui(.footnote, .bold)).foregroundStyle(isLit ? stage.accent.ink : Color(hex: 0x6B716F)) }
                            else if !round { Text(label).font(.ui(.footnote, .semibold)).foregroundStyle(isLit ? stage.accent.ink : Color(hex: 0x3D4341)) }
                        }
                    }
                    .scaleEffect(isLit ? 0.94 : 1)
                    .frame(width: round || raise ? (small ? 14 : 34) : nil, height: small ? (raise ? 8 : 12) : (raise ? 30 : 44))
                    .frame(maxWidth: round || raise ? nil : .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(onKey == nil)
                .accessibilityLabel("\(label) button").accessibilityAddTraits(selected == k ? .isSelected : [])
            }
        }
        .animation(.spring(response: 0.2, dampingFraction: 0.6), value: lit)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: selected)
        .padding(small ? 10 : 18)
        .frame(width: small ? 56 : 136)
        .background {
            RoundedRectangle(cornerRadius: small ? 18 : 38, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xF4F5F2), Color(hex: 0xD6D9D5)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: small ? 18 : 38, style: .continuous).strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: Color(hex: 0x1B2A4A).opacity(0.18), radius: small ? 6 : 14, y: small ? 4 : 10)
        }
    }
}

/// One remote: pick a button on the drawing (or press the real one), and its three presses are listed beside it
struct RemoteView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    let remoteId: String
    @State private var key: Int?
    @State private var lit: Int?
    @State private var editing: Edit?
    @State private var renaming = false
    @State private var resetting = false
    @State private var newName = ""
    @State private var confirmRemove = false
    @State private var removing = false
    @State private var refused: String?

    struct Edit: Identifiable { let key: Int; let gesture: String; var id: String { "\(key)/\(gesture)" } }

    var body: some View {
        if let r = home.dev(remoteId) {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 4) {
                        Text(Pico.modelNames[r.type] ?? "Remote").font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.text2)
                        Text(home.roomName(home.roomId(of: r))).font(.ui(.footnote)).foregroundStyle(Theme.text3)
                    }
                    PicoDrawing(remote: r, selected: key, lit: lit) { k in key = k; Haptics.play("selection") }
                    if let k = key {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(Pico.label(r.type, k)) button").sectionTitle().accessibilityAddTraits(.isHeader)
                            CardGroup {
                                ForEach(Array(Pico.gestures.enumerated()), id: \.offset) { i, g in
                                    if i > 0 { Hairline(inset: 16) }
                                    let line = home.pressLine(r.id, k, g.0)
                                    Button { editing = Edit(key: k, gesture: g.0) } label: {
                                        HStack(spacing: 12) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(g.1).font(.ui(.body, .semibold)).foregroundStyle(Theme.text1)
                                                Text(line.text).font(.ui(.footnote)).foregroundStyle(line.set ? Theme.text2 : Theme.text3).lineLimit(3).multilineTextAlignment(.leading)
                                            }
                                            Spacer(minLength: 8)
                                            Chevron()
                                        }
                                        .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                        .id(k)
                    } else {
                        Text("Press a button on the remote, or tap one here.").font(.ui(.subheadline)).foregroundStyle(Theme.text3).multilineTextAlignment(.center).padding(.horizontal, 24)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 32)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: key)
            }
            .scrollIndicators(.hidden)
            .pushedSheet(r.name)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Rename", systemImage: "pencil") { newName = r.name; renaming = true }
                        Button("Remote press timing", systemImage: "hand.tap") { router.open(.timing) }
                        Button("Reset this remote", systemImage: "arrow.counterclockwise", role: .destructive) { resetting = true }
                        if home.canRemove(r.id) {
                            Button("Remove remote", systemImage: "trash", role: .destructive) { confirmRemove = true }
                        }
                    } label: { if removing { ProgressView() } else { BarIcon("ellipsis") } }
                    .disabled(removing)
                    .accessibilityLabel("More")
                }
            }
            .onChange(of: home.live) { _, live in
                // a button pressed on the real remote is picked here
                guard let last = live.filter({ $0.key.hasPrefix("\(r.id)/") }).max(by: { $0.value < $1.value }), Date().timeIntervalSince(last.value) < 1.5,
                      let k = Int(last.key.split(separator: "/").last ?? "") else { return }
                key = k; lit = k
                Task { try? await Task.sleep(for: .seconds(1.2)); if lit == k { lit = nil } }
            }
            .sheet(item: $editing) { e in
                let b = home.binding(r.id, e.key, e.gesture)
                ActionEditor(title: "\(Pico.label(r.type, e.key)) · \(Pico.gestures.first { $0.0 == e.gesture }?.1 ?? "")", remote: true, allowHold: e.gesture == "hold",
                             unset: b == nil, current: b?.actions ?? [], night: b?.nightActions) { acts, night in
                    home.setBinding(remote: r.id, button: e.key, gesture: e.gesture, actions: acts, night: night)
                }
                .environment(\.stage, stage)
            }
            .alert("Rename", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Save") { home.renameDevice(r.id, newName) }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Reset \(r.name)?", isPresented: $resetting, titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    home.editConfig { c in c["bindings"] = .array(c["bindings"].array.filter { $0["device_id"].string != r.id }) }
                }
            } message: { Text("Its buttons go back to what the Lutron app set.") }
            .confirmationDialog("Remove \(r.name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { remove(r) }
            } message: { Text("It is unpaired from your Lutron bridge and its button settings are deleted. To use it again, add it as a new device.") }
            .alert("The bridge would not let it go", isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } })) {
                Button("Try again") { remove(r) }
                Button("Remove from this app only", role: .destructive) { home.removeFromAppOnly(r.id); leave() }
                Button("Keep it", role: .cancel) {}
            } message: { Text("\(refused ?? "") You can take it out of this app only: it stays paired to the bridge, and the Lutron app can remove it from there.") }
        } else {
            ContentUnavailableView("This remote is gone", systemImage: "av.remote").frame(maxWidth: .infinity, maxHeight: .infinity).pushedSheet("")
        }
    }

    private func remove(_ r: Device) {
        removing = true
        Task {
            do { try await home.removeDevice(r.id); removing = false; Haptics.play("success"); leave() }
            catch { removing = false; refused = error.localizedDescription }
        }
    }
    /// Its page is gone with it: back to the list it was opened from
    private func leave() {
        var p = router.paths[router.section] ?? []
        p.removeAll { $0 == .remote(remoteId) || $0 == .deviceInfo(remoteId) }
        router.paths[router.section] = p
    }
}

// ================================================================ activity
/// What happened, newest first, by day
struct ActivityView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @State private var filter = "all"

    var body: some View {
        let items = home.activity.enumerated().compactMap { i, e -> (Int, Date, (icon: String, title: String, sub: String?, kind: String))? in
            guard let s = e["at"].string, let d = HomeStore.isoFrac.date(from: s) ?? ISO8601DateFormatter().date(from: s) else { return nil }
            let t = home.activityText(e)
            return filter == "all" || t.kind == filter ? (i, d, t) : nil
        }
        let days = Dictionary(grouping: items) { Calendar.current.startOfDay(for: $0.1) }.sorted { $0.key > $1.key }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                GlassSegments(items: [("all", "All", nil), ("remotes", "Remotes", nil), ("routines", "Routines", nil), ("app", "App", nil)], selection: filter, height: 38) { filter = $0 }
                if items.isEmpty {
                    Text(filter == "all" ? "Nothing yet" : "Nothing from \(filter == "app" ? "the app" : filter) yet").font(.ui(.subheadline)).foregroundStyle(Theme.text3)
                        .frame(maxWidth: .infinity).padding(.top, 40)
                }
                ForEach(days, id: \.key) { day, list in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(Calendar.current.isDateInToday(day) ? "Today" : Calendar.current.isDateInYesterday(day) ? "Yesterday" : day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .sectionTitle().accessibilityAddTraits(.isHeader)
                        CardGroup {
                            ForEach(Array(list.enumerated()), id: \.element.0) { i, row in
                                if i > 0 { Hairline(inset: 56) }
                                HStack(spacing: 12) {
                                    Image(systemName: row.2.icon).font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.text2).frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.2.title).font(.ui(.subheadline, .medium)).foregroundStyle(Theme.text1)
                                        if let s = row.2.sub { Text(s).font(.ui(.footnote)).foregroundStyle(Theme.text3) }
                                    }
                                    Spacer(minLength: 8)
                                    Text(HomeStore.clock(row.1)).font(.ui(.footnote)).monospacedDigit().foregroundStyle(Theme.text3)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 12)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 32)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .pushedSheet("Activity")
    }
}

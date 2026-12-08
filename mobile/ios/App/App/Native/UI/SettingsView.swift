import SwiftUI

/// Settings, opened from Home's gear. One line per subject, each saying where it stands; the detail is a page deeper.
struct SettingsView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var homeName = ""
    @State private var confirmSignOut = false

    var body: some View {
        let s = home.settings
        Form {
            Section("Home") {
                LabeledContent("Name") {
                    TextField("Home", text: $homeName).multilineTextAlignment(.trailing).submitLabel(.done)
                        .onSubmit { home.setSetting("home_name", .s(homeName.trimmingCharacters(in: .whitespaces))) }
                }
                NavRow("Rooms", Words.count(home.filingRooms.count, "room"), .roomsManage)
                NavRow("Lights & devices", Words.count(home.controllable.count + home.remotes.count, "device"), .devices)
                NavRow("Light sets", home.lightSets.isEmpty ? "None" : "\(home.lightSets.count)", .lightSets)
                NavRow("Location", s["location"]["name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? (s["location"].isNull ? "Not set" : "Saved"), .whereHome)
            }
            Section("Day & night") {
                NavRow("Follow the day", follows, .followDay)
                NavRow("Evening wind-down", s["adaptive"]["enabled"].bool == true ? "On" : "Off", .windDown)
                NavRow("Night hours", "\(HomeStore.clock(s["night_start"].string ?? "22:30")) to \(HomeStore.clock(s["night_end"].string ?? "06:30"))", .evening)
                NavRow("Nightstand", nil, .nightstandSetup)
            }
            Section {
                NavRow("Lights come on at", "\(s["group_on_level"].int ?? 100)%", .defaults)
            } header: { Text("Defaults") }
            Section("Connections") {
                LabeledContent("Status") { HStack(spacing: 8) { ConnDot(); Text(home.connText).foregroundStyle(Theme.text3) } }
                NavRow("Lutron bridge", lutronLine, .lutron)
                NavRow("Philips Hue", home.agentInfo["hue"]["paired"].bool == true ? "Connected" : "Not set up", .hue)
                NavRow("Nanoleaf", nanoleafLine, .nanoleaf)
                NavRow("Add a Lutron device", nil, .addDevice)
                NavRow("Home connector", home.agentInfo.isNull ? "Offline" : "Online", .connector)
            }
            Section {
                NavRow("Remote press timing", nil, .timing)
                NavRow("Back up and restore", nil, .backup)
                NavRow("Activity", nil, .activity)
                Button("Sign out", role: .destructive) { confirmSignOut = true }
            } header: { Text("App") } footer: {
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
            }
        }
        .setupPage("Settings")
        .onAppear { homeName = home.homeName }
        .confirmationDialog("Sign out of your hub?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { home.signOut() }
        } message: { Text("Your home keeps running. This phone forgets how to reach it.") }
    }

    private var follows: String {
        let n = home.followIds.filter { home.dev($0) != nil }.count
        return n == 0 ? "Off" : Words.count(n, "light")
    }
    private var lutronLine: String {
        Words.count(home.devicesById.values.filter { !$0.isHue && !$0.isNanoleaf && $0.domain != "bridge" }.count, "device")
    }
    private var nanoleafLine: String {
        let n = home.agentInfo["nanoleaf"]["devices"].array.count
        return n == 0 ? "Not set up" : "\(n) connected"
    }
}

/// A settings line that opens a page: what it is, and where it stands now
struct NavRow: View {
    @Environment(Router.self) private var router
    let title: String
    let value: String?
    let dest: Dest
    init(_ title: String, _ value: String?, _ dest: Dest) { self.title = title; self.value = value; self.dest = dest }
    var body: some View {
        Button { router.open(dest) } label: {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(Theme.text1)
                Spacer(minLength: 8)
                if let value { Text(value).foregroundStyle(Theme.text3).lineLimit(1) }
                Chevron()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// What "on" means when nothing says otherwise
struct DefaultsView: View {
    @Environment(HomeStore.self) private var home
    var body: some View {
        Form {
            Section {
                Picker("Lights come on at", selection: Binding(get: { home.settings["group_on_level"].int ?? 100 }, set: { home.setSetting("group_on_level", .n($0)) })) {
                    ForEach([25, 50, 75, 100], id: \.self) { Text("\($0)%").tag($0) }
                }
                Picker("Fade", selection: Binding(get: { home.settings["default_fade"].double ?? 0.5 }, set: { home.setSetting("default_fade", .number($0)) })) {
                    Text("Instant").tag(0.0); Text("Quick").tag(0.5); Text("Soft").tag(1.0); Text("Slow").tag(3.0)
                }
                Picker("All on brings back", selection: Binding(get: { home.settings["power_on"].string ?? "restore" }, set: { home.setSetting("power_on", .s($0)) })) {
                    Text("What was on").tag("restore"); Text("Every light").tag("all")
                }
            } footer: { Text("These apply to remotes, routines and the app.") }
        }
        .setupPage("Defaults")
    }
}

/// The Nightstand: which light it turns on, and whether it opens by itself after Goodnight
struct NightstandSetupView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @AppStorage("nightstand.afterGoodnight") private var afterGoodnight = true
    var body: some View {
        let chosen = home.settings["night_light"].string ?? ""
        Form {
            Section {
                Picker("Night light", selection: Binding(get: { home.dev(chosen) == nil ? "" : chosen }, set: { home.setSetting("night_light", $0.isEmpty ? .null : .s($0)) })) {
                    Text("Chosen for you").tag("")
                    ForEach(home.lamps) { Text($0.name).tag($0.id) }
                }
            } footer: {
                Text(home.dev(chosen) == nil ? "With none chosen, it uses the bedroom, then the house." : "Holding the Nightstand turns this light on at 10%, warm, for 15 min.")
            }
            Section {
                Toggle("Open after Goodnight", isOn: $afterGoodnight)
                Button("Open the Nightstand") { router.nightstand = true }
            }
        }
        .setupPage("Nightstand")
    }
}

/// Every light, fan, shade and remote, by room: open one, or hide what the app shouldn't show
struct DevicesView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var body: some View {
        List {
            ForEach(home.rooms) { r in
                let ds = home.roomDevices(r.id) + home.remotes.filter { home.roomId(of: $0) == r.id }
                if !ds.isEmpty {
                    SwiftUI.Section(r.id == "none" ? "No room" : r.name) {
                        ForEach(ds) { d in
                            Button { router.open(d.domain == "pico" ? .remote(d.id) : .light(d.id)) } label: {
                                HStack { Image(systemName: d.symbol).foregroundStyle(Theme.text2).frame(width: 28); Text(d.name).foregroundStyle(Theme.text1); Spacer(); Chevron() }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Theme.surface)
                            .swipeActions {
                                Button("Hide") { home.setHidden(d.id, true) }.tint(.gray)
                                Button("Settings") { router.open(.deviceInfo(d.id)) }.tint(Theme.blue)
                            }
                            .contextMenu {
                                Button("Device settings", systemImage: "slider.horizontal.3") { router.open(.deviceInfo(d.id)) }
                                Button("Hide", systemImage: "eye.slash") { home.setHidden(d.id, true) }
                            }
                        }
                    }
                }
            }
            let hidden = home.settings["hidden_devices"].strings
            if !hidden.isEmpty {
                SwiftUI.Section("Hidden") {
                    ForEach(hidden, id: \.self) { id in
                        HStack {
                            Text(home.anyDevice(id)?.name ?? id).foregroundStyle(Theme.text3)
                            Spacer()
                            Button("Show") { home.setHidden(id, false) }.buttonStyle(.borderless)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }
            }
        }
        .setupPage("Lights & devices")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { router.open(.addDevice) } label: { BarIcon("plus") }.accessibilityLabel("Add a Lutron device") } }
    }
}

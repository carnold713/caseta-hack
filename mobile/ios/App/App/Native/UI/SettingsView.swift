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
            Section {
                LabeledContent("Home name") {
                    TextField("Home", text: $homeName).multilineTextAlignment(.trailing).submitLabel(.done).foregroundStyle(Theme.text3)
                        .onSubmit { home.setSetting("home_name", .s(homeName.trimmingCharacters(in: .whitespaces))) }
                }
                NavRow("Rooms", "\(home.filingRooms.count)", .roomsManage)
                NavRow("Devices", "\(Words.count(home.controllable.count, "light")) · \(Words.count(home.remotes.count, "remote"))", .devices)
                NavRow("Light sets", home.lightSets.isEmpty ? "None" : "\(home.lightSets.count)", .lightSets)
                NavRow("Location", s["location"]["name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? (s["location"].isNull ? "Not set" : "Saved"), .whereHome)
            } header: {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Settings").font(.serif(44)).foregroundStyle(Theme.text1).padding(.top, 4)
                    SettingsHead("Your home")
                }
            }
            Section {
                NavRow("Turning on", "\(s["group_on_level"].int ?? 100)% · \(fadeWord)", .defaults)
                NavRow("Follow the day", follows, .followDay)
                NavRow("Evening wind-down", s["adaptive"]["enabled"].bool == true ? "On" : "Off", .windDown)
                NavRow("Night hours", "\(HomeStore.clock(s["night_start"].string ?? "22:30"))–\(HomeStore.clock(s["night_end"].string ?? "06:30"))", .evening)
                NavRow("Nightstand", nil, .nightstandSetup)
            } header: { SettingsHead("How lights behave") }
            Section {
                LabeledContent("Status") { HStack(spacing: 8) { ConnDot(); Text(home.connText).foregroundStyle(Theme.text1) } }
                NavRow("Add a device", nil, .addDevice)
                NavRow("Lutron bridge", lutronLine, .lutron)
                NavRow("Philips Hue", home.agentInfo["hue"]["paired"].bool == true ? "Connected" : "Not set up", .hue)
                NavRow("Nanoleaf", nanoleafLine, .nanoleaf)
                NavRow("Home connector", home.agentInfo.isNull ? "Offline" : "Online", .connector)
            } header: { SettingsHead("Connections") }
            Section {
                NavRow("Back up and restore", nil, .backup)
                Button("Sign out", role: .destructive) { confirmSignOut = true }.foregroundStyle(Theme.red)
            } header: { SettingsHead("App") } footer: {
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
            }
        }
        .setupPage("", scrolled: "Settings")
        .onAppear { homeName = home.homeName }
        .confirmationDialog("Sign out of your hub?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { home.signOut() }
        } message: { Text("Your home keeps running. This phone forgets how to reach it.") }
    }

    private var fadeWord: String {
        switch home.settings["default_fade"].double ?? 0.5 { case 0: return "instant"; case ...0.6: return "quick fade"; case ...1.5: return "soft fade"; default: return "slow fade" }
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

/// A settings group's heading: dark, sentence case, not shouted
struct SettingsHead: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).font(.ui(size: 15, .medium)).foregroundStyle(Theme.text1).textCase(nil).padding(.leading, -4) }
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

/// Every light, fan and shade, or every remote, by room: open one, or hide what the app shouldn't show
struct DevicesView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var tab = "lights"
    @State private var moving: String?
    @State private var pressed: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                GlassSegments(items: [("lights", "Lights", nil), ("remotes", "Remotes", nil)], selection: tab) { v in withAnimation(.snappy(duration: 0.25)) { tab = v } }
                    .padding(.bottom, 6)
                ForEach(home.rooms) { r in
                    let ds = tab == "lights" ? home.roomDevices(r.id) : home.remotes.filter { home.roomId(of: $0) == r.id }
                    if !ds.isEmpty {
                        SettingsHead(r.id == "none" ? "No room" : r.name).padding(.leading, 6).padding(.top, 6)
                        GroupCard {
                            ForEach(ds) { d in
                                row(d)
                                if d.id != ds.last?.id { GroupDivider() }
                            }
                        }
                    }
                }
                if tab == "remotes" {
                    if home.remotes.isEmpty {
                        Text("Pico remotes paired with your bridge show up here.").font(.ui(.subheadline)).foregroundStyle(Theme.text3).padding(.horizontal, 6)
                    } else {
                        Text("Press a real remote and its row lights up.").font(.ui(size: 13)).foregroundStyle(Theme.text3).padding(.horizontal, 6)
                    }
                    GroupCard {
                        Button { router.open(.timing) } label: {
                            HStack { Text("Press timing").font(.ui(size: 15)).foregroundStyle(Theme.text1); Spacer(); Chevron() }
                                .padding(.horizontal, 16).frame(minHeight: 54).contentShape(Rectangle())
                        }
                        .buttonStyle(Pressable())
                    }
                    .padding(.top, 6)
                } else {
                    let hidden = home.settings["hidden_devices"].strings
                    if !hidden.isEmpty {
                        SettingsHead("Hidden").padding(.leading, 6).padding(.top, 6)
                        GroupCard {
                            ForEach(hidden, id: \.self) { id in
                                HStack(spacing: 12) {
                                    Image(systemName: "lightbulb").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text3)
                                        .frame(width: 32, height: 32).background(Theme.inset, in: Circle())
                                    Text(home.anyDevice(id)?.name ?? id).font(.ui(size: 15)).foregroundStyle(Theme.text3)
                                    Spacer()
                                    Button("Show") { home.setHidden(id, false) }.font(.ui(size: 14, .semibold)).foregroundStyle(Theme.text1)
                                }
                                .padding(.horizontal, 16).frame(minHeight: 54)
                                if id != hidden.last { GroupDivider() }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 32)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .pushedSheet("Devices")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { router.open(.addDevice) } label: { BarIcon("plus") }.accessibilityLabel("Add a device") } }
        .onAppear { if let t = router.devicesTab { tab = t; router.devicesTab = nil } }
        .sheet(item: Binding(get: { moving.map { MovingId(id: $0) } }, set: { moving = $0?.id })) { m in MoveSheet(deviceId: m.id) }
        .onChange(of: home.live) { _, live in
            guard let last = live.max(by: { $0.value < $1.value }), Date().timeIntervalSince(last.value) < 1.5 else { return }
            let id = String(last.key.split(separator: "/").first ?? "")
            withAnimation(.snappy) { pressed = id }
            Task { try? await Task.sleep(for: .seconds(1.4)); if pressed == id { withAnimation(.snappy) { pressed = nil } } }
        }
    }

    private func row(_ d: Device) -> some View {
        let remote = d.domain == "pico"
        let (fill, ink): (Color, Color) = remote ? (Theme.inset, Theme.text1) : d.domain == "fan" || d.domain == "cover" ? (Theme.blue, .white) : (home.isOn(d.id) ? Color(hex: 0xFF8A3D) : Color(hex: 0xFFC94A), .white)
        return Button { router.open(remote ? .remote(d.id) : .light(d.id)) } label: {
            HStack(spacing: 12) {
                Image(systemName: remote ? "av.remote" : DeviceTile.symbol(d)).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                    .frame(width: 32, height: 32).background(fill, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.name).font(.ui(size: 15)).foregroundStyle(Theme.text1)
                    if remote { Text(home.remoteLine(d)).font(.ui(size: 12)).foregroundStyle(Theme.text3).lineLimit(1) }
                }
                Spacer(minLength: 8)
                Chevron()
            }
            .padding(.horizontal, 16).padding(.vertical, remote ? 12 : 0).frame(minHeight: 56)
            .background(pressed == d.id ? Theme.blue.opacity(0.12) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .contextMenu {
            Button("Device settings", systemImage: "slider.horizontal.3") { router.open(.deviceInfo(d.id)) }
            if !remote { Button("Move to…", systemImage: "arrow.right.square") { moving = d.id } }
            Button("Hide", systemImage: "eye.slash") { home.setHidden(d.id, true) }
        }
    }
}

struct MovingId: Identifiable { let id: String }

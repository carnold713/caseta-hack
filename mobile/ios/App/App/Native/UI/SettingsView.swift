import SwiftUI

struct SettingsView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @State private var homeName = ""
    @State private var confirmSignOut = false

    var body: some View {
      VStack(spacing: 0) {
        BlueHeader(title: "Settings")
        Form {
            Section {
                LabeledContent("Name") { TextField("Home", text: $homeName).multilineTextAlignment(.trailing).onSubmit { home.setSetting("home_name", .s(homeName)) } }
                LabeledContent("Connection") { HStack(spacing: 8) { ConnDot(); if home.conn == .ok { Text("Connected").foregroundStyle(Theme.text3) } } }
            } header: { Text("Home") }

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
            } header: { Text("Lights") }

            Section {
                NavigationLink(value: Dest.roomsManage) { Label("Rooms", systemImage: "square.grid.2x2") }
                NavigationLink(value: Dest.devices) { Label("Devices", systemImage: "lightbulb.2") }
                NavigationLink(value: Dest.lightSets) { Label("Light sets", systemImage: "square.stack.3d.up") }
                NavigationLink(value: Dest.remotes) { Label("Remotes", systemImage: "av.remote") }
                NavigationLink(value: Dest.evening) { Label("Evening", systemImage: "moon.stars") }
            } header: { Text("Your home") }

            Section {
                NavigationLink(value: Dest.lutron) { LabeledContent { Text(lutronLine) } label: { Label("Lutron bridge", systemImage: "wave.3.right") } }
                NavigationLink(value: Dest.hue) { LabeledContent { Text(home.agentInfo["hue"]["paired"].bool == true ? "Connected" : "Not set up") } label: { Label("Philips Hue", systemImage: "lightbulb.led") } }
                NavigationLink(value: Dest.nanoleaf) { LabeledContent { Text(nanoleafLine) } label: { Label("Nanoleaf", systemImage: "hexagon") } }
                NavigationLink(value: Dest.addDevice) { Label("Add a Lutron device", systemImage: "plus.circle") }
            } header: { Text("Bridges") }

            Section {
                NavigationLink(value: Dest.whereHome) { LabeledContent { Text(home.settings["location"]["name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? (home.settings["location"].isNull ? "Not set" : "Saved")) } label: { Label("Where the home is", systemImage: "location") } }
                NavigationLink(value: Dest.timing) { Label("Press timing", systemImage: "hand.tap") }
                NavigationLink(value: Dest.connector) { Label("Home connector", systemImage: "desktopcomputer") }
                NavigationLink(value: Dest.backup) { Label("Back up and restore", systemImage: "externaldrive") }
                NavigationLink(value: Dest.activity) { Label("Activity", systemImage: "list.bullet.rectangle") }
            } header: { Text("More") }

            Section {
                Button("Sign out", role: .destructive) { confirmSignOut = true }
            } footer: {
                Text("Caseta \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
            }
        }
        .besideBar()
        .sheetBody()
      }
        .background(Theme.blue.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { homeName = home.homeName }
        .confirmationDialog("Sign out of your hub?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { home.signOut() }
        }
    }
}

extension SettingsView {
    var lutronLine: String {
        let n = home.devicesById.values.filter { !$0.isHue && !$0.isNanoleaf && $0.domain != "bridge" }.count
        return "\(n) device\(n == 1 ? "" : "s")"
    }
    var nanoleafLine: String {
        let n = home.agentInfo["nanoleaf"]["devices"].array.count
        return n == 0 ? "Not set up" : "\(n) connected"
    }
}

/// Every light, fan, shade and remote: rename, hide, or open
struct DevicesView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    var body: some View {
        List {
            ForEach(home.rooms) { r in
                let ds = home.roomDevices(r.id) + home.remotes.filter { home.roomId(of: $0) == r.id }
                if !ds.isEmpty {
                    SwiftUI.Section(r.name) {
                        ForEach(ds) { d in
                            Button { router.open(d.domain == "pico" ? .remote(d.id) : .light(d.id)) } label: {
                                HStack { Image(systemName: d.symbol).foregroundStyle(Theme.text2).frame(width: 28); Text(d.name).foregroundStyle(Theme.text1); Spacer(); Chevron() }
                            }
                            .listRowBackground(Theme.surface)
                            .swipeActions {
                                Button("Hide") { home.setHidden(d.id, true) }.tint(.gray)
                                Button("About") { router.open(.deviceInfo(d.id)) }.tint(Theme.blue)
                            }
                            .contextMenu {
                                Button("About and room", systemImage: "info.circle") { router.open(.deviceInfo(d.id)) }
                                Button("Hide from the app", systemImage: "eye.slash") { home.setHidden(d.id, true) }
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
        .besideBar()
        .pushedSheet("Devices")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { router.open(.addDevice) } label: { Image(systemName: "plus") }.tint(.white).accessibilityLabel("Add a Lutron device") } }
    }
}

/// A setup page of the web app, signed in, for what has no page of its own here yet

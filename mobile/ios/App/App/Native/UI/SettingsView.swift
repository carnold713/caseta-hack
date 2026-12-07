import SwiftUI
import WebKit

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
                if let v = home.agentInfo["version"].string { LabeledContent("Home connector", value: "v\(v)") }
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
                NavigationLink(value: Dest.remotes) { Label("Remotes", systemImage: "av.remote") }
                NavigationLink(value: Dest.devices) { Label("Devices", systemImage: "lightbulb.2") }
                NavigationLink(value: Dest.activity) { Label("Activity", systemImage: "list.bullet.rectangle") }
                Button { router.nightstand = true } label: { Label("Nightstand", systemImage: "moon.stars") }
            }

            Section {
                NavigationLink(value: Dest.web("settings", "More settings")) { Label("More settings", systemImage: "slider.horizontal.3") }
                NavigationLink(value: Dest.web("add", "Add a device")) { Label("Add a Lutron device", systemImage: "plus.circle") }
                NavigationLink(value: Dest.web("routines/winddown", "Evening wind-down")) { Label("Evening wind-down", systemImage: "sunset") }
            } header: { Text("Setup") } footer: { Text("Pairing Hue and Nanoleaf, adding devices, backups and the wind-down open the full setup pages.") }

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
                                Button("Hide") {
                                    home.editConfig { c in var s = c["settings"]; s["hidden_devices"] = .list(Array(Set(s["hidden_devices"].strings + [d.id]))); c["settings"] = s }
                                }.tint(.gray)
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
                            Text(home.devicesById[id]?.name ?? id).foregroundStyle(Theme.text3)
                            Spacer()
                            Button("Show") { home.editConfig { c in var s = c["settings"]; s["hidden_devices"] = .list(s["hidden_devices"].strings.filter { $0 != id }); c["settings"] = s } }
                        }
                        .listRowBackground(Theme.surface)
                    }
                }
            }
        }
        .besideBar()
        .pushedSheet("Devices")
    }
}

/// A setup page of the web app, signed in, for what has no page of its own here yet
struct WebPage: UIViewRepresentable {
    let route: String
    let title: String
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        if let token = HubStore.token, let data = try? JSONSerialization.data(withJSONObject: [token]), let s = String(data: data, encoding: .utf8) {
            cfg.userContentController.addUserScript(WKUserScript(source: "try{localStorage.setItem('token',\(s)[0]);localStorage.setItem('greeted','1')}catch(e){}", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.isOpaque = false
        v.backgroundColor = UIColor(Color(hex: 0x101719))
        v.scrollView.backgroundColor = UIColor(Color(hex: 0x101719))
        if let base = HubStore.url, let u = URL(string: base + "/#" + route) { v.load(URLRequest(url: u)) }
        return v
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

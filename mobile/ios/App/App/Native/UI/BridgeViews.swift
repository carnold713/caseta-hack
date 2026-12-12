import SwiftUI
import UniformTypeIdentifiers

// The bridges and the connector: the Lutron bridge, Philips Hue, Nanoleaf, adding a Lutron device, the home
// connector's updates, and backups.

/// The Lutron bridge: what it is answering with, and asking it for everything again
struct LutronBridgeView: View {
    @Environment(HomeStore.self) private var home
    @State private var asking = false
    @State private var asked = false

    var body: some View {
        let i = home.agentInfo, h = i["health"]
        let n = home.devicesById.values.filter { !$0.isHue && !$0.isNanoleaf && $0.domain != "bridge" }.count
        Form {
            Section {
                if let host = i["bridge"]["host"].string { LabeledContent("Address", value: host) }
                LabeledContent("Status", value: !home.agentOnline ? "Home connector offline" : h.isNull ? "Connected" : h["bridge_ok"].bool == false ? "Not answering" : "Answering")
                LabeledContent("Devices", value: "\(n)")
                if let b = h["buttons"].int { LabeledContent("Remote buttons", value: "\(b)") }
            }
            Section {
                Button {
                    asking = true
                    Task {
                        do { try await home.askBridgeAgain(); asked = true; Haptics.play("success") } catch { home.say(error.localizedDescription) }
                        asking = false
                    }
                } label: { HStack { Label("Look for new lights", systemImage: "arrow.clockwise"); Spacer(); if asking { ProgressView() } } }
                .disabled(asking)
                NavigationLink(value: Dest.addDevice) { Label("Add a Lutron device", systemImage: "plus.circle") }
            } footer: { Text(asked ? "Asked the bridge for everything again." : "Something added in the Lutron app shows up after the bridge is asked again.") }
        }
        .setupPage("Lutron bridge")
    }
}

/// Finding something on the network, or typing its address: the first step of pairing Hue and Nanoleaf
private struct FindSection: View {
    let noun: String
    let found: [JSON]
    let busy: Bool
    let error: String?
    let looked: Bool
    let hint: String
    let look: () -> Void
    let pick: (String) -> Void
    @State private var manual = ""

    var body: some View {
        Section {
            Button(action: look) { HStack { Label(looked ? "Look again" : "Look for my \(noun)", systemImage: "dot.radiowaves.left.and.right"); Spacer(); if busy { ProgressView() } } }
                .disabled(busy)
            ForEach(found, id: \.self) { b in
                Button { pick(b["host"].string ?? "") } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(b["name"].string ?? noun).foregroundStyle(Theme.text1)
                            Text(b["host"].string ?? "").font(.ui(.footnote)).foregroundStyle(Theme.text3)
                        }
                        Spacer(); Chevron()
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            else if looked && !busy && found.isEmpty { Text("Nothing answered. Is it on, and on the same network as the home connector?").foregroundStyle(Theme.text3) }
        } footer: { Text("It has to be on the same network as the home connector.") }
        Section {
            TextField("192.168.1.20", text: $manual).keyboardType(.numbersAndPunctuation).autocorrectionDisabled().textInputAutocapitalization(.never)
            Button("Use this address") { pick(manual.trimmingCharacters(in: .whitespaces)) }.disabled(manual.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: { Text("Or type its address") } footer: { Text(hint) }
    }
}

/// The second step: press the thing's button, then Connect
private struct PressSection: View {
    let host: String
    let ask: String
    let busy: Bool
    let error: String?
    let waiting: String
    let connect: () -> Void
    let back: () -> Void

    var body: some View {
        Section {
            Text(ask)
            Button(action: connect) { HStack { Text(busy ? waiting : "Connect").fontWeight(.semibold); Spacer(); if busy { ProgressView() } } }
                .disabled(busy)
            if let error { Text("Not yet: \(error) Press it again and tap Connect right after.").foregroundStyle(.red) }
        } header: { Text(host) } footer: { Text("You have about half a minute after pressing it.") }
        Section { Button("Pick a different one", action: back).disabled(busy) }
    }
}

struct HueView: View {
    @Environment(HomeStore.self) private var home
    @State private var found: [JSON] = []
    @State private var busy = false
    @State private var looked = false
    @State private var error: String?
    @State private var host: String?
    @State private var confirmForget = false

    var body: some View {
        let i = home.agentInfo["hue"]
        Form {
            if i["paired"].bool == true {
                Section {
                    LabeledContent("Bridge", value: i["host"].string ?? "")
                    LabeledContent("Lights", value: "\(i["lights"].int ?? 0) in \(i["rooms"].int ?? 0) room\(i["rooms"].int == 1 ? "" : "s")")
                    LabeledContent("Status", value: i["error"].string.flatMap { $0.isEmpty ? nil : $0 } ?? (i["live"].bool == true ? "Live" : "Reconnecting"))
                } header: { Text("Connected") } footer: { Text("Changes made in the Hue app show up here right away. Hue's own scenes stay in the Hue app; scenes made here can mix Hue and Caseta lights.") }
                Section {
                    Button("Forget this bridge", role: .destructive) { confirmForget = true }
                } footer: { Text("Its lights leave this app. The Hue app is not affected.") }
            } else if let host {
                PressSection(host: host, ask: "Press the round button on top of the Hue bridge, then tap Connect.", busy: busy, error: error, waiting: "Waiting for the button…", connect: { pair(host) }, back: { self.host = nil; error = nil })
            } else {
                FindSection(noun: "Hue bridge", found: found, busy: busy, error: error, looked: looked, hint: "The Hue app shows the address under Settings, Bridges, then the bridge.", look: discover) { host = $0; error = nil }
            }
        }
        .setupPage("Philips Hue")
        .confirmationDialog("Forget the Hue bridge?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget", role: .destructive) { Task { do { _ = try await home.hue(["op": "forget"]); host = nil } catch { home.say(error.localizedDescription) } } }
        }
    }

    private func discover() {
        busy = true; error = nil
        Task {
            do { found = try await home.hue(["op": "discover"])["detail"]["bridges"].array } catch { self.error = error.localizedDescription }
            busy = false; looked = true
        }
    }
    private func pair(_ host: String) {
        busy = true; error = nil
        Task {
            do { _ = try await home.hue(["op": "pair", "host": .s(host)]); Haptics.play("success") } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct NanoleafView: View {
    @Environment(HomeStore.self) private var home
    @State private var found: [JSON] = []
    @State private var busy = false
    @State private var looked = false
    @State private var error: String?
    @State private var host: String?
    @State private var forgetting: JSON?

    var body: some View {
        let paired = home.agentInfo["nanoleaf"]["devices"].array
        Form {
            if !paired.isEmpty {
                Section {
                    ForEach(paired, id: \.self) { d in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d["name"].string ?? "Nanoleaf").foregroundStyle(Theme.text1)
                                Text([d["model"].string, d["host"].string, d["error"].string.flatMap { $0.isEmpty ? nil : "Not reachable: \($0)" }].compactMap { $0 }.joined(separator: " · ")).font(.ui(.footnote)).foregroundStyle(Theme.text3)
                            }
                            Spacer()
                            Button("Forget") { forgetting = d }.buttonStyle(.borderless).tint(.red)
                        }
                    }
                } header: { Text("Connected") }
            }
            if let host {
                PressSection(host: host, ask: "Hold the power button on the controller for 5 to 7 seconds, until its panels flash, then tap Connect.", busy: busy, error: error, waiting: "Waiting for the panels…", connect: { pair(host) }, back: { self.host = nil; error = nil })
            } else {
                FindSection(noun: "Nanoleaf", found: found, busy: busy, error: error, looked: looked, hint: "Most routers list it by name in their device list, as \"Nanoleaf\" or similar.", look: discover) { host = $0; error = nil }
            }
        }
        .setupPage("Nanoleaf")
        .confirmationDialog("Forget \(forgetting?["name"].string ?? "this Nanoleaf")?", isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }), titleVisibility: .visible) {
            Button("Forget", role: .destructive) {
                guard let serial = forgetting?["serial"].string else { return }
                Task { do { _ = try await home.nanoleaf(["op": "forget", "serial": .s(serial)]) } catch { home.say(error.localizedDescription) } }
            }
        } message: { Text("It leaves this app. Pair it again with the button on its controller.") }
    }

    private func discover() {
        busy = true; error = nil
        Task {
            do { found = try await home.nanoleaf(["op": "discover"])["detail"]["devices"].array } catch { self.error = error.localizedDescription }
            busy = false; looked = true
        }
    }
    private func pair(_ host: String) {
        busy = true; error = nil
        Task {
            do { _ = try await home.nanoleaf(["op": "pair", "host": .s(host)]); self.host = nil; found = []; looked = false; Haptics.play("success") } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

/// Adding a Lutron device without the Lutron app: the bridge listens, a held button is heard, a name and a room make it
struct AddDeviceView: View {
    @Environment(HomeStore.self) private var home
    @State private var kind = 0
    @State private var busy = false
    @State private var error: String?
    @State private var started: Date?
    @State private var pick: JSON?
    @State private var name = ""
    @State private var room = ""
    @State private var created: String?

    private static let kinds: [(String, String)] = [
        ("Dimmer or switch", "Press and hold the Off button (the bottom one) on the dimmer or switch for about 10 seconds, until its light flashes."),
        ("Plug-in module", "Press and hold the Off button on the plug-in module for about 10 seconds, until its light flashes."),
        ("Pico remote", "Press and hold the Off button on the remote for about 10 seconds, until the light at its top flashes."),
        ("Shade", "Press and hold the button on the shade for about 6 seconds, until it moves a little."),
        ("Fan control", "Press and hold the Off button on the fan control for about 10 seconds, until its light flashes."),
    ]

    var body: some View {
        Form {
            if let created {
                Section {
                    Label(created, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.text1)
                    Button("Add another") { self.created = nil; pick = nil; error = nil; start() }
                } header: { Text("Added") }
            } else if let h = pick {
                Section {
                    LabeledContent("Found", value: HomeStore.addTypeName(h["device_type"].string))
                    LabeledContent("Serial", value: h["serial"].string ?? "")
                    LabeledContent("Name") { TextField(defaultName(h), text: $name).multilineTextAlignment(.trailing) }
                    Picker("Room", selection: $room) {
                        Text("Pick a room").tag("")
                        ForEach(home.filingRooms) { Text($0.name).tag($0.id) }
                    }
                } header: { Text("Name it") } footer: {
                    if !room.isEmpty, let a = home.lutronArea(for: room), !a.own {
                        Text("Your Lutron bridge has no room called \(home.roomName(room)), so the device is made in its \(a.name) and filed in \(home.roomName(room)) here.")
                    }
                }
                if let error { Section { Text("The bridge said no: \(error) Try once more. If it keeps failing, the Lutron app still works as before.").foregroundStyle(.red) } }
                Section {
                    Button { create(h) } label: { HStack { Text(busy ? "Adding…" : "Add to my home").fontWeight(.semibold); Spacer(); if busy { ProgressView() } } }
                        .disabled(busy || room.isEmpty)
                    Button("Back") { pick = nil; error = nil }.disabled(busy)
                }
            } else {
                Section {
                    Picker("What are you adding?", selection: $kind) {
                        ForEach(Array(Self.kinds.enumerated()), id: \.offset) { Text($1.0).tag($0) }
                    }
                    Text(Self.kinds[kind].1)
                } footer: { Text("This part of the bridge is undocumented, so if it says no, the Lutron app still works as before.") }
                Section {
                    if home.addActive {
                        HStack {
                            ProgressView()
                            Text("Listening").padding(.leading, 6)
                            Spacer()
                            if let started { Text(timerInterval: started...started.addingTimeInterval(180), countsDown: true).monospacedDigit().foregroundStyle(Theme.text3) }
                        }
                        Button("Stop listening") { Task { _ = try? await home.addDevice("stop") } }
                    } else {
                        Button { start() } label: { HStack { Text(busy ? "Getting the bridge ready…" : started == nil ? "Start listening" : "Listen again").fontWeight(.semibold); Spacer(); if busy { ProgressView() } } }
                            .disabled(busy)
                    }
                    if let error { Text("\(error) Is the home connector online and the bridge reachable?").foregroundStyle(.red) }
                } footer: {
                    Text("Nothing found? Let go, wait a moment, and hold again. The bridge only hears a device that is not already part of a home; one that came from another home needs a factory reset first.")
                }
                if !home.addHeard.isEmpty {
                    Section("Found") {
                        ForEach(home.addHeard, id: \.self) { h in
                            Button { pick = h; name = ""; error = nil } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(HomeStore.addTypeName(h["device_type"].string)).foregroundStyle(Theme.text1)
                                        Text([h["model"].string, h["serial"].string.map { "serial \($0)" }].compactMap { $0 }.joined(separator: " · ")).font(.ui(.footnote)).foregroundStyle(Theme.text3)
                                    }
                                    Spacer(); Chevron()
                                }
                            }
                        }
                    }
                }
            }
        }
        .setupPage("Add a Lutron device")
        .onDisappear { if home.addActive { Task { _ = try? await home.addDevice("stop") } } }
    }

    private func defaultName(_ h: JSON) -> String {
        let n = HomeStore.addTypeName(h["device_type"].string)
        return n.hasPrefix("Pico") ? "New remote" : "New \(n.lowercased())"
    }
    private func start() {
        busy = true; error = nil; started = Date()
        Task {
            do { _ = try await home.addDevice("start") } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
    private func create(_ h: JSON) {
        guard let serial = h["serial"].string else { return }
        guard let area = home.lutronArea(for: room) else {
            error = "Your Lutron bridge is not listing any rooms yet, so it has nowhere to put a new device. Use \"Look for new lights\" and try again."
            return
        }
        let n = name.trimmingCharacters(in: .whitespaces).isEmpty ? defaultName(h) : name.trimmingCharacters(in: .whitespaces)
        let rid = room
        busy = true; error = nil
        Task {
            do {
                let r = try await home.addDevice("create", ["serial": .s(serial), "name": .s(n), "area": .s(area.id)])
                let made = r["detail"]["device_id"].string
                // the bridge lists it a moment later: file it in the chosen room as soon as it does
                for wait in [0.0, 3.0, 6.0] {
                    try? await Task.sleep(for: .seconds(wait))
                    home.fileNewDevice(made: made, serial: serial, room: rid)
                }
                created = "\(n) is in \(home.roomName(rid))"
                Haptics.play("success")
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

/// The home connector: the small program in the house that talks to the bridges
struct ConnectorView: View {
    @Environment(HomeStore.self) private var home
    @State private var updating = false
    @State private var copied = false

    var body: some View {
        let i = home.agentInfo
        Form {
            Section {
                LabeledContent("Status") { HStack(spacing: 8) { ConnDot(); Text(home.agentOnline ? "Online" : "Offline").foregroundStyle(Theme.text3) } }
                if let v = i["version"].string { LabeledContent("Version", value: "v\(v.trimmingCharacters(in: CharacterSet(charactersIn: "v")))") }
                if i["update_available"].bool == true, let l = i["latest"].string { LabeledContent("Newest", value: "v\(l.trimmingCharacters(in: CharacterSet(charactersIn: "v")))") }
            }
            Section {
                Toggle("Updates itself", isOn: Binding(get: { home.settings["auto_update"].bool != false }, set: { home.setSetting("auto_update", .bool($0)) }))
                Button {
                    updating = true
                    Task {
                        do { try await home.updateConnector(); home.say("Updating the connector. It is back in a minute.") } catch { home.say(error.localizedDescription) }
                        updating = false
                    }
                } label: { HStack { Text("Update now"); Spacer(); if updating { ProgressView() } } }
                .disabled(updating || !home.agentOnline)
            } footer: { Text("Whenever a new version is out, the connector updates itself.") }
            Section {
                Text(home.installLine).font(.footnote.monospaced()).textSelection(.enabled)
                Button(copied ? "Copied" : "Copy the line") { UIPasteboard.general.string = home.installLine; copied = true; Haptics.play("success") }
            } header: { Text("How your home connects") } footer: {
                Text("Run this line once on a computer that stays on at home (a Mac, a Raspberry Pi). It carries the key to your home, so keep it to yourself.")
            }
        }
        .setupPage("Home connector")
    }
}

/// Every setting as one piece of text: copied or shared out, and pasted or picked back in
struct BackupView: View {
    @Environment(HomeStore.self) private var home
    @State private var text = ""
    @State private var picking = false
    @State private var confirm = false
    @State private var note: String?
    @AppStorage("backupAt") private var backupAt = 0.0

    var body: some View {
        Form {
            Section {
                ShareLink(item: BackupFile(text: home.backupText), preview: SharePreview("Caseta backup")) { Label("Save or share a backup", systemImage: "square.and.arrow.up") }
                    .simultaneousGesture(TapGesture().onEnded { backupAt = Date().timeIntervalSince1970 })
                Button { UIPasteboard.general.string = home.backupText; backupAt = Date().timeIntervalSince1970; note = "Copied to the clipboard"; Haptics.play("success") } label: { Label("Copy to the clipboard", systemImage: "doc.on.doc") }
            } header: { Text("Back up") } footer: {
                Text(note ?? (backupAt > 0 ? "Last backed up \(Date(timeIntervalSince1970: backupAt).formatted(.relative(presentation: .named)))." : "Rooms, scenes, remotes, routines and every setting, in one file."))
            }
            Section {
                TextEditor(text: $text).frame(minHeight: 110).font(.footnote.monospaced())
                    .overlay(alignment: .topLeading) { if text.isEmpty { Text("Paste a backup here").foregroundStyle(Theme.text4).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) } }
                Button("Paste from the clipboard") { text = UIPasteboard.general.string ?? "" }
                Button("Pick a file") { picking = true }
                Button("Restore", role: .destructive) { confirm = true }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: { Text("Restore") } footer: { Text("Everything is replaced by what is in the backup.") }
        }
        .setupPage("Back up and restore")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText]) { r in
            guard case .success(let u) = r else { return }
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: u) { text = String(decoding: d, as: UTF8.self) }
        }
        .confirmationDialog("Replace every setting with this backup?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Restore", role: .destructive) {
                Task {
                    if await home.restore(text) { text = ""; note = "Settings restored"; Haptics.play("success") }
                    else { home.say("That is not a settings backup, or the hub would not take it.") }
                }
            }
        }
    }
}

struct BackupFile: Transferable {
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { Data($0.text.utf8) }
            .suggestedFileName("caseta-backup.json")
    }
}

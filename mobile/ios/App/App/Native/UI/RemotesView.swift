import SwiftUI

/// Every remote in the house. A press on a real one lights its card.
struct RemotesView: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    private let cols = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(title: "Remotes")
                if home.remotes.isEmpty {
                    ContentUnavailableView("No remotes", systemImage: "av.remote", description: Text("Pico remotes paired with your bridge show up here."))
                }
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(home.remotes) { r in
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let pressed = home.buttons(of: r.id).contains { b in (home.live["\(r.id)/\(b)"].map { ctx.date.timeIntervalSince($0) < 2 }) ?? false }
                            Button { router.open(.remote(r.id)) } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    PicoDrawing(remote: r, small: true)
                                        .frame(height: 96).frame(maxWidth: .infinity)
                                    Text(r.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text1).lineLimit(1)
                                    Text(setUpLine(r)).font(.caption).foregroundStyle(Theme.text3)
                                }
                                .padding(14)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(pressed ? Theme.copper : .clear, lineWidth: 2))
                            }
                            .buttonStyle(Pressable())
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Theme.bg)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func setUpLine(_ r: Device) -> String {
        let keys = home.buttons(of: r.id)
        let set = keys.filter { k in Pico.gestures.contains { home.binding(r.id, k, $0.0) != nil } }.count
        if set == 0 { return "\(home.roomName(home.roomId(of: r))) · uses the bridge's own" }
        return "\(home.roomName(home.roomId(of: r))) · \(set) of \(keys.count) keys set"
    }
}

/// A Pico drawn as a rounded remote with its keys
struct PicoDrawing: View {
    @Environment(HomeStore.self) private var home
    let remote: Device
    var small = false
    var selected: Int? = nil
    var onKey: ((Int) -> Void)? = nil

    var body: some View {
        let keys = home.buttons(of: remote.id)
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            VStack(spacing: small ? 5 : 10) {
                ForEach(keys, id: \.self) { k in
                    let label = Pico.label(remote.type, k)
                    let lit = home.live["\(remote.id)/\(k)"].map { ctx.date.timeIntervalSince($0) < 1.5 } ?? false
                    let round = label == "Round"
                    let raise = label == "Raise" || label == "Lower"
                    Button { onKey?(k) } label: {
                        ZStack {
                            if round { Circle().fill(lit ? Theme.copper : (small ? Theme.text4 : Theme.inset)) }
                            else { Capsule().fill(lit ? Theme.copper : (selected == k ? Theme.teal.opacity(0.5) : (small ? Theme.text4 : Theme.inset))) }
                            if !small {
                                if raise { Image(systemName: label == "Raise" ? "chevron.up" : "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Theme.text2) }
                                else if !round { Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text1) }
                            }
                        }
                        .frame(width: round || raise ? (small ? 14 : 30) : nil, height: small ? (raise ? 8 : 12) : (raise ? 26 : 40))
                        .frame(maxWidth: round || raise ? nil : .infinity)
                    }
                    .buttonStyle(.plain)
                    .disabled(onKey == nil)
                    .accessibilityLabel(label)
                }
            }
            .padding(small ? 10 : 18)
            .frame(width: small ? 56 : 130)
            .background(Color(hex: 0xE9ECEA).opacity(0.1), in: RoundedRectangle(cornerRadius: small ? 18 : 36, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: small ? 18 : 36, style: .continuous).strokeBorder(Theme.line))
        }
    }
}

/// One remote: each key's three presses and what they do. A press on the real remote picks that key.
struct RemoteView: View {
    @Environment(HomeStore.self) private var home
    let remoteId: String
    @State private var key: Int?
    @State private var editing: (Int, String)?
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        if let r = home.dev(remoteId) {
            let keys = home.buttons(of: r.id)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 22) {
                        PicoDrawing(remote: r, selected: key) { k in key = k; Haptics.play("selection") }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(home.roomName(home.roomId(of: r))).font(.subheadline).foregroundStyle(Theme.text3)
                            Text(r.name).font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.text1)
                            Text(Pico.modelNames[r.type] ?? "Remote").font(.footnote).foregroundStyle(Theme.text3)
                            Text("Press a key on the remote, or tap one here.").font(.footnote).foregroundStyle(Theme.text3).padding(.top, 8)
                        }
                    }
                    ForEach(keys, id: \.self) { k in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(Pico.label(r.type, k)).sectionTitle()
                            CardGroup {
                                ForEach(Array(Pico.gestures.enumerated()), id: \.offset) { i, g in
                                    if i > 0 { Hairline() }
                                    let b = home.binding(r.id, k, g.0)
                                    Button { editing = (k, g.0) } label: {
                                        Row(symbol: g.0 == "single" ? "hand.tap" : g.0 == "double" ? "hand.tap.fill" : "hand.point.up.left", title: g.1,
                                            sub: b.map { home.describe($0.actions) + ($0.nightActions != nil ? " · different at night" : "") } ?? "Nothing set") { Chevron() }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .overlay(RoundedRectangle(cornerRadius: Theme.groupRadius, style: .continuous).strokeBorder(key == k ? Theme.teal : .clear, lineWidth: 1.5))
                            .id(k)
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 32)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(Theme.bg)
            .navigationTitle(r.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Rename", systemImage: "pencil") { newName = r.name; renaming = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .onChange(of: home.live) { _, live in
                // a key pressed on the real remote is picked here
                if let (k, _) = live.filter({ $0.key.hasPrefix("\(r.id)/") }).max(by: { $0.value < $1.value }).map({ (Int($0.key.split(separator: "/").last ?? "") ?? 0, $0.value) }) { key = k }
            }
            .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                if let (k, g) = editing {
                    ActionEditor(title: "\(Pico.label(r.type, k)) · \(Pico.gestures.first { $0.0 == g }?.1 ?? "")", allowHold: g == "hold",
                                 current: home.binding(r.id, k, g)?.actions ?? []) { acts in
                        home.setBinding(remote: r.id, button: k, gesture: g, actions: acts)
                    }
                }
            }
            .alert("Rename", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Save") { home.renameDevice(r.id, newName) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

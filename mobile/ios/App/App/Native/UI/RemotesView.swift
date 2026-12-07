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
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(pressed ? Theme.copper : .clear, lineWidth: 2))
                            }
                            .buttonStyle(KeyStyle(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)))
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
                            let keyFill = lit ? AnyShapeStyle(Surface.copperKey) : selected == k ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xBFE9E4), Color(hex: 0x8FD3CB)], startPoint: .top, endPoint: .bottom))
                                : AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xE2E4E0)], startPoint: .top, endPoint: .bottom))
                            Group {
                                if round { Circle().fill(keyFill).overlay(Circle().strokeBorder(Color.black.opacity(0.12))) }
                                else { Capsule().fill(keyFill).overlay(Capsule().strokeBorder(Color.black.opacity(0.12))) }
                            }
                            .shadow(color: lit ? Theme.copper.opacity(0.8) : .black.opacity(0.25), radius: lit ? 8 : 1.5, y: lit ? 0 : 1.5)
                            if !small {
                                if raise { Image(systemName: label == "Raise" ? "chevron.up" : "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Color(hex: 0x6B716F)) }
                                else if !round { Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0x3D4341)) }
                            }
                        }
                        .scaleEffect(lit ? 0.94 : 1)
                        .animation(.spring(response: 0.2, dampingFraction: 0.6), value: lit)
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
            .background {
                RoundedRectangle(cornerRadius: small ? 18 : 36, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xF4F5F2), Color(hex: 0xD6D9D5)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: small ? 18 : 36, style: .continuous).strokeBorder(LinearGradient(colors: [.white, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: small ? 6 : 14, y: small ? 4 : 10)
            }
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

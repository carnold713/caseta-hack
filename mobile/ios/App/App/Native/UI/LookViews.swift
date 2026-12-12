import SwiftUI

// A lamp has one look at a time: it follows the day, or holds a white, a color or a gradient, or plays an effect.
// The page says which in one line (the look strip); the sheet behind it is where it is chosen. There is no
// "follow the day" switch anywhere: Day is one of the looks, and choosing another leaves it.

// ================================================================ on the page
/// The look in words, with a swatch of it. Opens the look sheet.
struct LookStrip: View {
    @Environment(HomeStore.self) private var home
    let look: Look
    var lit = true
    var text: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                LookSwatch(look: look, size: 30).opacity(lit ? 1 : 0.5)
                Text(text ?? home.lookText(look)).font(.ui(.subheadline, .semibold)).foregroundStyle(lit ? Theme.text1 : Theme.text2)
                    .lineLimit(1).minimumScaleFactor(0.8).contentTransition(.opacity)
                Spacer(minLength: 6)
                Chevron()
            }
            .padding(.leading, 12).padding(.trailing, 18).frame(minHeight: 54)
            .contentShape(Capsule())
        }
        .buttonStyle(KeyStyle(shape: Capsule()))
        .accessibilityLabel("Look").accessibilityValue(text ?? home.lookText(look))
        .accessibilityHint("Opens whites, colors and effects.")
    }
}

/// A look as a round swatch
struct LookSwatch: View {
    @Environment(HomeStore.self) private var home
    let look: Look
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Circle().fill(Looks.fill(look, dayKelvin: home.dayKelvin))
            if look == .day { Image(systemName: "sun.max.fill").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Color(hex: 0x5A3A10).opacity(0.75)) }
            if case .effect(let e) = look { Image(systemName: Looks.effectSymbol(e)).font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white) }
        }
        .overlay(Circle().strokeBorder(Color.black.opacity(0.08), lineWidth: 1))
        .frame(width: size, height: size)
    }
}

/// The looks reached for most, one tap each: Day, three whites, and the colors used lately
struct QuickLooks: View {
    @Environment(HomeStore.self) private var home
    let ids: [String]
    var body: some View {
        let ds = ids.compactMap { home.dev($0) }
        let current = home.look(of: ids)
        let lit = ids.contains { home.isOn($0) }
        var looks: [Look] = []
        let _ = {
            if ds.contains(where: \.ct) { looks += [.day, .white(2700), .white(4000), .white(5000)] }
            if ds.contains(where: \.color) {
                if ds.contains(where: { $0.segments > 1 }) { looks += Recents.shared.gradients.prefix(1).map { Look.gradient($0) } }
                let recent = Recents.shared.colors.prefix(3).map { Look.color($0) }
                looks += recent.isEmpty ? [.color("#FF8A3D"), .color("#F06BD2"), .color("#4C8DFF")] : recent
            }
        }()
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(Array(looks.prefix(8).enumerated()), id: \.offset) { _, l in
                    let sel = lit && Self.same(l, current)
                    Button { Haptics.play("selection"); home.apply(l, to: ids) } label: {
                        LookSwatch(look: l, size: 40)
                            .padding(4)
                            .overlay(Circle().strokeBorder(Theme.text1.opacity(sel ? 0.85 : 0), lineWidth: 2.5))
                            .scaleEffect(sel ? 1.04 : 1)
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel(home.lookText(l)).accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 4)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: current)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .padding(.horizontal, -20)
    }

    static func same(_ a: Look, _ b: Look) -> Bool {
        switch (a, b) {
        case (.day, .day): return true
        case (.white(let x), .white(let y)): return abs(x - y) <= 150
        case (.color(let x), .color(let y)): return x.lowercased() == y.lowercased()
        case (.gradient(let x), .gradient(let y)): return x.map { $0.lowercased() } == y.map { $0.lowercased() }
        default: return false
        }
    }
}

// ================================================================ the sheet
extension View {
    /// How every sheet in the app comes up: on the page's own pale wash, with round shoulders and a grabber
    func houseSheet(_ detents: Set<PresentationDetent>, stage: Stage) -> some View {
        presentationDetents(detents)
            .presentationDragIndicator(.visible)
            .presentationBackground(Color.white)
            .presentationCornerRadius(Theme.sheetRadius)
    }
}

/// The look sheet for lamps in the house: one lamp, or a room's lamps together
struct LookSheet: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let ids: [String]
    var roomId: String? = nil

    var body: some View {
        let ds = ids.compactMap { home.dev($0) }
        let modes = Look.Mode.allCases.filter { m in ds.contains { $0.lookModes.contains(m) } }
        let look = home.look(of: ids)
        LookEditor(modes: modes, look: look, lit: ids.contains { home.isOn($0) },
                   canGradient: ds.contains { $0.color && $0.segments > 1 },
                   effects: ds.flatMap(\.effects).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } },
                   header: roomId.map { r in "\(Words.count(ds.count, "light")) in \(home.roomName(r))" },
                   leftOut: { mode in roomId == nil ? nil : leftOut(ds, mode) },
                   effectNote: { e in roomId == nil ? nil : effectNote(ds, e) },
                   apply: { home.apply($0, to: ids) })
        .safeAreaInset(edge: .bottom) {
            // one lamp's look, given to the rest of its room
            if roomId == nil, let d = ds.first, look != .plain {
                let mates = home.roomLights(home.roomId(of: d)).filter { $0.id != d.id && $0.hasLooks }.map(\.id)
                if !mates.isEmpty {
                    Button { Haptics.play("success"); home.apply(look, to: mates) } label: {
                        Text("Apply to the room").font(.ui(size: 15, .medium)).foregroundStyle(Theme.text1)
                            .frame(maxWidth: .infinity, minHeight: 52).background(Theme.inset, in: Capsule())
                    }
                    .buttonStyle(Pressable())
                    .padding(.horizontal, 20).padding(.vertical, 8).background(Color.white)
                }
            }
        }
    }

    /// Who an effect does not reach, and who plays something like it under another name
    private func effectNote(_ ds: [Device], _ e: String) -> String? {
        let able = ds.filter { !$0.effects.isEmpty }
        let out = able.filter { Looks.kin(e, in: $0.effects) == nil }.map(\.name)
        let other = able.compactMap { d in Looks.kin(e, in: d.effects).flatMap { $0 == e ? nil : "\(d.name) plays \(Looks.effectName($0))." } }
        var bits = other
        if out.count == 1 { bits.append("\(out[0]) has nothing like this, so it stays as it is.") }
        if out.count > 1 { bits.append("\(Words.list(out)) have nothing like this, so they stay as they are.") }
        return bits.isEmpty ? nil : bits.joined(separator: " ")
    }

    private func leftOut(_ ds: [Device], _ mode: Look.Mode) -> String? {
        let out = ds.filter { !$0.lookModes.contains(mode) }.map(\.name)
        guard !out.isEmpty else { return nil }
        if out.count == 1 { return "\(out[0]) stays as it is." }
        if out.count == 2 { return "\(out[0]) and \(out[1]) stay as they are." }
        return "\(out.count) lights stay as they are."
    }
}

/// Choosing a look. The chosen segment is the look: picking a segment gives the lamp that kind of light at once,
/// at the value last used in it. Works on live lamps or on a look kept in a scene, whichever `apply` writes to.
struct LookEditor: View {
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    let modes: [Look.Mode]
    let look: Look
    var lit = true
    var canGradient = false
    var effects: [String] = []
    var header: String? = nil
    var leftOut: (Look.Mode) -> String? = { _ in nil }
    var effectNote: (String) -> String? = { _ in nil }
    let apply: (Look) -> Void

    @State private var mode: Look.Mode?
    @State private var preview: Look.Mode?
    @State private var white = 2700
    @State private var color = "#FF8A3D"
    @State private var blend = false
    @State private var stops: [String] = ["#FF8A3D", "#F06BD2", "#4C8DFF"]
    @State private var at = 0
    @State private var effect: String?
    @State private var loaded = false

    var body: some View {
        let shown = preview ?? mode ?? modes.first ?? .white
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let header { Text(header).font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.text2).frame(maxWidth: .infinity, alignment: .center) }
                let tabs = modes.filter { $0 != .day }
                if tabs.count > 1 {
                    GlassSegments(items: tabs.map { ($0, $0.title, nil) }, selection: shown == .day ? .white : shown) { m in
                        if m == .white, mode == .day || mode == .white { return }
                        pick(m)
                    }
                }
                switch mode ?? modes.first ?? .white {
                case .day, .white: whites(shown)
                case .color: colors
                case .effect: effectGrid
                }
                if let note = leftOut(shown) { Text(note).font(.ui(.footnote)).foregroundStyle(Theme.text3) }
                if shown == .effect, case .effect(let e) = look, let note = effectNote(e) { Text(note).font(.ui(.footnote)).foregroundStyle(Theme.text3) }
            }
            .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .houseSheet([.height(height), .large], stage: stage)
        .onAppear(perform: load)
        .onChange(of: look) { _, l in
            // the house changed it from somewhere else
            if preview == nil, let m = l.mode, m != mode { withAnimation(.snappy) { mode = m } }
        }
        .onDisappear(perform: remember)
    }

    private var height: CGFloat {
        let base: CGFloat = (header == nil ? 0 : 30) + (modes.count > 1 ? 68 : 0)
        switch mode ?? modes.first ?? .white {
        case .day, .white: return base + (home.dayKelvin == nil ? 380 : 450)
        case .color: return base + (canGradient ? (blend ? 520 : 440) : 386)
        case .effect: return base + CGFloat(min(4, (effects.count + 1) / 2)) * 80 + 90
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        mode = look.mode ?? modes.first
        effect = effects.first
        if let c = Recents.shared.colors.first { color = c }
        if let g = Recents.shared.gradients.first { stops = g }
        switch look {
        case .white(let k): white = k
        case .color(let h): color = h
        case .gradient(let g): stops = Array(g.prefix(5)); blend = true
        case .effect(let e): effect = e
        case .day: white = home.dayKelvin ?? 2700
        case .plain: break
        }
    }
    private func remember() {
        switch look {
        case .color(let h): Recents.shared.used(color: h)
        case .gradient(let g): Recents.shared.used(gradient: g)
        default: break
        }
    }

    /// A segment chosen: the lamp takes that kind of light, at the value last used in it
    private func pick(_ m: Look.Mode) {
        remember()
        withAnimation(.snappy(duration: 0.3)) { mode = m }
        switch m {
        case .day: apply(.day)
        case .white: apply(.white(white))
        case .color: apply(blend && canGradient ? .gradient(stops) : .color(color))
        case .effect: if let e = effect ?? effects.first { apply(.effect(e)) }
        }
    }

    // ---------------------------------------------------------------- Day and White: one sky
    @ViewBuilder private func whites(_ shown: Look.Mode) -> some View {
        let following = shown == .day
        let outside = home.dayKelvin
        if mode == .day && outside == nil {
            // the app cannot follow a day it knows nothing about
            VStack(alignment: .leading, spacing: 10) {
                Label("Set where your home is to follow the day", systemImage: "location").font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.text1)
                Text("The app uses sunrise and sunset there to warm and cool the light.").font(.ui(.footnote)).foregroundStyle(Theme.text3)
                Button("Set location") { dismiss(); router.section = .home; router.paths[.home] = [.settings, .whereHome] }
                    .font(.ui(.subheadline, .semibold))
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading).card(24)
        } else {
            SkyWhite(kelvin: following ? outside : white, lit: lit, following: following, outside: outside,
                     onPick: { k in
                         white = k
                         if mode != .white { withAnimation(.snappy) { mode = .white } }
                         apply(.white(k))
                     },
                     onFollow: { on in
                         withAnimation(.snappy) { mode = on ? .day : .white }
                         if on { apply(.day) } else { apply(.white(white)) }
                     },
                     onDockPreview: { p in withAnimation(.snappy(duration: 0.25)) { preview = p.map { $0 ? .day : .white } } })

            if outside != nil {
                Toggle(isOn: Binding(get: { following }, set: { on in
                    withAnimation(.snappy) { mode = on ? .day : .white }
                    if on { apply(.day) } else { apply(.white(white)) }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Follow the day").font(.ui(size: 15, .medium)).foregroundStyle(Theme.text1)
                        Text(following ? outside.map { "\(Looks.kelvin($0)) now · cool at midday, warm by evening" } ?? "" : "The white changes with the sun")
                            .font(.ui(size: 12)).foregroundStyle(Theme.text3)
                    }
                }
                .tint(Theme.ink)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                if following, home.settings["adaptive"]["enabled"].bool == true {
                    Toggle(isOn: Binding(get: { home.settings["follow_day"]["brightness"].bool == true }, set: { home.setFollowBrightness($0) })) {
                        Text("Dim through the evening").font(.ui(size: 15, .medium)).foregroundStyle(Theme.text1)
                    }
                    .tint(Theme.ink)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            Text("Named whites").font(.ui(size: 14, .medium)).foregroundStyle(Theme.text1).padding(.top, 4)
            HStack(spacing: 0) {
                ForEach(Whites.named, id: \.kelvin) { n in
                    let sel = !following && abs(white - n.kelvin) <= 60
                    Button {
                        white = n.kelvin; Haptics.play("selection")
                        if mode != .white { withAnimation(.snappy) { mode = .white } }
                        apply(.white(n.kelvin))
                    } label: {
                        VStack(spacing: 6) {
                            Circle().fill(Color(kelvin: n.kelvin).mixed(with: n.kelvin < 3500 ? Color(hex: 0xFF8A3D) : Color(hex: 0x9CC0FF), n.kelvin < 2500 || n.kelvin > 6000 ? 0.45 : 0.15))
                                .frame(width: 36, height: 36)
                                .overlay(Circle().strokeBorder(Color.black.opacity(0.05), lineWidth: 1))
                                .padding(3)
                                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: sel ? 2 : 0))
                            Text(n.name).font(.ui(size: 11, sel ? .semibold : .regular)).foregroundStyle(sel ? Theme.text1 : Theme.text3).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(Pressable())
                    .accessibilityLabel("\(n.name) white").accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: white)
        }
    }

    // ---------------------------------------------------------------- Color: one, or several along the lamp
    @ViewBuilder private var colors: some View {
        if canGradient {
            GlassSegments(items: [(false, "One color", nil), (true, "Gradient", nil)], selection: blend, tint: Theme.surface, height: 38) { b in
                withAnimation(.snappy(duration: 0.3)) { blend = b }
                apply(b ? .gradient(stops) : .color(color))
            }
        }
        if blend && canGradient {
            GradientBar(stops: $stops, at: $at) { apply(.gradient($0)) }
            ColorWheel(hex: stops.indices.contains(at) ? stops[at] : nil, onPick: { h in
                guard stops.indices.contains(at) else { return }
                stops[at] = h; apply(.gradient(stops))
            }, size: 196)
            .frame(maxWidth: .infinity)
            swatchRow {
                ForEach(Array((Recents.shared.gradients.map { ("Recent", $0) } + GradientBar.ready.map { ($0.name, $0.hexes) }).enumerated()), id: \.offset) { _, r in
                    Button { withAnimation(.snappy) { stops = r.1; at = 0 }; Haptics.play("selection"); apply(.gradient(r.1)) } label: {
                        HStack(spacing: 8) {
                            Capsule().fill(LinearGradient(colors: r.1.map { Color(hexString: $0) ?? .white }, startPoint: .leading, endPoint: .trailing)).frame(width: 34, height: 18)
                            Text(r.0).font(.ui(.footnote, .semibold)).foregroundStyle(Theme.text1)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 44).contentShape(Capsule())
                    }
                    .buttonStyle(Pressable())
                    .glassed(Capsule(), or: Theme.surface)
                }
            }
        } else {
            HStack(spacing: 8) {
                Circle().fill(Color(hexString: color) ?? .white).frame(width: 12, height: 12)
                Text(LampColors.name(color)).font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.text1)
                Text(color.uppercased()).font(.ui(.subheadline)).monospaced().foregroundStyle(Theme.text3)
                Spacer()
            }
            .padding(.horizontal, 4)
            ColorWheel(hex: color, onPick: { h in color = h; apply(.color(h)) }, size: 228)
                .frame(maxWidth: .infinity).padding(.vertical, 2)
            swatchRow {
                ForEach(Recents.shared.colors, id: \.self) { h in swatch(h, name: "Recent, \(LampColors.name(h))").contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { Recents.shared.forget(color: h) } } }
                if !Recents.shared.colors.isEmpty { Capsule().fill(Theme.line).frame(width: 1.5, height: 26) }
                ForEach(LampColors.all, id: \.hex) { c in swatch(c.hex, name: c.name) }
            }
        }
    }
    private func swatch(_ hex: String, name: String) -> some View {
        let sel = LampColors.same(color, hex)
        return Button { color = hex; Haptics.play("selection"); apply(.color(hex)) } label: {
            Circle().fill(Color(hexString: hex) ?? .white).frame(width: 36, height: 36)
                .padding(4)
                .overlay(Circle().strokeBorder(Color(hexString: hex)?.deepened ?? .gray, lineWidth: sel ? 2.5 : 0))
                .scaleEffect(sel ? 1.06 : 1).animation(.spring(response: 0.3, dampingFraction: 0.6), value: sel)
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(sel ? .isSelected : [])
    }
    private func swatchRow<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) { content() }.padding(.horizontal, 20).padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -20)
    }

    // ---------------------------------------------------------------- Effect
    private var effectGrid: some View {
        let playing: String? = { if case .effect(let e) = look { return e }; return nil }()
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(effects, id: \.self) { e in
                let sel = playing == e
                let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                Button { effect = e; Haptics.play("selection"); apply(.effect(e)) } label: {
                    ZStack(alignment: .bottomLeading) {
                        LinearGradient(colors: Self.effectColors(e), startPoint: .topLeading, endPoint: .bottomTrailing)
                        Text(Looks.effectName(e)).font(.ui(size: 14, .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(12)
                        if sel {
                            Text("Playing").font(.ui(size: 11, .medium)).foregroundStyle(.white.opacity(0.9))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(10)
                        }
                    }
                    .frame(height: 70)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Theme.ink, lineWidth: sel ? 2 : 0))
                    .contentShape(shape)
                }
                .buttonStyle(Pressable())
                .accessibilityLabel(Looks.effectName(e))
                .accessibilityAddTraits(sel ? .isSelected : [])
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: playing)
    }

    /// Each effect drawn as the colors it plays
    static func effectColors(_ e: String) -> [Color] {
        let n = Looks.effectName(e).lowercased()
        let pick: [String: [UInt32]] = [
            "candle": [0xFF8A2B, 0xFFC27A], "fire": [0xD92D3F, 0xFF8A2B], "sparkle": [0x7B5CFF, 0xB9A6FF],
            "prism": [0xF0577A, 0x9B5CFF, 0x2BC8C0], "sunrise": [0xFF8A2B, 0xFFD49A, 0x9CC0FF], "ocean": [0x1F3FB8, 0x2BC8C0],
            "aurora": [0x2BC8A0, 0x7B5CFF], "rain": [0x4C8DFF, 0x9CC0FF], "party": [0xFF4FA3, 0xFFC94A, 0x4C8DFF],
            "glisten": [0xFFD49A, 0xFFFFFF], "sunset": [0xFF5E57, 0xFFB35C], "loop": [0x4C8DFF, 0xF0577A],
        ]
        for (k, v) in pick where n.contains(k) { return v.map { Color(hex: $0) } }
        return [Color(hex: 0x55514D), Color(hex: 0x8E8984)]
    }
}

// ================================================================ the timer
/// Turn this off later: a ring of minutes, and when that comes to. One sheet for a light, a room, or the house.
struct TimerSheet: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.stage) private var stage
    @Environment(\.dismiss) private var dismiss
    /// "d:<id>", "a:<room>" or "h:all"
    let target: String
    let name: String
    @State private var minutes = Recents.shared.timerMinutes

    /// The timer this target is under, by the hub's own key: its own, or one on something that holds it
    private var running: (key: String, ends: Date)? {
        if let e = home.timerEnds(target), e > Date() { return (target, e) }
        if target.hasPrefix("d:") {
            let id = String(target.dropFirst(2))
            for t in home.runningTimers where home.targetDevices(t.key.contains("|") ? .list(t.key.components(separatedBy: "|")) : .s(t.key)).contains(id) { return (t.key, t.ends) }
        }
        return nil
    }

    var body: some View {
        let on = home.targetDevices(.s(target)).contains { home.isOn($0) }
        VStack(spacing: 18) {
            Text(running == nil ? "Turn \(name) off in" : "\(name) turns off in").font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.text2)
            if let r = running {
                VStack(spacing: 4) {
                    Text(timerInterval: Date()...r.ends, countsDown: true).font(.serif(56)).monospacedDigit().foregroundStyle(Theme.text1)
                        .multilineTextAlignment(.center)
                    Text("Off at \(r.ends.formatted(date: .omitted, time: .shortened))").font(.ui(.subheadline)).foregroundStyle(Theme.text3)
                }
                .frame(height: 200)
                HStack(spacing: 10) {
                    PillButton(title: "+15 min") { home.startTimer(r.key, minutes: max(1, Int(r.ends.timeIntervalSinceNow / 60) + 15)) }
                    PillButton(title: "Cancel timer", destructive: true) { home.cancelTimer(r.key); dismiss() }
                }
            } else {
                MinuteRing(minutes: $minutes, tint: stage.accent)
                    .frame(width: 200, height: 200)
                PillButton(title: on ? "Start" : "Turn it on first", prominent: on) {
                    Recents.shared.timerMinutes = minutes
                    home.startTimer(target, minutes: minutes); dismiss()
                }
                .disabled(!on).opacity(on ? 1 : 0.6)
            }
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .houseSheet([.height(390)], stage: stage)
    }
}

/// Minutes as a ring: once round is two hours. It catches at 15, 30, 45, 60 and 90.
struct MinuteRing: View {
    @Binding var minutes: Int
    var tint: Color
    @State private var held = false
    private let width: CGFloat = 26
    private static let stops = [15, 30, 45, 60, 90, 120]

    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width, g.size.height)
            let r = side / 2 - width / 2 - 4
            let frac = Double(minutes) / 120
            let a = Angle.degrees(-90 + 360 * frac)
            ZStack {
                Circle().stroke(tint.mixed(with: .white, 0.72), lineWidth: width).frame(width: r * 2, height: r * 2)
                Circle().trim(from: 0, to: max(0.001, frac)).stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: r * 2, height: r * 2)
                Circle().fill(.white).frame(width: width + 6, height: width + 6)
                    .shadow(color: Color(hex: 0x0B1E4A).opacity(held ? 0.32 : 0.2), radius: held ? 10 : 4, y: held ? 5 : 2)
                    .scaleEffect(held ? 1.12 : 1)
                    .offset(x: r * cos(a.radians), y: r * sin(a.radians))
                VStack(spacing: 2) {
                    Text(Self.words(minutes)).font(.serif(34)).monospacedDigit().foregroundStyle(Theme.text1)
                        .contentTransition(.numericText()).animation(.snappy, value: minutes)
                    Text("off at \(Date().addingTimeInterval(Double(minutes) * 60).formatted(date: .omitted, time: .shortened))").font(.ui(.footnote)).foregroundStyle(Theme.text3)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !held { held = true; Haptics.play("light") }
                    let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
                    var deg = atan2(v.location.y - c.y, v.location.x - c.x) * 180 / .pi + 90
                    if deg < 0 { deg += 360 }
                    var m = max(5, Int((deg / 360 * 120 / 5).rounded()) * 5)
                    // it never leaps over the top from two hours to five minutes
                    if abs(m - minutes) > 60 { m = minutes > 60 ? 120 : 5 }
                    if let s = Self.stops.first(where: { abs($0 - m) <= 3 }) { m = s }
                    if m != minutes { minutes = m; Haptics.play(Self.stops.contains(m) ? "medium" : "selection") }
                }
                .onEnded { _ in held = false })
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: held)
        }
        .accessibilityElement()
        .accessibilityLabel("Minutes").accessibilityValue(Self.words(minutes))
        .accessibilityAdjustableAction { d in minutes = max(5, min(120, minutes + (d == .increment ? 5 : -5))) }
    }
    static func words(_ m: Int) -> String { m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(m % 60)" }
}

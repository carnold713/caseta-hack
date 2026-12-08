import SwiftUI

/// The phone on the nightstand at 2 am: as dark and warm as it gets, one large soft area. Rest a thumb on it and the
/// night light comes up at its warmest for 15 minutes; keep the thumb down and slide to set it anywhere from 1 to
/// 10%. A tap turns it off. Nothing here ever turns anything above 10%.
struct NightstandView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var lit = false
    @State private var pressing = false
    @State private var level = 10
    @State private var base: Int?

    private var target: String {
        // the light the person chose for the night light, else the bedroom's, else the house
        if let id = home.settings["night_light"].string, home.dev(id) != nil { return "d:\(id)" }
        if let r = home.rooms.first(where: { $0.name.range(of: "bed", options: .caseInsensitive) != nil && !home.roomLights($0.id).isEmpty }) { return "a:\(r.id)" }
        return "h:all"
    }
    private var line: String {
        if home.conn == .off { return "Can't reach your home" }
        if base != nil { return "\(level)%" }
        return lit ? "Night light on · tap to turn off" : "Hold for a night light"
    }

    var body: some View {
        let ember = Color(hex: 0xFF8A3D)
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [ember.opacity(lit ? 0.08 + Double(level) * 0.016 : pressing ? 0.1 : 0.03), .clear], center: .center, startRadius: 10, endRadius: 360)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: lit && base != nil ? 0.2 : 1.2), value: lit)
                .animation(.easeOut(duration: 0.2), value: level)
            VStack(spacing: 14) {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text(ctx.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 72, weight: .ultraLight, design: .rounded))
                        .foregroundStyle(Color(hex: 0x8A4B20))
                }
                Text(line).font(.footnote).monospacedDigit().foregroundStyle(Color(hex: 0x5A3418)).contentTransition(.numericText())
            }
            VStack {
                Spacer()
                Text("Swipe down from the top to leave").font(.caption).foregroundStyle(Color(hex: 0x3A2210)).padding(.bottom, 24)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if lit { turnOff() } }
        .gesture(
            LongPressGesture(minimumDuration: 0.25)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .onChanged { v in
                    switch v {
                    case .first: pressing = true
                    case .second(_, let drag):
                        if base == nil { base = lit ? level : 10; if !lit { turnOn() } }
                        guard let drag, let base else { return }
                        let next = max(1, min(10, base - Int((drag.translation.height / 26).rounded())))
                        if next != level { level = next; Haptics.play("selection"); Task { await home.run(["type": "level", "target": .s(target), "level": .n(next), "fade": 0.3]) } }
                    }
                }
                .onEnded { _ in pressing = false; base = nil }
        )
        // leaving: a pull down that starts in the top of the screen, where a thumb at rest never is
        .overlay(alignment: .top) {
            Color.clear.frame(height: 110).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 20).onEnded { if $0.translation.height > 70 { dismiss() } })
                .ignoresSafeArea()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(.escape) { dismiss() }
        .accessibilityAction(named: lit ? "Turn off" : "Turn on") { lit ? turnOff() : turnOn() }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func turnOn() {
        lit = true; level = 10
        Haptics.play("light")
        let t = JSON.s(target)
        Task {
            await home.run(["type": "level", "target": t, "level": 10, "fade": 1.6])
            await home.run(["type": "color", "target": t, "kelvin": 2200, "fade": 1.6])
            await home.run(["type": "timer", "target": t, "minutes": 15])
        }
    }
    private func turnOff() {
        lit = false; Haptics.play("light")
        Task { await home.run(["type": "level", "target": .s(target), "level": "off", "fade": 1.6]) }
    }
}

/// Signing in: the hub's address and its password, on the blue
struct SignInView: View {
    @Environment(HomeStore.self) private var home
    @State private var url = HubStore.url ?? ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var help = false

    var body: some View {
        let ready = !busy && url.trimmingCharacters(in: .whitespaces).count >= 4 && !password.isEmpty
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Caséta").font(.system(size: 44, weight: .bold)).foregroundStyle(.white).padding(.top, 72).padding(.bottom, 14)
                VStack(spacing: 0) {
                    TextField("Hub address", text: $url, prompt: Text("home.example.com"))
                        .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.next).padding(16).accessibilityLabel("Hub address")
                    Hairline(inset: 16)
                    SecureField("Password", text: $password)
                        .textContentType(.password).submitLabel(.go).padding(16)
                        .onSubmit { if ready { go() } }
                }
                .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                if let error { Text(error).font(.footnote.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 4) }
                Button(action: go) {
                    Text(busy ? "Signing in…" : "Sign in").font(.headline)
                        .foregroundStyle(Theme.blue).frame(maxWidth: .infinity, minHeight: 56)
                        .background(.white.opacity(ready ? 1 : 0.45), in: Capsule())
                }
                .buttonStyle(Pressable()).disabled(!ready)
                Button { withAnimation(.snappy(duration: 0.2)) { help.toggle() } } label: {
                    Text("Where do I find this?").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                }
                .padding(.horizontal, 4).padding(.top, 4)
                if help {
                    Text("The hub address and password were chosen when your hub was set up. They're in the notes from that setup.")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 4).transition(.opacity)
                }
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.blue.ignoresSafeArea())
    }

    private func go() {
        busy = true; error = nil
        Task {
            do { try await home.signIn(url: url, password: password); Haptics.play("success") }
            catch { self.error = error.localizedDescription; Haptics.play("warning") }
            busy = false
        }
    }
}

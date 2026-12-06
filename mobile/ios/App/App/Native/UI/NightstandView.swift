import SwiftUI

/// The phone on the nightstand at 2 am: as dark and warm as it gets, one large soft area. Rest a thumb on it for a
/// moment and the bedroom's lamp (or the house's dimmest lights) rises to 10% at its warmest for 15 minutes; a tap
/// turns it off. Nothing here ever turns anything above 10%.
struct NightstandView: View {
    @Environment(HomeStore.self) private var home
    @Environment(\.dismiss) private var dismiss
    @State private var lit = false
    @State private var pressing = false

    private var target: String {
        // the light the person chose for the night light, else the bedroom's, else the house
        if let id = home.settings["night_light"]["device_id"].string, home.dev(id) != nil { return "d:\(id)" }
        if let r = home.rooms.first(where: { $0.name.range(of: "bed", options: .caseInsensitive) != nil && !home.roomLights($0.id).isEmpty }) { return "a:\(r.id)" }
        return "h:all"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [Color(hex: 0xFF8A3D).opacity(lit ? 0.22 : pressing ? 0.1 : 0.03), .clear], center: .center, startRadius: 10, endRadius: 360)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 1.6), value: lit)
            VStack(spacing: 14) {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text(ctx.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 72, weight: .ultraLight, design: .rounded))
                        .foregroundStyle(Color(hex: 0x8A4B20))
                }
                Text(lit ? "Night light on · tap to turn off" : "Hold for a night light")
                    .font(.footnote).foregroundStyle(Color(hex: 0x5A3418))
            }
            VStack {
                HStack {
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(Color(hex: 0x5A3418)).frame(width: 44, height: 44) }
                        .accessibilityLabel("Close")
                }
                Spacer()
            }
            .padding()
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if lit { lit = false; Haptics.play("light"); Task { await home.run(["type": "level", "target": .s(target), "level": "off", "fade": 1.6]) } }
        }
        .onLongPressGesture(minimumDuration: 0.25) {
            lit = true
            Haptics.play("light")
            let t = JSON.s(target)
            Task {
                await home.run(["type": "level", "target": t, "level": 10, "fade": 1.6])
                await home.run(["type": "color", "target": t, "kelvin": 2200, "fade": 1.6])
                await home.run(["type": "timer", "target": t, "minutes": 15])
            }
        } onPressingChanged: { pressing = $0 }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

struct SignInView: View {
    @Environment(HomeStore.self) private var home
    @State private var url = HubStore.url ?? "https://"
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "lightbulb.max.fill").font(.system(size: 44)).foregroundStyle(Theme.copper).padding(.top, 60)
                Text("Caseta").font(.system(size: 40, weight: .bold)).foregroundStyle(Theme.text1)
                Text("Sign in to your hub to see your home.").foregroundStyle(Theme.text2)
                VStack(spacing: 12) {
                    TextField("Hub address", text: $url)
                        .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(16).card(16)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .padding(16).card(16)
                        .onSubmit(go)
                }
                if let error { Text(error).foregroundStyle(.red).font(.footnote) }
                Button(action: go) {
                    HStack { if busy { ProgressView().tint(Theme.tileOnInk) }; Text("Sign in").font(.headline) }
                        .foregroundStyle(Theme.tileOnInk).frame(maxWidth: .infinity, minHeight: 54)
                        .background(Theme.copper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .disabled(busy || url.count < 10)
            }
            .padding(24)
            .frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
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

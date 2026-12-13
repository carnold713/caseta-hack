import SwiftUI

// The hero: the top of a lit room's or lamp's page, drawn in the color the light gives off. It runs up under the
// status bar and ends in round shoulders. Several colors at once become a mesh.

extension Color {
    private var hsb: (h: Double, s: Double, b: Double) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (Double(h), Double(s), Double(b))
    }
    /// the deep end of a hero or a room bar
    var heroDeep: Color { let c = hsb; return Color(hue: c.h, saturation: min(1, c.s * 1.5 + 0.35), brightness: 0.86) }
    /// the middle, full and bright
    var heroVivid: Color { let c = hsb; return Color(hue: c.h, saturation: min(1, c.s * 1.25 + 0.22), brightness: 1) }
    /// the soft end
    var heroLight: Color { heroVivid.mixed(with: .white, 0.5) }
    /// The bar's fill, deep at the left and soft at the level
    var barFill: LinearGradient {
        LinearGradient(stops: [.init(color: heroDeep, location: 0), .init(color: heroVivid, location: 0.6), .init(color: heroLight, location: 1)],
                       startPoint: .leading, endPoint: .trailing)
    }
}

/// The color behind a hero: deep at the top and soft at the bottom, or a mesh of a room's colors
struct HeroBackground: View {
    let stage: Stage
    var body: some View {
        if stage.colors.count > 1 {
            let c = stage.colors
            let a = c[0], b = c[1 % c.count], d = c.count > 2 ? c[2] : c[0].mixed(with: c[1], 0.5)
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.55, 0.45], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                a.heroDeep, a.heroVivid, b.heroDeep,
                a.heroVivid, d.heroVivid, b.heroVivid,
                a.heroLight, d.heroLight, b.heroLight,
            ])
        } else if stage.color == Stage.unlit.color {
            LinearGradient(colors: [Color(hex: 0xCFCAC3), Color(hex: 0xE7E3DD)], startPoint: .top, endPoint: .bottom)
        } else {
            let c = stage.color
            LinearGradient(stops: [.init(color: c.heroDeep, location: 0), .init(color: c.heroVivid, location: 0.55), .init(color: c.heroLight, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

extension View {
    /// Sits the view on a hero that runs up under the status bar and ends in round shoulders
    func onHero(_ stage: Stage, radius: CGFloat = 40) -> some View { modifier(OnHero(stage: stage, radius: radius)) }
}

extension EnvironmentValues {
    /// how far down a hero page's content starts: the status bar and the bar's height
    @Entry var heroTop: CGFloat = 0
    /// On the opened Duo the hero hangs as a card inside its half, clear of the fold and the side bar
    @Entry var heroInset: CGFloat = 0
    /// Half open like a laptop, the top half is the hero, so the page below leaves its own out
    @Entry var heroHidden = false
    /// On an iPhone (and the Duo's cover) one canopy behind every page draws the hero; pages only say how tall it is
    @Entry var canopy: Canopy? = nil
    /// Which page this is, so the canopy follows the one in front
    @Entry var canopyKey = ""
}

/// The one colored top of the app. Pages report where their hero ends; the canopy, drawn once behind the tabs and
/// every page, takes that height and the page's colors, so moving from page to page reshapes and recolors the same
/// surface instead of sliding a new one in.
@Observable final class Canopy {
    private(set) var heights: [String: CGFloat] = [:]
    func report(_ key: String, _ y: CGFloat) {
        guard !key.isEmpty, abs((heights[key] ?? -1) - y) > 0.5 else { return }
        heights[key] = y
    }
}

/// The canopy itself: the page's fade, and over it the hero, from the top of the screen down to where the page in
/// front says its hero ends. It never scrolls away; scrolled, it gathers into a slim colored bar under the title.
struct CanopyLayer: View {
    @Environment(\.stage) private var stage
    @Environment(Router.self) private var router
    let canopy: Canopy
    @State private var morphing = false

    static func key(_ router: Router) -> String {
        (router.paths[router.section] ?? []).last.map { "\($0)" } ?? "root:\(router.section)"
    }

    var body: some View {
        let key = Self.key(router)
        let reported = stage.hero ? (canopy.heights[key] ?? 0) : 0
        GeometryReader { g in
            let floor = g.safeAreaInsets.top + 56
            let h = reported > 0 ? max(floor, reported) : 0
            let r = min(40, h * 0.3)
            ZStack(alignment: .top) {
                stage.fade
                HeroBackground(stage: stage)
                    .frame(height: max(h, 1))
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: r, bottomTrailingRadius: r, style: .continuous))
                    .shadow(color: stage.color.heroDeep.opacity(stage.color == Stage.unlit.color ? 0 : 0.18), radius: 20, y: 10)
                    .opacity(h > 0 ? 1 : 0)
            }
            .animation(morphing ? .spring(response: 0.5, dampingFraction: 0.86) : nil, value: h)
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: key) {
            morphing = true
            Task { try? await Task.sleep(for: .seconds(0.7)); morphing = false }
        }
    }
}

private struct OnHero: ViewModifier {
    @Environment(\.heroTop) private var top
    @Environment(\.heroInset) private var inset
    @Environment(\.heroHidden) private var hidden
    @Environment(\.canopy) private var canopy
    @Environment(\.canopyKey) private var key
    let stage: Stage
    let radius: CGFloat
    @State private var clip: CGFloat = 0
    @ViewBuilder func body(content: Content) -> some View {
        if hidden { Color.clear.frame(height: top + 4) }
        else if let canopy, inset == 0 {
            // the canopy draws the color; the page only says where it ends, scrolled or not
            content.padding(.top, top)
                // scrolled up, the hero's controls slip under the bar's edge instead of running over the title
                .mask(alignment: .top) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: clip)
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                        Color.black
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { f in
                    canopy.report(key, f.maxY)
                    clip = max(0, top - 6 - f.minY)
                }
        }
        else { hero(content) }
    }
    private func hero(_ content: Content) -> some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
        return content.padding(.top, top).padding(.horizontal, inset).background {
            VStack(spacing: 0) {
                HeroBackground.top(stage).frame(height: 600)
                HeroBackground(stage: stage)
            }
            .padding(.top, -600)
            .clipShape(shape)
            .shadow(color: stage.color.heroDeep.opacity(stage.color == Stage.unlit.color ? 0 : 0.18), radius: 20, y: 10)
            .padding(.horizontal, inset)
        }
    }
}

extension HeroBackground {
    /// The color above the hero's first line, under the bar and the status bar: the deep end, held
    static func top(_ stage: Stage) -> Color {
        if stage.colors.count > 1 { return stage.colors[0].heroDeep }
        if stage.color == Stage.unlit.color { return Color(hex: 0xCFCAC3) }
        return stage.color.heroDeep
    }
}

/// The round white power button on a hero
struct HeroPower: View {
    @Environment(\.stage) private var stage
    var on: Bool
    var size: CGFloat = 52
    var action: () -> Void
    var body: some View {
        Button { Haptics.play("medium"); action() } label: {
            Image(systemName: "power").font(.system(size: size * 0.38, weight: .medium))
                .foregroundStyle(on ? stage.color.heroDeep : Theme.text2)
                .frame(width: size, height: size)
                .background(Color.white, in: Circle())
                .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
        }
        .buttonStyle(Pressable())
        .accessibilityLabel(on ? "Turn off" : "Turn on")
    }
}

/// The big number: brightness in the serif, with a small percent sign beside it
struct HeroNumber: View {
    @Environment(\.stage) private var stage
    let value: Int
    var on = true
    var size: CGFloat = 150
    var unit = "%"
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(on && value > 0 ? "\(value)" : "Off").font(.serifFixed(size)).monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
            if on && value > 0 && !unit.isEmpty { Text(unit).font(.serifFixed(size * 0.32)) }
        }
        .foregroundStyle(stage.heroInk)
        .lineLimit(1).minimumScaleFactor(0.5)
        .animation(.snappy(duration: 0.2), value: value)
        .accessibilityElement(children: .combine)
    }
}

/// A tall capsule to drag up and down: the room's brightness. White fills it from the bottom; a sun sits low in it.
struct HeroLevel: View {
    @Environment(\.stage) private var stage
    var value: Int
    var enabled = true
    @Binding var live: Int?
    var onBegin: () -> Void = {}
    var onChange: (Int) -> Void
    @State private var start: Int?
    @State private var lastTick = -1

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let shown = live ?? value
            let fillH = max(0, h * CGFloat(shown) / 100)
            ZStack(alignment: .bottom) {
                Capsule().fill(Color.white.opacity(0.32))
                UnevenRoundedRectangle(topLeadingRadius: min(34, fillH / 2), bottomLeadingRadius: 34, bottomTrailingRadius: 34, topTrailingRadius: min(34, fillH / 2), style: .continuous)
                    .fill(Color.white)
                    .frame(height: fillH)
                    .overlay(alignment: .top) {
                        Capsule().fill(stage.color.heroDeep.opacity(0.45)).frame(width: 22, height: 4).padding(.top, 14)
                            .opacity(fillH > 44 ? 1 : 0)
                    }
                Image(systemName: "sun.max").font(.system(size: 19, weight: .medium))
                    .foregroundStyle(shown > 8 ? stage.color.heroDeep : stage.heroInk.opacity(0.8))
                    .padding(.bottom, 20)
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard enabled else { return }
                    if start == nil { start = value; lastTick = value / 10; onBegin(); Haptics.play("light") }
                    let n = Int(max(0, min(100, Double(start ?? value) - Double(v.translation.height / max(1, h)) * 100)).rounded())
                    guard n != live else { return }
                    if n / 10 != lastTick { lastTick = n / 10; if n == 0 || n == 100 { Haptics.play("medium") } else { Haptics.tick(n) } }
                    live = n
                    onChange(n)
                }
                .onEnded { _ in
                    start = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if start == nil { live = nil } }
                })
            .animation(live == nil ? .spring(response: 0.35, dampingFraction: 0.85) : nil, value: shown)
        }
        .accessibilityElement()
        .accessibilityLabel("Brightness").accessibilityValue("\(value)%")
        .accessibilityAdjustableAction { dir in onChange(max(0, min(100, value + (dir == .increment ? 10 : -10)))) }
    }
}

/// The look on a hero: a swatch, its name and its number, on a pane of white glass. Opens the look sheet.
struct HeroLook: View {
    @Environment(\.stage) private var stage
    @Environment(HomeStore.self) private var home
    let look: Look
    var text: String? = nil
    var action: () -> Void
    var body: some View {
        let (title, sub) = Looks.split(text ?? home.lookText(look))
        Button(action: action) {
            HStack(spacing: 10) {
                LookSwatch(look: look, size: 30)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.ui(size: 15, .semibold, relativeTo: .subheadline)).lineLimit(1)
                    if let sub { Text(sub).font(.ui(size: 12, .medium, relativeTo: .caption)).opacity(0.85).lineLimit(1) }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).opacity(0.85)
            }
            .foregroundStyle(stage.heroInk)
            .padding(.leading, 12).padding(.trailing, 16).frame(height: 52)
            .background(Color.white.opacity(0.24), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .accessibilityLabel("Look").accessibilityValue(text ?? home.lookText(look))
    }
}

extension Looks {
    /// "Warm white · 2700 K" as a name and a number, for two lines
    static func split(_ s: String) -> (String, String?) {
        let parts = s.components(separatedBy: " · ")
        guard parts.count > 1 else { return (s, nil) }
        return (parts[0], parts.dropFirst().joined(separator: " · "))
    }
}

/// A page's title in the bar, with a smaller line under it (a light's room)
struct BarTitle: View {
    @Environment(\.stage) private var stage
    let title: String
    var sub: String? = nil
    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(.ui(size: 17, .semibold, relativeTo: .headline)).lineLimit(1)
            if let sub { Text(sub).font(.ui(size: 13, .medium, relativeTo: .footnote)).opacity(0.8).lineLimit(1) }
        }
        .foregroundStyle(stage.hero ? stage.heroInk : Theme.text1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// A page whose hero runs under the bar: the bar is see-through and its words take the hero's ink
    func heroPage(_ title: String, sub: String? = nil) -> some View { modifier(HeroPage(title: title, sub: sub)) }
}
private struct HeroPage: ViewModifier {
    @Environment(\.stage) private var stage
    @Environment(\.canopy) private var canopy
    @Environment(\.canopyKey) private var key
    let title: String
    let sub: String?
    @State private var top: CGFloat = 0
    @State private var deep = false
    /// Scrolled until the canopy has gathered under the title, the bar takes the hero's color, so the title and its
    /// buttons stay readable over whatever scrolls up beneath them
    private var collapsed: Bool {
        if let canopy { return (canopy.heights[key] ?? .infinity) <= top + 57 }
        return deep
    }
    private var barFill: LinearGradient {
        let c = stage.color
        if c == Stage.unlit.color { return LinearGradient(colors: [Color(hex: 0xCFCAC3), Color(hex: 0xD6D1CB)], startPoint: .top, endPoint: .bottom) }
        return LinearGradient(colors: [c.heroDeep, c.heroDeep.mixed(with: c.heroVivid, 0.35)], startPoint: .top, endPoint: .bottom)
    }
    func body(content: Content) -> some View {
        content
            .environment(\.heroTop, top)
            .scrollContentBackground(.hidden)
            .background { if canopy == nil { stage.fade.ignoresSafeArea() } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { BarTitle(title: title, sub: sub) } }
            .toolbarBackground(stage.hero && collapsed ? .visible : .hidden, for: .navigationBar)
            .toolbarBackground(barFill, for: .navigationBar)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 240 } action: { _, v in deep = v }
            .animation(.easeOut(duration: 0.2), value: collapsed)
            .toolbarColorScheme(stage.hero && stage.heroInk == .white ? .dark : .light, for: .navigationBar)
            .noTopEdgeEffect()
            .ignoresSafeArea(.container, edges: .top)
            .background { GeometryReader { g in Color.clear.onAppear { top = g.safeAreaInsets.top }.onChange(of: g.safeAreaInsets.top) { _, t in top = t } } }
    }
}

extension View {
    /// The bar keeps no blur of its own over the page, so a hero runs clean up under it
    @ViewBuilder func noTopEdgeEffect() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectHidden(true, for: .top) } else { self }
    }
}

/// A heading over a group on the page, with something to do at its right
struct SectionHead<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack {
            Text(title).sectionTitle().accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 2)
    }
}
extension SectionHead where Trailing == EmptyView {
    init(_ title: String) { self.title = title; self.trailing = { EmptyView() } }
}

/// "+ New" beside a heading
struct NewButton: View {
    var title = "New"
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) { Image(systemName: "plus").font(.system(size: 12, weight: .semibold)); Text(title) }
                .font(.ui(size: 14, .medium, relativeTo: .subheadline)).foregroundStyle(Theme.text3)
                .frame(minHeight: 32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

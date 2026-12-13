import SwiftUI

/// The look: calm pages on a soft fade of the color the lights are giving off, white cards with a faint shadow, a
/// serif for titles and the big numbers, and near black for whatever is chosen. A lit room or lamp shows a hero in
/// its own color at the top of its page.
enum Theme {
    static let ink = Color(hex: 0x161412)
    static let blue = Color(hex: 0x3F74FF)
    static let blueDeep = Color(hex: 0x1437C4)
    static let blueSoft = Color(hex: 0xE3EAFB)
    /// the page where nothing sets its color: a cool pale gray
    static let bg = Color(hex: 0xECEEF4)
    static let surface = Color.white
    /// a card on the fade: white, letting a little of the wash through
    static let card = Color.white.opacity(0.78)
    static let inset = Color(hex: 0xF4F3F1)
    static let line = Color(hex: 0xECEAE6)
    static let text1 = ink
    static let text2 = Color(hex: 0x55514D)
    static let text3 = Color(hex: 0x6E6A66)
    static let text4 = Color(hex: 0xB8B3AD)
    static let teal = blue
    static let lutron = Color(hex: 0x4C8FE4)
    /// the accent: near black, as on the chosen chip or segment
    static let copper = ink
    static let copperHi = Color(hex: 0x3A3632)
    static let copperLo = ink
    static let tileOn = ink
    static let tileOnInk = Color.white
    static let tileOnMeta = Color.white.opacity(0.75)

    static let amber = Color(hex: 0xF29A1F)
    static let red = Color(hex: 0xD92D3F)
    static let sunGold = Color(hex: 0xFFD27A)
    /// the dark plate a scene's colors are shown on
    static let nightWell = Color(hex: 0x1C1A18)
    /// the soft shadow under a card
    static let shadow = Color.black.opacity(0.05)

    static let cardRadius: CGFloat = 26
    static let groupRadius: CGFloat = 24
    static let sheetRadius: CGFloat = 36

    /// The color a light gives off: its own color, its white, or blue
    static func glow(level: Int, kelvin: Int? = nil, hex: String? = nil) -> Color {
        if let hex, let c = Color(hexString: hex) { return c }
        if let k = kelvin { return Color(kelvin: k) }
        return level > 0 ? blue : .clear
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
    init?(hexString s: String) {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        self.init(hex: v)
    }
    /// An approximate color for a white temperature
    init(kelvin k: Int) {
        let c = LightTint.rgb(LightTint.hex(kelvin: k)) ?? (1, 0.82, 0.54)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b)
    }
    /// Whether dark words read better on it than white ones
    var isPale: Bool {
        let u = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.62
    }
    /// The color of words and icons drawn on it
    var ink: Color { isPale ? Theme.text1 : .white }
    var hexString: String {
        let u = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}

// ---------------------------------------------------------------- Surfaces
enum Surface {
    static let well = Theme.inset
    static let lit = Theme.blue
    static let copperKey = Theme.blue
}

extension View {
    /// A white card resting on the sheet
    func raised<S: InsettableShape>(_ shape: S, fill: AnyShapeStyle = AnyShapeStyle(Theme.surface), pressed: Bool = false, glow: Color? = nil) -> some View {
        background {
            shape.fill(fill)
                .shadow(color: (glow ?? .black).opacity(glow == nil ? (pressed ? 0.03 : 0.05) : 0.3), radius: pressed ? 4 : 8, y: pressed ? 1 : 4)
        }
    }
    /// A soft gray recess
    func well<S: InsettableShape>(_ shape: S, fill: Color = Theme.inset) -> some View {
        background { shape.fill(fill) }
    }
    func card(_ radius: CGFloat = Theme.cardRadius, fill: Color? = nil) -> some View {
        raised(RoundedRectangle(cornerRadius: radius, style: .continuous), fill: AnyShapeStyle(fill ?? Theme.card))
    }
    /// The page as a white sheet with round shoulders, running to the bottom of the screen
    func sheetBody() -> some View { modifier(SheetBody()) }
    /// A page opened from another: the sheet under the system's bar, on the stage's color, its title in the stage's ink
    func pushedSheet(_ title: String, scrolled: String? = nil) -> some View { modifier(PushedSheet(title: title, scrolledTitle: scrolled)) }
    /// A tab's own page: its big title scrolls away, and a bar in the page's wash with the title slides in for it
    func stageBar(_ title: String) -> some View { modifier(StageBar(title: title)) }
    /// A list keeps its right margin beside the system's vertical bar, where the system would otherwise run its rows to the edge
    func besideBar() -> some View { modifier(BesideBar()) }
    func sectionTitle() -> some View {
        font(.ui(size: 15, .semibold, relativeTo: .headline)).foregroundStyle(Theme.text1)
    }
}

/// The colors around a page. Every page sits on a soft fade from a pale wash at the top to white. Where nothing sets
/// it the wash is a cool gray; on a lit room or lamp (and on Home while lights are on) it is a pale wash of the light's
/// color, and that page's hero is drawn in the color itself.
struct Stage: Equatable {
    /// the light's own color, for a hero
    var color: Color = Theme.blue
    /// the wash at the top of the page
    var sheet: Color = Theme.bg
    /// words on the page
    var ink: Color = Theme.text1
    /// words on the hero
    var heroInk: Color = .white
    /// whatever is chosen
    var accent: Color = Theme.ink
    var soft: Color = Theme.blueSoft
    /// how much light spills into the page: 0 for none, 1 for a lamp at full
    var glow: Double = 0
    /// the page shows a hero under the status bar
    var hero = false
    /// several colors at once, for a mesh
    var colors: [Color] = []
    /// the page goes dark (night, or the moment after Goodnight)
    var dark = false

    init() {}
    init(wash: Color) { sheet = wash }
    /// The lights have just gone out here: the page falls dark for a moment before it settles
    static let night: Stage = {
        var s = Stage()
        s.color = Color(hex: 0x1C1A18)
        s.sheet = Color(hex: 0x2A2724)
        s.dark = true
        return s
    }()
    init(light raw: Color, level: Int = 100, colors: [Color] = [], hero: Bool = false) {
        glow = Double(max(0, min(100, level))) / 100
        let c = raw.staged
        color = c
        sheet = c.heroVivid.mixed(with: .white, 0.82)
        heroInk = .white
        soft = c.mixed(with: .white, 0.7)
        self.colors = colors.count > 1 ? colors.map(\.staged) : []
        self.hero = hero
    }
    /// The page behind everything: the wash fading to white
    var fade: LinearGradient {
        LinearGradient(stops: [.init(color: sheet, location: 0), .init(color: sheet, location: 0.36),
                               .init(color: dark ? sheet.mixed(with: .black, 0.3) : .white, location: 0.72)],
                       startPoint: .top, endPoint: .bottom)
    }
}
extension EnvironmentValues {
    @Entry var stage = Stage()
}

extension Color {
    var rgb: (r: Double, g: Double, b: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
    }
    func mixed(with other: Color, _ t: Double) -> Color {
        let a = rgb, b = other.rgb
        return Color(.sRGB, red: a.r + (b.r - a.r) * t, green: a.g + (b.g - a.g) * t, blue: a.b + (b.b - a.b) * t)
    }
    /// A light's color with enough of its hue left to fill a page: a near white lamp would otherwise wash the page out
    var staged: Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.02 { return Color(hue: 0.1, saturation: 0.08, brightness: 0.9) }
        return Color(hue: Double(h), saturation: Double(max(s, 0.24)), brightness: Double(min(b, 0.97)))
    }
    /// The same hue, deep and full enough to be read on white
    var deepened: Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: Double(h), saturation: Double(max(s, 0.6)), brightness: Double(min(b, s < 0.15 ? 0.45 : 0.62)))
    }
}

/// A page's body. Pages no longer sit on a sheet of their own: they lie straight on the fade.
private struct SheetBody: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden)
    }
}
/// A page opened from another, on the fade, its title small in the bar
private struct PushedSheet: ViewModifier {
    @Environment(\.stage) private var stage
    @Environment(\.canopy) private var canopy
    let title: String
    var scrolledTitle: String? = nil
    @State private var scrolled = false
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { if canopy == nil { stage.fade.ignoresSafeArea() } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if title.isEmpty, let s = scrolledTitle {
                    ToolbarItem(placement: .principal) {
                        Text(s).font(.ui(size: 17, .semibold, relativeTo: .headline)).foregroundStyle(stage.ink).opacity(scrolled ? 1 : 0)
                    }
                }
            }
            // scrolled, the bar fills with the page's wash so the title and buttons stay clear of the rows under them
            .toolbarBackground(scrolled ? .visible : .hidden, for: .navigationBar)
            .toolbarBackground(stage.sheet, for: .navigationBar)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 20 } action: { _, v in
                withAnimation(.easeOut(duration: 0.2)) { scrolled = v }
            }
            .toolbarColorScheme(stage.dark ? .dark : .light, for: .navigationBar)
    }
}

private struct StageBar: ViewModifier {
    @Environment(\.stage) private var stage
    let title: String
    @State private var scrolled = false
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 56 } action: { _, v in
                withAnimation(.easeOut(duration: 0.2)) { scrolled = v }
            }
            .overlay(alignment: .top) {
                GeometryReader { g in
                    VStack(spacing: 0) {
                        Text(title).font(.ui(size: 17, .semibold, relativeTo: .headline)).foregroundStyle(stage.ink).lineLimit(1)
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .padding(.top, g.safeAreaInsets.top)
                            .background(stage.sheet)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.5) }
                        Spacer(minLength: 0)
                    }
                    .ignoresSafeArea(edges: .top)
                }
                .opacity(scrolled ? 1 : 0)
                .offset(y: scrolled ? 0 : -8)
                .allowsHitTesting(false)
            }
    }
}

private struct BesideBar: ViewModifier {
    @State private var inset: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .padding(.trailing, inset > 0 ? 20 : 0)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { inset = $0 }
    }
}

/// A drawing from web/ui/art, bundled in the asset catalog (vector).
struct ArtImage: View {
    let name: String
    var body: some View {
        if UIImage(named: name) != nil {
            Image(name).resizable().scaledToFit()
        } else {
            Image(systemName: "lightbulb").resizable().scaledToFit().foregroundStyle(Theme.text3).padding(8)
        }
    }
}


/// Light spilling down from the top of a lit page. Its strength follows the brightness. It holds still: a glow that
/// moves all the time under the glass makes the whole screen draw again on every frame.
struct StageGlow: View {
    let stage: Stage
    var body: some View {
        let c = stage.color.mixed(with: .white, 0.6)
        GeometryReader { g in
            let w = max(g.size.width, 300)
            Ellipse().fill(RadialGradient(colors: [c.opacity(0.85), c.opacity(0.3), c.opacity(0)], center: .center, startRadius: 0, endRadius: w * 0.62))
                .frame(width: w * 1.24, height: w * 0.9)
                .position(x: g.size.width / 2, y: 40)
                .opacity(stage.glow <= 0 ? 0 : 0.25 + 0.75 * stage.glow)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Goodnight: the night comes down over the house
struct GoodnightSweep: View {
    @State private var shown = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x05081A), Color(hex: 0x0A1026), Color(hex: 0x16204A)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "moon.stars.fill").font(.system(size: 54)).foregroundStyle(.white)
                    .symbolEffect(.bounce, value: shown)
                Text("Goodnight").font(.ui(.title2, .bold)).foregroundStyle(.white)
            }
            .opacity(shown ? 1 : 0).offset(y: shown ? 0 : -18)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.5).delay(0.35)) { shown = true } }
    }
}

// ================================================================ glass
extension View {
    /// Liquid Glass where the phone has it, and a plain fill where it does not
    @ViewBuilder func glassed<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = true, or fallback: some ShapeStyle) -> some View {
        if #available(iOS 26, *) {
            glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(fallback, in: shape)
        }
    }
}
/// Glass shapes drawn together, so they share one sheet of glass and can run into each other
struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if #available(iOS 26, *) { GlassEffectContainer { content } } else { content }
    }
}

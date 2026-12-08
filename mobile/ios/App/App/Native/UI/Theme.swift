import SwiftUI

/// The look: a bright blue stage with the page on a soft white sheet, white cards, and blue for whatever is on.
enum Theme {
    static let blue = Color(hex: 0x0560FD)
    static let blueDeep = Color(hex: 0x0449C9)
    static let blueSoft = Color(hex: 0xE5EDFF)
    static let bg = Color(hex: 0xF4F5F8)          // the sheet
    static let surface = Color.white              // a card on it
    static let inset = Color(hex: 0xECEEF3)
    static let line = Color(hex: 0xE2E5EB)
    static let text1 = Color(hex: 0x0B0F1A)
    static let text2 = Color(hex: 0x3F4656)
    static let text3 = Color(hex: 0x8B92A1)
    static let text4 = Color(hex: 0xB9BFCA)
    static let teal = blue
    static let lutron = Color(hex: 0x4C8FE4)
    /// the accent, and the color of anything on
    static let copper = blue
    static let copperHi = Color(hex: 0x4D8DFF)
    static let copperLo = blueDeep
    static let tileOn = blue
    static let tileOnInk = Color.white
    static let tileOnMeta = Color.white.opacity(0.75)

    static let amber = Color(hex: 0xF5A524)
    static let red = Color(hex: 0xD92D20)
    static let sunGold = Color(hex: 0xFFD27A)
    /// the dark plate a scene's colors are shown on
    static let nightWell = Color(hex: 0x121A33)

    static let cardRadius: CGFloat = 24
    static let groupRadius: CGFloat = 22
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
                .shadow(color: (glow ?? Color(hex: 0x1B2A4A)).opacity(glow == nil ? (pressed ? 0.03 : 0.07) : 0.3), radius: pressed ? 4 : 14, y: pressed ? 1 : 6)
        }
    }
    /// A soft gray recess
    func well<S: InsettableShape>(_ shape: S, fill: Color = Theme.inset) -> some View {
        background { shape.fill(fill) }
    }
    func card(_ radius: CGFloat = Theme.cardRadius, fill: Color? = nil) -> some View {
        raised(RoundedRectangle(cornerRadius: radius, style: .continuous), fill: AnyShapeStyle(fill ?? Theme.surface))
    }
    /// The page as a white sheet with round shoulders, running to the bottom of the screen
    func sheetBody() -> some View { modifier(SheetBody()) }
    /// A page opened from another: the sheet under the system's bar, on the stage's color, its title in the stage's ink
    func pushedSheet(_ title: String) -> some View { modifier(PushedSheet(title: title)) }
    /// A list keeps its right margin beside the system's vertical bar, where the system would otherwise run its rows to the edge
    func besideBar() -> some View { modifier(BesideBar()) }
    func sectionTitle() -> some View {
        font(.title3.weight(.bold)).foregroundStyle(Theme.text1)
    }
}

/// The colors around a page. Blue with a soft white sheet, until a lit lamp's own page (or a lit room's) takes them
/// over: the stage becomes the color the light is giving off, the sheet a pale wash of it, and the accent a deeper
/// shade of it that still reads on white.
struct Stage: Equatable {
    var color: Color = Theme.blue
    var sheet: Color = Theme.bg
    var ink: Color = .white
    var accent: Color = Theme.blue
    var soft: Color = Theme.blueSoft
    /// how much light spills into the header: 0 for none, 1 for a lamp at full
    var glow: Double = 0

    init() {}
    /// The lights have just gone out here: the page falls dark for a moment before it settles
    static let night: Stage = {
        var s = Stage()
        s.color = Color(hex: 0x0A1026)
        s.sheet = Theme.bg.mixed(with: Color(hex: 0x0A1026), 0.14)
        return s
    }()
    init(light raw: Color, level: Int = 100) {
        glow = Double(max(0, min(100, level))) / 100
        let c = raw.staged
        color = c
        sheet = c.mixed(with: .white, 0.84)
        ink = c.ink
        accent = c.deepened
        soft = c.mixed(with: .white, 0.7)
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

private struct SheetBody: ViewModifier {
    @Environment(\.stage) private var stage
    func body(content: Content) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: Theme.sheetRadius, topTrailingRadius: Theme.sheetRadius, style: .continuous)
        content
            .scrollContentBackground(.hidden)
            .background { shape.fill(stage.sheet).ignoresSafeArea(edges: .bottom) }
            .mask { shape.ignoresSafeArea(edges: .bottom) }
    }
}
private struct PushedSheet: ViewModifier {
    @Environment(\.stage) private var stage
    let title: String
    func body(content: Content) -> some View {
        content
            .sheetBody()
            .background(stage.color.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(stage.ink == .white ? .dark : .light, for: .navigationBar)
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
                Text("Goodnight").font(.title2.weight(.bold)).foregroundStyle(.white)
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

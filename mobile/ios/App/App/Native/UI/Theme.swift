import SwiftUI

/// The Ahead look (web/ui/ahead.css): a dark teal night, copper light.
enum Theme {
    static let bg = Color(hex: 0x101719)
    static let surface = Color(hex: 0x182225)
    static let inset = Color(hex: 0x202C2F)
    static let line = Color(hex: 0x2A3639)
    static let text1 = Color(hex: 0xEEF2EF)
    static let text2 = Color(hex: 0xB9C4C1)
    static let text3 = Color(hex: 0x93A09D)
    static let text4 = Color(hex: 0x4C5A5D)
    static let teal = Color(hex: 0x2FA59C)
    static let lutron = Color(hex: 0x4C8FE4)
    static let copper = Color(hex: 0xF4A53C)
    static let copperHi = Color(hex: 0xFFDB99)
    static let copperLo = Color(hex: 0xE38E37)
    static let tileOn = Color(hex: 0xFFE6C4)
    static let tileOnInk = Color(hex: 0x0A2F33)
    static let tileOnMeta = Color(hex: 0x8A5A22)
    static let tide = Color(hex: 0x13302F)
    static let amber = LinearGradient(colors: [copperHi, copper], startPoint: .leading, endPoint: .trailing)

    static let cardRadius: CGFloat = 22
    static let groupRadius: CGFloat = 20

    /// The colour a light gives off: its own colour, its white, or copper by how bright
    static func glow(level: Int, kelvin: Int? = nil, hex: String? = nil) -> Color {
        if let hex, let c = Color(hexString: hex) { return c }
        if let k = kelvin { return Color(kelvin: k) }
        return level > 0 ? copper : .clear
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
    /// An approximate colour for a white temperature
    init(kelvin k: Int) {
        let t = Double(max(1000, min(10000, k))) / 100
        var r: Double, g: Double, b: Double
        if t <= 66 { r = 255; g = 99.47 * log(t) - 161.12 } else { r = 329.7 * pow(t - 60, -0.1332); g = 288.12 * pow(t - 60, -0.0755) }
        if t >= 66 { b = 255 } else if t <= 19 { b = 0 } else { b = 138.52 * log(t - 10) - 305.04 }
        func c(_ x: Double) -> Double { max(0, min(255, x)) / 255 }
        self.init(.sRGB, red: c(r), green: c(g), blue: c(b))
    }
    var hexString: String {
        let u = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}

extension View {
    func card(_ radius: CGFloat = Theme.cardRadius, fill: Color = Theme.surface) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
    func sectionTitle() -> some View {
        font(.footnote.weight(.semibold)).textCase(.uppercase).tracking(0.8).foregroundStyle(Theme.text3)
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

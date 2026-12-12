import SwiftUI

/// The two typefaces: Instrument Serif for titles and the big numbers, Host Grotesk for everything else. Both scale
/// with the reader's text size.
enum UIWeight { case regular, medium, semibold, bold, heavy, black, light, thin, ultraLight }

extension Font {
    private static func face(_ w: UIWeight) -> String {
        switch w {
        case .regular, .light, .thin, .ultraLight: return "HostGrotesk-Regular"
        case .medium: return "HostGrotesk-Medium"
        case .semibold: return "HostGrotesk-SemiBold"
        case .bold, .heavy, .black: return "HostGrotesk-Bold"
        }
    }
    private static func size(_ s: Font.TextStyle) -> CGFloat {
        switch s {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
    }
    /// The interface face at a text style's size
    static func ui(_ style: Font.TextStyle, _ w: UIWeight = .regular) -> Font {
        .custom(face(style == .headline && w == .regular ? .semibold : w), size: size(style), relativeTo: style)
    }
    /// The interface face at a set size
    static func ui(size: CGFloat, _ w: UIWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(face(w), size: size, relativeTo: style)
    }
    /// The serif, for titles and the big numbers
    static func serif(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .custom("InstrumentSerif-Regular", size: size, relativeTo: style)
    }
    /// A number that should not grow with the reader's text size, because it is sized to its space
    static func serifFixed(_ size: CGFloat) -> Font { .custom("InstrumentSerif-Regular", fixedSize: size) }
}

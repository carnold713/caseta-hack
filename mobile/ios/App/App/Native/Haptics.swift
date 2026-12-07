import UIKit

/// A tap felt in the hand: selection, light, medium, heavy, success or warning.
@MainActor
enum Haptics {
    private static let selection = UISelectionFeedbackGenerator()
    private static let notify = UINotificationFeedbackGenerator()
    private static var impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [:]

    /// One notch of a dial or a slider under the finger: firmer the brighter it is
    static func tick(_ level: Int) {
        let g = impacts[.rigid] ?? UIImpactFeedbackGenerator(style: .rigid)
        impacts[.rigid] = g
        g.impactOccurred(intensity: 0.3 + 0.5 * CGFloat(max(0, min(100, level))) / 100)
    }
    /// Lights going out: a heavy beat and a soft one after it, like a door closing
    static func thunk() {
        let g = impacts[.heavy] ?? UIImpactFeedbackGenerator(style: .heavy)
        impacts[.heavy] = g
        g.impactOccurred(intensity: 0.9)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            let s = impacts[.soft] ?? UIImpactFeedbackGenerator(style: .soft)
            impacts[.soft] = s
            s.impactOccurred(intensity: 0.6)
        }
    }

    static func play(_ kind: String) {
        switch kind {
        case "selection": selection.selectionChanged()
        case "success": notify.notificationOccurred(.success)
        case "warning": notify.notificationOccurred(.warning)
        default:
            let style: UIImpactFeedbackGenerator.FeedbackStyle = kind == "medium" ? .medium : kind == "heavy" ? .heavy : .light
            let g = impacts[style] ?? UIImpactFeedbackGenerator(style: style)
            impacts[style] = g
            g.impactOccurred()
        }
    }
}

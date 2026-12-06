import UIKit

/// A tap felt in the hand: selection, light, medium, heavy, success or warning.
@MainActor
enum Haptics {
    private static let selection = UISelectionFeedbackGenerator()
    private static let notify = UINotificationFeedbackGenerator()
    private static var impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [:]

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

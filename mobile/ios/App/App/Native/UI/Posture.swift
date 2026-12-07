import SwiftUI
import UIKit

/// How the phone is being held, for the iPhone Duo: whether it has a hinge, how open it is, and where the fold
/// crosses the screen (UIKit's division regions, iOS 27.1). On any other iPhone `hinge` stays false.
@MainActor @Observable
final class Posture {
    enum Status { case unknown, closed, partlyOpen, open }

    var hinge = false
    var status: Status = .unknown
    var angle: CGFloat = 0
    /// the fold, in the root view's coordinates; empty when the screen is not divided
    var folds: [CGRect] = []

    /// the fold runs across the screen (a laptop: a screen above, a keyboard below)
    var horizontalFold: CGRect? { folds.first { $0.width > $0.height } }
    /// the fold runs down the screen (a book: two pages side by side)
    var verticalFold: CGRect? { folds.first { $0.height >= $0.width } }
}

/// Watches the hinge and the screen's reserved regions from inside the view hierarchy and keeps `Posture` current.
struct PostureProbe: UIViewRepresentable {
    let posture: Posture

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.posture = posture
        v.isUserInteractionEnabled = false
        if #available(iOS 27.1, *) {
            let interaction = UIHingeInteraction { [weak v] _, update in
                guard let v, let p = v.posture else { return }
                if let h = update.hinge {
                    p.hinge = true
                    p.angle = h.angle
                    switch h.status {
                    case .closed: p.status = .closed
                    case .partiallyOpen: p.status = .partlyOpen
                    case .fullyOpen: p.status = .open
                    default: p.status = .unknown
                    }
                } else {
                    p.status = .unknown
                }
                v.setNeedsLayout()
            }
            v.addInteraction(interaction)
        }
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) { uiView.posture = posture }

    final class ProbeView: UIView {
        weak var posture: Posture?
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let posture else { return }
            var folds: [CGRect] = []
            if #available(iOS 27.1, *) {
                folds = reservedRegions(kind: .division).filter(\.isActive).map(\.frame)
            }
            if posture.folds != folds { posture.folds = folds }
        }
    }
}

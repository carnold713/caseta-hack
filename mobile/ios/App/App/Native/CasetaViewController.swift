import UIKit
import Capacitor

/// The app's web view controller: registers the plugin that lives in this app (HubPlugin), makes the web view feel
/// like an iPhone app (a swipe in from the left edge steps back and the page follows the finger, no zoom, no link
/// previews), and opens a page of the app when a widget or a Live Activity asks for one (caseta://open/<route>).
class CasetaViewController: CAPBridgeViewController, UIGestureRecognizerDelegate {
    /// whether the page took the swipe that is under way (false: Back had nowhere to go, nothing moves)
    private var swiping = false

    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(HubPlugin())

        guard let web = webView else { return }
        // an app, not a page: it never zooms (the page's viewport also says so), and a long press on a link or an
        // image opens nothing
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.configuration.ignoresViewportScaleLimits = false
        let scroll = web.scrollView
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 1
        scroll.bouncesZoom = false
        scroll.pinchGestureRecognizer?.isEnabled = false

        // Back, as every iPhone app has it: a swipe in from the left edge. Each part of it goes to the page's own
        // back (web/ui/predictiveback.js, written for Android's predictive back), which draws the page following
        // the finger and the one underneath, and takes the step itself on a commit.
        let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgePan(_:)))
        pan.edges = .left
        pan.delegate = self
        web.addGestureRecognizer(pan)
    }

    /// An iPhone stays upright, as Home and Remotes are laid out for it. A screen big enough to turn (iPhone Duo
    /// opened, at about 670 by 950) turns, and the app is a column in the middle of it.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        let size = view.window?.windowScene?.screen.bounds.size ?? view.bounds.size
        return min(size.width, size.height) >= 600 ? .all : .portrait
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // iPhone Duo opening or closing moves the app from one screen to the other
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    @objc private func edgePan(_ g: UIScreenEdgePanGestureRecognizer) {
        guard let web = webView else { return }
        let at = g.location(in: web)
        let p = min(1, max(0, g.translation(in: web).x / max(web.bounds.width, 1)))
        func page(_ js: String, _ done: ((Any?) -> Void)? = nil) {
            web.evaluateJavaScript("(function(){var b=window.__caseta&&window.__caseta.back;if(!b)return false;return b.\(js)})()") { r, _ in done?(r) }
        }
        switch g.state {
        case .began:
            swiping = true
            page("start('left', \(at.x), \(at.y))") { [weak self] r in if (r as? Bool) != true { self?.swiping = false } }
        case .changed:
            if swiping { page("progress(\(p), \(at.x), \(at.y))") }
        case .ended:
            guard swiping else { return }
            swiping = false
            let v = g.velocity(in: web).x
            // past a third of the way, or flicked toward the right: back; a flick back to the left cancels
            if (p > 0.33 && v > -300) || v > 600 { page("commit()") } else { page("cancel()") }
        case .cancelled, .failed:
            if swiping { swiping = false; page("cancel()") }
        default: break
        }
    }

    /// Sets the page's route once the hub's page has loaded (on a cold start it has not yet), as Android's
    /// MainActivity.openRoute does.
    func open(route: String, tries: Int = 40) {
        guard let web = webView, tries > 0 else { return }
        let hash = "#" + route
        guard let quoted = try? String(data: JSONSerialization.data(withJSONObject: [hash]), encoding: .utf8) else { return }
        let js = "(function(){if(document.readyState!=='complete'||!window.__caseta)return false;try{location.hash=\(quoted)[0]}catch(e){}return true})()"
        web.evaluateJavaScript(js) { [weak self] result, _ in
            if (result as? Bool) == true { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.open(route: route, tries: tries - 1) }
        }
    }

    /// caseta://open/room/3 → "room/3"
    static func route(of url: URL) -> String? {
        guard url.scheme == "caseta", url.host == "open" else { return nil }
        let path = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        return path.isEmpty ? "home" : path
    }
}

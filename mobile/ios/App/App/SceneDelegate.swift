import UIKit
import SwiftUI

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = CasetaHostingController(rootView: AnyView(RootView().environment(HomeStore.shared)))
        window.backgroundColor = UIColor(Theme.bg)
        self.window = window
        window.makeKeyAndVisible()
        if let url = connectionOptions.urlContexts.first?.url { openRoute(url) }
    }

    /// caseta://open/<route>, from a widget or a Live Activity: that page of the app
    private func openRoute(_ url: URL) {
        guard url.scheme == "caseta", url.host == "open" else { return }
        let path = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        let route = path.isEmpty ? "home" : path
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NotificationCenter.default.post(name: .casetaOpenRoute, object: route)
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url { openRoute(url) }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        Task { @MainActor in HomeStore.shared.wake() }
    }
}

/// An iPhone stays upright; a screen big enough to turn (iPhone Duo opened, about 670 by 950) turns, so it can be
/// held like a laptop.
final class CasetaHostingController: UIHostingController<AnyView> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        let size = view.window?.windowScene?.screen.bounds.size ?? view.bounds.size
        return min(size.width, size.height) >= 600 ? .all : .portrait
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Self.current = self
        setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    /// The page behind the status bar is pale (a lit lamp's color), so the clock and battery go dark
    static var paleStage = false { didSet { if oldValue != paleStage { current?.setNeedsStatusBarAppearanceUpdate() } } }
    static weak var current: CasetaHostingController?
    override var preferredStatusBarStyle: UIStatusBarStyle { Self.paleStage ? .darkContent : .lightContent }
}

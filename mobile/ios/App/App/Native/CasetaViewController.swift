import UIKit
import Capacitor

/// The app's web view controller: registers the plugin that lives in this app (HubPlugin), and opens a page of the
/// app when a widget or a Live Activity asks for one (caseta://open/<route>).
class CasetaViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(HubPlugin())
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

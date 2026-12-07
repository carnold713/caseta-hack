import Foundation

/// The hub's own API from outside the page: the same POST /api/command the app sends, with the same sign-in
/// (Android: HubClient.java). Used by Siri, the widgets, the Control Center control and the Live Activity buttons.
enum HubError: Error, CustomLocalizedStringResourceConvertible {
    case signedOut
    case unreachable
    case refused(Int)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .signedOut: return "Open Caseta and sign in first."
        case .unreachable: return "Caseta couldn't reach your hub."
        case .refused(let status): return "The hub said no (\(status))."
        }
    }
}

enum HubClient {
    static func command(_ action: [String: Any]) async throws {
        _ = try await request("POST", "/api/command", body: action)
    }

    /// Every light and switch off.
    static func allOff() async throws {
        try await command(["type": "level", "target": "h:all", "level": "off"])
        var h = HubStore.house
        h.on = 0; h.level = 0; h.levels = h.levels.mapValues { _ in 0 }; h.at = Date()
        HubStore.house = h
    }

    /// A target the hub takes: one id, or a list of them.
    static func target(_ ids: [String]) -> Any { ids.count == 1 ? ids[0] : ids }

    /// The house as it is now, read from the hub's snapshot, and kept for the next time the hub cannot be reached.
    static func fetchHouse() async -> House? {
        guard let data = try? await request("GET", "/api/snapshot", body: nil, timeout: 8),
              let snap = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let inventory = snap["inventory"] as? [String: Any],
              let devices = inventory["devices"] as? [String: Any] else { return nil }
        let states = snap["states"] as? [String: Any] ?? [:]
        var on = 0, sum = 0
        var levels: [String: Int] = [:]
        var tints: [String: String] = [:]
        for (id, d) in devices {
            guard let d = d as? [String: Any], let domain = d["domain"] as? String, domain == "light" || domain == "switch" else { continue }
            let lv = ((states[id] as? [String: Any])?["level"] as? NSNumber)?.intValue ?? 0
            levels[id] = lv
            let color = (states[id] as? [String: Any])?["color"] as? [String: Any]
            tints[id] = LightTint.hex(mode: color?["mode"] as? String, hex: color?["hex"] as? String, kelvin: (color?["kelvin"] as? NSNumber)?.intValue)
            if lv > 0 { on += 1; sum += lv }
        }
        let h = House(on: on, level: on == 0 ? 0 : Int((Double(sum) / Double(on)).rounded()), levels: levels, at: Date(), tints: tints)
        HubStore.house = h
        return h
    }

    /// One request to the hub. A request that could not connect is tried again briefly (the network may not be back
    /// yet when the system wakes the extension); once connected, a command is never sent twice.
    @discardableResult
    static func request(_ method: String, _ path: String, body: [String: Any]?, timeout: TimeInterval = 12) async throws -> Data {
        guard let base = HubStore.url, let token = HubStore.token, let url = URL(string: base + path) else { throw HubError.signedOut }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        var last: Error = HubError.unreachable
        for delay in [0, 250, 600, 1000] as [UInt64] {
            if delay > 0 { try? await Task.sleep(nanoseconds: delay * 1_000_000) }
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if status == 401 { HubStore.clear(); throw HubError.signedOut }
                guard (200..<300).contains(status) else { throw HubError.refused(status) }
                return data
            } catch let e as URLError where [.cannotConnectToHost, .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed].contains(e.code) {
                last = HubError.unreachable
                if method != "GET" && e.code == .networkConnectionLost { break }
            } catch let e as HubError {
                throw e
            } catch {
                last = HubError.unreachable
                if method != "GET" { break }
            }
        }
        throw last
    }
}

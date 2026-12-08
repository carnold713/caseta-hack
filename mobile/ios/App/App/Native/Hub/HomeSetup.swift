import Foundation
import CoreLocation
import SwiftUI

/// Setting the house up: its rooms, what each light is, light sets, the bridges, and the connector. The same
/// changes web/data/edit.js makes for the web app, saved whole and then kept in step with the bridges.
extension HomeStore {
    func mutate(_ change: (inout JSON) -> Void) { var c = config; change(&c); config = c }

    // ================================================================ rooms
    /// The app's own list of rooms, made once from the rooms the bridges report (web/data/home.js ensureRooms)
    func seedRooms(_ c: inout JSON) {
        var s = c["settings"]
        if s["rooms_seeded"].bool == true { return }
        if s["rooms"].array.isEmpty {
            let fresh: [JSON] = bridgeAreas.sorted { $0.value < $1.value }.map { id, name in
                var r: JSON = ["id": .s(id), "name": .s(String(name.prefix(40))), "device_ids": []]
                if id.hasPrefix("hue_") { r["hue_room"] = .s(id) } else { r["bridge_area"] = .s(id) }
                return r
            }
            if fresh.isEmpty { return }
            s["rooms"] = .array(fresh)
        }
        s["rooms_seeded"] = true
        c["settings"] = s
    }

    private func roomsApi(_ body: JSON) async throws -> JSON { try await request("POST", "/api/rooms", body, timeout: 30) }
    private func appRoom(_ id: String) -> JSON? { appRooms.first { $0["id"].string == id } }
    private func setRoom(_ id: String, _ key: String, _ v: JSON) {
        mutate { c in
            var s = c["settings"]
            s["rooms"] = .array(s["rooms"].array.map { var r = $0; if r["id"].string == id { r[key] = v }; return r })
            c["settings"] = s
        }
    }

    /// The rooms something can be filed in, by name
    var filingRooms: [Room] { rooms.filter { $0.id != "none" } }

    @discardableResult
    func createRoom(_ name: String = "") -> String {
        let id = HomeStore.uid()
        var made = ""
        mutate { c in
            seedRooms(&c)
            var s = c["settings"]
            let names = Set(s["rooms"].array.compactMap { $0["name"].string?.lowercased() })
            var n = String(name.trimmingCharacters(in: .whitespaces).prefix(40))
            if n.isEmpty { n = "New room"; var i = 2; while names.contains(n.lowercased()) { n = "New room \(i)"; i += 1 } }
            else if names.contains(n.lowercased()) { var i = 2; while names.contains("\(n) \(i)".lowercased()) { i += 1 }; n = "\(n) \(i)" }
            let room: JSON = ["id": .s(id), "name": .s(n), "device_ids": []]
            s["rooms"] = .array(s["rooms"].array + [room])
            c["settings"] = s
            made = n
        }
        Task {
            guard await saveNow() else { return }
            // the Lutron bridge gets a room of the same name; the room works here either way
            guard let r = try? await roomsApi(["op": "area_create", "name": .s(made)]) else { return }
            if let a = r["detail"]["area_id"].string, !a.isEmpty, appRoom(id) != nil { setRoom(id, "bridge_area", .s(a)); await saveNow() }
        }
        return id
    }

    /// Put the rooms in a new order: the order Home shows them in
    func orderRooms(_ ids: [String]) {
        editConfig { c in
            seedRooms(&c)
            var s = c["settings"]
            let all = s["rooms"].array
            let rank = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            s["rooms"] = .array(all.enumerated().sorted { a, b in
                (rank[a.element["id"].string ?? ""] ?? 1000 + a.offset) < (rank[b.element["id"].string ?? ""] ?? 1000 + b.offset)
            }.map(\.element))
            c["settings"] = s
        }
    }

    func renameRoom(_ id: String, _ name: String) {
        let n = String(name.trimmingCharacters(in: .whitespaces).prefix(40))
        guard !n.isEmpty else { return }
        mutate { c in seedRooms(&c) }
        guard let r = appRoom(id), r["name"].string != n else { return }
        setRoom(id, "name", .s(n))
        Task {
            guard await saveNow() else { return }
            if let h = r["hue_room"].string { _ = try? await roomsApi(["op": "hue_rename", "room": .s(h), "name": .s(n)]) }
            if let a = r["bridge_area"].string {
                do { _ = try await roomsApi(["op": "area_rename", "area": .s(a), "name": .s(n)]) }
                catch { say("Renamed here. The Lutron bridge kept its own name: \(error.localizedDescription)") }
            }
        }
    }

    func deleteRoom(_ id: String) {
        editConfig { c in
            seedRooms(&c)
            var s = c["settings"]
            s["rooms"] = .array(s["rooms"].array.filter { $0["id"].string != id })
            c["settings"] = s
            c["favorites"] = .list(c["favorites"].strings.filter { $0 != "a:\(id)" })
        }
    }

    /// A device into a room: here first, then on its bridge so the Lutron and Hue apps agree
    func moveDevice(_ id: String, to rid: String) {
        mutate { c in
            seedRooms(&c)
            var s = c["settings"]
            s["rooms"] = .array(s["rooms"].array.map {
                var r = $0
                var ids = r["device_ids"].strings.filter { $0 != id }
                if r["id"].string == rid { ids.append(id) }
                r["device_ids"] = .list(ids)
                return r
            })
            c["settings"] = s
        }
        Haptics.play("success")
        Task {
            guard await saveNow(), let r = appRoom(rid) else { return }
            do {
                if id.hasPrefix("hue_") {
                    var target = r["hue_room"].string
                    if target == nil {
                        let made = try await roomsApi(["op": "hue_create", "name": .s(r["name"].string ?? "Room")])
                        target = made["detail"]["room"].string
                        if let t = target { setRoom(rid, "hue_room", .s(t)); await saveNow() }
                    }
                    if let t = target { _ = try await roomsApi(["op": "hue_move", "device": .s(id), "room": .s(t)]) }
                } else if !id.hasPrefix("nanoleaf_"), let a = r["bridge_area"].string {
                    _ = try await roomsApi(["op": "device_move", "id": .s(id), "area": .s(a)])
                }
            } catch { say("Moved here. The bridge kept it where it was: \(error.localizedDescription)") }
        }
    }

    // ================================================================ the color a light is giving off
    func tintHex(_ id: String) -> String {
        let st = states[id]
        // a light playing an effect gives no color of its own: the effect stands in
        if st?.hex == nil, let e = playing(id) { return Looks.effectHex(e) }
        return LightTint.hex(mode: st?.hex != nil ? "xy" : nil, hex: st?.hex, kelvin: st?.kelvin)
    }
    /// A lamp's own color, its white, or a warm white for a plain dimmer; a fan or a shade keeps the app's blue
    func tint(_ id: String) -> Color {
        guard let d = dev(id), d.isLamp else { return Theme.blue }
        return Color(hexString: tintHex(id)) ?? Theme.blue
    }
    /// Several lights as one color: what is on, mixed
    func tint(of ids: [String]) -> Color {
        let lit = ids.filter { isOn($0) }
        // lamps that can change their white or color set the room's color; plain dimmers only when there are none
        let able = lit.filter { id in dev(id).map { $0.ct || $0.color } ?? false }
        let on = (able.isEmpty ? lit : able).compactMap { LightTint.rgb(tintHex($0)) }
        guard !on.isEmpty else { return Color(hexString: LightTint.warm) ?? Theme.blue }
        let n = Double(on.count)
        return Color(.sRGB, red: on.map(\.r).reduce(0, +) / n, green: on.map(\.g).reduce(0, +) / n, blue: on.map(\.b).reduce(0, +) / n)
    }

    // ================================================================ what a light is
    var isHiddenSet: Set<String> { Set(settings["hidden_devices"].strings) }
    func setHidden(_ id: String, _ on: Bool) {
        editConfig { c in HomeStore.hide(&c, id, on) }
    }
    private static func hide(_ c: inout JSON, _ id: String, _ on: Bool) {
        var s = c["settings"]
        var list = s["hidden_devices"].strings.filter { $0 != id }
        if on { list.append(id) }
        s["hidden_devices"] = .list(list)
        c["settings"] = s
    }

    /// The device as the bridge lists it, hidden or not
    func anyDevice(_ id: String) -> Device? {
        guard var d = devicesById[id] else { return nil }
        if let n = settings["device_names"][id].string?.trimmingCharacters(in: .whitespaces), !n.isEmpty { d.name = n }
        return d
    }

    func role(_ id: String) -> String? {
        if let r = settings["roles"][id].string { return r }
        return lightKind(id).flatMap { Kinds.role[$0] }
    }
    func setRole(_ id: String, _ r: String?) {
        editConfig { c in var s = c["settings"]; var m = s["roles"]; m[id] = r.map(JSON.s) ?? .null; if m.isNull { m = .object([:]) }; s["roles"] = m; c["settings"] = s }
    }
    /// The kind: a place and a fixture. Picking it sets the part the fixture plays; nil clears both.
    func setKind(_ id: String, _ k: String?) {
        editConfig { c in
            var s = c["settings"]; var kinds = s["light_kinds"]; var roles = s["roles"]
            if let k, let r = Kinds.role[k] { kinds[id] = .s(k); roles[id] = .s(r) }
            else { kinds[id] = .s("none"); roles[id] = .null }
            if roles.isNull { roles = .object([:]) }
            s["light_kinds"] = kinds; s["roles"] = roles; c["settings"] = s
        }
    }

    // ---------- following the day ----------
    var followIds: [String] { settings["follow_day"]["device_ids"].strings }
    func isFollowing(_ id: String) -> Bool { followIds.contains(id) }
    func setFollow(_ ids: [String], _ on: Bool) {
        editConfig { c in
            var s = c["settings"]; var fd = s["follow_day"]
            var list = fd["device_ids"].strings.filter { !ids.contains($0) }
            if on { list += ids }
            fd["device_ids"] = .list(list)
            if fd["brightness"].bool == nil { fd["brightness"] = false }
            s["follow_day"] = fd; c["settings"] = s
        }
    }
    func setFollowBrightness(_ on: Bool) {
        editConfig { c in
            var s = c["settings"]; var fd = s["follow_day"]
            if fd["device_ids"].isNull { fd["device_ids"] = [] }
            fd["brightness"] = .bool(on)
            s["follow_day"] = fd; c["settings"] = s
        }
    }

    // ---------- removing ----------
    func canRemove(_ id: String) -> Bool { !id.hasPrefix("hue_") && !id.hasPrefix("nanoleaf_") }

    /// Everything a removed device was part of: its buttons, the routines and scenes that named it, its pin, its
    /// kind, its room (web/data/edit.js forgetDevice)
    private static func forget(_ c: inout JSON, _ id: String) {
        let t = "d:\(id)"
        func strip(_ list: [JSON]) -> [JSON] {
            list.compactMap { a in
                let target = a["target"]
                if target.isNull { return a }
                let all: [JSON]; if case .array(let x) = target { all = x } else { all = [target] }
                let rest = all.filter { $0.string != t }
                if rest.count == all.count { return a }
                if rest.isEmpty { return nil }
                var b = a; b["target"] = rest.count == 1 ? rest[0] : .array(rest); return b
            }
        }
        var bindings = c["bindings"].array.filter { $0["device_id"].string != id }.map { b -> JSON in
            var b = b
            b["actions"] = .array(strip(b["actions"].array))
            if !b["night"].isNull { var n = b["night"]; n["actions"] = .array(strip(n["actions"].array)); b["night"] = n }
            return b
        }
        bindings = bindings.filter { !$0["actions"].array.isEmpty || !$0["night"]["actions"].array.isEmpty }
        c["bindings"] = .array(bindings)
        c["schedules"] = .array(c["schedules"].array.map { var sc = $0; sc["actions"] = .array(strip(sc["actions"].array)); return sc }.filter { !$0["actions"].array.isEmpty })
        c["presets"] = .array(c["presets"].array.map { var p = $0; var lv = p["levels"]; lv[id] = .null; if lv.isNull { lv = .object([:]) }; p["levels"] = lv; return p })
        c["groups"] = .array(c["groups"].array.map { var g = $0; g["device_ids"] = .list(g["device_ids"].strings.filter { $0 != id }); return g })
        c["favorites"] = .list(c["favorites"].strings.filter { $0 != t })
        var s = c["settings"]
        for key in ["light_kinds", "roles", "remote_looks", "device_names"] where !s[key].isNull {
            var m = s[key]; m[id] = .null; if m.isNull { m = .object([:]) }; s[key] = m
        }
        s["rooms"] = .array(s["rooms"].array.map { var r = $0; r["device_ids"] = .list(r["device_ids"].strings.filter { $0 != id }); return r })
        var fd = s["follow_day"]
        if !fd.isNull { fd["device_ids"] = .list(fd["device_ids"].strings.filter { $0 != id }); s["follow_day"] = fd }
        c["settings"] = s
    }

    /// Asks the Lutron bridge to let a device go, then forgets it here
    func removeDevice(_ id: String) async throws {
        let r = try await request("POST", "/api/removedevice", ["id": .s(id)], timeout: 45)
        mutate { c in
            HomeStore.forget(&c, id)
            if r["detail"]["still_listed"].bool == true { HomeStore.hide(&c, id, true) }
        }
        await saveNow()
    }
    /// When the bridge will not let go: forgotten and hidden here, still paired there
    func removeFromAppOnly(_ id: String) {
        editConfig { c in HomeStore.forget(&c, id); HomeStore.hide(&c, id, true) }
    }

    // ================================================================ light sets
    var lightSets: [JSON] { config["groups"].array }
    @discardableResult
    func createLightSet(_ name: String) -> String {
        let id = HomeStore.uid()
        let g: JSON = ["id": .s(id), "name": .s(String(name.prefix(60))), "device_ids": []]
        editConfig { c in c["groups"] = .array(c["groups"].array + [g]) }
        return id
    }
    func updateLightSet(_ id: String, _ change: (inout JSON) -> Void) {
        editConfig { c in c["groups"] = .array(c["groups"].array.map { var g = $0; if g["id"].string == id { change(&g) }; return g }) }
    }
    /// How many buttons, routines and timers turn a set on or off
    func lightSetUses(_ id: String) -> Int {
        let t = "g:\(id)"
        func uses(_ a: JSON) -> Bool {
            if case .array(let x) = a["target"] { return x.contains { $0.string == t } }
            return a["target"].string == t
        }
        let b = config["bindings"].array.filter { ($0["actions"].array + $0["night"]["actions"].array).contains(where: uses) }.count
        return b + config["schedules"].array.filter { $0["actions"].array.contains(where: uses) }.count
    }
    func deleteLightSet(_ id: String) {
        let t = "g:\(id)"
        editConfig { c in
            func strip(_ list: [JSON]) -> [JSON] {
                list.compactMap { a in
                    let target = a["target"]
                    let all: [JSON]; if case .array(let x) = target { all = x } else if target.isNull { return a } else { all = [target] }
                    let rest = all.filter { $0.string != t }
                    if rest.count == all.count { return a }
                    if rest.isEmpty { return nil }
                    var b = a; b["target"] = rest.count == 1 ? rest[0] : .array(rest); return b
                }
            }
            c["groups"] = .array(c["groups"].array.filter { $0["id"].string != id })
            c["bindings"] = .array(c["bindings"].array.map { b -> JSON in
                var b = b
                b["actions"] = .array(strip(b["actions"].array))
                if !b["night"].isNull { var n = b["night"]; n["actions"] = .array(strip(n["actions"].array)); b["night"] = n }
                return b
            }.filter { !$0["actions"].array.isEmpty || !$0["night"]["actions"].array.isEmpty })
            c["schedules"] = .array(c["schedules"].array.map { var sc = $0; sc["actions"] = .array(strip(sc["actions"].array)); return sc }.filter { !$0["actions"].array.isEmpty })
            c["favorites"] = .list(c["favorites"].strings.filter { $0 != t })
        }
    }

    // ================================================================ the evening
    var windDown: JSON { settings["adaptive"]["winddown"] }
    func setAdaptive(_ change: (inout JSON) -> Void) {
        editConfig { c in var s = c["settings"]; var ad = s["adaptive"]; change(&ad); s["adaptive"] = ad; c["settings"] = s }
    }
    func setWindDown(_ key: String, _ v: JSON) { setAdaptive { ad in var w = ad["winddown"]; w[key] = v; ad["winddown"] = w } }
    /// The night hours belong to the house: the wind-down and the remotes' night versions both read them
    func setNight(_ key: String, _ hm: String) {
        editConfig { c in
            var s = c["settings"]
            s[key] = .s(hm)
            if key == "night_start" {
                // a curve drawn by the hour ends where the house goes quiet
                var ad = s["adaptive"]
                var pts = ad["points"].array.sorted { ($0["time"].string ?? "") < ($1["time"].string ?? "") }
                if pts.count >= 2 {
                    var last = pts.removeLast(); last["time"] = .s(hm)
                    var kept = pts.filter { ($0["time"].string ?? "") < hm } + [last]
                    if kept.count < 2 { kept = [pts.last ?? last, last] }
                    ad["points"] = .array(kept); s["adaptive"] = ad
                }
            }
            c["settings"] = s
        }
    }

    // ================================================================ where the home is
    static let cities: [JSON] = {
        guard let u = Bundle.main.url(forResource: "cities", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [] }
        return JSON.parse(d)?.array ?? []
    }()
    static func nearestCity(_ lat: Double, _ lng: Double) -> JSON? {
        cities.min { a, b in
            func dist(_ c: JSON) -> Double { let dl = (c[2].double ?? 0) - lat, dg = ((c[3].double ?? 0) - lng) * cos(lat * .pi / 180); return dl * dl + dg * dg }
            return dist(a) < dist(b)
        }
    }
    func setLocation(lat: Double, lng: Double, name: String?, zone: String? = TimeZone.current.identifier) {
        let nm = name ?? HomeStore.nearestCity(lat, lng)?[0].string ?? ""
        editConfig { c in
            var s = c["settings"]
            s["location"] = ["lat": .number((lat * 10000).rounded() / 10000), "lng": .number((lng * 10000).rounded() / 10000), "name": .s(nm)]
            if let zone { s["timezone"] = .s(zone) }
            c["settings"] = s
        }
    }

    // ================================================================ the bridges and the connector
    func hue(_ body: JSON) async throws -> JSON { try await request("POST", "/api/hue", body, timeout: body["op"].string == "pair" ? 75 : 30) }
    func nanoleaf(_ body: JSON) async throws -> JSON { try await request("POST", "/api/nanoleaf", body, timeout: body["op"].string == "pair" ? 75 : 30) }
    func askBridgeAgain() async throws { _ = try await request("POST", "/api/refresh", nil, timeout: 30) }
    func updateConnector() async throws { _ = try await request("POST", "/api/update-connector", nil, timeout: 20) }
    var installLine: String { "curl -fsSL \"\(url ?? "")/install.sh?token=\(token ?? "")\" | sh" }

    // ---------- adding a Lutron device ----------
    var addActive: Bool { addState["active"].bool == true }
    var addHeard: [JSON] { addState["heard"].array }
    func addDevice(_ op: String, _ more: JSON = .null) async throws -> JSON {
        var body: JSON = ["op": .s(op)]
        for (k, v) in more.object { body[k] = v }
        return try await request("POST", "/api/adddevice", body, timeout: 35)
    }
    static func addTypeName(_ t: String?) -> String {
        guard let t, !t.isEmpty else { return "Device" }
        func has(_ p: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }
        if has("Pico") { return "Pico remote" }
        if has("Shade|Blind|Drape|Tilt") { return "Shade" }
        if has("Fan") { return "Fan control" }
        if has("PlugIn.*Dimmer") { return "Plug-in dimmer" }
        if has("PlugIn.*Switch") { return "Plug-in switch" }
        if has("Dimmer|Dimmed|Tune") { return "Dimmer" }
        if has("Switch") { return "Switch" }
        return t
    }
    /// The bridge can only make a device in one of its own rooms: the room's own when it has one, else the one its
    /// Lutron lights already use, else one of the same name, else the first (web/data/edit.js lutronHomeFor).
    func lutronArea(for rid: String) -> (id: String, name: String, own: Bool)? {
        let areas = bridgeAreas.filter { !$0.key.hasPrefix("hue_") }.sorted { $0.value < $1.value }
        guard let first = areas.first else { return nil }
        let r = appRoom(rid)
        if let a = r?["bridge_area"].string, let n = bridgeAreas[a] { return (a, n, true) }
        if r == nil, let n = bridgeAreas[rid], !rid.hasPrefix("hue_") { return (rid, n, true) }
        if let mate = roomDevices(rid).first(where: { !$0.isHue && !$0.isNanoleaf && $0.area != nil && bridgeAreas[$0.area!] != nil }), let a = mate.area, !a.hasPrefix("hue_") {
            return (a, bridgeAreas[a] ?? "", false)
        }
        if let want = r?["name"].string?.lowercased(), let near = areas.first(where: { $0.value.lowercased() == want }) { return (near.key, near.value, false) }
        return (first.key, first.value, false)
    }
    /// A device just made goes in the room the person picked, and comes back from hidden if it was removed before
    func fileNewDevice(made: String?, serial: String, room rid: String) {
        let ids = Set([made].compactMap { $0 } + rawDevices.filter { $0.value["serial"].string == serial || $0.value["serial"].int.map(String.init) == serial }.map(\.key))
        guard let did = made ?? ids.first else { return }
        let hiddenNow = isHiddenSet
        let filed = appRoom(rid)?["device_ids"].strings.contains(did) ?? true
        if filed && hiddenNow.isDisjoint(with: ids) { return }
        editConfig { c in
            seedRooms(&c)
            var s = c["settings"]
            s["hidden_devices"] = .list(s["hidden_devices"].strings.filter { !ids.contains($0) })
            s["rooms"] = .array(s["rooms"].array.map {
                var r = $0
                var list = r["device_ids"].strings.filter { $0 != did }
                if r["id"].string == rid { list.append(did) }
                r["device_ids"] = .list(list)
                return r
            })
            c["settings"] = s
        }
    }

    // ================================================================ backup
    var backupText: String {
        guard let d = try? JSONSerialization.data(withJSONObject: config.any, options: [.prettyPrinted, .sortedKeys]) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }
    /// Everything is replaced by the backup. False when the text is not one.
    func restore(_ text: String) async -> Bool {
        guard let j = JSON.parse(Data(text.utf8)), !j["settings"].isNull else { return false }
        config = j
        return await saveNow()
    }
}

/// What a light is: the places and their fixtures, the same table the web app and the hub's validator load
/// (web/js/kinds.js), bundled as kinds.json.
enum Kinds {
    struct Fixture: Identifiable, Hashable { let id: String; let name: String; let role: String }
    struct Place: Identifiable, Hashable { let id: String; let name: String; let fixtures: [Fixture] }
    static let places: [Place] = {
        guard let u = Bundle.main.url(forResource: "kinds", withExtension: "json"), let d = try? Data(contentsOf: u), let j = JSON.parse(d) else { return [] }
        return j.array.map { p in
            Place(id: p["id"].string ?? "", name: p["name"].string ?? "", fixtures: p["fixtures"].array.map { Fixture(id: $0["id"].string ?? "", name: $0["name"].string ?? "", role: $0["role"].string ?? "ambient") })
        }
    }()
    static let role: [String: String] = Dictionary(places.flatMap { $0.fixtures.map { ($0.id, $0.role) } }, uniquingKeysWith: { a, _ in a })
    static func place(of kind: String?) -> Place? { kind.flatMap { k in places.first { $0.fixtures.contains { $0.id == k } } } }
    static func name(_ kind: String?) -> String? { kind.flatMap { k in places.lazy.flatMap(\.fixtures).first { $0.id == k }?.name } }
    static let roles: [(id: String, title: String, sub: String)] = [
        ("ambient", "Main light", "Bright and Relax use this"),
        ("task", "Task light", "Dropped for Relax"),
        ("accent", "Lamp for atmosphere", "Kept on for Relax and Movie"),
        ("decor", "Decorative", "Low in every scene"),
    ]
}

/// The phone's location, asked once, for sunrise and sunset
@MainActor
final class WhereAsk: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var done: ((CLLocation?) -> Void)?
    func find() async -> CLLocation? {
        await withCheckedContinuation { (k: CheckedContinuation<CLLocation?, Never>) in
            done = { k.resume(returning: $0) }
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyKilometer
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .denied, .restricted: finish(nil)
            default: manager.requestLocation()
            }
        }
    }
    private func finish(_ l: CLLocation?) { done?(l); done = nil }
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in
            guard done != nil else { return }
            switch m.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: m.requestLocation()
            case .denied, .restricted: finish(nil)
            default: break
            }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations ls: [CLLocation]) { Task { @MainActor in finish(ls.last) } }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) { Task { @MainActor in finish(nil) } }
}

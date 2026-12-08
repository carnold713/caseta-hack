import Foundation
import Observation
import SwiftUI
import UIKit
import WidgetKit

/// The house, live: the hub's snapshot and every message after it on the socket (the same /ws/app the web app
/// listens to), every command sent over POST /api/command, and the config saved whole over PUT /api/config.
/// What web/data/caseta-data.js and web/data/home.js work out for the web app is worked out here for the screens.
@MainActor @Observable
final class HomeStore {
    static let shared = HomeStore()

    enum Conn { case connecting, ok, reconnecting, off }

    // ---------- the sign-in ----------
    private(set) var url: String? = HubStore.url
    private(set) var token: String? = HubStore.token
    var signedIn: Bool { url != nil && token != nil }

    // ---------- the house as the hub says it ----------
    private(set) var ready = false
    private(set) var devicesById: [String: Device] = [:] { didSet { indexCache = nil } }
    private(set) var buttons: [RemoteButton] = []
    private(set) var lutronScenes: [LutronScene] = []
    private(set) var bridgeAreas: [String: String] = [:] { didSet { indexCache = nil } }
    private(set) var rawDevices: [String: JSON] = [:]     // each device as the bridge lists it (serial, product)
    private(set) var addState: JSON = .null               // the "Add a device" session: active, heard, log
    private(set) var states: [String: LightState] = [:]
    var config: JSON = .null { didSet { indexCache = nil } }
    private(set) var timers: [String: JSON] = [:]
    private(set) var activity: [JSON] = []
    private(set) var agentOnline = false
    private(set) var agentInfo: JSON = .null
    private(set) var sun: JSON = .null
    private(set) var nextRuns: JSON = .null
    private(set) var live: [String: Date] = [:]            // "<remote>/<button>" -> when it was last pressed
    private(set) var conn: Conn = .connecting
    private(set) var lastError: String?

    // ---------- holding what this phone just changed ----------
    private var truth: [String: LightState] = [:]
    private var expect: [String: (level: Int, until: Date, slider: Bool)] = [:]
    private var settleTask: Task<Void, Never>?
    /// Where the lights have just gone out ("house", a room's id, "d:" and a lamp's id, or "night" for Goodnight):
    /// that page falls dark for a moment
    var lull: String?
    private var lullTask: Task<Void, Never>?
    func lullNow(_ key: String, for seconds: Double = 1.3) {
        lull = key
        lullTask?.cancel()
        lullTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.lull = nil
        }
    }
    private var expectColor: [String: (kelvin: Int?, hex: String?, until: Date)] = [:]
    private var colorSettle: Task<Void, Never>?

    private var socket: URLSessionWebSocketTask?
    private var socketGen = 0
    private var troubleSince: Date?
    private var lastSaved: Data?

    private init() {
        #if DEBUG
        // a test build pointed at a local hub (the simulator rig): CASETA_SEED_URL and CASETA_SEED_TOKEN
        let env = ProcessInfo.processInfo.environment
        if let u = env["CASETA_SEED_URL"], let t = env["CASETA_SEED_TOKEN"] {
            HubStore.setCredentials(url: u, token: t); url = u; token = t
        }
        #endif
    }

    // ================================================================ sign-in
    func signIn(url raw: String, password: String) async throws {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.contains("://") { base = "https://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        guard let u = URL(string: base + "/api/login") else { throw Failure("That doesn't look like an address.") }
        var req = URLRequest(url: u, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = (["password": .string(password)] as JSON).data
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw Failure("Nothing answered at that address. Check it and try again.") }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let body = JSON.parse(data) ?? .null
        guard status == 200, let token = body["token"].string else {
            throw Failure(status == 401 ? "That password didn't work." : body["error"].string ?? "The hub said no (\(status)).")
        }
        HubStore.setCredentials(url: base, token: token)
        self.url = base
        self.token = token
        connect()
    }

    func signOut() {
        HubStore.clear()
        url = nil; token = nil; ready = false
        socket?.cancel(with: .goingAway, reason: nil); socket = nil
        devicesById = [:]; states = [:]; config = .null
        Task { await LiveTimers.endAll() }
        Widgets.reload()
    }

    /// The App Group may have been given a new sign-in (or lost one) while the app was away.
    func refreshCredentials() {
        if HubStore.url != url || HubStore.token != token {
            url = HubStore.url; token = HubStore.token
            if signedIn { connect() }
        }
    }

    // ================================================================ the socket
    func connect() {
        guard let url, let token, var c = URLComponents(string: url) else { return }
        c.scheme = c.scheme == "https" ? "wss" : "ws"
        c.path = "/ws/app"
        c.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let wsURL = c.url else { return }
        socket?.cancel(with: .goingAway, reason: nil)
        socketGen += 1
        let gen = socketGen
        let task = URLSession.shared.webSocketTask(with: wsURL)
        task.maximumMessageSize = 64 * 1024 * 1024
        socket = task
        task.resume()
        receive(task, gen)
        ping(task, gen)
        // a token the hub no longer takes shows up as a socket that never opens: ask once over HTTP to be sure
        Task { [weak self] in
            do { _ = try await self?.request("GET", "/api/snapshot", nil) } catch { }
        }
    }

    /// The app came back to the front: a socket that died while it was away is dialled again at once.
    func wake() {
        refreshCredentials()
        guard signedIn else { return }
        if socket == nil || socket?.state != .running { connect() }
    }

    private func receive(_ task: URLSessionWebSocketTask, _ gen: Int) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, gen == self.socketGen else { return }
                switch result {
                case .success(let msg):
                    let data: Data?
                    switch msg { case .string(let s): data = s.data(using: .utf8); case .data(let d): data = d; @unknown default: data = nil }
                    if let data, let m = JSON.parse(data) { self.apply(m) }
                    self.receive(task, gen)
                case .failure:
                    self.dropped(gen)
                }
            }
        }
    }

    private func ping(_ task: URLSessionWebSocketTask, _ gen: Int) {
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(20))
                guard let self, await self.socketGen == gen else { return }
                task.sendPing { _ in }
            }
        }
    }

    private func dropped(_ gen: Int) {
        socket = nil
        if troubleSince == nil { troubleSince = Date() }
        updateConn()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.socketGen == gen, self.signedIn else { return }
            if UIApplication.shared.applicationState != .background { self.connect() }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10.5))
            self?.updateConn()
        }
    }

    private func updateConn() {
        if agentOnline && socket != nil && troubleSince == nil { conn = .ok; return }
        if !ready { conn = .connecting; return }
        guard let t = troubleSince else { conn = agentOnline ? .ok : .off; return }
        conn = Date().timeIntervalSince(t) < 10 ? .reconnecting : .off
    }

    private func noteConn(_ ok: Bool) {
        if ok { troubleSince = nil } else if troubleSince == nil { troubleSince = Date(); Task { [weak self] in try? await Task.sleep(for: .seconds(10.5)); self?.updateConn() } }
        updateConn()
    }

    // ================================================================ messages
    private func apply(_ m: JSON) {
        switch m["type"].string {
        case "snapshot":
            let inv = m["inventory"]
            let kept = inv["devices"].object.isEmpty && !devicesById.isEmpty
            if !kept {
                setInventory(inv)
                timers = m["timers"].object
                truth = [:]
                var next: [String: LightState] = [:]
                for (id, st) in m["states"].object { next[id] = LightState(st) }
                for (id, st) in next { truth[id] = st }
                for (id, e) in expect where e.until > Date() { next[id] = LightState(level: e.level).with(next[id]) }
                states = next
            }
            agentOnline = m["agent"]["online"].bool ?? false
            agentInfo = m["agent"]["info"]
            activity = m["activity"].array
            sun = m["sun"]; nextRuns = m["next_runs"]
            addState = m["add"]
            config = m["config"]; lastSaved = m["config"].data
            ready = true
            troubleSince = nil
            noteConn(agentOnline)
            publish(model: true)
        case "inventory":
            if m["inventory"]["devices"].object.isEmpty && !devicesById.isEmpty { return }
            setInventory(m["inventory"]); publish(model: true)
        case "state":
            for (id, st) in m["states"].object { heard(id, LightState(st)) }
            publish(model: false)
        case "timers":
            timers = m["timers"].object; publishTimers()
        case "config":
            let d = m["config"].data
            if d == lastSaved { return }
            config = m["config"]; lastSaved = d; publish(model: true)
        case "agent":
            agentOnline = m["online"].bool ?? false
            if !m["info"].isNull { agentInfo = m["info"] }
            noteConn(agentOnline)
        case "activity":
            activity.insert(m["entry"], at: 0)
            if activity.count > 100 { activity.removeLast(activity.count - 100) }
        case "sun":
            sun = m["sun"]; nextRuns = m["next_runs"]
        case "button", "gesture":
            if let d = m["device_id"].string, let b = m["button_number"].int { live["\(d)/\(b)"] = Date() }
        case "add_state":
            addState = m["state"]
        case "add_heard":
            addState["heard"] = m["heard"]
        default: break
        }
    }

    private func setInventory(_ inv: JSON) {
        var ds: [String: Device] = [:]
        for (_, j) in inv["devices"].object { if let d = Device(j) { ds[d.id] = d } }
        devicesById = ds
        rawDevices = inv["devices"].object
        buttons = inv["buttons"].object.values.compactMap { b in
            guard let d = b["device_id"].string, let n = b["button_number"].int else { return nil }
            return RemoteButton(deviceId: d, number: n)
        }
        lutronScenes = inv["scenes"].object.values.compactMap { s in
            guard let id = s["scene_id"].string else { return nil }
            return LutronScene(id: id, name: s["name"].string ?? "Scene")
        }.sorted { $0.name < $1.name }
        var areas: [String: String] = [:]
        for (id, a) in inv["areas"].object { areas[id] = a["name"].string ?? id }
        bridgeAreas = areas
    }

    // One report for one light: the truth, and shown unless this phone is holding the light where it is going.
    private func heard(_ id: String, _ heardState: LightState) {
        truth[id] = heardState
        var st = heardState
        if let c = expectColor[id], c.until > Date() { st.kelvin = c.kelvin; st.hex = c.hex; st.gradient = states[id]?.gradient; st.effect = states[id]?.effect }
        if let e = expect[id], e.until > Date() {
            if !e.slider && reached(id, e.level, st) { expect[id]?.until = min(e.until, Date().addingTimeInterval(0.5)); planSettle() }
            states[id] = LightState(level: states[id]?.level ?? e.level).with(st)
            return
        }
        expect[id] = nil
        guard let was = states[id] else { states[id] = st; return }
        if was == st { return }
        // a color that changed somewhere else (a scene, another phone) fades over; a level lands as it is
        if was.kelvin != st.kelvin || was.hex != st.hex { withAnimation(.easeInOut(duration: 0.35)) { states[id] = st } } else { states[id] = st }
    }

    private func reached(_ id: String, _ level: Int, _ st: LightState) -> Bool {
        let d = devicesById[id]
        if d?.domain == "fan", let s = st.fanSpeed { return s == FanSpeed.at(level).rawValue }
        if d?.domain == "switch" { return (st.level > 0) == (level > 0) }
        return abs(st.level - level) <= 1
    }

    private func planSettle() {
        settleTask?.cancel()
        guard let next = expect.values.map(\.until).min() else { return }
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow) + 0.01))
            guard !Task.isCancelled, let self else { return }
            let now = Date()
            for (id, e) in self.expect where e.until <= now {
                self.expect[id] = nil
                if !e.slider, var t = self.truth[id] {
                    if let c = self.expectColor[id], c.until > now { t.kelvin = c.kelvin; t.hex = c.hex }
                    if self.states[id] != t { self.states[id] = t }
                }
            }
            self.planSettle()
            self.publish(model: false)
        }
    }

    /// This phone is switching these lights: each is shown where it will land now and held there until the bridge
    /// catches up (caseta-data.js expect).
    private func expectLevels(_ levels: [String: Int], fade: Double, slider: Bool = false) {
        let until = Date().addingTimeInterval(slider ? 1.5 : fade + 3)
        for (id, lv) in levels {
            let land = landing(id, lv)
            if !slider, expect[id] == nil, states[id]?.level == land { continue }
            var st = states[id] ?? LightState(level: land)
            st.level = land
            if devicesById[id]?.domain == "fan" { st.fanSpeed = FanSpeed.at(land).rawValue }
            states[id] = st
            expect[id] = (land, until, slider)
        }
        planSettle()
    }

    private func landing(_ id: String, _ level: Int) -> Int {
        guard let d = devicesById[id] else { return level }
        if d.domain == "fan" { return FanSpeed.at(level).level }
        if level > 0 && d.domain == "switch" && !d.isHue && !d.isNanoleaf { return 100 }
        return max(0, min(100, level))
    }

    // ================================================================ talking to the hub
    struct Failure: LocalizedError { let message: String; init(_ m: String) { message = m }; var errorDescription: String? { message } }

    @discardableResult
    func request(_ method: String, _ path: String, _ body: JSON?, timeout: TimeInterval = 15) async throws -> JSON {
        guard let url, let token, let u = URL(string: url + path) else { throw Failure("Signed out") }
        var req = URLRequest(url: u, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if let body { req.httpBody = body.data }
        let (data, resp): (Data, URLResponse)
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw Failure("Can't reach your hub right now.") }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { signOut(); throw Failure("Signed out") }
        let j = JSON.parse(data) ?? .null
        guard (200..<300).contains(status) else {
            let msg = j["error"].string ?? "\(status)"
            if msg.range(of: "agent is offline", options: .caseInsensitive) != nil { throw Failure("Can't reach your home right now. Is the home connector running?") }
            if msg.range(of: "did not answer", options: .caseInsensitive) != nil { throw Failure("Your home did not respond. Try again in a moment.") }
            throw Failure(msg)
        }
        return j
    }

    /// One command, as the web app's run(). A failure is said once, on the screen, and never thrown at it.
    @discardableResult
    func run(_ action: JSON) async -> Bool {
        if conn == .off { lastError = "Your home is offline right now."; Haptics.play("warning"); return false }
        do { try await request("POST", "/api/command", action); return true }
        catch { lastError = error.localizedDescription; Haptics.play("warning"); return false }
    }

    func clearError() { lastError = nil }

    /// Switch lights the way the web app's turn() does: shown at once where they land, then the bridge has its say.
    func turn(_ action: JSON) {
        if let land = landFor(action) { expectLevels(land.levels, fade: land.fade) }
        publish(model: false)
        Task {
            let ok = await run(action)
            if !ok { for (id, _) in expect where !(expect[id]?.slider ?? true) { expect[id]?.until = Date() }; planSettle() }
        }
    }

    private func landFor(_ action: JSON) -> (levels: [String: Int], fade: Double)? {
        let fade = action["fade"].double ?? settings["default_fade"].double ?? 0.5
        switch action["type"].string {
        case "level":
            let target = action["target"]
            let ids = targetDevices(target).filter { id in let d = devicesById[id]; return d?.isLamp == true || d?.domain == "fan" }
            let anyOn = ids.contains { isOn($0) }
            var out: [String: Int] = [:]
            for id in ids {
                switch action["level"] {
                case .string("on"): out[id] = onLevel(id, target.string)
                case .string("off"): out[id] = 0
                case .string("toggle"): out[id] = anyOn ? 0 : onLevel(id, target.string)
                default: if let n = action["level"].int { out[id] = n }
                }
            }
            return (out, fade)
        case "preset":
            guard let p = scenes.first(where: { $0.id == action["preset_id"].string }) else { return nil }
            var out: [String: Int] = [:]
            for (id, v) in p.levels where devicesById[id]?.isLamp == true { out[id] = Scene.levelOf(v) }
            return (out, p.fade ?? fade)
        default: return nil
        }
    }

    func onLevel(_ id: String, _ target: String? = nil) -> Int {
        let base = settings["group_on_level"].int ?? 100
        if settings["roles"][id].string == "task" { return base }
        return sun["curve_level"].int.map { min($0, 100) } ?? base
    }

    // ---------- a finger on a slider: one command in flight per key, the newest value next ----------
    private var inflight: Set<String> = []
    private var latest: [String: JSON] = [:]

    func slide(key: String, _ action: JSON, levels: [String: Int]) {
        expectLevels(levels, fade: 0, slider: true)
        latest[key] = action
        guard !inflight.contains(key) else { return }
        inflight.insert(key)
        Task {
            while let next = latest.removeValue(forKey: key) { _ = await run(next) }
            inflight.remove(key)
        }
    }

    func setLevel(_ id: String, _ level: Int) {
        slide(key: "d:\(id)", ["type": "level", "target": .s("d:\(id)"), "level": .n(level), "fade": 0], levels: [id: level])
    }

    /// A room or the house dragged as one: the lights keep their proportions (CasetaHome.scaleLevels).
    func setLevels(key: String, start: [String: Int], to v: Int) {
        let ref = start.isEmpty ? 0 : Double(start.values.reduce(0, +)) / Double(start.count)
        var out: [String: Int] = [:]
        let vv = Double(max(0, min(100, v)))
        for (id, lv0) in start {
            let lv = Double(max(0, min(100, lv0)))
            var x: Double
            if !(ref > 0) || vv <= 0 { x = vv }
            else if vv <= ref { x = lv * vv / ref }
            else { x = ref >= 100 ? 100 : lv + (100 - lv) * (vv - ref) / (100 - ref) }
            out[id] = vv > 0 ? max(1, min(100, Int(x.rounded()))) : 0
        }
        guard !out.isEmpty else { return }
        slide(key: "levels:\(key)", ["type": "levels", "levels": .object(out.mapValues { .n($0) }), "fade": 0], levels: out)
    }

    func setColor(_ id: String, kelvin: Int? = nil, hex: String? = nil) { setColor([id], kelvin: kelvin, hex: hex) }

    /// Several lamps take a white or a color together. They are all shown in it at once, in one soft step, and held
    /// there while the bridge catches up, so its reports (one lamp at a time, some of them mid fade) do not show.
    func setColor(_ ids: [String], kelvin: Int? = nil, hex: String? = nil) {
        // a white or a color chosen by hand takes the lamp off following the day: it is one or the other
        let following = ids.filter { isFollowing($0) }
        if !following.isEmpty { setFollow(following, false) }
        // choosing a white or a color for a lamp that is off turns it on, so the choice is seen
        for id in ids where !isOn(id) { turn(["type": "level", "target": .s("d:\(id)"), "level": "on"]) }
        showColors(Dictionary(uniqueKeysWithValues: ids.map { ($0, (kelvin, hex)) }), hold: 4)
        for id in ids {
            var a: JSON = ["type": "color", "target": .s("d:\(id)"), "fade": 0]
            if let kelvin { a["kelvin"] = .n(kelvin) }
            if let hex { a["hex"] = .s(hex) }
            let key = "color:\(id)"
            latest[key] = a
            guard !inflight.contains(key) else { continue }
            inflight.insert(key)
            Task {
                while let next = latest.removeValue(forKey: key) { _ = await run(next) }
                inflight.remove(key)
            }
        }
    }

    /// Colors laid along the gradient lights among these lamps; a lamp that shows one color takes the first
    func setGradient(_ ids: [String], _ hexes: [String]) {
        guard hexes.count >= 2 else { return }
        let following = ids.filter { isFollowing($0) }
        if !following.isEmpty { setFollow(following, false) }
        for id in ids where !isOn(id) { turn(["type": "level", "target": .s("d:\(id)"), "level": "on"]) }
        showColors(Dictionary(uniqueKeysWithValues: ids.map { ($0, (nil as Int?, hexes[0] as String?)) }), hold: 4)
        withAnimation(.easeInOut(duration: 0.35)) {
            for id in ids where (dev(id)?.segments ?? 1) > 1 { states[id]?.gradient = hexes; states[id]?.effect = nil }
        }
        for id in ids {
            let key = "color:\(id)"
            latest[key] = ["type": "color", "target": .s("d:\(id)"), "gradient": .list(hexes), "fade": 0]
            guard !inflight.contains(key) else { continue }
            inflight.insert(key)
            Task {
                while let next = latest.removeValue(forKey: key) { _ = await run(next) }
                inflight.remove(key)
            }
        }
    }
    /// One of a lamp's built in moving looks, by the bridge's name; nil ends it
    func setEffect(_ id: String, _ name: String?) {
        Haptics.play("selection")
        if !isOn(id), name != nil { turn(["type": "level", "target": .s("d:\(id)"), "level": "on"]) }
        states[id]?.effect = name
        Task { _ = await run(["type": "color", "target": .s("d:\(id)"), "effect": .s(name ?? "none")]) }
    }

    /// Show these lamps in the colors they are about to take, all in one soft step, and hold them there
    private func showColors(_ colors: [String: (kelvin: Int?, hex: String?)], hold: Double) {
        guard !colors.isEmpty else { return }
        let until = Date().addingTimeInterval(hold)
        withAnimation(.easeInOut(duration: 0.35)) {
            for (id, c) in colors {
                expectColor[id] = (c.kelvin, c.hex, until)
                if var st = states[id] { st.kelvin = c.kelvin; st.hex = c.hex; st.gradient = nil; st.effect = nil; if states[id] != st { states[id] = st } }
            }
        }
        colorSettle?.cancel()
        colorSettle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(hold + 0.05))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                for id in self.expectColor.keys { if let t = self.truth[id], self.expect[id] == nil, self.states[id] != t { self.states[id] = t } }
                self.expectColor = [:]
            }
            self.publish(model: false)
        }
    }

    // ---------- the config ----------
    /// Save the whole config, as the web app does after every change. The hub hands back what it kept.
    /// Saves the whole config and waits for the hub's answer
    @discardableResult
    func saveNow() async -> Bool {
        let body = config
        do {
            let r = try await request("PUT", "/api/config", body)
            if !r["config"].isNull { config = r["config"]; lastSaved = r["config"].data }
            publish(model: true)
            return true
        } catch {
            lastError = "Couldn't save. \(error.localizedDescription)"
            if let d = lastSaved, let j = JSON.parse(d) { config = j }
            return false
        }
    }
    func save() { Task { await saveNow() } }
    /// One line said on the screen, the way a failed command is
    func say(_ msg: String) { lastError = msg }

    func editConfig(_ change: (inout JSON) -> Void) {
        var c = config
        change(&c)
        config = c
        save()
    }

    func history(from: Date, to: Date) async -> JSON? {
        try? await request("GET", "/api/history?from=\(Int(from.timeIntervalSince1970 * 1000))&to=\(Int(to.timeIntervalSince1970 * 1000))", nil)
    }

    // ================================================================ what the screens ask
    var settings: JSON { config["settings"] }
    var homeName: String { settings["home_name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? "Home" }

    private var hidden: Set<String> { Set(settings["hidden_devices"].strings) }

    /// Who is where, worked out once each time the devices or the settings change. Pages ask for these many times
    /// in one drawing, and every light that reports makes them draw again, so none of it is worked out on the way.
    struct Index {
        var named: [String: Device] = [:]
        var devices: [Device] = []
        var controllable: [Device] = []
        var lamps: [Device] = []
        var roomOf: [String: String] = [:]
        var roomNames: [String: String] = [:]
        var byRoom: [String: [Device]] = [:]
        var lightsByRoom: [String: [Device]] = [:]
        var rooms: [Room] = []
        var scenes: [Scene] = []
    }
    @ObservationIgnored private var indexCache: Index?
    private var index: Index {
        // read what it is made from, so a page that uses it is drawn again when they change
        let ds = devicesById, areas = bridgeAreas, st = settings
        if let indexCache { return indexCache }
        var x = Index()
        let hide = Set(st["hidden_devices"].strings)
        let names = st["device_names"]
        let appRooms = st["rooms"].array
        for r in appRooms { if let id = r["id"].string { x.roomNames[id] = r["name"].string ?? "Room" } }
        var owner: [String: String] = [:], standsFor: [String: String] = [:]
        for r in appRooms.reversed() {
            let rid = r["id"].string ?? "none"
            for d in r["device_ids"].strings { owner[d] = rid }
            if let a = r["bridge_area"].string { standsFor[a] = r["id"].string ?? a }
            if let a = r["hue_room"].string { standsFor[a] = r["id"].string ?? a }
        }
        func name(_ rid: String) -> String { x.roomNames[rid] ?? areas[rid] ?? "Elsewhere" }
        for (id, d0) in ds {
            var d = d0
            if let n = names[id].string?.trimmingCharacters(in: .whitespaces), !n.isEmpty { d.name = n }
            x.named[id] = d
            if appRooms.isEmpty { x.roomOf[id] = d.area ?? "none" }
            else if let o = owner[id] { x.roomOf[id] = o }
            else if let a = d.area { x.roomOf[id] = standsFor[a] ?? a }
            else { x.roomOf[id] = "none" }
            if !hide.contains(id) { x.devices.append(d) }
        }
        x.controllable = x.devices.filter { ["light", "switch", "fan", "cover"].contains($0.domain) }
            .map { (name(x.roomOf[$0.id] ?? "none") + $0.name, $0) }.sorted { $0.0 < $1.0 }.map(\.1)
        x.lamps = x.controllable.filter(\.isLamp)
        var out: [Room] = appRooms.compactMap { r in r["id"].string.map { Room(id: $0, name: r["name"].string ?? "Room", photo: r["photo"].string) } }
        var have = Set(out.map(\.id))
        for d in x.controllable {
            let rid = x.roomOf[d.id] ?? "none"
            x.byRoom[rid, default: []].append(d)
            if d.isLamp { x.lightsByRoom[rid, default: []].append(d) }
            if have.insert(rid).inserted { out.append(Room(id: rid, name: rid == "none" ? "Elsewhere" : name(rid))) }
        }
        // the app's own rooms keep the order they were put in; the rest follow by name
        let own = appRooms.count
        x.rooms = Array(out.prefix(own)) + out.dropFirst(own).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        x.scenes = config["presets"].array.compactMap(Scene.init)
        indexCache = x
        return x
    }

    func dev(_ id: String) -> Device? { index.named[id] }

    var devices: [Device] { index.devices }

    var appRooms: [JSON] { settings["rooms"].array }

    /// Which room a device is in: the app room that names it, the app room standing for its bridge room, or the
    /// bridge room itself (caseta-data.js devArea).
    func roomId(of d: Device) -> String { index.roomOf[d.id] ?? d.area ?? "none" }

    func roomName(_ id: String) -> String { index.roomNames[id] ?? bridgeAreas[id] ?? "Elsewhere" }

    var controllable: [Device] { index.controllable }
    var remotes: [Device] { devices.filter { $0.domain == "pico" }.sorted { $0.name < $1.name } }

    /// Every room, in name order: the app's own list, then rooms something is in, then Elsewhere.
    var rooms: [Room] { index.rooms }

    func room(_ id: String) -> Room? { rooms.first { $0.id == id } }

    func roomDevices(_ rid: String) -> [Device] { index.byRoom[rid] ?? [] }
    func roomLights(_ rid: String) -> [Device] { index.lightsByRoom[rid] ?? [] }

    func level(_ id: String) -> Int { states[id]?.level ?? 0 }
    func isOn(_ id: String) -> Bool { states[id]?.isOn ?? false }

    var lamps: [Device] { index.lamps }
    var litLights: [Device] { lamps.filter { level($0.id) > 0 } }
    func mean(_ ids: [String]) -> Int { ids.isEmpty ? 0 : Int((Double(ids.map(level).reduce(0, +)) / Double(ids.count)).rounded()) }
    var houseLevel: Int { mean(litLights.map(\.id)) }
    var houseSummary: String { homeSummary }

    func roomOnCount(_ rid: String) -> Int { roomLights(rid).filter { isOn($0.id) }.count }
    func roomLevel(_ rid: String) -> Int { mean(roomLights(rid).filter { isOn($0.id) }.map(\.id)) }
    func roomSummary(_ rid: String) -> String {
        let ls = roomLights(rid), on = ls.filter { isOn($0.id) }
        if ls.isEmpty { let n = roomDevices(rid).count; return n == 0 ? "Empty" : n == 1 ? "1 device" : "\(n) devices" }
        if on.isEmpty { return "Off" }
        let p = mean(on.map(\.id))
        if ls.count == 1 { return "On · \(p)%" }
        if on.count == ls.count { return "All on · \(p)%" }
        return "\(on.count) of \(ls.count) on · \(p)%"
    }

    func lightKind(_ id: String) -> String? {
        let k = settings["light_kinds"][id].string
        return k == "none" ? nil : k
    }

    // ---------- scenes ----------
    var scenes: [Scene] { index.scenes }
    static let moodOrder = ["bright", "relax", "dinner", "movie", "night"]
    func roomScenes(_ rid: String) -> [Scene] {
        let rank: (Scene) -> Int = { HomeStore.moodOrder.firstIndex(of: $0.mood ?? "") ?? HomeStore.moodOrder.count }
        return scenes.enumerated().filter { $0.element.area == rid }
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
    func sceneShortName(_ p: Scene) -> String {
        guard let a = p.area else { return p.name }
        let prefix = roomName(a) + " · "
        return p.name.hasPrefix(prefix) ? String(p.name.dropFirst(prefix.count)) : p.name
    }
    func levelsMatch(_ lv: [String: JSON]) -> Bool {
        let ids = lv.keys.filter { dev($0) != nil }
        guard !ids.isEmpty, ids.contains(where: { Scene.levelOf(lv[$0]!) > 0 }) else { return false }
        return ids.allSatisfy { id in
            let cur = level(id), want = Scene.levelOf(lv[id]!)
            let d = dev(id)!
            return d.domain == "switch" || d.domain == "fan" ? (cur > 0) == (want > 0) : abs(cur - want) <= 2
        }
    }
    private var lastRun: [String: String] = [:]
    func sceneShowing(_ rid: String) -> String? {
        let fits = roomScenes(rid).filter { levelsMatch($0.levels) }
        guard !fits.isEmpty else { return nil }
        if let l = lastRun[rid], fits.contains(where: { $0.id == l }) { return l }
        let lit = roomLights(rid).filter { isOn($0.id) }.map(\.id)
        return (fits.first { p in lit.allSatisfy { p.levels[$0] != nil } } ?? fits[0]).id
    }
    func runScene(_ p: Scene) {
        if let a = p.area { lastRun[a] = p.id }
        Haptics.play("medium")
        var colors: [String: (kelvin: Int?, hex: String?)] = [:]
        for (id, v) in p.levels where v["kelvin"].int != nil || v["hex"].string != nil { colors[id] = (v["kelvin"].int, v["hex"].string) }
        showColors(colors, hold: (p.fade ?? 0.5) + 4)
        turn(["type": "preset", "preset_id": .s(p.id)])
    }
    func runLutronScene(_ s: LutronScene) {
        Haptics.play("medium")
        Task { await run(["type": "scene", "scene_id": .s(s.id)]) }
    }

    /// A new scene from how the room's lights are now.
    func saveSceneFromNow(name: String, room rid: String?) {
        let ids = rid.map { roomDevices($0).map(\.id) } ?? lamps.map(\.id)
        var levels: [String: JSON] = [:]
        for id in ids {
            guard let d = dev(id) else { continue }
            if d.domain == "fan" { levels[id] = .s(states[id]?.fanSpeed ?? "Off"); continue }
            if d.domain == "cover" { continue }
            let lv = level(id)
            if let st = states[id], (d.ct || d.color), lv > 0 {
                if let hex = st.hex, d.color { levels[id] = ["level": .n(lv), "hex": .s(hex)]; continue }
                if let k = st.kelvin { levels[id] = ["level": .n(lv), "kelvin": .n(k)]; continue }
            }
            levels[id] = .n(lv)
        }
        let p: JSON = ["id": .s(Self.uid()), "name": .s(name), "levels": .object(levels), "area": rid.map { .s($0) } ?? .null, "edited": true]
        editConfig { c in c["presets"] = .array(c["presets"].array + [p]) }
    }

    /// How one device is right now, as a scene keeps it
    func sceneLevelNow(_ id: String) -> JSON? {
        guard let d = dev(id), d.domain != "cover" else { return nil }
        if d.domain == "fan" { return .s(states[id]?.fanSpeed ?? "Off") }
        let lv = level(id)
        if let st = states[id], (d.ct || d.color), lv > 0 {
            if let hex = st.hex, d.color { return ["level": .n(lv), "hex": .s(hex)] }
            if let k = st.kelvin { return ["level": .n(lv), "kelvin": .n(k)] }
        }
        return .n(lv)
    }

    /// Change one scene in place
    func updateScene(_ id: String, _ change: (inout JSON) -> Void) {
        editConfig { c in c["presets"] = .array(c["presets"].array.map { var p = $0; if p["id"].string == id { change(&p); p["edited"] = true }; return p }) }
    }

    /// Set one light's brightness in a scene, keeping the color the scene had for it
    func setSceneLevel(_ id: String, device: String, level: Int) {
        updateScene(id) { p in
            var lv = p["levels"]
            if case .object = lv[device] { var o = lv[device]; o["level"] = .n(level); lv[device] = o } else { lv[device] = .n(level) }
            p["levels"] = lv
        }
    }

    /// Make a scene match how its lights are right now
    func recaptureScene(_ id: String) {
        updateScene(id) { p in
            var lv = p["levels"]
            for k in lv.object.keys { if let now = sceneLevelNow(k) { lv[k] = now } }
            p["levels"] = lv
        }
    }

    func renameScene(_ id: String, _ name: String) {
        editConfig { c in c["presets"] = .array(c["presets"].array.map { var p = $0; if p["id"].string == id { p["name"] = .s(name); p["edited"] = true }; return p }) }
    }

    func deleteScene(_ id: String) {
        editConfig { c in
            c["presets"] = .array(c["presets"].array.filter { $0["id"].string != id })
            c["favorites"] = .list(c["favorites"].strings.filter { $0 != "p:\(id)" })
        }
    }

    // ---------- pins ----------
    var favorites: [String] { config["favorites"].strings }
    func isPinned(_ key: String) -> Bool { favorites.contains(key) }
    func togglePin(_ key: String) {
        Haptics.play("medium")
        editConfig { c in
            var f = c["favorites"].strings
            if let i = f.firstIndex(of: key) { f.remove(at: i) } else { f.append(key) }
            c["favorites"] = .list(Array(f.prefix(24)))
        }
    }

    // ---------- the whole house ----------
    var powerOnAll: Bool { (settings["power_on"].string ?? "restore") == "all" }
    var houseOnLabel: String { !litLights.isEmpty || powerOnAll ? "All on" : "Lights back on" }
    func allOff() { Haptics.thunk(); lullNow("house"); turn(["type": "level", "target": "h:all", "level": "off"]) }
    func allOn() {
        Haptics.play("medium")
        if !litLights.isEmpty || powerOnAll { turn(["type": "level", "target": "h:all", "level": "on"]) }
        else { turn(["type": "restore", "target": "h:all"]) }
    }
    var houseLevelTargets: [String] { litLights.isEmpty ? lamps.map(\.id) : litLights.map(\.id) }
    func goodnight() {
        Haptics.thunk()
        lullNow("night", for: 2.4)
        turn(["type": "level", "target": "h:all", "level": "off"])
        for d in controllable {
            if d.domain == "cover" { Task { await run(["type": "lower", "target": .s("d:\(d.id)")]) } }
            if d.domain == "fan" { Task { await run(["type": "fan", "target": .s("d:\(d.id)"), "speed": "Off"]) } }
        }
    }

    func toggleRoom(_ rid: String) {
        let off = roomOnCount(rid) > 0
        if off { Haptics.thunk(); lullNow(rid) } else { Haptics.play("medium") }
        turn(["type": "level", "target": .s("a:\(rid)"), "level": off ? "off" : "on"])
    }
    func roomPower(_ rid: String, on: Bool) {
        if !on { Haptics.thunk(); lullNow(rid) } else { Haptics.play("medium") }
        turn(["type": "level", "target": .s("a:\(rid)"), "level": on ? "on" : "off"])
    }
    func toggleLight(_ id: String) {
        Haptics.play("light")
        guard let d = dev(id) else { return }
        if d.domain == "fan" { setFan(id, isOn(id) ? .off : .medium); return }
        if d.domain == "cover" { Task { await run(["type": level(id) > 0 ? "lower" : "raise", "target": .s("d:\(id)")]) }; return }
        if isOn(id) && d.isLamp { Haptics.play("medium"); lullNow("d:\(id)") }
        turn(["type": "level", "target": .s("d:\(id)"), "level": isOn(id) ? "off" : "on"])
    }
    func setFan(_ id: String, _ s: FanSpeed) {
        Haptics.play("selection")
        if var st = states[id] { st.fanSpeed = s.rawValue; st.level = s.level; states[id] = st }
        expect[id] = (s.level, Date().addingTimeInterval(4), false); planSettle()
        Task { await run(["type": "fan", "target": .s("d:\(id)"), "speed": .s(s.rawValue)]) }
    }
    func shade(_ id: String, _ op: String) {
        Haptics.play("light")
        Task { await run(["type": .s(op), "target": .s("d:\(id)")]) }
    }

    // ---------- timers ----------
    /// The running sleep timer on a target, if any: when it ends
    func timerEnds(_ target: String) -> Date? {
        guard let t = timers[target], let e = t["ends_at"].double else { return nil }
        return Date(timeIntervalSince1970: e < 1e12 ? e : e / 1000)
    }
    func timerOn(device id: String) -> Date? {
        for (k, v) in timers {
            guard let e = v["ends_at"].double else { continue }
            let targets: JSON = k.contains("|") ? .list(k.components(separatedBy: "|")) : .s(k)
            if targetDevices(targets).contains(id) { return Date(timeIntervalSince1970: e < 1e12 ? e : e / 1000) }
        }
        return nil
    }
    var runningTimers: [(key: String, name: String, ends: Date)] {
        timers.compactMap { k, v in
            guard let e = v["ends_at"].double else { return nil }
            let ends = Date(timeIntervalSince1970: e < 1e12 ? e : e / 1000)
            guard ends > Date() else { return nil }
            let t: JSON = k.contains("|") ? .list(k.components(separatedBy: "|")) : .s(k)
            return (k, targetName(t), ends)
        }.sorted { $0.ends < $1.ends }
    }
    func startTimer(_ target: String, minutes: Int) {
        Haptics.play("success")
        Task { await run(["type": "timer", "target": .s(target), "minutes": .n(minutes)]) }
    }
    func cancelTimer(_ target: String) {
        Haptics.play("light")
        let t: JSON = target.contains("|") ? .list(target.components(separatedBy: "|")) : .s(target)
        Task { await run(["type": "cancel_timer", "target": t]) }
    }

    // ---------- targets ----------
    func targetDevices(_ t: JSON) -> [String] {
        if case .array(let a) = t { return Array(Set(a.flatMap(targetDevices))) }
        guard let s = t.string, s.count >= 2 else { return [] }
        let k = s.prefix(1), id = String(s.dropFirst(2))
        switch (k, s) {
        case (_, "h:all"): return lamps.map(\.id)
        case (_, "h:shades"): return controllable.filter { $0.domain == "cover" }.map(\.id)
        case (_, "h:fans"): return controllable.filter { $0.domain == "fan" }.map(\.id)
        case ("d", _): return dev(id) != nil ? [id] : []
        case ("a", _): return controllable.filter { roomId(of: $0) == id && $0.domain != "cover" }.map(\.id)
        case ("g", _): return config["groups"].array.first { $0["id"].string == id }?["device_ids"].strings.filter { dev($0) != nil } ?? []
        default: return []
        }
    }

    func targetName(_ t: JSON) -> String {
        if case .array(let a) = t {
            let names = a.map(targetName)
            return names.count > 3 ? "\(names.prefix(2).joined(separator: ", ")) and \(names.count - 2) more" : names.joined(separator: ", ")
        }
        guard let s = t.string else { return "nothing" }
        if s == "h:all" { return "the house" }
        if s == "h:shades" { return "the shades" }
        if s == "h:fans" { return "the fans" }
        let k = s.prefix(1), id = String(s.dropFirst(2))
        switch k {
        case "d": return dev(id)?.name ?? "a light that's gone"
        case "a": return id == "none" ? "lights with no room" : Words.the(roomName(id))
        case "g": return config["groups"].array.first { $0["id"].string == id }?["name"].string ?? "a light set that's gone"
        case "p": return scenes.first { $0.id == id }?.name ?? "a scene that's gone"
        case "s": return lutronScenes.first { $0.id == id }?.name ?? "a scene that's gone"
        default: return s
        }
    }

    // ---------- remotes and routines ----------
    func buttons(of remote: String) -> [Int] {
        let d = dev(remote)
        return Pico.order(d?.type ?? "", buttons.filter { $0.deviceId == remote }.map(\.number))
    }
    var bindings: [PicoBinding] { config["bindings"].array.compactMap { j in j["id"].string.map { PicoBinding(id: $0, raw: j) } } }
    func binding(_ remote: String, _ button: Int, _ gesture: String) -> PicoBinding? {
        bindings.first { b in b.deviceId == remote && b.button == button && b.gesture == gesture }
            ?? (gesture == "hold" ? bindings.first { b in b.deviceId == remote && b.button == button && b.gesture == "hold_start" } : nil)
    }
    /// `actions` nil puts the button back to what the Lutron app set; an empty list makes it do nothing.
    /// `night`, when given, is what it does in the night hours instead.
    func setBinding(remote: String, button: Int, gesture: String, actions: [JSON]?, night: [JSON]? = nil) {
        editConfig { c in
            var list = c["bindings"].array.filter { b in
                !(b["device_id"].string == remote && b["button_number"].int == button &&
                  (b["gesture"].string == gesture || (gesture == "hold" && ["hold_start", "hold_end"].contains(b["gesture"].string ?? ""))))
            }
            if let actions, actions.isEmpty {
                list.append(["id": .s(Self.uid()), "device_id": .s(remote), "button_number": .n(button), "gesture": .s(gesture), "actions": .array([]), "enabled": true])
            } else if let actions {
                let t = actions[0]["type"].string
                if gesture == "hold", t == "raise" || t == "lower" {
                    // dimming while the key is held: start on the press, stop on the release
                    list.append(["id": .s(Self.uid()), "device_id": .s(remote), "button_number": .n(button), "gesture": "hold_start", "actions": .array(actions), "enabled": true])
                    list.append(["id": .s(Self.uid()), "device_id": .s(remote), "button_number": .n(button), "gesture": "hold_end", "actions": [["type": "stop", "target": actions[0]["target"]]], "enabled": true])
                } else {
                    var b: JSON = ["id": .s(Self.uid()), "device_id": .s(remote), "button_number": .n(button), "gesture": .s(gesture), "actions": .array(actions), "enabled": true]
                    if let night { b["night"] = ["actions": .array(night)] }
                    list.append(b)
                }
            }
            c["bindings"] = .array(list)
        }
    }

    var routines: [Routine] { config["schedules"].array.compactMap { j in j["id"].string.map { Routine(id: $0, raw: j) } } }
    func updateRoutine(_ id: String, _ change: @escaping (inout JSON) -> Void) {
        editConfig { c in c["schedules"] = .array(c["schedules"].array.map { var r = $0; if r["id"].string == id { change(&r) }; return r }) }
    }
    func addRoutine(_ r: JSON) { editConfig { c in c["schedules"] = .array(c["schedules"].array + [r]) } }
    func deleteRoutine(_ id: String) { editConfig { c in c["schedules"] = .array(c["schedules"].array.filter { $0["id"].string != id }) } }
    func nextRun(_ id: String) -> Date? {
        let v = nextRuns[id]
        if let s = v.string { return ISO8601DateFormatter().date(from: s) ?? Self.isoFrac.date(from: s) }
        if let n = v.double { return Date(timeIntervalSince1970: n < 1e12 ? n : n / 1000) }
        return nil
    }
    static let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()

    static func uid() -> String { String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased() }

    // ---------- settings ----------
    func setSetting(_ key: String, _ v: JSON) { editConfig { c in var s = c["settings"]; s[key] = v; c["settings"] = s } }
    func renameDevice(_ id: String, _ name: String) {
        editConfig { c in
            var s = c["settings"]; var names = s["device_names"]
            let n = name.trimmingCharacters(in: .whitespaces)
            names[id] = n.isEmpty || n == devicesById[id]?.name ? .null : .s(String(n.prefix(40)))
            if case .null = names { names = .object([:]) }
            s["device_names"] = names; c["settings"] = s
        }
    }
    func roomPhotoURL(_ rid: String) -> URL? {
        guard let r = appRooms.first(where: { $0["id"].string == rid }), let photo = r["photo"].string, let url, let token else { return nil }
        var c = URLComponents(string: url + "/api/roomphoto/" + rid)
        c?.queryItems = [URLQueryItem(name: "token", value: token), URLQueryItem(name: "v", value: photo)]
        return c?.url
    }

    // ================================================================ the widgets, Siri and the Live Activities
    private var publishTask: Task<Void, Never>?
    private var lastModel: Data?
    private func publish(model: Bool) {
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, !Task.isCancelled, self.ready else { return }
            var h = HubStore.house
            h.on = self.litLights.count; h.level = self.houseLevel
            h.levels = Dictionary(uniqueKeysWithValues: self.lamps.map { ($0.id, self.level($0.id)) })
            h.tints = Dictionary(uniqueKeysWithValues: self.lamps.map { ($0.id, self.tintHex($0.id)) })
            h.at = Date()
            HubStore.house = h
            let rooms: [JSON] = self.rooms.map { r in ["id": .s(r.id), "name": .s(r.name), "lights": .list(self.roomLights(r.id).map(\.id))] }
            let lights: [JSON] = self.lamps.map { d in ["id": .s(d.id), "name": .s(d.name), "roomName": .s(self.roomName(self.roomId(of: d)))] }
            var scenes: [JSON] = self.scenes.map { p in ["key": .s("p:\(p.id)"), "name": .s(p.name), "roomName": p.area.map { .s(self.roomName($0)) } ?? .null] }
            scenes += self.lutronScenes.map { s in ["key": .s("s:\(s.id)"), "name": .s(s.name)] }
            let m: JSON = ["home": .s(self.homeName), "rooms": .array(rooms), "lights": .array(lights), "scenes": .array(scenes), "pins": .list(self.favorites)]
            let data = m.data
            if data != self.lastModel, HubStore.setModel(data) { CasetaShortcuts.updateAppShortcutParameters() }
            self.lastModel = data
            Widgets.reload()
        }
        if model { publishTimers() }
    }

    private func publishTimers() {
        let items = runningTimers.map { LiveTimers.Item(key: $0.key, title: $0.name.prefix(1).uppercased() + $0.name.dropFirst(), route: "routines", endsAt: $0.ends) }
        Task { await LiveTimers.sync(items) }
    }
}

private extension LightState {
    /// this phone's level, with the bridge's color
    func with(_ other: LightState?) -> LightState {
        guard let o = other else { return self }
        var s = o; s.level = level
        return s
    }
}

enum Widgets {
    private static var pending = false
    static func reload() {
        if pending { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            pending = false
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

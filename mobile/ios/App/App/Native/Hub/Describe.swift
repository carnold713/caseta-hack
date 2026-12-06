import Foundation

/// What a list of actions does, in words (caseta-data.js describe): "Turns the Kitchen on, then runs the Relax scene".
extension HomeStore {
    func describe(_ actions: [JSON]) -> String {
        guard !actions.isEmpty else { return "" }
        func dur(_ s: Double) -> String { s >= 60 ? "\(Int((s / 60).rounded())) min" : "\(Int(s)) \(Int(s) == 1 ? "second" : "seconds")" }
        func fanName(_ s: String) -> String { ["Off": "off", "Low": "low", "Medium": "medium", "MediumHigh": "medium-high", "High": "high"][s] ?? s }
        let parts: [String] = actions.map { a in
            let t = a["target"].isNull ? "" : targetName(a["target"])
            let shade = targetDevices(a["target"]).allSatisfy { dev($0)?.domain == "cover" } && !targetDevices(a["target"]).isEmpty
            let fade = a["fade"].double ?? 0
            switch a["type"].string ?? "" {
            case "level":
                switch a["level"] {
                case .string("toggle"): return "Turns \(t) on or off"
                case .string("on"): return "Turns \(t) on"
                case .string("off"), .number(0): return fade >= 5 ? "Fades \(t) off over \(dur(fade))" : "Turns \(t) off"
                default:
                    let l = a["level"].int ?? 0
                    return fade >= 5 ? "Fades \(t) to \(l)% over \(dur(fade))" : "Sets \(t) to \(l)%"
                }
            case "restore": return "Puts \(t) back the way it was"
            case "step": return (a["delta"].int ?? 0) > 0 ? "Makes \(t) a little brighter" : "Makes \(t) a little dimmer"
            case "cycle": return "Steps \(t) through " + a["levels"].array.compactMap(\.int).map { $0 == 0 ? "off" : "\($0)%" }.joined(separator: ", ")
            case "raise": return shade ? "Opens \(t)" : "Brightens \(t) while holding"
            case "lower": return shade ? "Closes \(t)" : "Dims \(t) while holding"
            case "stop": return "Stops \(t)"
            case "cap": return "Lowers \(t) to \(a["level"].int ?? 0)% where it is brighter"
            case "cycle_presets":
                let n = a["preset_ids"].array.count
                return "Steps\(a["dir"].int == -1 ? " backwards" : "") through \(n) scenes"
            case "fan":
                let fans = t == "the fans" ? "" : " fan"
                return a["speed"].string == "Off" ? "Turns \(t)\(fans) off" : "Sets \(t)\(fans) to \(fanName(a["speed"].string ?? ""))"
            case "scene": return "Runs the \(targetName(.s("s:" + (a["scene_id"].string ?? "")))) scene"
            case "preset": return "Runs the \(targetName(.s("p:" + (a["preset_id"].string ?? "")))) scene"
            case "timer": return "Turns \(t) \((a["level"].int ?? 0) > 0 ? "to \(a["level"].int!)%" : "off") after \(a["minutes"].int ?? 0) min"
            case "cancel_timer": return "Cancels the timer on \(t)"
            case "color":
                if a["follow"].bool == true { return "Sets \(t) to follow the day" }
                if let k = a["kelvin"].int { return "Sets \(t) to \(k)K white" }
                return "Sets \(t) to a colour"
            case "screen_sync":
                switch a["op"].string { case "on": return "Switches the PC screen on"; case "off": return "Switches the PC screen off"; default: return "Switches the PC screen on or off" }
            case "delay":
                let ms = a["ms"].int ?? 0
                return "waits " + (ms >= 1000 ? "\(Double(ms) / 1000) s" : "\(ms) ms")
            default: return a["type"].string ?? ""
            }
        }
        var kept: [String] = []
        for p in parts where kept.last != p { kept.append(p) }
        let joined = kept.enumerated().map { i, x in i == 0 ? x : x.prefix(1).lowercased() + x.dropFirst() }.joined(separator: ", then ")
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    /// When a routine runs, in words: "7:00 am", "Sunset", "30 min after sunset"
    func whenText(_ at: JSON) -> String {
        let off = at["offset_min"].int ?? 0
        switch at["type"].string {
        case "sunrise", "sunset":
            let name = at["type"].string == "sunrise" ? "sunrise" : "sunset"
            if off == 0 { return name.prefix(1).uppercased() + name.dropFirst() }
            return "\(abs(off)) min \(off < 0 ? "before" : "after") \(name)"
        default:
            return Self.clock(at["time"].string ?? "00:00")
        }
    }

    static func clock(_ hm: String) -> String {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return hm }
        let h = p[0], m = p[1]
        return "\(h % 12 == 0 ? 12 : h % 12)\(m > 0 ? ":" + String(format: "%02d", m) : "") \(h >= 12 ? "pm" : "am")"
    }

    static func daysText(_ days: [Int]) -> String {
        let set = Set(days)
        if set.count == 7 { return "Every day" }
        if set == [1, 2, 3, 4, 5] { return "Weekdays" }
        if set == [0, 6] { return "Weekends" }
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return days.sorted { ($0 + 6) % 7 < ($1 + 6) % 7 }.map { names[$0] }.joined(separator: ", ")
    }

    /// One line of the activity log
    func activityText(_ e: JSON) -> (icon: String, title: String, sub: String?) {
        switch e["kind"].string {
        case "pico":
            let name = dev(e["device_id"].string ?? "")?.name ?? "A remote"
            let type = dev(e["device_id"].string ?? "")?.type ?? ""
            let key = Pico.label(type, e["button_number"].int ?? 0)
            let g = Pico.gestures.first { $0.0 == e["gesture"].string }?.1 ?? "Press"
            return ("av.remote", "\(name): \(key)", e["bound"].bool == false ? "\(g) · nothing set" : g)
        case "agent":
            return e["online"].bool == true ? ("checkmark.circle", "Home connector back", nil) : ("exclamationmark.triangle", "Home connector offline", nil)
        case "schedule", "routine":
            let name = e["name"].string ?? routines.first { $0.id == e["id"].string }?.name ?? "A routine"
            return ("clock", "\(name) ran", e["ok"].bool == false ? (e["error"].string ?? "It couldn't finish") : nil)
        case "command", "app":
            return ("iphone", e["text"].string ?? (e["action"].isNull ? "A change from the app" : describe([e["action"]])), nil)
        default:
            return ("circle", e["text"].string ?? e["kind"].string?.capitalized ?? "Something happened", nil)
        }
    }
}

import Foundation

/// What a list of actions does, in words (caseta-data.js describe): "Turns the Kitchen on, then runs the Relax scene".
extension HomeStore {
    func describe(_ actions: [JSON]) -> String {
        guard !actions.isEmpty else { return "Does nothing" }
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
                case .string("off"), .number(0): return fade >= 5 ? "Fades \(t) off over \(Words.duration(seconds: fade))" : "Turns \(t) off"
                default:
                    let l = a["level"].int ?? 0
                    return fade >= 5 ? "Fades \(t) to \(l)% over \(Words.duration(seconds: fade))" : "Sets \(t) to \(l)%"
                }
            case "restore": return "Puts \(t) back the way it was"
            case "step": return (a["delta"].int ?? 0) > 0 ? "Makes \(t) a little brighter" : "Makes \(t) a little dimmer"
            case "cycle": return "Steps \(t) through " + a["levels"].array.compactMap(\.int).map { $0 == 0 ? "off" : "\($0)%" }.joined(separator: ", ")
            case "raise": return shade ? "Opens \(t)" : "Brightens \(t) while held"
            case "lower": return shade ? "Closes \(t)" : "Dims \(t) while held"
            case "stop": return "Stops \(t)"
            case "cap": return "Lowers \(t) to \(a["level"].int ?? 0)% if it's brighter"
            case "cycle_presets":
                let n = a["preset_ids"].array.count
                return "Steps\(a["dir"].int == -1 ? " back" : "") through \(n) scenes"
            case "fan":
                return a["speed"].string == "Off" ? "Turns \(t) off" : "Sets \(t) to \(fanName(a["speed"].string ?? ""))"
            case "scene", "preset":
                let name = targetName(.s((a["type"].string == "scene" ? "s:" + (a["scene_id"].string ?? "") : "p:" + (a["preset_id"].string ?? ""))))
                if name.hasPrefix("a scene") { return "Sets \(name)" }
                return name.lowercased().hasSuffix("scene") ? "Sets \(name)" : "Sets the \(name) scene"
            case "timer": return "Turns \(t) \((a["level"].int ?? 0) > 0 ? "to \(a["level"].int!)%" : "off") after \(Words.duration(seconds: Double(a["minutes"].int ?? 0) * 60))"
            case "cancel_timer": return "Cancels the timer on \(t)"
            case "color":
                let at = a["level"].int.map { " at \($0)%" } ?? ""
                if a["follow"].bool == true { return "Sets \(t) to follow the day" + at }
                if let k = a["kelvin"].int { return "Sets \(t) to \(Whites.name(k).map { $0.lowercased() } ?? Looks.kelvin(k)) white" + at }
                if let h = a["hex"].string { return "Sets \(t) to \(LampColors.name(h).lowercased())" + at }
                if a["gradient"].array.count > 1 { return "Sets \(t) to a gradient" }
                if let e = a["effect"].string { return "Plays \(Looks.effectName(e)) on \(t)" }
                return "Sets \(t) to a color"
            case "screen_sync":
                switch a["op"].string { case "on": return "Turns the PC screen on"; case "off": return "Turns the PC screen off"; default: return "Turns the PC screen on or off" }
            case "delay":
                return "waits " + Words.duration(seconds: Double(a["ms"].int ?? 0) / 1000)
            default: return "Does something this app can't show"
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
            return "\(Words.duration(seconds: Double(abs(off)) * 60)) \(off < 0 ? "before" : "after") \(name)"
        default:
            return Self.clock(at["time"].string ?? "00:00")
        }
    }

    /// The clock time a routine's "when" comes to today, where the home knows its sun
    func whenToday(_ at: JSON) -> Date? {
        let hm: String?
        switch at["type"].string {
        case "sunrise": hm = sun["sunrise"].string
        case "sunset": hm = sun["sunset"].string
        default: hm = at["time"].string
        }
        guard let m = DayPhase.minutes(hm) else { return nil }
        let total = m + (at["type"].string == "time" ? 0 : (at["offset_min"].int ?? 0))
        return Calendar.current.date(byAdding: .minute, value: total, to: Calendar.current.startOfDay(for: Date()))
    }

    static func clock(_ hm: String) -> String {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return hm }
        let h = p[0], m = p[1]
        return "\(h % 12 == 0 ? 12 : h % 12):\(String(format: "%02d", m)) \(h >= 12 ? "pm" : "am")"
    }
    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return clock(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))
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
    func activityText(_ e: JSON) -> (icon: String, title: String, sub: String?, kind: String) {
        switch e["kind"].string {
        case "pico":
            let d = dev(e["device_id"].string ?? "")
            let name = d?.name ?? "A remote"
            let key = Pico.label(d?.type ?? "", e["button_number"].int ?? 0)
            let how = ["double": "pressed twice", "hold": "held", "hold_start": "held"][e["gesture"].string ?? ""] ?? "pressed"
            if e["bound"].bool == false { return ("av.remote", "\(name): \(key) \(how)", "Nothing set", "remotes") }
            if !e["actions"].array.isEmpty { return ("av.remote", "\(name) \(Words.past(describe(e["actions"].array)))", nil, "remotes") }
            return ("av.remote", "\(name): \(key) \(how)", nil, "remotes")
        case "agent":
            return e["online"].bool == true ? ("checkmark.circle", "Home connector is back", nil, "app") : ("exclamationmark.triangle", "Home connector went offline", nil, "app")
        case "schedule", "routine":
            let name = e["name"].string ?? routines.first { $0.id == e["id"].string }?.name ?? "A routine"
            if e["ok"].bool == false { return ("clock.badge.exclamationmark", "\(name) couldn't finish", e["error"].string ?? "Some lights didn't answer", "routines") }
            if e["skipped"].bool == true { return ("clock", "\(name) skipped", nil, "routines") }
            let did = routines.first { $0.id == e["id"].string }.map { Words.past(describe($0.actions)) }
            return ("clock", did.map { "\(name) ran · \($0)" } ?? "\(name) ran", nil, "routines")
        case "command", "app":
            if let t = e["text"].string { return ("iphone", t, nil, "app") }
            return ("iphone", e["action"].isNull ? "Something changed" : "You \(Words.past(describe([e["action"]])))", nil, "app")
        default:
            return ("circle", e["text"].string ?? "Something changed", nil, "app")
        }
    }
}

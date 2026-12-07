import SwiftUI
import WidgetKit
import AppIntents

/// The iPhone's widgets, Control Center controls and the sleep timer's Live Activity. They talk to the hub directly
/// (HubClient) with the sign-in the app handed over, and name rooms and scenes from the home the app last described.
@main
struct CasetaWidgets: WidgetBundle {
    var body: some Widget {
        HouseWidget()
        RoomsWidget()
        ScenesWidget()
        AllOffControl()
        RoomControl()
        SceneControl()
        TimerLiveActivity()
    }
}

// ---------- the look ----------
enum Look {
    static let background = Color(red: 15 / 255, green: 17 / 255, blue: 23 / 255)
    /// the app's blue, lightened so it reads on the dark card
    static let amber = Color(red: 77 / 255, green: 141 / 255, blue: 255 / 255)
    /// the fill of whatever is on, as in the app
    static let lit = Color(red: 5 / 255, green: 96 / 255, blue: 253 / 255)
    static let tile = Color.white.opacity(0.08)
}

func openURL(_ route: String) -> URL { URL(string: "caseta://open/\(route)")! }

// ---------- what every widget draws from ----------
struct HomeEntry: TimelineEntry {
    let date: Date
    let signedIn: Bool
    let home: String
    let house: House
    let rooms: [HomeModel.Room]
    let scenes: [HomeModel.Scene]

    static func now(_ house: House) -> HomeEntry {
        let m = HubStore.model
        let pins = Set(m?.pins ?? [])
        // starred rooms first, as on the app's Home
        let rooms = (m?.rooms ?? []).enumerated().sorted { a, b in
            let pa = pins.contains("a:\(a.element.id)"), pb = pins.contains("a:\(b.element.id)")
            return pa != pb ? pa : a.offset < b.offset
        }.map(\.element)
        return HomeEntry(date: Date(), signedIn: HubStore.signedIn, home: m?.home.flatMap { $0.isEmpty ? nil : $0 } ?? "Home",
                         house: house, rooms: rooms, scenes: m?.scenes ?? [])
    }

    static let sample = HomeEntry(
        date: Date(), signedIn: true, home: "Home",
        house: House(on: 3, level: 60, levels: ["1": 60], at: Date()),
        rooms: [], scenes: [])
}

struct HomeProvider: TimelineProvider {
    func placeholder(in context: Context) -> HomeEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (HomeEntry) -> Void) {
        completion(HomeEntry.now(HubStore.house))
    }

    /// Asks the hub as it redraws, and again every 15 minutes; between those the app and the buttons redraw it.
    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry>) -> Void) {
        Task {
            let house = await HubClient.fetchHouse() ?? HubStore.house
            completion(Timeline(entries: [HomeEntry.now(house)], policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
}

struct SignedOutView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "lightbulb").foregroundStyle(Look.amber)
            Text("Open Caseta to sign in").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// ---------- the house: "3 on · 60%" and All off ----------
struct HouseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "house", provider: HomeProvider()) { entry in
            HouseView(entry: entry)
                .containerBackground(Look.background, for: .widget)
                .widgetURL(openURL("home"))
        }
        .configurationDisplayName("House")
        .description("How many lights are on, and All off.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct HouseView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: HomeEntry

    var body: some View {
        let h = entry.house
        switch family {
        case .accessoryInline:
            Label(entry.signedIn ? h.summary : "Caseta", systemImage: h.on > 0 ? "lightbulb.fill" : "lightbulb")
        case .accessoryCircular:
            Button(intent: AllOffIntent()) {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: "power").font(.caption)
                        Text("\(h.on)").font(.title3.bold())
                    }
                }
            }
            .buttonStyle(.plain)
            .widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label(entry.home, systemImage: "lightbulb.fill").font(.caption).widgetAccentable()
                Text(h.on == 0 ? "All off" : "\(h.on) on").font(.headline)
                if h.on > 0 { Text("\(h.level)% average").font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            if !entry.signedIn { SignedOutView() } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.home).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(h.on == 0 ? "All off" : "\(h.on) on").font(.title.bold()).foregroundStyle(.white)
                    Text(h.on == 0 ? "Nothing's on" : "\(h.level)% average").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Button(intent: AllOffIntent()) {
                        Label("All off", systemImage: "power").font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .frame(height: 34)
                    .background {
                        Capsule().fill(mode == .fullColor ? (h.on > 0 ? Look.lit : Look.tile) : Color.white.opacity(h.on > 0 ? 0.3 : 0.08))
                            .widgetAccentable(h.on > 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }
}

// ---------- rooms: a tap turns one on, or off ----------
struct RoomsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "rooms", provider: HomeProvider()) { entry in
            GridView(entry: entry, kind: .rooms)
                .containerBackground(Look.background, for: .widget)
                .widgetURL(openURL("rooms"))
        }
        .configurationDisplayName("Rooms")
        .description("Your rooms, starred ones first. Tap one to turn it on or off.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// ---------- scenes: a tap sets one ----------
struct ScenesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "scenes", provider: HomeProvider()) { entry in
            GridView(entry: entry, kind: .scenes)
                .containerBackground(Look.background, for: .widget)
                .widgetURL(openURL("scenes"))
        }
        .configurationDisplayName("Scenes")
        .description("Tap a scene to set it.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct GridView: View {
    enum Kind { case rooms, scenes }
    @Environment(\.widgetFamily) var family
    let entry: HomeEntry
    let kind: Kind

    private var capacity: Int { family == .systemLarge ? 10 : 4 }
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        if !entry.signedIn { SignedOutView() } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(kind == .rooms ? "Rooms" : "Scenes").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    if kind == .rooms { Text(entry.house.summary).font(.caption).foregroundStyle(.secondary) }
                }
                LazyVGrid(columns: columns, spacing: 8) {
                    switch kind {
                    case .rooms:
                        ForEach(entry.rooms.prefix(capacity), id: \.id) { room in
                            let on = entry.house.roomIsOn(room)
                            Button(intent: ToggleRoomIntent(room: RoomEntity(room))) {
                                Tile(title: room.name, icon: on ? "lightbulb.fill" : "lightbulb", lit: on, tint: entry.house.roomTint(room))
                            }
                            .buttonStyle(.plain)
                        }
                    case .scenes:
                        ForEach(entry.scenes.prefix(capacity), id: \.key) { scene in
                            Button(intent: RunSceneIntent(scene: SceneEntity(scene))) {
                                Tile(title: scene.name, icon: "sparkles", lit: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if (kind == .rooms ? entry.rooms.isEmpty : entry.scenes.isEmpty) {
                    Text("Open Caseta once to fill this in.").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct Tile: View {
    @Environment(\.widgetRenderingMode) private var mode
    let title: String
    let icon: String
    let lit: Bool
    /// the color the room's lights are giving off
    var tint: (r: Double, g: Double, b: Double)? = nil

    var body: some View {
        let color = tint.map { Color(red: $0.r, green: $0.g, blue: $0.b) }
        let ink: Color = mode == .fullColor && lit && tint.map(LightTint.isPale) == true ? Look.background : .white
        // Tinted and clear widgets draw every color as white at its own opacity, so a solid fill under dark text
        // comes out as a blank white pill. The text stays white, and what is on is told by a stronger fill.
        let full = mode == .fullColor
        HStack(spacing: 6) {
            Image(systemName: icon).font(.footnote).foregroundStyle(lit || !full ? ink : Look.amber)
            Text(title).font(.footnote.weight(.medium)).lineLimit(1).foregroundStyle(ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(full ? (lit ? (color ?? Look.lit) : Look.tile) : Color.white.opacity(lit ? 0.3 : 0.08))
                .widgetAccentable(lit)
        }
    }
}

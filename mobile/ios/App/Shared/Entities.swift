import AppIntents

/// Rooms and scenes as Siri, Shortcuts and the widgets name them, read from the home the page last described
/// (HubStore.model). The page refreshes it every time the app is open.

struct RoomEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Room"
    static var defaultQuery = RoomQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    var target: String { "a:\(id)" }

    init(id: String, name: String) { self.id = id; self.name = name }
    init(_ room: HomeModel.Room) { self.init(id: room.id, name: room.name) }
}

struct RoomQuery: EntityStringQuery {
    private var all: [RoomEntity] { (HubStore.model?.rooms ?? []).map(RoomEntity.init) }

    func entities(for identifiers: [RoomEntity.ID]) async throws -> [RoomEntity] { all.filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [RoomEntity] { all.filter { $0.name.localizedCaseInsensitiveContains(string) } }
    func suggestedEntities() async throws -> [RoomEntity] { all }
}

struct SceneEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Scene"
    static var defaultQuery = SceneQuery()

    /// "p:<id>" for the app's own scenes, "s:<id>" for Lutron's
    var id: String
    var name: String
    var subtitle: String

    var displayRepresentation: DisplayRepresentation {
        subtitle.isEmpty ? DisplayRepresentation(title: "\(name)") : DisplayRepresentation(title: "\(name)", subtitle: "\(subtitle)")
    }

    init(id: String, name: String, subtitle: String = "") { self.id = id; self.name = name; self.subtitle = subtitle }
    init(_ scene: HomeModel.Scene) { self.init(id: scene.key, name: scene.name, subtitle: scene.roomName ?? "") }
}

struct SceneQuery: EntityStringQuery {
    private var all: [SceneEntity] { (HubStore.model?.scenes ?? []).map(SceneEntity.init) }

    func entities(for identifiers: [SceneEntity.ID]) async throws -> [SceneEntity] { all.filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [SceneEntity] { all.filter { $0.name.localizedCaseInsensitiveContains(string) } }
    func suggestedEntities() async throws -> [SceneEntity] { all }
}

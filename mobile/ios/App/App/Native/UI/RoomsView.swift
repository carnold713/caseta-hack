import SwiftUI

/// A room opened on its own page (from a link or a widget): the same controls as on Home.
struct RoomView: View {
    @Environment(HomeStore.self) private var home
    let roomId: String

    var body: some View {
        let on = home.roomOnCount(roomId) > 0
        ScrollView {
            RoomPane(roomId: roomId)
                .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 40)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .pushedSheet(home.roomName(roomId))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                PlaceMenu(place: roomId, toolbar: true).tint(.white)
                if !home.roomLights(roomId).isEmpty {
                    Button { home.toggleRoom(roomId) } label: { Image(systemName: on ? "power.circle.fill" : "power") }
                        .accessibilityLabel(on ? "Turn off" : "Turn on").tint(.white)
                }
            }
        }
    }
}

struct SceneMenu: View {
    @Environment(HomeStore.self) private var home
    let scene: Scene
    var body: some View {
        Button("Set it", systemImage: "play") { home.runScene(scene) }
        Button("Delete", systemImage: "trash", role: .destructive) { home.deleteScene(scene.id) }
    }
}

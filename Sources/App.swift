import SwiftUI

@main
struct SyncthingBarApp: App {
    @StateObject private var client = SyncthingClient()

    var body: some Scene {
        MenuBarExtra {
            StatusView(client: client)
        } label: {
            Image(systemName: client.statusIcon)
        }
        .menuBarExtraStyle(.window)
    }
}

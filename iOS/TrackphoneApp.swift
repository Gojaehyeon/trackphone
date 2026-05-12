import SwiftUI

@main
struct TrackphoneApp: App {
    @StateObject private var session = ClientSession()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .onAppear { session.start() }
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

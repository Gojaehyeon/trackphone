import SwiftUI

@main
struct TrackphoneApp: App {
    @StateObject private var session = ClientSession()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .onAppear { session.start() }
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .onChange(of: scenePhase) { phase in
                    if phase == .active { session.reconnectIfNeeded() }
                }
        }
    }
}

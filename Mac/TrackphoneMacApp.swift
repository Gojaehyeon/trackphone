import SwiftUI

@main
struct TrackphoneMacApp: App {
    @StateObject private var coordinator = Coordinator()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(coordinator)
                .frame(minWidth: 420, minHeight: 320)
                .onAppear { coordinator.start() }
        }
        .windowResizability(.contentSize)
    }
}

import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject var session: ClientSession

    var body: some View {
        if session.isConnected {
            TrackpadScreen()
        } else {
            DiscoveryScreen()
        }
    }
}

struct DiscoveryScreen: View {
    @EnvironmentObject var session: ClientSession

    var body: some View {
        ZStack {
            LinearGradient(colors: [.black, .indigo.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 24) {
                Image(systemName: "rectangle.and.hand.point.up.left.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.white)
                    .padding(.top, 64)

                Text("Trackphone")
                    .font(.largeTitle).bold()
                    .foregroundStyle(.white)

                Text(session.status)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                List {
                    Section {
                        ForEach(session.discovered) { host in
                            Button {
                                session.connect(to: host)
                            } label: {
                                HStack {
                                    Image(systemName: "desktopcomputer")
                                    VStack(alignment: .leading) {
                                        Text(host.name).bold()
                                        Text("Tap to connect")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    } header: {
                        Text("Available Macs")
                    } footer: {
                        Text("Both devices must be on the same Wi-Fi network.")
                    }
                }
                .scrollContentBackground(.hidden)
                .background(.clear)
            }
        }
    }
}

struct TrackpadScreen: View {
    @EnvironmentObject var session: ClientSession

    var body: some View {
        ZStack(alignment: .top) {
            Color(white: 0.06).ignoresSafeArea()

            TrackpadRepresentable { surface, touches in
                session.sendTouches(surface: surface, touches: touches)
            }
            .ignoresSafeArea()

            HStack {
                Button {
                    session.disconnect()
                } label: {
                    Label("Disconnect", systemImage: "xmark.circle.fill")
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .foregroundStyle(.white)
                Spacer()
                if let host = session.connectedHost {
                    HStack(spacing: 6) {
                        Circle().fill(.green).frame(width: 8, height: 8)
                        Text(host.name)
                            .font(.caption).bold()
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .foregroundStyle(.white)
                }
            }
            .padding()
        }
        .defersSystemGestures(on: .bottom)
        .persistentSystemOverlays(.hidden)
    }
}

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var coordinator: Coordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "rectangle.and.hand.point.up.left")
                    .font(.system(size: 32))
                Text("Trackphone")
                    .font(.title)
                    .bold()
                Spacer()
                StatusDot(connected: coordinator.connected)
            }

            GroupBox("Permissions") {
                HStack {
                    Image(systemName: coordinator.hasAccessibility ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(coordinator.hasAccessibility ? .green : .orange)
                    Text(coordinator.hasAccessibility
                         ? "Accessibility granted"
                         : "Accessibility permission required to inject input")
                    Spacer()
                    if !coordinator.hasAccessibility {
                        Button("Open Settings") { coordinator.openAccessibilitySettings() }
                    }
                }
                .padding(8)
            }

            GroupBox("Status") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(coordinator.status)
                    if coordinator.connected {
                        Text("Client: \(coordinator.clientName.isEmpty ? "iPhone" : coordinator.clientName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(coordinator.packetsPerSecond) packets/s")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Quick Guide") {
                VStack(alignment: .leading, spacing: 4) {
                    Label("1 finger drag — move cursor", systemImage: "1.circle")
                    Label("1 finger tap — left click", systemImage: "hand.tap")
                    Label("2 finger tap — right click", systemImage: "2.circle")
                    Label("2 finger drag — scroll", systemImage: "arrow.up.and.down")
                    Label("2 finger pinch — zoom", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                    Label("3 finger swipe — Mission Control / Spaces", systemImage: "rectangle.3.group")
                    Label("3 finger tap — Look Up", systemImage: "3.circle")
                }
                .font(.caption)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer()
        }
        .padding(20)
    }
}

struct StatusDot: View {
    let connected: Bool
    var body: some View {
        Circle()
            .fill(connected ? .green : .gray)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(.secondary.opacity(0.3), lineWidth: 1))
    }
}

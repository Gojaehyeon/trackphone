import Foundation
import AppKit
import Combine

@MainActor
final class Coordinator: ObservableObject {
    @Published var status: String = "Idle"
    @Published var clientName: String = ""
    @Published var connected: Bool = false
    @Published var hasAccessibility: Bool = false
    @Published var packetsPerSecond: Int = 0

    private let receiver = TouchReceiver()
    private let engine = GestureEngine()

    private let counterLock = NSLock()
    private var packetCounter = 0
    private var pendingConnect = false
    private var counterTimer: Timer?

    func start() {
        refreshAccessibility()
        startCounterTimer()
        EventInjector.resyncCursor()

        receiver.onPacket = { [weak self] packet in
            guard let self else { return }
            self.engine.process(packet: packet)
            self.counterLock.lock()
            self.packetCounter += 1
            let needConnect = !self.pendingConnect
            self.pendingConnect = true
            self.counterLock.unlock()
            if needConnect {
                Task { @MainActor in
                    if !self.connected {
                        self.connected = true
                        self.status = "Connected"
                    }
                }
            }
        }
        receiver.onControl = { [weak self] message in
            switch message {
            case .mouseDown(let button):
                EventInjector.mouseDown(button: button == .left ? .left : .right)
                return
            case .mouseUp(let button):
                EventInjector.mouseUp(button: button == .left ? .left : .right)
                return
            default:
                break
            }
            Task { @MainActor in
                switch message {
                case .hello(let name):
                    self?.clientName = name
                    self?.connected = true
                    self?.status = "Connected — \(name)"
                case .bye:
                    self?.connected = false
                    self?.clientName = ""
                    self?.status = "Disconnected"
                default:
                    break
                }
            }
        }

        do {
            let name = "Trackphone — \(hostName())"
            let port = try receiver.start(preferredPort: NetworkConfig.defaultPort, serviceName: name)
            status = "Listening on \(port). Waiting for iPhone…"
        } catch {
            status = "Failed to start: \(error.localizedDescription)"
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func refreshAccessibility() {
        hasAccessibility = AXIsProcessTrusted()
    }

    private func startCounterTimer() {
        counterTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.counterLock.lock()
                let count = self.packetCounter
                self.packetCounter = 0
                self.counterLock.unlock()
                self.packetsPerSecond = count
                self.refreshAccessibility()
            }
        }
    }

    private func hostName() -> String {
        Host.current().localizedName ?? "Mac"
    }
}

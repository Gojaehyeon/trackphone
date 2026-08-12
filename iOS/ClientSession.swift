import Foundation
import Combine
import UIKit

@MainActor
final class ClientSession: ObservableObject {
    @Published var discovered: [DiscoveredHost] = []
    @Published var connectedHost: DiscoveredHost?
    @Published var status: String = "Searching for Mac…"

    private let browser = BonjourBrowser()
    private let sender = TouchSender()
    private var seq: UInt32 = 0

    var isConnected: Bool { connectedHost != nil }

    func start() {
        browser.onChange = { [weak self] hosts in
            Task { @MainActor in
                self?.discovered = hosts
                if hosts.isEmpty {
                    self?.status = "Searching for Mac…"
                } else if self?.connectedHost == nil {
                    self?.status = "\(hosts.count) Mac\(hosts.count > 1 ? "s" : "") found — tap to connect"
                }
            }
        }
        browser.start()
        UIApplication.shared.isIdleTimerDisabled = true
    }

    func connect(to host: DiscoveredHost) {
        sender.connect(to: host.endpoint) { [weak self] ok in
            Task { @MainActor in
                if ok {
                    self?.connectedHost = host
                    self?.status = "Connected to \(host.name)"
                    self?.sender.sendControl(.hello(name: UIDevice.current.name))
                } else {
                    self?.status = "Connection failed"
                }
            }
        }
    }

    /// iOS invalidates the UDP socket while backgrounded, so reconnect to the same host.
    func reconnectIfNeeded() {
        guard let host = connectedHost else { return }
        sender.disconnect()
        connect(to: host)
    }


    func disconnect() {
        sender.sendControl(.bye)
        sender.disconnect()
        connectedHost = nil
        status = "Disconnected"
    }

    func sendMouseDown(_ button: MouseButton) {
        sender.sendControl(.mouseDown(button: button))
    }

    func sendMouseUp(_ button: MouseButton) {
        sender.sendControl(.mouseUp(button: button))
    }

    func sendTouches(surface: CGSize, touches: [TouchSample]) {
        seq &+= 1
        let packet = TouchPacket(
            seq: seq,
            ts: Date().timeIntervalSince1970,
            surfaceWidth: Float(surface.width),
            surfaceHeight: Float(surface.height),
            touches: touches
        )
        sender.send(packet)
    }
}

import Foundation
import Network

final class TouchSender {
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "trackphone.sender")

    func connect(to endpoint: NWEndpoint, completion: @escaping (Bool) -> Void) {
        let conn = NWConnection(to: endpoint, using: .udp)
        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                completion(true)
            case .failed:
                completion(false)
            default:
                break
            }
        }
        conn.start(queue: queue)
        connection = conn
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
    }

    func send(_ packet: TouchPacket) {
        guard let conn = connection else { return }
        let data = packet.encoded()
        conn.send(content: data, completion: .idempotent)
    }

    func sendControl(_ message: ControlMessage) {
        guard let conn = connection else { return }
        guard let data = try? JSONEncoder().encode(message) else { return }
        conn.send(content: data, completion: .idempotent)
    }
}

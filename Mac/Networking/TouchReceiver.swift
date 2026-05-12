import Foundation
import Network

/// Single NWListener that both publishes the Bonjour service and receives UDP touch packets.
final class TouchReceiver {
    var onPacket: ((TouchPacket) -> Void)?
    var onControl: ((ControlMessage) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "trackphone.receiver")
    private var connections: [NWConnection] = []

    func start(preferredPort: UInt16, serviceName: String) throws -> UInt16 {
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: preferredPort)!)
        listener.service = NWListener.Service(name: serviceName, type: NetworkConfig.serviceType)
        listener.serviceRegistrationUpdateHandler = { change in
            NSLog("Bonjour: \(change)")
        }
        listener.stateUpdateHandler = { state in
            NSLog("Listener state: \(state)")
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.accept(conn)
        }
        listener.start(queue: queue)
        self.listener = listener
        return preferredPort
    }

    private func accept(_ conn: NWConnection) {
        connections.append(conn)
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let conn else { return }
            switch state {
            case .ready:
                self?.receiveLoop(conn)
            case .failed, .cancelled:
                self?.connections.removeAll { $0 === conn }
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    private func receiveLoop(_ conn: NWConnection) {
        conn.receiveMessage { [weak self, weak conn] data, _, _, error in
            guard let self, let conn else { return }
            if let data, !data.isEmpty {
                self.dispatch(data)
            }
            if error == nil {
                self.receiveLoop(conn)
            }
        }
    }

    private func dispatch(_ data: Data) {
        guard data.first == UInt8(ascii: "{") else { return }
        if let packet = TouchPacket.decode(data) {
            onPacket?(packet)
            return
        }
        if let control = try? JSONDecoder().decode(ControlMessage.self, from: data) {
            onControl?(control)
        }
    }
}

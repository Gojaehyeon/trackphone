import Foundation

enum TouchPhase: UInt8, Codable {
    case began = 1
    case moved = 2
    case stationary = 3
    case ended = 4
    case cancelled = 5
}

struct TouchSample: Codable {
    var id: UInt32
    var x: Float
    var y: Float
    var force: Float
    var majorRadius: Float
    var phase: TouchPhase
}

struct TouchPacket: Codable {
    static let magic: UInt32 = 0x54504B54
    static let version: UInt8 = 1

    var seq: UInt32
    var ts: Double
    var surfaceWidth: Float
    var surfaceHeight: Float
    var touches: [TouchSample]
}

enum MouseButton: String, Codable {
    case left, right
}

enum ControlMessage: Codable {
    case hello(name: String)
    case bye
    case ping
    case pong
    case mouseDown(button: MouseButton)
    case mouseUp(button: MouseButton)
}

extension TouchPacket {
    func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func decode(_ data: Data) -> TouchPacket? {
        try? JSONDecoder().decode(TouchPacket.self, from: data)
    }
}

enum NetworkConfig {
    static let serviceType = "_trackphone._udp"
    static let serviceDomain = "local."
    static let defaultPort: UInt16 = 51234
}

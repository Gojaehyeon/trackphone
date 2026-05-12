import Foundation
import Network

struct DiscoveredHost: Identifiable, Equatable {
    let id: String
    let name: String
    let endpoint: NWEndpoint

    static func == (lhs: DiscoveredHost, rhs: DiscoveredHost) -> Bool { lhs.id == rhs.id }
}

final class BonjourBrowser {
    var onChange: (([DiscoveredHost]) -> Void)?

    private var browser: NWBrowser?
    private let queue = DispatchQueue(label: "trackphone.browser")

    func start() {
        let descriptor = NWBrowser.Descriptor.bonjour(type: NetworkConfig.serviceType, domain: NetworkConfig.serviceDomain)
        let browser = NWBrowser(for: descriptor, using: .udp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let hosts: [DiscoveredHost] = results.compactMap { result in
                guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                return DiscoveredHost(id: name, name: name, endpoint: result.endpoint)
            }
            self?.onChange?(hosts)
        }
        browser.stateUpdateHandler = { state in
            NSLog("Browser state: \(state)")
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}

import Foundation
import Network

class PortMonitor: ObservableObject {
    @Published var checkInterval: Double = 2.0
    @Published var portNum: UInt16 = 3000
    @Published var portStatusCode: String = "UNKNOWN"
    
    var timer: Timer?
    
    func startMonitoring() {
        timer = Timer.scheduledTimer(withTimeInterval: self.checkInterval, repeats: true) { _ in
            self.checkPortStatus(port: self.portNum)
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    func checkPortStatus(port: UInt16) {
        let host = NWEndpoint.Host("127.0.0.1")
        let connection = NWConnection(host: host, port: NWEndpoint.Port(rawValue: port)!, using: .tcp)

        connection.stateUpdateHandler = { newState in
            switch newState {
            case .ready:
                DispatchQueue.main.async {
                    self.portStatusCode = "RUNNING"
                }
            default:
                DispatchQueue.main.async {
                    self.portStatusCode = "IDLE"
                }
            }
        }

        connection.start(queue: .global())
    }

}

import Darwin
import XCTest
@testable import port_pulse

final class ListenerScannerTests: XCTestCase {
    func testFindsAnIPv4ListenerUntilItCloses() throws {
        let server = try Listener(family: AF_INET)
        XCTAssertTrue(try XCTUnwrap(ListenerScanner.listeningPorts()).contains(server.port))
        server.close()
        XCTAssertFalse(try XCTUnwrap(ListenerScanner.listeningPorts()).contains(server.port))
    }

    // Vite and other dev servers may listen on ::1 only, which connecting to 127.0.0.1 misses.
    func testFindsAnIPv6OnlyListener() throws {
        let server = try Listener(family: AF_INET6)
        defer { server.close() }
        XCTAssertTrue(try XCTUnwrap(ListenerScanner.listeningPorts()).contains(server.port))
    }

    func testIgnoresASocketThatIsBoundButNotListening() throws {
        let socket = try Listener(family: AF_INET, listens: false)
        defer { socket.close() }
        XCTAssertFalse(try XCTUnwrap(ListenerScanner.listeningPorts()).contains(socket.port))
    }
}

/// A loopback TCP socket on a port the system picks.
private final class Listener {
    let port: UInt16
    private let descriptor: Int32

    init(family: Int32, listens: Bool = true) throws {
        let descriptor = socket(family, SOCK_STREAM, 0)
        self.descriptor = descriptor
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var storage = sockaddr_storage()
        var length = socklen_t(family == AF_INET ? MemoryLayout<sockaddr_in>.size : MemoryLayout<sockaddr_in6>.size)
        let result = withUnsafeMutablePointer(to: &storage) { pointer -> Int32 in
            if family == AF_INET {
                pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    $0.pointee.sin_len = UInt8(length)
                    $0.pointee.sin_family = sa_family_t(AF_INET)
                    $0.pointee.sin_addr.s_addr = inet_addr("127.0.0.1")
                }
            } else {
                pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    $0.pointee.sin6_len = UInt8(length)
                    $0.pointee.sin6_family = sa_family_t(AF_INET6)
                    $0.pointee.sin6_addr = in6addr_loopback
                }
            }
            return pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                guard bind(descriptor, address, length) == 0 else { return -1 }
                guard !listens || listen(descriptor, 1) == 0 else { return -1 }
                return getsockname(descriptor, address, &length)
            }
        }
        guard result == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        port = withUnsafePointer(to: &storage) { pointer in
            pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt16(bigEndian: $0.pointee.sin_port) }
        }
    }

    func close() { Darwin.close(descriptor) }
}

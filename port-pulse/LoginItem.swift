import Foundation
import ServiceManagement

/// Whether Port Pulse opens at login. macOS keeps the answer, and it can change in System Settings at any time.
struct LoginItemService {
    enum Status { case off, on, needsApproval }

    /// Why the switch cannot be used, if it cannot.
    var unavailable: String?
    let status: () -> Status
    let register: () throws -> Void
    let unregister: () throws -> Void
    let openSettings: () -> Void
}

extension LoginItemService {
    static var live: LoginItemService {
        #if DEBUG
        if ScenarioDriver.isRunning { return LoginItemDemo().service }
        // Not even connected to macOS, so that a build from Xcode or a test never becomes a login item.
        return LoginItemService(unavailable: "Not available in Debug builds.", status: { .off }, register: {}, unregister: {}, openSettings: {})
        #else
        return LoginItemService(
            unavailable: isTranslocated(Bundle.main.bundlePath) ? "Move Port Pulse to Applications first." : nil,
            status: { Status(SMAppService.mainApp.status) },
            register: { try SMAppService.mainApp.register() },
            unregister: { try SMAppService.mainApp.unregister() },
            openSettings: { SMAppService.openSystemSettingsLoginItems() }
        )
        #endif
    }

    /// macOS runs a downloaded app from a random read-only folder until it is moved. That folder is gone at the next login.
    static func isTranslocated(_ bundlePath: String) -> Bool {
        bundlePath.contains("/AppTranslocation/")
    }
}

extension LoginItemService.Status {
    init(_ status: SMAppService.Status) {
        self = switch status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        // macOS says "not found" for an app that was never registered.
        case .notRegistered, .notFound: .off
        @unknown default: .off
        }
    }
}

@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var status = LoginItemService.Status.off
    @Published private(set) var error: String?
    private let service: LoginItemService

    var unavailable: String? { service.unavailable }

    init(service: LoginItemService) {
        self.service = service
    }

    func menuWillOpen() {
        error = nil
        refresh()
    }

    func setOn(_ isOn: Bool) {
        guard unavailable == nil else { return }
        var reason: String?
        do {
            try isOn ? service.register() : service.unregister()
        } catch {
            reason = error.localizedDescription
        }
        refresh()
        // Only the status counts. macOS also throws when the user still has to approve it, or when it was off already.
        error = (status != .off) == isOn ? nil : "macOS did not change this. \(reason ?? "")"
    }

    func openSettings() { service.openSettings() }

    private func refresh() {
        status = unavailable == nil ? service.status() : .off
    }
}

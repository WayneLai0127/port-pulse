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
        #endif
        return LoginItemService(
            unavailable: unavailable(bundlePath: Bundle.main.bundlePath),
            status: {
                switch SMAppService.mainApp.status {
                case .enabled: .on
                case .requiresApproval: .needsApproval
                // macOS says "not found" for an app that was never registered.
                case .notRegistered, .notFound: .off
                @unknown default: .off
                }
            },
            register: { try SMAppService.mainApp.register() },
            unregister: {
                do {
                    try SMAppService.mainApp.unregister()
                } catch let error as NSError where error.code == kSMErrorJobNotFound {
                    // Already gone.
                }
            },
            openSettings: { SMAppService.openSystemSettingsLoginItems() }
        )
    }

    static func unavailable(bundlePath: String) -> String? {
        #if DEBUG
        return "Not available in Debug builds."
        #else
        return isTranslocated(bundlePath) ? "Move Port Pulse to Applications first." : nil
        #endif
    }

    /// macOS runs a downloaded app from a random read-only folder until it is moved. That folder is gone at the next login.
    static func isTranslocated(_ bundlePath: String) -> Bool {
        bundlePath.contains("/AppTranslocation/")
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
        error = nil
        do {
            try isOn ? service.register() : service.unregister()
            refresh()
        } catch {
            refresh()
            // Registering can fail only because the user still has to approve it, which the status says better.
            if (status != .off) != isOn { self.error = "macOS did not change this: \(error.localizedDescription)" }
        }
    }

    func openSettings() { service.openSettings() }

    private func refresh() {
        status = unavailable == nil ? service.status() : .off
    }
}

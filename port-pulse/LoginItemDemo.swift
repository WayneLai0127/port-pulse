#if DEBUG
import Foundation

/// Stands in for macOS during a scenario, because a recording must not change the login items of the Mac it runs on.
/// Turning it on works the first time, needs approval the second time, and fails the third time.
final class LoginItemDemo {
    private var status = LoginItemService.Status.off
    private var attempts = 0

    var service: LoginItemService {
        log("login item is simulated in this recording, macOS is not asked")
        return LoginItemService(
            status: { self.status },
            register: {
                self.attempts += 1
                switch self.attempts {
                case 1: self.status = .on
                case 2: self.status = .needsApproval
                default:
                    self.log("simulated login item: error")
                    throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "simulated error."])
                }
                self.log("simulated login item: \(self.status)")
            },
            unregister: {
                self.status = .off
                self.log("simulated login item: off")
            },
            openSettings: { self.log("simulated login item: would open System Settings") }
        )
    }

    private func log(_ text: String) {
        print(text)
        fflush(stdout)
    }
}
#endif

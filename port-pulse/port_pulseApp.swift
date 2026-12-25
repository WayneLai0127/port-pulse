import SwiftUI

@main
struct port_pulseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(delegate.monitor)
        }
    }
}

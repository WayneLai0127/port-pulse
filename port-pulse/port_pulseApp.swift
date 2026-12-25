import SwiftUI

@main
struct port_pulseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(delegate.monitor)
                .onReceive(delegate.monitor.$checkInterval) { newInterval in
                    delegate.monitor.timer?.invalidate()
                    delegate.monitor.startMonitoring()
                }
        }
    }
}

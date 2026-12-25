import SwiftUI

@main
struct port_pulseApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        // The app lives in the menu bar and has no window. An app needs a scene, and this one also
        // brings the Edit menu, whose shortcuts make copy and paste work in the port field.
        Settings { EmptyView() }
            .commands { CommandGroup(replacing: .appSettings) {} }
    }
}

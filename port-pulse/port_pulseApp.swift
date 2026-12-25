import SwiftUI

@main
struct port_pulseApp: App {
    // Create a state object for PortMonitor
    @StateObject private var monitor = PortMonitor()
    
    var body: some Scene {
        // Inject the PortMonitor into the environment
        WindowGroup {
            ContentView()
                .environmentObject(monitor)
                .onReceive(monitor.$checkInterval) { newInterval in
                    monitor.timer?.invalidate()
                    monitor.startMonitoring()
                }
        }

        MenuBarExtra() {
                VStack {
                    Form {
                        Section {
                            TextField("", text: Binding(
                                get: { "\(monitor.portNum)" },
                                set: { newValue in
                                    if let newPortNum = UInt16(newValue) {
                                        monitor.portNum = newPortNum
                                    }
                                }
                            )).padding(.all)
                        } header: {
                            Text("target port:")
                        }
                        Section {
                            TextField("", text: Binding(
                                get: { "\(monitor.checkInterval)" },
                                set: { newValue in
                                    if let newCheckInterval = Double(newValue) {
                                        monitor.checkInterval = newCheckInterval
                                    }
                                }
                            )).padding(.all)
                        } header: {
                            Text("check interval:")
                        }
                    }
                }
        } label: {
            let colors: [String: NSColor] = ["UNKNOWN":.red, "IDLE":.gray, "RUNNING":.green]
            let colorCode = monitor.portStatusCode
            let iconColor = colors[colorCode] ?? .red
            let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .light)
                .applying(.init(paletteColors: [iconColor]))
            let image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)
            let updateImage = image?.withSymbolConfiguration(configuration)
            Image(nsImage: updateImage!)
            Text("\(String(monitor.portNum))").font(.system(size: 3))
        }
        .menuBarExtraStyle(.window)
    }
}

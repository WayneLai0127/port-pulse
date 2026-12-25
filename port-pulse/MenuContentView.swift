import SwiftUI

struct MenuContentView: View {
    @ObservedObject var monitor: PortMonitor

    var body: some View {
        Form {
            Section {
                TextField("", text: Binding(
                    get: { "\(monitor.portNum)" },
                    set: { newValue in
                        if let newPortNum = UInt16(newValue) {
                            monitor.portNum = newPortNum
                        }
                    }
                ))
                .accessibilityIdentifier("port")
                .padding(.all)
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
                ))
                .accessibilityIdentifier("interval")
                .padding(.all)
            } header: {
                Text("check interval:")
            }
        }
        .frame(width: 260)
        .padding(.vertical)
    }
}

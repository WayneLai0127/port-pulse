import SwiftUI

struct MenuContentView: View {
    @ObservedObject var monitor: PortMonitor
    @State private var port: String
    @State private var interval: String
    @State private var isPortValid = true
    @State private var isIntervalValid = true

    init(monitor: PortMonitor) {
        self.monitor = monitor
        _port = State(initialValue: String(monitor.port))
        _interval = State(initialValue: monitor.interval.formatted(.number.grouping(.never)))
    }

    var body: some View {
        Form {
            Section {
                TextField("", text: $port)
                    .accessibilityIdentifier("port")
                    .onChange(of: port) { isPortValid = monitor.setPort(port) }
                hint("Enter a port from 1 to 65535.", isShown: !isPortValid)
            } header: {
                Text("target port:")
            }
            Section {
                TextField("", text: $interval)
                    .accessibilityIdentifier("interval")
                    .onChange(of: interval) { isIntervalValid = monitor.setInterval(interval) }
                hint("Enter 1 to 3600 seconds.", isShown: !isIntervalValid)
            } header: {
                Text("check interval:")
            }
        }
        .frame(width: 228)
        .padding()
    }

    private func hint(_ text: String, isShown: Bool) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.red)
            .opacity(isShown ? 1 : 0)
            .accessibilityHidden(!isShown)
    }
}

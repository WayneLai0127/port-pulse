import SwiftUI

struct MenuContentView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: PortMonitor
    @ObservedObject var portEntry: PortEntry
    let stop: StopController
    let list: PortListController
    let loginItem: LoginItem
    @FocusState private var isEditingPort: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            status
            PortHoldersView(settings: settings, monitor: monitor, stop: stop)
            Divider()
            PortListView(settings: settings, monitor: monitor, stop: stop, list: list)
            Divider()
            portField
            Picker("Check every", selection: $settings.interval) {
                ForEach(AppSettings.intervals, id: \.self) { seconds in
                    Text(Duration.seconds(seconds).formatted(.units(width: .wide))).tag(seconds)
                }
            }
            .accessibilityIdentifier("interval")
            Toggle("Show port in menu bar", isOn: $settings.showsPort)
                .accessibilityIdentifier("showsPort")
            LoginItemView(loginItem: loginItem)
            Divider()
            Button("Quit Port Pulse") { NSApp.terminate(nil) }
                .accessibilityIdentifier("quit")
        }
        .padding()
        .frame(width: 300)
    }

    private var status: some View {
        HStack(spacing: 10) {
            if let status = monitor.status {
                Image(systemName: status.symbolName)
                    .foregroundStyle(Color(nsColor: status.color))
                    .imageScale(.large)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Port \(settings.port)").font(.headline).monospacedDigit()
                Text(monitor.status?.text ?? "Checking…").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var portHint: String { "Enter a port from 1 to 65535. Still checking \(settings.port)." }

    private var portField: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Port") {
                TextField("Port", text: $portEntry.text)
                    .labelsHidden()
                    .monospacedDigit()
                    .frame(width: 80)
                    .focused($isEditingPort)
                    .onSubmit(portEntry.commit)
                    .onChange(of: isEditingPort) { if !isEditingPort { portEntry.commit() } }
                    .accessibilityIdentifier("port")
                    .onChange(of: portEntry.isInvalid) {
                        if portEntry.isInvalid { AccessibilityNotification.Announcement(portHint).post() }
                    }
            }
            if portEntry.isInvalid {
                Text(verbatim: portHint)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

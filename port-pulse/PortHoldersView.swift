import SwiftUI

/// Who uses the port, and a way to stop it.
struct PortHoldersView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: PortMonitor
    @ObservedObject var stop: StopController

    var body: some View {
        // Nothing at all when there is nothing to say, so that the menu has no gap.
        if !monitor.holders.isEmpty || stop.message != nil { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Positions, not pids, name the buttons, so that a recording script can find them.
            ForEach(Array(monitor.holders.enumerated()), id: \.element.id) { index, holder in
                row(holder, index: index)
            }
            if let message = stop.message {
                Text(verbatim: message)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("stopMessage")
            }
        }
        .onChange(of: stop.message) {
            if let message = stop.message { AccessibilityNotification.Announcement(message).post() }
        }
    }

    @ViewBuilder
    private func row(_ holder: PortHolder, index: Int) -> some View {
        let process = holder.process
        if let confirmation = stop.confirmation, confirmation.process.isSame(as: process) {
            confirm(confirmation)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: process.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text(verbatim: details(of: holder)).font(.caption).foregroundStyle(.secondary)
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            let uptime = Uptime.seconds(since: process.startTime, now: context.date)
                            let isPinned = settings.pinnedPorts.contains(settings.port)
                            UptimeText(seconds: uptime, isStale: Uptime.isStale(uptime, process: process, port: settings.port, isPinned: isPinned))
                        }
                    }
                    Spacer()
                    button(for: process, index: index)
                }
                if let folder = process.shownFolder {
                    Text(verbatim: folder)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
                if let reason = StopRule.reason(against: process, port: settings.port) {
                    Text(reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .help(process.path ?? process.name)
        }
    }

    @ViewBuilder
    private func button(for process: RunningProcess, index: Int) -> some View {
        if let stopping = stop.stopping, stopping.isSame(as: process) {
            if stop.canForceQuit {
                Button("Force Quit…") { stop.ask(toStop: process, with: .kill) }
                    .accessibilityIdentifier("forceQuit-\(index)")
            }
        } else if StopRule.reason(against: process, port: settings.port) == nil {
            Button("Stop…") { stop.ask(toStop: process, with: .terminate) }
                .accessibilityLabel("Stop \(process.name)…")
                .accessibilityIdentifier("stop-\(index)")
        }
    }

    // Inside the menu, because an alert would close it. Neither button reacts to Return.
    private func confirm(_ confirmation: StopController.Confirmation) -> some View {
        let process = confirmation.process, isForced = confirmation.signal == .kill
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(isForced ? "Force quit" : "Stop") \(process.name) (pid \(String(process.pid)))?").fontWeight(.medium)
            Text(verbatim: process.path ?? "")
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if isForced {
                Text("It cannot save its work first, so data may be lost.").font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Cancel") { stop.cancel() }.accessibilityIdentifier("cancelStop")
                Button(isForced ? "Force Quit" : "Stop", role: .destructive) { stop.confirm() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .accessibilityIdentifier("confirmStop")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func details(of holder: PortHolder) -> String {
        let pid = "pid \(holder.process.pid)"
        switch holder.workers {
        case 0: return pid
        case 1: return "\(pid) and 1 worker"
        default: return "\(pid) and \(holder.workers) workers"
        }
    }
}

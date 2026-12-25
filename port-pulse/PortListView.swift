import SwiftUI

/// The other ports in use, so that forgotten servers can be found.
struct PortListView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: PortMonitor
    @ObservedObject var stop: StopController
    @ObservedObject var list: PortListController
    @State private var contentHeight: CGFloat = 0

    /// Six rows or so, which keeps the menu on small screens.
    private static let maximumHeight: CGFloat = 250

    var body: some View {
        let sections = PortSections(
            listings: monitor.listings, watched: settings.port,
            pinned: settings.pinnedPorts, hidden: settings.hiddenPorts, recent: list.recent
        )
        VStack(alignment: .leading, spacing: 6) {
            Text("Other ports").font(.subheadline).foregroundStyle(.secondary)
            // Uptimes grow while nothing else changes.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                ScrollView {
                    rows(sections, now: context.date)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .frame(height: min(contentHeight, Self.maximumHeight))
            }
            Text("Your own processes only. Click a port to watch it.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rows(_ sections: PortSections, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if sections == PortSections.empty { Text("Nothing else is listening.").font(.callout) }
            ForEach(sections.pinned + sections.main) { row($0, now: now) }
            group("From macOS and apps (\(sections.background.count))", id: "showBackground", sections.background, isOpen: $list.showsBackground, now: now)
            group("\(sections.hidden.count) hidden", id: "showHidden", sections.hidden, isOpen: $list.showsHidden, now: now)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func group(_ title: String, id: String, _ rows: [PortSections.Row], isOpen: Binding<Bool>, now: Date) -> some View {
        if !rows.isEmpty {
            Button { isOpen.wrappedValue.toggle() } label: {
                Label(title, systemImage: isOpen.wrappedValue ? "chevron.down" : "chevron.right").font(.callout)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier(id)
            if isOpen.wrappedValue { ForEach(rows) { row($0, now: now) } }
        }
    }

    private func row(_ row: PortSections.Row, now: Date) -> some View {
        let isPinned = settings.pinnedPorts.contains(row.port), isHidden = settings.hiddenPorts.contains(row.port)
        return HStack(spacing: 6) {
            Button { list.watch(row.port) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: String(row.port)).monospacedDigit().fontWeight(.medium).frame(width: 46, alignment: .leading)
                    if let listing = row.listing {
                        details(listing, isPinned: isPinned, now: now)
                    } else {
                        Text(PortStatus.idle.text).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(stop.stopping != nil)
            .help(row.listing.map { $0.process.path ?? $0.process.name } ?? "")
            .accessibilityHint("Watches this port")
            .accessibilityIdentifier("row-\(row.port)")

            if !isHidden {
                icon(isPinned ? "pin.fill" : "pin", isPinned ? "Unpin port \(row.port)" : "Pin port \(row.port)", id: "pin-\(row.port)") {
                    settings.setPinned(!isPinned, port: row.port)
                }
            }
            icon(isHidden ? "eye" : "eye.slash", isHidden ? "Show port \(row.port) again" : "Hide port \(row.port), whatever uses it", id: "hide-\(row.port)") {
                settings.setHidden(!isHidden, port: row.port)
            }
        }
    }

    private func details(_ listing: PortListing, isPinned: Bool, now: Date) -> some View {
        let process = listing.process
        let uptime = Uptime.seconds(since: listing.startTime, now: now)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(verbatim: process.name).lineLimit(1).truncationMode(.middle)
                if listing.holders.count > 1 { Text(verbatim: "+\(listing.holders.count - 1)").foregroundStyle(.secondary) }
            }
            UptimeText(seconds: uptime, isStale: Uptime.isStale(uptime, process: process, port: listing.port, isPinned: isPinned))
            if let folder = process.shownFolder {
                Text(verbatim: folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
        }
    }

    private func icon(_ symbol: String, _ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 16) }
            .buttonStyle(.borderless)
            .help(label)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }
}

/// Amber and a clock for a server that was probably forgotten.
struct UptimeText: View {
    let seconds: TimeInterval
    let isStale: Bool

    var body: some View {
        HStack(spacing: 3) {
            if isStale { Image(systemName: "clock.badge.exclamationmark").accessibilityLabel("Running for a long time") }
            Text(verbatim: Uptime.text(seconds))
        }
        .font(.caption)
        .foregroundStyle(isStale ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
    }
}

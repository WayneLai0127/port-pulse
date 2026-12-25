import AppKit
import Combine
import SwiftUI

/// Owns the menu bar item and the popover it opens.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    let portEntry: PortEntry
    let stop: StopController
    let list: PortListController
    private let loginItem: LoginItem
    private var subscription: AnyCancellable?

    var button: NSStatusBarButton { statusItem.button! }

    init(settings: AppSettings, monitor: PortMonitor, stop: StopController, loginItem: LoginItem) {
        self.loginItem = loginItem
        self.stop = stop
        portEntry = PortEntry(settings: settings)
        list = PortListController(settings: settings, monitor: monitor, portEntry: portEntry, stop: stop)
        super.init()

        let content = NSHostingController(rootView: MenuContentView(
            settings: settings, monitor: monitor, portEntry: portEntry, stop: stop, list: list, loginItem: loginItem
        ))
        // Without this the popover is placed before SwiftUI knows its size, and opens far below the menu bar.
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.behavior = .transient
        popover.delegate = self

        button.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
        button.target = self
        button.action = #selector(togglePopover)

        update(status: monitor.status, port: settings.port, showsPort: settings.showsPort)
        subscription = Publishers.CombineLatest3(monitor.$status, settings.$port, settings.$showsPort)
            // Published values arrive before they are set. Resizing the item then would redraw the popover with old ones.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.update(status: $0, port: $1, showsPort: $2) }
    }

    func remove() {
        popover.close()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func update(status: PortStatus?, port: UInt16, showsPort: Bool) {
        let description = "Port \(port): \(status?.text ?? "Checking…")"
        button.image = Self.icon(for: status, description: description)
        button.title = showsPort ? String(port) : ""
        button.imagePosition = showsPort ? .imageLeading : .imageOnly
        button.toolTip = description
        button.setAccessibilityLabel(description)
    }

    @objc func togglePopover() {
        if popover.isShown {
            popover.close()
        } else {
            // The port field only takes typing in the active app's key window.
            NSApp.activate()
            list.menuWillOpen()
            loginItem.menuWillOpen()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private static func icon(for status: PortStatus?, description: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            .applying(.init(paletteColors: [status?.color ?? .systemGray]))
        return NSImage(systemSymbolName: status?.symbolName ?? "circle.dotted", accessibilityDescription: description)?
            .withSymbolConfiguration(configuration)
    }
}

// SwiftUI does not call `onDisappear` when the popover closes.
extension StatusItemController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        portEntry.finish()
        stop.menuDidClose()
        list.menuDidClose()
    }
}

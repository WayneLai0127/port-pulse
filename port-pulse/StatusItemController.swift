import AppKit
import Combine
import SwiftUI

/// Owns the menu bar item and the popover it opens.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var subscription: AnyCancellable?

    var button: NSStatusBarButton { statusItem.button! }
    var isPopoverShown: Bool { popover.isShown }

    init(monitor: PortMonitor) {
        super.init()

        let content = NSHostingController(rootView: MenuContentView(monitor: monitor))
        // Without this the popover is placed before SwiftUI knows its size, and opens far below the menu bar.
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.behavior = .transient

        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(togglePopover)

        subscription = monitor.$portStatusCode
            .combineLatest(monitor.$portNum)
            .sink { [weak self] status, port in
                self?.button.image = Self.icon(for: status)
                self?.button.title = String(port)
            }
    }

    func remove() {
        popover.close()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.close()
        } else {
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    static func color(for status: String) -> NSColor {
        let colors: [String: NSColor] = ["UNKNOWN": .red, "IDLE": .gray, "RUNNING": .green]
        return colors[status] ?? .red
    }

    private static func icon(for status: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 12, weight: .light)
            .applying(.init(paletteColors: [color(for: status)]))
        return NSImage(systemSymbolName: "circle.fill", accessibilityDescription: status)?
            .withSymbolConfiguration(configuration)
    }
}

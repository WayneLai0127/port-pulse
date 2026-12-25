#if DEBUG
import AppKit

/// Plays a script of mouse and key events against the app's own windows, for recording evidence.
///
/// Set `PORT_PULSE_SCENARIO` to run one. Commands are separated by newlines or semicolons:
/// `wait <seconds>`, `click item`, `click <id>`, `select <id>` (triple click), `type <text>`, `key return|escape|tab`,
/// `note <text>`, `quit`. `<id>` is an accessibility identifier.
///
/// It only posts events. It never reads or changes the app's model, so what a recording shows is what a user would get.
@MainActor
final class ScenarioDriver {
    private let button: NSStatusBarButton
    private var commands: [String]
    private var resumeAt = Date()
    private var timer: Timer?
    private let mirror: ItemMirrorPanel

    init?(button: NSStatusBarButton) {
        guard let script = ProcessInfo.processInfo.environment["PORT_PULSE_SCENARIO"] else { return nil }
        self.button = button
        commands = script.split(whereSeparator: { $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        mirror = ItemMirrorPanel(button: button)

        // Common modes, so the script keeps running while an alert or a menu is open.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        mirror.refresh()
        guard Date() >= resumeAt, !commands.isEmpty else { return }
        run(commands.removeFirst())
        resumeAt = max(resumeAt, Date().addingTimeInterval(0.3))
    }

    private func run(_ command: String) {
        let parts = command.split(separator: " ", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "wait":
            resumeAt = Date().addingTimeInterval(Double(argument) ?? 0)
            return
        case "click": click(argument, count: 1)
        case "select": click(argument, count: 3)
        case "type": type(argument)
        case "key": key(argument)
        case "note": break
        case "quit":
            log(command)
            NSApp.terminate(nil)
            return
        default: fail("unknown command: \(command)")
        }
        log(command)
    }

    // MARK: Events

    private func click(_ target: String, count: Int) {
        if target == "item" {
            guard let window = button.window else { return fail("the menu bar item has no window") }
            postClick(in: window, at: button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil), count: count)
            return
        }
        for window in NSApp.windows where window.isVisible && !window.ignoresMouseEvents {
            if let root = window.contentView, let frame = frame(of: target, in: root) {
                let point = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
                postClick(in: window, at: point, count: count)
                return
            }
        }
        fail("no visible control with identifier \(target)")
    }

    private func postClick(in window: NSWindow, at point: NSPoint, count: Int) {
        for click in 1...count {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSApp.postEvent(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: click, pressure: 1
                )!, atStart: false)
            }
        }
    }

    private func type(_ text: String) {
        for character in text { postKey(String(character), code: 0) }
    }

    private func key(_ name: String) {
        switch name {
        case "return": postKey("\r", code: 36)
        case "tab": postKey("\t", code: 48)
        case "escape": postKey("\u{1b}", code: 53)
        default: fail("unknown key: \(name)")
        }
    }

    private func postKey(_ characters: String, code: UInt16) {
        guard let window = NSApp.keyWindow else { return fail("no key window to type into") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            )!, atStart: false)
        }
    }

    /// SwiftUI's accessibility nodes answer the Objective-C methods without conforming to `NSAccessibilityProtocol`.
    private func frame(of identifier: String, in element: Any, depth: Int = 0) -> NSRect? {
        guard depth < 30, let object = element as? NSObject else { return nil }
        if value("accessibilityIdentifier", of: object) as? String == identifier {
            return (value("accessibilityFrame", of: object) as? NSValue)?.rectValue
        }
        for child in value("accessibilityChildren", of: object) as? [Any] ?? [] {
            if let frame = frame(of: identifier, in: child, depth: depth + 1) { return frame }
        }
        return nil
    }

    private func value(_ key: String, of object: NSObject) -> Any? {
        object.responds(to: Selector(key)) ? object.value(forKey: key) : nil
    }

    // MARK: Log

    private func log(_ command: String) {
        let time = Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        print("\(time) \(command) | item: \(button.image?.accessibilityDescription ?? "-") \(button.title)")
        fflush(stdout)
    }

    private func fail(_ message: String) {
        print("SCENARIO FAILED: \(message)")
        fflush(stdout)
        exit(1)
    }
}

/// Shows the pixels of the real menu bar button, for Macs where something covers the menu bar and it cannot be recorded.
/// Clicks pass through it, so a scenario can only ever click the real item.
@MainActor
final class ItemMirrorPanel {
    private let button: NSStatusBarButton
    private let imageView = NSImageView()
    private let panel: NSPanel

    var image: NSImage? { imageView.image }

    init(button: NSStatusBarButton) {
        self.button = button
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 230, height: 110), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Menu bar item, live render"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        panel.contentView = imageView
        if let screen = NSScreen.main {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.midX - 420, y: screen.visibleFrame.maxY - 12))
        }
        panel.orderFrontRegardless()
    }

    func close() { panel.close() }

    func refresh() {
        guard let copy = button.bitmapImageRepForCachingDisplay(in: button.bounds) else { return }
        button.cacheDisplay(in: button.bounds, to: copy)
        let image = NSImage(size: button.bounds.size)
        image.addRepresentation(copy)
        imageView.image = image
        // The title is drawn for the menu bar, which can be dark while the rest of the app is light.
        panel.appearance = button.effectiveAppearance
    }
}
#endif

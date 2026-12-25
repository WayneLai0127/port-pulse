#if DEBUG
import AppKit

/// Plays a script of mouse and key events against the app's own windows, for recording evidence.
///
/// Set `PORT_PULSE_SCENARIO` to run one. Commands are separated by newlines or semicolons:
/// `wait <seconds>`, `click item`, `click <id>`, `select <id>` (triple click), `type <text>`, `paste <text>` (Cmd+V),
/// `key return|escape|tab|up|down`, `note <text>`, `quit`. `<id>` is an accessibility identifier.
/// The log also gets a line whenever the menu bar item changes.
///
/// It only posts events. It never reads or changes the app's model, so what a recording shows is what a user would get.
@MainActor
final class ScenarioDriver {
    private let button: NSStatusBarButton
    private var commands: [String]
    private var resumeAt = Date()
    private var timer: Timer?
    private let mirror: ItemMirrorPanel
    private var lastItem = ""

    nonisolated static let isRunning = ProcessInfo.processInfo.environment["PORT_PULSE_SCENARIO"] != nil
    /// Only this process's descendants are visible during a scenario.
    nonisolated static let demoRoot = ProcessInfo.processInfo.environment["PORT_PULSE_DEMO_ROOT"].flatMap { pid_t($0) }

    /// Lets a recording show what a server looks like after hours.
    nonisolated static let staleSeconds = isRunning ? ProcessInfo.processInfo.environment["PORT_PULSE_STALE_SECONDS"].flatMap { Double($0) } : nil

    nonisolated static func logSignal(_ signal: Int32, to pid: pid_t) {
        guard isRunning else { return }
        print("SIGNAL \(signal) to pid \(pid)")
        fflush(stdout)
    }

    init?(button: NSStatusBarButton) {
        guard let script = ProcessInfo.processInfo.environment["PORT_PULSE_SCENARIO"] else { return nil }
        self.button = button
        commands = script.split(whereSeparator: { $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        mirror = ItemMirrorPanel(button: button)
        if let limit = Self.staleSeconds { print("servers count as forgotten after \(Int(limit)) s in this recording, not 8 h") }
        print("only servers started by this script are listed, and apps in /private/tmp/port-pulse-demo/Applications count as installed")

        // Common modes, so the script keeps running while an alert or a menu is open.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        mirror.refresh()
        if item != lastItem {
            lastItem = item
            log("(item changed)")
        }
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
        case "paste": paste(argument)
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
            Self.postClick(in: window, at: button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil), count: count)
            return
        }
        if !Self.clickControl(target, count: count) { fail("no visible control with identifier \(target)") }
    }

    /// Returns false if no visible window has the control.
    static func clickControl(_ identifier: String, count: Int = 1) -> Bool {
        for window in NSApp.windows where window.isVisible && !window.ignoresMouseEvents {
            guard let frame = control(identifier, in: window.contentView)?.frame else { continue }
            postClick(in: window, at: window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY)), count: count)
            return true
        }
        return false
    }

    private static func postClick(in window: NSWindow, at point: NSPoint, count: Int) {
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
        case "up": postKey("\u{f700}", code: 126)
        case "down": postKey("\u{f701}", code: 125)
        default: fail("unknown key: \(name)")
        }
    }

    /// Puts the text on the clipboard only for as long as the paste takes, then puts back what was there.
    private func paste(_ text: String) {
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { item.data(forType: type).map { _ = copy.setData($0, forType: type) } }
            return copy
        }
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Asks clipboard managers not to keep it.
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        postKey("v", code: 9, modifiers: .command)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            pasteboard.clearContents()
            pasteboard.writeObjects(saved)
        }
    }

    private func postKey(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = []) {
        guard let window = NSApp.keyWindow else { return fail("no key window to type into") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            )!, atStart: false)
        }
    }

    // MARK: Controls

    /// The control's frame and value as accessibility reports them, which is what is drawn rather than what the model holds.
    static func control(_ identifier: String, in element: Any?, depth: Int = 0) -> (frame: NSRect, value: String)? {
        guard depth < 30, let object = element as? NSObject else { return nil }
        if attribute("accessibilityIdentifier", of: object) as? String == identifier {
            guard let frame = (attribute("accessibilityFrame", of: object) as? NSValue)?.rectValue else { return nil }
            return (frame, attribute("accessibilityValue", of: object).map { "\($0)" } ?? "")
        }
        for child in attribute("accessibilityChildren", of: object) as? [Any] ?? [] {
            if let control = control(identifier, in: child, depth: depth + 1) { return control }
        }
        return nil
    }

    /// SwiftUI's accessibility nodes answer the Objective-C methods without conforming to `NSAccessibilityProtocol`.
    private static func attribute(_ key: String, of object: NSObject) -> Any? {
        object.responds(to: Selector(key)) ? object.value(forKey: key) : nil
    }

    // MARK: Log

    private var item: String {
        [button.image?.accessibilityDescription ?? "no image", button.title.isEmpty ? "(no title)" : button.title].joined(separator: " | ")
    }

    private func log(_ command: String) {
        let time = Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        let controls = ["port", "interval", "showsPort", "openAtLogin", "stopMessage"].compactMap { id in
            NSApp.windows.lazy.filter(\.isVisible).compactMap { Self.control(id, in: $0.contentView) }.first.map { "\(id)=\($0.value)" }
        }
        print("\(time) \(command) | item: \(item) | menu: \(controls.isEmpty ? "closed" : controls.joined(separator: " "))")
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

import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var status: NSTextField!
    private var button: NSButton!

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 190),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Draft Clicker"
        window.center()

        let instructions = NSTextField(wrappingLabelWithString:
            "Leave TikTok on its drafts list in iPhone Mirroring. " +
            "This sends one click to the first thumbnail, not to an accessibility button. " +
            "Do not move or resize the window during the countdown."
        )
        instructions.frame = NSRect(x: 20, y: 100, width: 400, height: 70)
        window.contentView?.addSubview(instructions)

        status = NSTextField(wrappingLabelWithString: "Ready.")
        status.frame = NSRect(x: 20, y: 54, width: 400, height: 40)
        window.contentView?.addSubview(status)

        button = NSButton(title: "Click first draft", target: self, action: #selector(startClick))
        button.frame = NSRect(x: 20, y: 15, width: 150, height: 32)
        window.contentView?.addSubview(button)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc private func startClick() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(prompt) else {
            status.stringValue = "Allow Draft Clicker in Accessibility settings, then click the button again."
            return
        }

        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenContinuity")
        guard apps.count == 1, let phone = apps.first else {
            status.stringValue = "Open one iPhone Mirroring app before trying again."
            return
        }

        button.isEnabled = false
        status.stringValue = "Switching to iPhone Mirroring; clicking in 2 seconds..."
        guard phone.activate() else {
            status.stringValue = "Could not activate iPhone Mirroring."
            button.isEnabled = true
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            defer { button.isEnabled = true }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == phone.processIdentifier else {
                status.stringValue = "Cancelled: iPhone Mirroring is no longer the active app."
                return
            }
            do {
                let frame = try mirroringWindowFrame(pid: phone.processIdentifier)
                guard frame.width >= 220, frame.height >= 450 else {
                    throw ClickError.message("The mirroring window is unexpectedly small.")
                }

                // Coordinates are relative to the observed 318 x 701 drafts-list window.
                let point = CGPoint(x: frame.minX + frame.width * (50.0 / 318.0),
                                    y: frame.minY + frame.height * (250.0 / 701.0))
                guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                         mouseCursorPosition: point, mouseButton: .left),
                      let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                                       mouseCursorPosition: point, mouseButton: .left) else {
                    throw ClickError.message("Could not create mouse events.")
                }
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                status.stringValue = "Click sent. Check the phone: the app cannot verify whether it opened."
            } catch {
                status.stringValue = "Not clicked: \(error.localizedDescription)"
            }
        }
    }
}

enum ClickError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

func mirroringWindowFrame(pid: pid_t) throws -> CGRect {
    let app = AXUIElementCreateApplication(pid)
    var windowsValue: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsValue)
    guard result == .success, let windows = windowsValue as? [AXUIElement] else {
        throw ClickError.message("Cannot read iPhone Mirroring windows (Accessibility error \(result.rawValue)).")
    }
    let matching = windows.filter { window in
        var title: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title) == .success
            && (title as? String) == "iPhone Mirroring"
    }
    guard matching.count == 1, let window = matching.first else {
        throw ClickError.message("Could not identify exactly one iPhone Mirroring window.")
    }

    var positionValue: CFTypeRef?
    var sizeValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
          AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
          let positionValue, CFGetTypeID(positionValue) == AXValueGetTypeID(),
          let sizeValue, CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
        throw ClickError.message("Could not read the mirroring window position and size.")
    }
    var position = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
          AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else {
        throw ClickError.message("The mirroring window has invalid bounds.")
    }
    return CGRect(origin: position, size: size)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()

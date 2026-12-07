import AppKit
import ApplicationServices
import CoreGraphics

@MainActor
final class NavigationTestApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var status: NSTextField!
    private var button: NSButton!

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 230),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Draft Saver Navigation Test"
        window.center()

        let instructions = NSTextField(wrappingLabelWithString:
            "Leave TikTok on its drafts list. This test opens the first draft, reads its " +
            "timeline duration, returns to the editor, and opens the full-screen preview. " +
            "It does not record, edit, or post. Do not use the mouse or keyboard during the test."
        )
        instructions.frame = NSRect(x: 20, y: 138, width: 480, height: 75)
        window.contentView?.addSubview(instructions)
        status = NSTextField(wrappingLabelWithString: "Ready.")
        status.frame = NSRect(x: 20, y: 59, width: 480, height: 70)
        window.contentView?.addSubview(status)
        button = NSButton(title: "Test first draft", target: self, action: #selector(startTest))
        button.frame = NSRect(x: 20, y: 15, width: 150, height: 32)
        window.contentView?.addSubview(button)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func startTest() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            status.stringValue = "Allow this app in Accessibility settings, then click again."
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            status.stringValue = "Allow Screen & System Audio Recording, then quit and reopen this app."
            return
        }
        button.isEnabled = false
        status.stringValue = "Starting..."
        Task {
            defer { button.isEnabled = true }
            do {
                let navigator = try await DraftNavigation.connect()
                try navigator.activate()
                try await Task.sleep(for: .seconds(2))
                try await navigator.openDraft(column: 0, centerY: 250.0 / 701.0)
                status.stringValue = "Reading timeline..."
                let duration = try await navigator.readDuration()
                status.stringValue = "Opening preview..."
                try await navigator.openPreview()
                status.stringValue = "Sent full-screen click. Timeline showed \(duration) seconds. Check the phone."
            } catch {
                status.stringValue = "Stopped without continuing: \(error.localizedDescription)"
            }
        }
    }
}

@main
struct NavigationTestMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = NavigationTestApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

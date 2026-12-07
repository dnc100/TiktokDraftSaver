import AppKit
import ApplicationServices
import CoreGraphics

private struct Variant {
    let name: String
    let run: @MainActor () throws -> Void
}

@MainActor
private let variants: [Variant] = [
    Variant(name: "single pixel event (-135)") {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                  wheel1: -135, wheel2: 0, wheel3: 0) else {
            throw NavigationError.message("Could not create the scroll event.")
        }
        event.post(tap: .cghidEventTap)
    }
]

@MainActor
final class ScrollProbeApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var status: NSTextField!
    private var button: NSButton!

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 230),
                          styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "Draft Saver Scroll Probe"
        window.center()
        let instructions = NSTextField(wrappingLabelWithString:
            "Leave TikTok on its drafts list, at the top. This test sends the same single scroll " +
            "event as your Shortcut. It never taps a draft. After clicking the button, move the pointer " +
            "over the drafts list. Watch the list to verify whether it moves.")
        instructions.frame = NSRect(x: 20, y: 138, width: 480, height: 75)
        window.contentView?.addSubview(instructions)
        status = NSTextField(wrappingLabelWithString: "Ready.")
        status.frame = NSRect(x: 20, y: 59, width: 480, height: 70)
        window.contentView?.addSubview(status)
        button = NSButton(title: "Probe scrolling", target: self, action: #selector(start))
        button.frame = NSRect(x: 20, y: 15, width: 150, height: 32)
        window.contentView?.addSubview(button)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc private func start() {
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
        Task {
            defer { button.isEnabled = true }
            do { try await probe() } catch {
                status.stringValue = "Stopped: \(error.localizedDescription)"
            }
        }
    }

    private func probe() async throws {
        let navigator = try await DraftNavigation.connect()
        try navigator.activate()
        status.stringValue = "Move the pointer over the drafts list now..."
        try await Task.sleep(for: .seconds(5))
        let first = try await navigator.screenshot()
        guard identifyScreen(try recognizeText(in: first)) == .drafts else {
            throw NavigationError.message("Start on the drafts list.")
        }
        var before = try GridFingerprint(image: first, centerX: 0.5, centerY: 0.45)
        var results: [String] = []
        for variant in variants {
            status.stringValue = "Trying: \(variant.name)..."
            try variant.run()
            try await Task.sleep(for: .milliseconds(1500))
            let image = try await navigator.screenshot()
            guard identifyScreen(try recognizeText(in: image)) == .drafts else {
                throw NavigationError.message("The screen changed during \(variant.name).")
            }
            let after = try GridFingerprint(image: image, centerX: 0.5, centerY: 0.45)
            let moved = before.distance(to: after) > 15
            results.append("\(variant.name): \(moved ? "MOVED" : "no movement")")
            if moved {
                status.stringValue = "Image changed after \(variant.name). Please confirm visually whether the list moved."
                try results.joined(separator: "\n").write(
                    to: URL(fileURLWithPath: NSHomeDirectory() + "/Movies/scroll-probe.txt"),
                    atomically: true, encoding: .utf8)
                return
            }
            before = after
        }
        status.stringValue = "No image change detected. Please confirm visually whether the list moved."
    }
}

@main
struct ScrollProbeMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = ScrollProbeApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

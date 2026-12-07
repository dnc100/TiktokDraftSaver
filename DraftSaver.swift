import AppKit
import ApplicationServices
import CoreGraphics

@MainActor
final class DraftSaverApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var status: NSTextField!
    private var startButton: NSButton!
    private var stopButton: NSButton!
    private var startField: NSTextField!
    private var running = false
    private var stopRequested = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 245),
                          styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "TikTok Draft Saver"
        window.delegate = self
        window.center()
        let instructions = NSTextField(wrappingLabelWithString:
            "Leave TikTok on its drafts list in iPhone Mirroring. The saver reads each " +
            "timeline, records its full-screen playback with system audio, and saves local " +
            "videos. Do not move the phone window or use the mouse or keyboard during a run. " +
            "It stops if a screen, duration, or draft position cannot be verified."
        )
        instructions.frame = NSRect(x: 20, y: 139, width: 520, height: 90)
        window.contentView?.addSubview(instructions)
        status = NSTextField(wrappingLabelWithString: "Ready.")
        status.frame = NSRect(x: 20, y: 56, width: 520, height: 78)
        window.contentView?.addSubview(status)
        startButton = NSButton(title: "Save drafts", target: self, action: #selector(start))
        startButton.frame = NSRect(x: 20, y: 14, width: 135, height: 32)
        window.contentView?.addSubview(startButton)
        stopButton = NSButton(title: "Stop", target: self, action: #selector(stop))
        stopButton.frame = NSRect(x: 160, y: 14, width: 90, height: 32)
        stopButton.isEnabled = false
        window.contentView?.addSubview(stopButton)
        let startLabel = NSTextField(labelWithString: "Start at draft #")
        startLabel.frame = NSRect(x: 280, y: 21, width: 105, height: 20)
        window.contentView?.addSubview(startLabel)
        startField = NSTextField(string: "1")
        startField.frame = NSRect(x: 388, y: 18, width: 60, height: 26)
        window.contentView?.addSubview(startField)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if running {
            stopRequested = true
            status.stringValue = "Stopping; leave this window open until the recording has stopped."
            return false
        }
        return true
    }

    @objc private func stop() {
        stopRequested = true
        status.stringValue = "Stopping; the current recording will be preserved for recovery."
    }

    private func checkStop() throws {
        if stopRequested { throw RecordingError.message("Stopped by user.") }
    }

    @objc private func start() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            status.stringValue = "Allow TikTok Draft Saver in Accessibility settings, then click again."
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            status.stringValue = "Allow Screen & System Audio Recording, then quit and reopen this app."
            return
        }
        guard FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/ffmpeg") else {
            status.stringValue = "Missing required ffmpeg at /opt/homebrew/bin/ffmpeg."
            return
        }
        guard let startAt = Int(startField.stringValue.trimmingCharacters(in: .whitespaces)), startAt >= 1 else {
            status.stringValue = "Enter the draft number to start at (1 or higher)."
            return
        }
        running = true
        stopRequested = false
        startButton.isEnabled = false
        stopButton.isEnabled = true
        status.stringValue = "Starting..."
        Task {
            defer {
                running = false
                startButton.isEnabled = true
                stopButton.isEnabled = false
            }
            do {
                let navigator = try await DraftNavigation.connect()
                try navigator.activate()
                try await Task.sleep(for: .seconds(2))
                try await saveAll(using: navigator, startAt: startAt)
            } catch {
                let message = error.localizedDescription
                status.stringValue = message.hasPrefix("Stopped:") ? message : "Stopped: \(message)"
            }
        }
    }

    private func saveAll(using navigator: DraftNavigation, startAt: Int) async throws {
        let first = try await navigator.screenshot()
        let firstText = try recognizeText(in: first)
        guard identifyScreen(firstText) == .drafts else {
            throw NavigationError.message("Start on the drafts list, with its header visible.")
        }
        let count = try draftCount(firstText)
        guard count > 0 else {
            status.stringValue = "No drafts to save."
            return
        }
        guard startAt <= count else {
            throw NavigationError.message("Stopped: the start number \(startAt) is above the \(count) drafts in the list.")
        }
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies/TikTok Drafts", isDirectory: true)
            .appendingPathComponent("run-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var saved: [GridFingerprint] = []
        var rowY = CGFloat(250.0 / 701.0)
        var hasScrolled = false
        var skipped: [Int] = []
        for index in 0..<count {
            try checkStop()
            let column = index % 3
            let x = CGFloat(50.0 / 318.0) + CGFloat(column) * CGFloat(102.0 / 318.0)
            let image = try await navigator.screenshot()
            let observations = try recognizeText(in: image)
            guard try matchesDraftsList(observations, expectedCount: count, allowHiddenCount: hasScrolled) else {
                throw NavigationError.message("The drafts list or count changed. Saved files: \(folder.path)")
            }
            let thumbnail = try GridFingerprint(image: image, centerX: x, centerY: rowY)
            guard !thumbnail.isBlank else {
                throw NavigationError.message("Cannot confidently identify draft \(index + 1). Saved files: \(folder.path)")
            }
            guard saved.allSatisfy({ $0.distance(to: thumbnail) > 3 }) else {
                throw NavigationError.message("A draft thumbnail matches a previous one; stopping rather than risking a duplicate. Saved files: \(folder.path)")
            }

            let skipping = index + 1 < startAt
            status.stringValue = skipping ? "Skipping ahead to draft \(startAt) (at \(index + 1))..."
                : "Draft \(index + 1) of \(count): opening timeline..."
            let opened = skipping ? nil : try await navigator.openDraftTimelineFullscreen(column: column, centerY: rowY)
            if let player = opened {
                try checkStop()
                let window = try await navigator.recordingWindow()
                let raw = folder.appendingPathComponent(".draft-\(index + 1)-\(UUID().uuidString).mp4")
                let output = folder.appendingPathComponent(String(format: "draft-%04d.mp4", index + 1))
                let recording = DraftRecording(window: window, url: raw)
                do {
                    try await recording.start()
                    try checkStop()
                    let start = try await navigator.playFromStart(duration: player.seconds) {
                        try recording.currentTime()
                    }
                    status.stringValue = "Draft \(index + 1) of \(count): recording \(player.seconds) seconds..."
                    try await navigator.waitUntilPlaybackEnds(duration: player.seconds, start: start) {
                        try recording.currentTime()
                    }
                    try checkStop()
                    let end = try recording.currentTime()
                    try await recording.stop()
                    let available = end - start
                    guard available >= Double(player.seconds) else {
                        let captured = String(format: "%.2f", available)
                        throw RecordingError.message("Recording was shorter than the displayed duration (\(captured)s captured, \(player.seconds)s expected).")
                    }
                    let width = Int(window.frame.width * 2) / 2 * 2
                    let height = Int(window.frame.height * 2) / 2 * 2
                    let crop = try PreviewCrop(windowWidth: width, windowHeight: height, elapsedY: player.elapsedY)
                    status.stringValue = "Draft \(index + 1) of \(count): saving video..."
                    try await exportDraft(input: raw, output: output, start: start,
                                          duration: min(available, Double(player.seconds) + 1.5), crop: crop)
                } catch {
                    let message = error.localizedDescription
                    do {
                        try await recording.stopAfterFailure()
                    } catch {
                        throw RecordingError.message("\(message); also could not stop recording: \(error.localizedDescription). Check \(raw.path)")
                    }
                    throw RecordingError.message("\(message). Check \(raw.path) for any partial recording.")
                }
                try checkStop()
                try await navigator.leaveTimelineFullscreen(duration: player.seconds)
            } else if !skipping {
                skipped.append(index + 1)
                status.stringValue = "Draft \(index + 1) of \(count): timeline not found, skipping..."
            }
            let returned = try await navigator.screenshot()
            let returnedText = try recognizeText(in: returned)
            guard try matchesDraftsList(returnedText, expectedCount: count, allowHiddenCount: hasScrolled) else {
                throw NavigationError.message("Could not verify the drafts list after saving. Saved files: \(folder.path)")
            }
            let after = try GridFingerprint(image: returned, centerX: x, centerY: rowY)
            guard thumbnail.distance(to: after) <= 8 else {
                throw NavigationError.message("The draft order or scroll position changed. Saved files: \(folder.path)")
            }
            saved.append(thumbnail)

            if column == 2 && index + 1 < count {
                var nextY = rowY + draftRowStep
                if !isDraftRowVisible(nextY) {
                    status.stringValue = "Scrolling to the next drafts..."
                    var anchor = after
                    var anchorY = rowY
                    var scrolled = hasScrolled
                    for attempt in 0..<3 {
                        anchorY = try await navigator.scrollDown(anchor: anchor, columnX: x,
                                                                 oldY: anchorY, expectedCount: count,
                                                                 allowHiddenCount: scrolled)
                        scrolled = true
                        nextY = anchorY + draftRowStep
                        if isDraftRowVisible(nextY) || attempt == 2 { break }
                        let current = try await navigator.screenshot()
                        anchor = try GridFingerprint(image: current, centerX: x, centerY: anchorY)
                    }
                    guard isDraftRowVisible(nextY) else {
                        let detail = String(format: "previous row now at %.3f, next row would be at %.3f", anchorY, nextY)
                        throw NavigationError.message("Could not locate the next row after scrolling (\(detail)). Saved files: \(folder.path)")
                    }
                    hasScrolled = true
                }
                rowY = nextY
            }
        }
        if skipped.isEmpty {
            status.stringValue = "Saved drafts \(startAt)-\(count) to \(folder.path)"
        } else {
            let list = skipped.map(String.init).joined(separator: ", ")
            status.stringValue = "Saved \(count - startAt + 1 - skipped.count) of \(count - startAt + 1) draft(s) (from \(startAt)) to \(folder.path). Skipped (timeline not found): draft \(list)."
        }
    }
}

@main
struct DraftSaverMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = DraftSaverApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

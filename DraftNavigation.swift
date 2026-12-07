import AppKit
import ApplicationServices
import CoreGraphics
import ScreenCaptureKit

struct TimelineUnavailable: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

enum NavigationError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

@MainActor
final class DraftNavigation {
    private let phone: NSRunningApplication
    private let window: SCWindow
    private let originalFrame: CGRect
    private var previewHeaderY: CGFloat?
    private var fullscreenControlsY: CGFloat?

    static func connect() async throws -> DraftNavigation {
        guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
            throw NavigationError.message("Accessibility and Screen & System Audio Recording permissions are required.")
        }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenContinuity")
        guard apps.count == 1, let phone = apps.first else {
            throw NavigationError.message("Open one iPhone Mirroring window.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let windows = content.windows.filter {
            $0.owningApplication?.processID == phone.processIdentifier && $0.title == "iPhone Mirroring"
        }
        guard windows.count == 1, let window = windows.first else {
            throw NavigationError.message("Could not identify one visible iPhone Mirroring window.")
        }
        let frame = window.frame
        guard frame.width >= 220, frame.height >= 450,
              abs(frame.width / frame.height - 318.0 / 701.0) < 0.02 else {
            throw NavigationError.message("The mirroring window has an unsupported size or aspect ratio.")
        }
        return DraftNavigation(phone: phone, window: window, originalFrame: frame)
    }

    private init(phone: NSRunningApplication, window: SCWindow, originalFrame: CGRect) {
        self.phone = phone
        self.window = window
        self.originalFrame = originalFrame
    }

    func activate() throws {
        guard phone.activate() else {
            throw NavigationError.message("Could not activate iPhone Mirroring.")
        }
    }

    func recordingWindow() async throws -> SCWindow {
        try await checkWindow()
        return window
    }

    private func checkWindow() async throws {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == phone.processIdentifier else {
            throw NavigationError.message("Stopped because iPhone Mirroring lost focus.")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let current = content.windows.first(where: { $0.windowID == window.windowID }),
              abs(current.frame.minX - originalFrame.minX) < 1,
              abs(current.frame.minY - originalFrame.minY) < 1,
              abs(current.frame.width - originalFrame.width) < 1,
              abs(current.frame.height - originalFrame.height) < 1 else {
            throw NavigationError.message("Stopped because the mirroring window moved, resized, or closed.")
        }
    }

    func screenshot() async throws -> CGImage {
        try await checkWindow()
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = Int(originalFrame.width * 2)
        config.height = Int(originalFrame.height * 2)
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    func observe() async throws -> [RecognizedText] {
        try recognizeText(in: await screenshot())
    }

    private func observePlayer(expectedSeconds: Int) async throws -> [RecognizedText] {
        try recognizePlayerText(in: await screenshot(), expectedSeconds: expectedSeconds)
    }

    private func click(x: CGFloat, y: CGFloat) async throws {
        try await checkWindow()
        try postClick(x: x, y: y)
    }

    private func postClick(x: CGFloat, y: CGFloat) throws {
        guard (0...1).contains(x), (0...1).contains(y) else {
            throw NavigationError.message("Refusing an invalid click position.")
        }
        let point = CGPoint(x: originalFrame.minX + originalFrame.width * x,
                            y: originalFrame.minY + originalFrame.height * y)
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                 mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                               mouseCursorPosition: point, mouseButton: .left) else {
            throw NavigationError.message("Could not create a click.")
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func waitFor(_ target: DraftScreen, phase: String = "", attempts: Int = 20) async throws -> [RecognizedText] {
        for _ in 0..<attempts {
            let observations = try await observe()
            if identifyScreen(observations) == target { return observations }
            if try await dismissSoundDialog(observations) { continue }
            try await Task.sleep(for: .milliseconds(500))
        }
        let suffix = phase.isEmpty ? "" : " \(phase)"
        throw NavigationError.message("Stopped: expected \(target.rawValue) screen did not appear\(suffix).")
    }

    // TikTok asks to pick a replacement when a draft's sound is no longer available.
    private func dismissSoundDialog(_ observations: [RecognizedText]) async throws -> Bool {
        guard observations.contains(where: { $0.text.localizedCaseInsensitiveContains("Select new sound") }),
              let notNow = observations.first(where: {
                  $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
                      .localizedCaseInsensitiveCompare("Not now") == .orderedSame
                      && (0.1...0.6).contains($0.bounds.midY)
              }) else { return false }
        try await click(x: notNow.bounds.midX, y: 1 - notNow.bounds.midY)
        try await Task.sleep(for: .milliseconds(800))
        return true
    }

    private func clickLabel(_ label: String, from observations: [RecognizedText],
                            region: CGRect) async throws {
        let matches = observations.filter {
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(label) == .orderedSame
                && region.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY))
        }
        guard matches.count == 1, let match = matches.first else {
            throw NavigationError.message("Stopped: could not locate one \(label) control.")
        }
        try await click(x: match.bounds.midX, y: 1 - match.bounds.midY)
    }

    func openDraft(column: Int, centerY: CGFloat) async throws {
        guard (0...2).contains(column) else {
            throw NavigationError.message("Stopped: invalid draft position.")
        }
        _ = try await waitFor(.drafts)
        let x = 50.0 / 318.0 + CGFloat(column) * (102.0 / 318.0)
        guard isDraftRowVisible(centerY) else {
            throw NavigationError.message("Stopped: the next draft is not fully visible.")
        }
        try await click(x: x, y: centerY)
        do {
            _ = try await waitFor(.editor, phase: "after opening the draft", attempts: 120)
        } catch let error as NavigationError {
            throw TimelineUnavailable(reason: error.localizedDescription)
        }
    }

    func scrollDown(anchor: GridFingerprint, columnX: CGFloat, oldY: CGFloat,
                    expectedCount: Int, allowHiddenCount: Bool) async throws -> CGFloat {
        let current = try await observe()
        guard try matchesDraftsList(current, expectedCount: expectedCount, allowHiddenCount: allowHiddenCount) else {
            throw NavigationError.message("Stopped: the drafts list changed before scrolling.")
        }
        try await checkWindow()
        let point = CGPoint(x: originalFrame.minX + originalFrame.width * 0.5,
                            y: originalFrame.minY + originalFrame.height * 0.62)
        guard CGWarpMouseCursorPosition(point) == .success else {
            throw NavigationError.message("Could not position the pointer.")
        }
        guard let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                 mouseCursorPosition: point, mouseButton: .left) else {
            throw NavigationError.message("Could not create a pointer movement event.")
        }
        move.post(tap: .cghidEventTap)
        try await Task.sleep(for: .milliseconds(300))
        try await checkWindow()
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                  wheelCount: 1, wheel1: -135, wheel2: 0, wheel3: 0) else {
            throw NavigationError.message("Could not create a scroll event.")
        }
        event.post(tap: .cghidEventTap)
        try await Task.sleep(for: .milliseconds(1500))
        let image = try await screenshot()
        let observations = try recognizeText(in: image)
        guard try matchesDraftsList(observations, expectedCount: expectedCount, allowHiddenCount: true) else {
            throw NavigationError.message("Stopped: could not verify the drafts list after scrolling.")
        }
        let y = try locateAnchor(anchor, in: image, columnX: columnX)
        guard oldY - y >= 0.01 else {
            throw NavigationError.message("Stopped: the drafts list did not scroll enough.")
        }
        return y
    }

    private func openTimeline() async throws -> (seconds: Int, timerY: CGFloat) {
        let editor: [RecognizedText]
        let trim: CGPoint
        do {
            editor = try await waitFor(.editor, attempts: 120)
            trim = try trimPosition(in: try await screenshot(), editor: editor)
        } catch let error as NavigationError {
            throw TimelineUnavailable(reason: error.localizedDescription)
        }
        try await click(x: trim.x, y: trim.y)
        var timeline: (seconds: Int, timerY: CGFloat)?
        var readings = "none"
        for _ in 0..<20 {
            let observations = try await observe()
            if try await dismissSoundDialog(observations) { continue }
            let seen = observations.filter { $0.bounds.midX < 0.5 && (0.3...0.6).contains($0.bounds.midY) }.map(\.text)
            if !seen.isEmpty { readings = seen.joined(separator: " | ") }
            if let value = try? readTimeline(observations) {
                timeline = value
                break
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        guard let timeline else {
            throw TimelineUnavailable(reason: "Stopped: the timeline did not appear or its duration could not be read (read: \(readings)). Check the editor layout.")
        }
        return timeline
    }

    // Opens a draft's full-screen player. If the editor or timeline never appears, backs out
    // and re-enters the draft twice; returns nil (back on the drafts list) if it still fails.
    func openDraftTimelineFullscreen(column: Int, centerY: CGFloat) async throws -> (seconds: Int, elapsedY: CGFloat)? {
        for attempt in 0..<3 {
            do {
                try await openDraft(column: column, centerY: centerY)
                return try await openTimelineFullscreen()
            } catch is TimelineUnavailable {
                try await recoverToDrafts()
                if attempt == 2 { return nil }
            }
        }
        return nil
    }

    private func recoverToDrafts() async throws {
        var unknownStreak = 0
        for _ in 0..<15 {
            let image = try await screenshot()
            let observations = try recognizeText(in: image)
            let screen = identifyScreen(observations)
            if screen == .drafts { return }
            if try await dismissSoundDialog(observations) { continue }
            if let item = observations.first(where: {
                $0.text.localizedCaseInsensitiveContains("save and exit")
                    && $0.bounds.midX < 0.7 && $0.bounds.midY > 0.5
            }) {
                try await click(x: item.bounds.midX, y: 1 - item.bounds.midY)
                try await Task.sleep(for: .milliseconds(2000))
                continue
            }
            let y: CGFloat
            if screen == .editor, let header = editorHeader(observations) {
                y = 1 - header.bounds.midY
            } else {
                // An unrecognised screen may just be a transition, so wait for it to persist.
                unknownStreak += 1
                if unknownStreak < 2 {
                    try await Task.sleep(for: .milliseconds(1000))
                    continue
                }
                y = nextButtonY(in: image) ?? 0.085
            }
            guard (0.05...0.2).contains(y) else {
                throw NavigationError.message("Stopped: could not find the way back to the drafts list.")
            }
            try await click(x: 0.10, y: y)
            unknownStreak = 0
            try await Task.sleep(for: .milliseconds(2000))
        }
        throw NavigationError.message("Stopped: could not get back to the drafts list.")
    }

    private func leaveTimeline(_ timeline: (seconds: Int, timerY: CGFloat)) async throws {
        let observations = try await observe()
        var backY = timelineBackY(observations, timerY: timeline.timerY,
                                  width: originalFrame.width, height: originalFrame.height)
        if let found = nextButtonY(in: try await screenshot()) { backY = found }
        guard (0.05...0.2).contains(backY) else {
            throw NavigationError.message("Stopped: the timeline has an unexpected layout.")
        }
        try await click(x: 0.10, y: backY)
        _ = try await waitFor(.editor, phase: "after leaving the timeline")
    }

    func readDuration() async throws -> Int {
        let timeline = try await openTimeline()
        try await leaveTimeline(timeline)
        return timeline.seconds
    }

    func openTimelineFullscreen() async throws -> (seconds: Int, elapsedY: CGFloat) {
        let timeline = try await openTimeline()
        try await click(x: 0.93, y: timeline.timerY)
        var readings = "none"
        for _ in 0..<20 {
            let observations = try await observePlayer(expectedSeconds: timeline.seconds)
            if let elapsedY = fullscreenElapsedY(observations, expectedSeconds: timeline.seconds, requireZero: true) {
                fullscreenControlsY = elapsedY
                return (timeline.seconds, elapsedY)
            }
            let timers = observations.filter {
                $0.bounds.midY < 0.18 && ($0.bounds.midX < 0.3 || $0.bounds.midX > 0.65)
                    && $0.text.contains(":")
            }.map { $0.text }
            readings = timers.isEmpty ? "none" : timers.joined(separator: ", ")
            try await Task.sleep(for: .milliseconds(500))
        }
        throw NavigationError.message("Stopped: could not verify the full-screen player at 00:00 (timeline \(timeline.seconds)s; player labels: \(readings)).")
    }

    func playFromStart(duration: Int, timestamp: () throws -> Double) async throws -> Double {
        var readings = "none"
        var verified = false
        for _ in 0..<10 {
            let observations = try await observePlayer(expectedSeconds: duration)
            if let status = fullscreenStatus(observations, expectedSeconds: duration, requireZero: false) {
                guard status.seconds == 0 else {
                    throw NavigationError.message("Stopped: the player is at \(status.seconds)s, not 00:00.")
                }
                verified = true
                break
            }
            let timers = observations.filter { $0.text.contains(":") }.map(\.text)
            readings = timers.isEmpty ? "none" : timers.joined(separator: ", ")
            try await Task.sleep(for: .milliseconds(300))
        }
        guard verified else {
            throw NavigationError.message("Stopped: could not verify the player at 00:00 (timeline \(duration)s; player labels: \(readings)).")
        }
        try await checkWindow()
        let start = try timestamp()
        try postClick(x: 0.5, y: 0.51)
        return start
    }

    // The timeline's duration is authoritative, so playback is timed rather than
    // read from the player; the displayed time only extends the wait if it is
    // clearly still short of the end.
    func waitUntilPlaybackEnds(duration: Int, start: Double,
                               timestamp: () throws -> Double) async throws {
        let target = Double(duration) + 1.5
        while try timestamp() - start < target {
            try await Task.sleep(for: .milliseconds(100))
        }
        for _ in 0..<8 {
            let observations = try await observePlayer(expectedSeconds: duration)
            guard let status = fullscreenStatus(observations, expectedSeconds: duration, requireZero: false),
                  status.seconds < duration else { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        try await checkWindow()
    }

    func leaveTimelineFullscreen(duration: Int) async throws {
        guard let y = fullscreenControlsY else {
            throw NavigationError.message("Stopped: no verified full-screen player was opened.")
        }
        // Look before clicking: the player may already have left full-screen, and a blind
        // click at the exit spot would then re-enter it. Slow mirroring needs generous waits.
        var timeline: (seconds: Int, timerY: CGFloat)?
        var lastClick = Date.distantPast
        for _ in 0..<60 {
            let image = try await screenshot()
            let observations = try recognizeText(in: image)
            if try await dismissSoundDialog(observations) { continue }
            if let value = try? readTimeline(observations), value.seconds == duration {
                timeline = value
                break
            }
            let playerText = try recognizePlayerText(in: image, expectedSeconds: duration)
            if fullscreenStatus(playerText, expectedSeconds: duration, requireZero: false) != nil,
               Date().timeIntervalSince(lastClick) > 4 {
                try await click(x: 0.90, y: y)
                lastClick = Date()
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        guard let timeline else {
            // The recording is already saved, so recover to the list rather than losing the run.
            try await recoverToDrafts()
            fullscreenControlsY = nil
            return
        }
        try await leaveTimeline(timeline)
        let editor = try await waitFor(.editor)
        guard let header = editorHeader(editor) else {
            throw NavigationError.message("Stopped: could not locate the editor header.")
        }
        try await click(x: 0.10, y: 1 - header.bounds.midY)
        try await confirmSaveAndExit()
        _ = try await waitFor(.drafts)
        fullscreenControlsY = nil
    }

    // Some iPhones ask "Save and exit / Continue recording" when leaving the editor.
    private func confirmSaveAndExit() async throws {
        var clicked = false
        for _ in 0..<8 {
            let observations = try await observe()
            if identifyScreen(observations) == .drafts { return }
            if !clicked, let item = observations.first(where: {
                $0.text.localizedCaseInsensitiveContains("save and exit")
                    && $0.bounds.midX < 0.7 && $0.bounds.midY > 0.5
            }) {
                try await click(x: item.bounds.midX, y: 1 - item.bounds.midY)
                clicked = true
            }
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    func openPreview() async throws {
        let editor = try await waitFor(.editor)
        try await clickLabel("Next", from: editor, region: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.2))
        let details = try await waitFor(.postDetails)
        try await clickLabel("Preview", from: details, region: CGRect(x: 0.5, y: 0.75, width: 0.5, height: 0.25))
        let preview = try await waitFor(.preview)
        let headers = preview.filter {
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare("Preview") == .orderedSame
                && $0.bounds.midY > 0.75
        }
        guard headers.count == 1, let header = headers.first else {
            throw NavigationError.message("Stopped: could not locate the preview toolbar.")
        }
        previewHeaderY = 1 - header.bounds.midY
        try await click(x: 0.91, y: 1 - header.bounds.midY)
    }

    func returnToDrafts() async throws {
        guard let headerY = previewHeaderY else {
            throw NavigationError.message("Stopped: no preview was opened by this session.")
        }
        let fullscreen = try await observe()
        let bottom = fullscreen.filter { $0.bounds.midY < 0.2 }
        guard bottom.contains(where: { $0.text.localizedCaseInsensitiveContains("Edit cover") }),
              bottom.contains(where: { $0.text.split(whereSeparator: \.isWhitespace).last?.localizedCaseInsensitiveCompare("Post") == .orderedSame }) else {
            throw NavigationError.message("Stopped: the playback controls could not be verified.")
        }
        try await click(x: 0.10, y: headerY)
        let details = try await waitFor(.postDetails)
        guard let preview = details.first(where: {
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare("Preview") == .orderedSame
                && $0.bounds.midY > 0.75
        }) else {
            throw NavigationError.message("Stopped: the post-details header could not be verified.")
        }
        try await click(x: 0.10, y: 1 - preview.bounds.midY)
        let editor = try await waitFor(.editor)
        guard let header = editorHeader(editor) else {
            throw NavigationError.message("Stopped: the editor header could not be verified.")
        }
        try await click(x: 0.10, y: 1 - header.bounds.midY)
        _ = try await waitFor(.drafts)
        previewHeaderY = nil
    }
}

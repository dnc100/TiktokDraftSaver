import AppKit
import AVFoundation
import CoreGraphics
import ScreenCaptureKit

@MainActor
final class RecorderTestApp: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var status: NSTextField!
    private var button: NSButton!
    private var stream: SCStream?
    private var recording: SCRecordingOutput?
    private var recordingURL: URL?
    private var recordingFailed = false
    private var recordingFinished = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 220),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Draft Saver Recording Test"
        window.center()

        let instructions = NSTextField(wrappingLabelWithString:
            "Leave a TikTok draft playing in iPhone Mirroring with its sound audible. " +
            "This test records the mirroring window and system audio for 8 seconds. " +
            "It does not click, edit, or post anything."
        )
        instructions.frame = NSRect(x: 20, y: 133, width: 480, height: 70)
        window.contentView?.addSubview(instructions)

        status = NSTextField(wrappingLabelWithString: "Ready.")
        status.frame = NSRect(x: 20, y: 58, width: 480, height: 70)
        window.contentView?.addSubview(status)

        button = NSButton(title: "Record 8-second test", target: self, action: #selector(startRecording))
        button.frame = NSRect(x: 20, y: 15, width: 180, height: 32)
        window.contentView?.addSubview(button)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc private func startRecording() {
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            status.stringValue = "Allow Draft Saver Recording Test under Screen & System Audio Recording, then quit and reopen this app."
            return
        }

        button.isEnabled = false
        recordingFailed = false
        recordingFinished = false
        status.stringValue = "Finding iPhone Mirroring..."
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let matching = content.windows.filter {
                    $0.owningApplication?.bundleIdentifier == "com.apple.ScreenContinuity"
                        && $0.title == "iPhone Mirroring"
                }
                guard matching.count == 1, let phoneWindow = matching.first else {
                    throw TestError.message("Could not find exactly one visible iPhone Mirroring window.")
                }
                let folder = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Movies/DraftSaver Tests", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let url = folder.appendingPathComponent("recording-\(UUID().uuidString).mp4")
                recordingURL = url

                let filter = SCContentFilter(desktopIndependentWindow: phoneWindow)
                let configuration = SCStreamConfiguration()
                configuration.width = Int(phoneWindow.frame.width * 2) / 2 * 2
                configuration.height = Int(phoneWindow.frame.height * 2) / 2 * 2
                configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                configuration.showsCursor = false
                configuration.capturesAudio = true
                configuration.excludesCurrentProcessAudio = true
                configuration.captureMicrophone = false

                let outputConfiguration = SCRecordingOutputConfiguration()
                outputConfiguration.outputURL = url
                outputConfiguration.outputFileType = .mp4
                let output = SCRecordingOutput(configuration: outputConfiguration, delegate: self)
                let capture = SCStream(filter: filter, configuration: configuration, delegate: self)
                try capture.addRecordingOutput(output)
                recording = output
                stream = capture
                try await capture.startCapture()
                status.stringValue = "Recording for 8 seconds..."
                try await Task.sleep(for: .seconds(8))
                try await capture.stopCapture()
                if recordingFailed {
                    button.isEnabled = true
                    stream = nil
                    recording = nil
                } else if !recordingFinished {
                    status.stringValue = "Finishing the recording..."
                }
            } catch {
                status.stringValue = "Recording failed: \(error.localizedDescription)"
                button.isEnabled = true
                stream = nil
                recording = nil
            }
        }
    }
}

extension RecorderTestApp: SCRecordingOutputDelegate {
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {}

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in
            recordingFailed = true
            status.stringValue = "Recording failed: \(error.localizedDescription)"
        }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in
            guard !recordingFailed, let url = recordingURL else { return }
            recordingFinished = true
            do {
                let asset = AVURLAsset(url: url)
                let videos = try await asset.loadTracks(withMediaType: .video)
                let audio = try await asset.loadTracks(withMediaType: .audio)
                let duration = try await asset.load(.duration).seconds
                guard !videos.isEmpty, duration > 0 else {
                    throw TestError.message("The file contains no usable video.")
                }
                let audioStatus = audio.isEmpty ? "No audio track was detected." : "An audio track was detected; listen to confirm it contains the draft."
                status.stringValue = "Saved: \(url.path)\n\(audioStatus)"
            } catch {
                status.stringValue = "Saved file could not be verified: \(error.localizedDescription)"
            }
            button.isEnabled = true
            stream = nil
            recording = nil
        }
    }
}

extension RecorderTestApp: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            recordingFailed = true
            status.stringValue = "Capture stopped unexpectedly: \(error.localizedDescription)"
        }
    }
}

enum TestError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = RecorderTestApp()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}

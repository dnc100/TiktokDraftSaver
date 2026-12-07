import AVFoundation
import Foundation
import ScreenCaptureKit

enum RecordingError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

@MainActor
final class DraftRecording: NSObject {
    private let window: SCWindow
    let url: URL
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var started = false
    private var finished = false
    private var failure: String?
    private(set) var capturing = false

    init(window: SCWindow, url: URL) {
        self.window = window
        self.url = url
    }

    func start() async throws {
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw RecordingError.message("Refusing to overwrite \(url.path).")
        }
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * 2) / 2 * 2
        config.height = Int(window.frame.height * 2) / 2 * 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = false
        config.showsCursor = false

        let recordingConfig = SCRecordingOutputConfiguration()
        recordingConfig.outputURL = url
        recordingConfig.outputFileType = .mp4
        let output = SCRecordingOutput(configuration: recordingConfig, delegate: self)
        let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                              configuration: config, delegate: self)
        try stream.addRecordingOutput(output)
        self.output = output
        self.stream = stream
        try await stream.startCapture()
        capturing = true
        for _ in 0..<100 {
            if let failure { throw RecordingError.message(failure) }
            if started, output.recordedDuration.seconds.isFinite,
               output.recordedDuration.seconds >= 0.25 { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw RecordingError.message("Recording did not start in time.")
    }

    func currentTime() throws -> Double {
        if let failure { throw RecordingError.message(failure) }
        guard let output, output.recordedDuration.seconds.isFinite,
              output.recordedDuration.seconds >= 0 else {
            throw RecordingError.message("The recording timeline is unavailable.")
        }
        return output.recordedDuration.seconds
    }

    func stop() async throws {
        guard let stream else { throw RecordingError.message("Recording was not started.") }
        try await stream.stopCapture()
        capturing = false
        for _ in 0..<100 {
            if let failure { throw RecordingError.message(failure) }
            if finished {
                let asset = AVURLAsset(url: url)
                let video = try await asset.loadTracks(withMediaType: .video)
                let audio = try await asset.loadTracks(withMediaType: .audio)
                let duration = try await asset.load(.duration).seconds
                guard !video.isEmpty, !audio.isEmpty, duration > 0 else {
                    throw RecordingError.message("The recording is missing video or an audio track: \(url.path)")
                }
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw RecordingError.message("Recording did not finish in time: \(url.path)")
    }

    func stopAfterFailure() async throws {
        guard capturing, let stream else { return }
        try await stream.stopCapture()
        capturing = false
    }
}

extension DraftRecording: SCRecordingOutputDelegate {
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in started = true }
    }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in finished = true }
    }
    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in failure = "Recording failed: \(error.localizedDescription)" }
    }
}

extension DraftRecording: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in failure = "Capture stopped: \(error.localizedDescription)" }
    }
}

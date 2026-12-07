import AVFoundation
import Foundation

struct PreviewCrop {
    let x: Int
    let y: Int
    let width: Int
    let height: Int

    init(windowWidth: Int, windowHeight: Int, elapsedY: CGFloat) throws {
        let w = Double(windowWidth)
        let h = Double(windowHeight)
        guard w > 0, h > 0, (0.8...1.0).contains(elapsedY) else {
            throw RecordingError.message("The full-screen player layout is unexpected.")
        }
        let fullWidth = w * 0.95
        let fullHeight = fullWidth * 16 / 9
        let width = Int(fullWidth / 18) * 18
        let height = width / 9 * 16
        let x = (windowWidth - width) / 2
        let bottom = Double(elapsedY) * h - w * 0.075
        let y = Int((bottom - fullHeight + (fullHeight - Double(height)) / 2).rounded())
        guard width > 0, height > 0, x >= 0, y >= 0,
              x + width <= windowWidth, y + height <= windowHeight else {
            throw RecordingError.message("Cannot crop this full-screen player layout safely.")
        }
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

func exportDraft(input: URL, output: URL, start: Double, duration: Double,
                 crop: PreviewCrop) async throws {
    let ffmpeg = "/opt/homebrew/bin/ffmpeg"
    guard FileManager.default.isExecutableFile(atPath: ffmpeg) else {
        throw RecordingError.message("ffmpeg is required at \(ffmpeg).")
    }
    guard !FileManager.default.fileExists(atPath: output.path) else {
        throw RecordingError.message("Refusing to overwrite \(output.path).")
    }
    guard start.isFinite, duration.isFinite, start >= 0, duration > 0 else {
        throw RecordingError.message("Invalid recording times.")
    }
    let locale = Locale(identifier: "en_US_POSIX")
    let args = ["-v", "error", "-nostdin", "-n", "-ss", String(format: "%.3f", locale: locale, start),
                "-i", input.path, "-t", String(format: "%.3f", locale: locale, duration),
                "-map", "0:v:0", "-map", "0:a:0",
                "-vf", "crop=\(crop.width):\(crop.height):\(crop.x):\(crop.y)",
                "-c:v", "libx264", "-preset", "medium", "-crf", "18",
                "-c:a", "aac", "-movflags", "+faststart", output.path]
    let result = try await Task.detached {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = args
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }.value
    guard result.0 == 0 else {
        throw RecordingError.message("Export failed: \(result.1). Original recording: \(input.path)")
    }
    let asset = AVURLAsset(url: output)
    let video = try await asset.loadTracks(withMediaType: .video)
    let audio = try await asset.loadTracks(withMediaType: .audio)
    let actualDuration = try await asset.load(.duration).seconds
    guard video.count == 1, !audio.isEmpty, actualDuration.isFinite,
          actualDuration >= max(0, duration - 0.5) else {
        throw RecordingError.message("Export validation failed. Original recording: \(input.path)")
    }
    let size = try await video[0].load(.naturalSize)
    guard Int(size.width) == crop.width, Int(size.height) == crop.height else {
        throw RecordingError.message("Export has unexpected dimensions. Original recording: \(input.path)")
    }
    try FileManager.default.removeItem(at: input)
}

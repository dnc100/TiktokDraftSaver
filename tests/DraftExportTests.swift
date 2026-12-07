import Foundation

@main
struct DraftExportTests {
    static func main() async throws {
        guard CommandLine.arguments.count == 3 else {
            fatalError("Provide synthetic input and output paths.")
        }
        let crop = try PreviewCrop(windowWidth: 636, windowHeight: 1402, elapsedY: 650.0 / 701.0)
        precondition(crop.width == 594 && crop.height == 1056)
        do {
            _ = try PreviewCrop(windowWidth: 636, windowHeight: 1402, elapsedY: 0.2)
            fatalError("Invalid layout was accepted")
        } catch RecordingError.message {}
        try await exportDraft(input: URL(fileURLWithPath: CommandLine.arguments[1]),
                              output: URL(fileURLWithPath: CommandLine.arguments[2]),
                              start: 0.1, duration: 0.5, crop: crop)
        print("Exported and validated 9:16 video with audio.")
    }
}

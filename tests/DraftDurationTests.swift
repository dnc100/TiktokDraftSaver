import CoreGraphics
import Foundation
import ImageIO

@main
struct DraftDurationTests {
    static func main() throws {
        func item(_ text: String) -> RecognizedText {
            RecognizedText(text: text, bounds: .zero)
        }
        let short = try readDraftDuration([item("00:00/00:10")])
        let twoSeconds = try readDraftDuration([item("00:00/00:02")])
        let long = try readDraftDuration([item("01:02 / 12:34")])
        precondition(short == 10)
        precondition(twoSeconds == 2)
        precondition(long == 754)
        let player = [
            RecognizedText(text: "00:00", bounds: CGRect(x: 0.05, y: 0.05, width: 0.1, height: 0.02)),
            RecognizedText(text: "00:02", bounds: CGRect(x: 0.75, y: 0.05, width: 0.1, height: 0.02))
        ]
        precondition(fullscreenStatus(player, expectedSeconds: 2, requireZero: true)?.seconds == 0)
        let ended = [
            RecognizedText(text: "00:02", bounds: CGRect(x: 0.05, y: 0.05, width: 0.1, height: 0.02)),
            player[1]
        ]
        precondition(fullscreenStatus(ended, expectedSeconds: 2, requireZero: true) == nil)
        precondition(fullscreenStatus(ended, expectedSeconds: 2, requireZero: false)?.seconds == 2)
        for invalid in [
            [item("00:00/00:00")],
            [item("00:12/00:10")],
            [item("00:00/00:10"), item("00:00/00:11")],
            [item("00:00")]
        ] {
            do {
                _ = try readDraftDuration(invalid)
                fatalError("Ambiguous duration was accepted")
            } catch DurationReadError.missingOrAmbiguous {}
        }

        guard CommandLine.arguments.count == 2,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            fatalError("Provide the trim-screen screenshot.")
        }
        let observations = try recognizeText(in: image)
        let duration = try readTimeline(observations).seconds
        precondition(duration == 10)
        print("Trim-screen duration: \(duration) seconds")
    }
}

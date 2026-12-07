import CoreGraphics
import Foundation
import ImageIO

@main
struct DraftGridTests {
    static func main() throws {
        guard CommandLine.arguments.count == 2,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            fatalError("Provide the drafts-list screenshot.")
        }
        let observations = try recognizeText(in: image)
        let count = try draftCount(observations)
        precondition(count == 2)
        let first = try GridFingerprint(image: image, centerX: 0.16, centerY: 0.35)
        let second = try GridFingerprint(image: image, centerX: 0.49, centerY: 0.35)
        let empty = try GridFingerprint(image: image, centerX: 0.81, centerY: 0.35)
        precondition(!first.isBlank && !second.isBlank && empty.isBlank)
        precondition(first.distance(to: second) > 8)
        let found = try locateAnchor(first, in: image, columnX: 0.16)
        precondition(abs(found - 0.35) < 0.015)
        print("Draft count, thumbnails, and anchor matching verified.")
    }
}

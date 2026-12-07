import CoreGraphics
import Foundation
import ImageIO

@main
struct BottomDraftRowTests {
    static func main() throws {
        guard CommandLine.arguments.count == 2,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            fatalError("Provide the screenshot of the bottom of the drafts list.")
        }
        let lastSaved = try GridFingerprint(image: image, centerX: 0.81, centerY: 0.65)
        let anchorY = try locateAnchor(lastSaved, in: image, columnX: 0.81)
        let nextY = anchorY + draftRowStep
        let lastDraft = try GridFingerprint(image: image, centerX: 50.0 / 318.0, centerY: nextY)
        precondition(isDraftRowVisible(nextY) && !lastDraft.isBlank)
        let screenshotY = nextY * CGFloat(image.height)
        precondition((1011...1270).contains(screenshotY), "The next click missed draft 13.")
        precondition(!isDraftRowVisible(0.90), "A clipped bottom row must not be accepted.")
        print("Visible last draft remains selectable at y=\(nextY).")
    }
}

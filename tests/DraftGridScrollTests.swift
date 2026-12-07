import CoreGraphics
import Foundation
import ImageIO

@main
struct DraftGridScrollTests {
    static func main() throws {
        guard CommandLine.arguments.count == 2,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            fatalError("Provide the drafts-list screenshot.")
        }
        let x: CGFloat = 0.81
        let oldY: CGFloat = 0.65
        let anchor = try GridFingerprint(image: image, centerX: x, centerY: oldY)
        for pixels in 35...120 {
            guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                          bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                fatalError("Could not create scrolled fixture.")
            }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: pixels, width: image.width, height: image.height))
            guard let scrolled = context.makeImage() else { fatalError("Could not make scrolled fixture.") }
            let found: CGFloat
            do {
                found = try locateAnchor(anchor, in: scrolled, columnX: x)
            } catch {
                throw NSError(domain: "DraftGridScrollTests", code: pixels,
                              userInfo: [NSLocalizedDescriptionKey: "Offset \(pixels): \(error.localizedDescription)"])
            }
            let expected = oldY - CGFloat(pixels) / CGFloat(image.height)
            precondition(abs(found - expected) < 0.003, "Incorrect anchor position: \(found), expected \(expected)")
        }
        guard let blankContext = CGContext(data: nil, width: image.width, height: image.height,
                                           bitsPerComponent: 8, bytesPerRow: 0,
                                           space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let blank = blankContext.makeImage() else {
            fatalError("Could not create blank fixture.")
        }
        do {
            _ = try locateAnchor(anchor, in: blank, columnX: x)
            fatalError("An absent thumbnail was accepted.")
        } catch NavigationError.message {}
        print("Sub-row scroll offsets correctly preserve the anchor.")
    }
}

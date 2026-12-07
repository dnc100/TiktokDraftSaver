import CoreGraphics
import Foundation
import ImageIO

@main
struct FullscreenOCRTests {
    static func main() throws {
        guard (3...4).contains(CommandLine.arguments.count),
              let expected = Int(CommandLine.arguments[2]),
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            fatalError("Provide the full-screen screenshot and expected duration.")
        }
        let ended = CommandLine.arguments.count == 4 && CommandLine.arguments[3] == "--ended"
        if CommandLine.arguments.count == 4 && !ended {
            precondition(CommandLine.arguments[3] == "--window")
            let player = try recognizePlayerText(in: image, expectedSeconds: expected)
            guard fullscreenElapsedY(player, expectedSeconds: expected, requireZero: true) != nil else {
                fatalError("Player time was not recognized: \(player.map(\.text))")
            }
            print("Mirroring window: full-screen 00:00 and \(expected)-second duration recognized.")
            return
        }
        guard let context = CGContext(data: nil, width: 636, height: 1402, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fatalError("Could not create padded test image.")
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 636, height: 1402))
        context.draw(image, in: CGRect(x: 16, y: 16, width: 604, height: 1310))
        guard let padded = context.makeImage() else { fatalError("Could not create padded test image.") }
        for (label, sample) in [("original", image), ("mirroring window", padded)] {
            let observations = try recognizePlayerText(in: sample, expectedSeconds: expected)
            let status = fullscreenStatus(observations, expectedSeconds: expected, requireZero: !ended)
            if status?.seconds != (ended ? expected : 0) {
                for item in observations where item.bounds.midY < 0.18 {
                    print("\(label): \(item.text) \(item.bounds)")
                }
                throw NSError(domain: "FullscreenOCRTests", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "\(label) player time was not recognized: \(observations.map(\.text))."])
            }
            if ended {
                precondition(fullscreenStatus(observations, expectedSeconds: expected, requireZero: true) == nil)
            }
            print("\(label): full-screen \(ended ? "end" : "start") and \(expected)-second duration recognized.")
        }
    }
}

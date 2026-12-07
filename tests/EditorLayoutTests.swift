import Foundation
import ImageIO

@main
struct EditorLayoutTests {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else {
            fatalError("Provide two editor screenshots with Share above Trim.")
        }
        let fixtures: [(path: String, expectedY: CGFloat, phone: CGRect, paddedY: CGFloat)] = [
            (CommandLine.arguments[1], 0.259, CGRect(x: 36, y: 0, width: 604, height: 1296), 0.295),
            (CommandLine.arguments[2], 0.250, CGRect(x: 27, y: 15, width: 603, height: 1309), 0.282)
        ]
        for fixture in fixtures {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: fixture.path) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let phone = image.cropping(to: fixture.phone),
                  let context = CGContext(data: nil, width: 636, height: 1402, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                fatalError("Could not load or pad editor screenshot.")
            }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 636, height: 1402))
            context.draw(phone, in: CGRect(x: 16, y: 16, width: 604, height: 1310))
            guard let padded = context.makeImage() else { fatalError("Could not make fixture.") }
            for (sample, expectedY) in [(image, fixture.expectedY), (padded, fixture.paddedY)] {
                let observations = try recognizeText(in: sample)
                let position = try trimPosition(in: sample, editor: observations)
                precondition(abs(position.x - 0.92) < 0.025)
                precondition(abs(position.y - expectedY) < 0.012)
                print("Trim position verified at \(position).")
            }
        }

        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: fixtures[1].path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fatalError("Could not create masked fixture.")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 560, y: image.height - 360, width: 65, height: 55))
        guard let masked = context.makeImage() else { fatalError("Could not make masked fixture.") }
        let position = try trimPosition(in: masked, editor: recognizeText(in: masked))
        precondition(abs(position.y - fixtures[1].expectedY) < 0.012)
        do {
            _ = try trimPosition(in: masked, editor: [])
            fatalError("A missing editor was accepted.")
        } catch NavigationError.message {}
        print("Position is independent of the icon background; unrecognized editors are rejected.")
    }
}

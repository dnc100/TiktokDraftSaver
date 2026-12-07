import CoreGraphics
import Foundation

func trimPosition(in image: CGImage, editor: [RecognizedText]) throws -> CGPoint {
    guard identifyScreen(editor) == .editor, let header = editorHeader(editor),
          image.width > 0, image.height > 0 else {
        throw NavigationError.message("Stopped: could not verify the editor controls.")
    }
    let aspect = CGFloat(image.width) / CGFloat(image.height)
    let y = 1 - header.bounds.midY + 0.283 * aspect
    guard (0.15...0.35).contains(y) else {
        throw NavigationError.message("Stopped: the editor has an unexpected layout.")
    }
    return CGPoint(x: 0.93, y: y)
}

// The red Next circle shares a row with the back arrow; returns its centre as a fraction from the top.
func nextButtonY(in image: CGImage) -> CGFloat? {
    guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
          image.bitsPerPixel >= 24 else { return nil }
    let step = image.bitsPerPixel / 8
    let order = image.bitmapInfo.contains(.byteOrderMask) || image.alphaInfo == .premultipliedFirst
        || image.alphaInfo == .noneSkipFirst
    var sumY = 0, sumX = 0, count = 0
    for y in Int(Double(image.height) * 0.03)..<Int(Double(image.height) * 0.2) {
        for x in Int(Double(image.width) * 0.8)..<Int(Double(image.width) * 0.98) {
            let offset = y * image.bytesPerRow + x * step
            let r = Int(bytes[offset + (order ? 2 : 0)]), g = Int(bytes[offset + 1])
            let b = Int(bytes[offset + (order ? 0 : 2)])
            if r > 200, g < 110, b > 40, b < 150 { sumY += y; sumX += x; count += 1 }
        }
    }
    guard count > Int(Double(image.width) * 0.02 * Double(image.width) * 0.02) else { return nil }
    return CGFloat(sumY) / CGFloat(count) / CGFloat(image.height)
}

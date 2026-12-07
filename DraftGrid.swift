import CoreGraphics
import Foundation

let draftRowStep: CGFloat = 135.0 / 701.0

func isDraftRowVisible(_ centerY: CGFloat) -> Bool {
    (0.25...0.875).contains(centerY)
}

func visibleDraftCount(_ observations: [RecognizedText]) throws -> Int? {
    let regex = try NSRegularExpression(pattern: #"(?i)\b(\d+)\s+drafts?\b"#)
    var counts: [Int] = []
    for observation in observations where observation.bounds.midY > 0.75 {
        let text = observation.text
        let range = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: range) {
            if let range = Range(match.range(at: 1), in: text), let count = Int(text[range]) {
                counts.append(count)
            }
        }
    }
    guard counts.count <= 1 else {
        throw NavigationError.message("Stopped: could not read one draft count.")
    }
    return counts.first
}

func draftCount(_ observations: [RecognizedText]) throws -> Int {
    guard let count = try visibleDraftCount(observations) else {
        throw NavigationError.message("Stopped: could not read one draft count.")
    }
    return count
}

func matchesDraftsList(_ observations: [RecognizedText], expectedCount: Int,
                       allowHiddenCount: Bool) throws -> Bool {
    guard identifyScreen(observations) == .drafts else { return false }
    if let count = try visibleDraftCount(observations) {
        return count == expectedCount
    }
    return allowHiddenCount
}

struct GridFingerprint {
    let pixels: [UInt8]

    init(image: CGImage, centerX: CGFloat, centerY: CGFloat) throws {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let rect = CGRect(x: (centerX - 0.06) * width, y: (centerY - 0.045) * height,
                          width: 0.12 * width, height: 0.09 * height).integral
        guard rect.minX >= 0, rect.minY >= 0, rect.maxX <= width, rect.maxY <= height,
              let crop = image.cropping(to: rect) else {
            throw NavigationError.message("Stopped: draft thumbnail is not fully visible.")
        }
        var buffer = [UInt8](repeating: 0, count: 16 * 16 * 4)
        let ok = buffer.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 16, height: 16,
                                          bitsPerComponent: 8, bytesPerRow: 16 * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            return true
        }
        guard ok else { throw NavigationError.message("Could not inspect a draft thumbnail.") }
        self.pixels = stride(from: 0, to: buffer.count, by: 4).flatMap {
            [buffer[$0], buffer[$0 + 1], buffer[$0 + 2]]
        }
    }

    func distance(to other: GridFingerprint) -> Double {
        guard pixels.count == other.pixels.count, !pixels.isEmpty else { return .infinity }
        return Double(zip(pixels, other.pixels).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) })
            / Double(pixels.count)
    }

    var isBlank: Bool {
        guard !pixels.isEmpty else { return true }
        return (0..<3).allSatisfy { channel in
            let values = stride(from: channel, to: pixels.count, by: 3).map { Int(pixels[$0]) }
            return (values.max() ?? 0) - (values.min() ?? 0) < 8
        }
    }
}

func locateAnchor(_ anchor: GridFingerprint, in image: CGImage, columnX: CGFloat) throws -> CGFloat {
    var matches: [(y: CGFloat, distance: Double)] = []
    for step in 0...1000 {
        let y = 0.25 + CGFloat(step) * 0.0005
        let candidate = try GridFingerprint(image: image, centerX: columnX, centerY: y)
        matches.append((y, anchor.distance(to: candidate)))
    }
    guard let best = matches.min(by: { $0.distance < $1.distance }),
          best.distance <= 8 else {
        let closest = matches.min(by: { $0.distance < $1.distance })
        let detail = closest.map { String(format: " (closest difference %.1f at y=%.2f)", $0.distance, $0.y) } ?? ""
        throw NavigationError.message("Stopped: could not find the previous thumbnail after scrolling\(detail).")
    }
    let other = matches.filter { abs($0.y - best.y) >= 0.07 }.map(\.distance).min() ?? .infinity
    guard other - best.distance >= 3 else {
        throw NavigationError.message("Stopped: scrolling produced an ambiguous thumbnail match.")
    }
    return best.y
}

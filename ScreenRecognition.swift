import CoreGraphics
import Foundation
import ImageIO
import Vision

struct RecognizedText {
    let text: String
    // Vision coordinates have their origin at the bottom left.
    let bounds: CGRect
}

enum ScreenRecognitionError: LocalizedError {
    case playerControls
    var errorDescription: String? { "Could not inspect the player controls." }
}

func recognizePlayerText(in image: CGImage, expectedSeconds: Int) throws -> [RecognizedText] {
    let narrow = try recognizePlayerText(in: image, fullWidth: false)
    if fullscreenStatus(narrow, expectedSeconds: expectedSeconds, requireZero: false) != nil {
        return narrow
    }
    let wide = try recognizePlayerText(in: image, fullWidth: true)
    if fullscreenStatus(wide, expectedSeconds: expectedSeconds, requireZero: false) != nil {
        return wide
    }
    return narrow
}

private func recognizePlayerText(in image: CGImage, fullWidth: Bool) throws -> [RecognizedText] {
    let startY = image.height * 4 / 5
    let height = image.height - startY
    let regions: [(start: Int, end: Int)] = fullWidth ? [(0, image.width)] : [
        (0, image.width * 3 / 10),
        (image.width * 65 / 100, (image.width * 85 + 99) / 100)
    ]
    var result: [RecognizedText] = []
    for region in regions {
        let width = region.end - region.start
        guard let crop = image.cropping(to: CGRect(x: region.start, y: startY, width: width, height: height)),
              let context = CGContext(data: nil, width: crop.width * 2, height: crop.height * 2,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ScreenRecognitionError.playerControls
        }
        context.interpolationQuality = .high
        context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width * 2, height: crop.height * 2))
        guard let enlarged = context.makeImage() else {
            throw ScreenRecognitionError.playerControls
        }
        let xOffset = CGFloat(region.start) / CGFloat(image.width)
        let xFraction = CGFloat(width) / CGFloat(image.width)
        let yFraction = CGFloat(height) / CGFloat(image.height)
        result += try recognizeText(in: enlarged).map {
            RecognizedText(text: $0.text,
                           bounds: CGRect(x: xOffset + $0.bounds.minX * xFraction,
                                          y: $0.bounds.minY * yFraction,
                                          width: $0.bounds.width * xFraction,
                                          height: $0.bounds.height * yFraction))
        }
    }
    return result
}

enum DraftScreen: String {
    case drafts, editor, postDetails, preview, unknown
}

func recognizeText(in image: CGImage) throws -> [RecognizedText] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { observation in
        guard let candidate = observation.topCandidates(1).first,
              candidate.confidence >= 0.5 else { return nil }
        return RecognizedText(text: candidate.string, bounds: observation.boundingBox)
    }
}

func editorHeader(_ observations: [RecognizedText]) -> RecognizedText? {
    let candidates = observations.filter {
        (0.25...0.75).contains($0.bounds.midX) && (0.78...0.91).contains($0.bounds.midY)
            && $0.bounds.width > 0.07
    }
    return candidates.count == 1 ? candidates.first : nil
}

func identifyScreen(_ text: [RecognizedText]) -> DraftScreen {
    func has(_ word: String, in region: CGRect) -> Bool {
        text.contains {
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
                .localizedCaseInsensitiveCompare(word) == .orderedSame
                && region.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY))
        }
    }
    let top = CGRect(x: 0, y: 0.75, width: 1, height: 0.25)
    let bottom = CGRect(x: 0, y: 0, width: 1, height: 0.2)
    let post = text.contains {
        let words = $0.text.split(whereSeparator: \.isWhitespace)
        return words.last?.localizedCaseInsensitiveCompare("Post") == .orderedSame
            && bottom.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY))
            && $0.bounds.midX > 0.5
    }

    if has("Select", in: top),
       text.contains(where: { $0.text.localizedCaseInsensitiveContains("Sort by:") && top.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }) {
        let hasTitle = text.contains {
            $0.text.localizedCaseInsensitiveContains("drafts")
                && top.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY))
        }
        if hasTitle || (has("Uses effect", in: top) && has("Uses template", in: top)) {
            return .drafts
        }
    }
    if has("Next", in: bottom), has("Your Story", in: bottom), editorHeader(text) != nil {
        return .editor
    }
    if has("Preview", in: top), post,
       text.contains(where: { $0.text.localizedCaseInsensitiveContains("Drafts") && bottom.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }) {
        return .postDetails
    }
    if post,
       text.contains(where: { $0.text.localizedCaseInsensitiveContains("Edit cover") && bottom.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }) {
        return has("Preview", in: top) ? .preview : .unknown
    }
    return .unknown
}

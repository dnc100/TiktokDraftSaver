import CoreGraphics
import Foundation
import ImageIO

@main
struct ScreenRecognitionTests {
    static func main() throws {
        func item(_ value: String, x: CGFloat, y: CGFloat) -> RecognizedText {
            RecognizedText(text: value, bounds: CGRect(x: x, y: y, width: 0.1, height: 0.02))
        }
        let incompleteEditor = [
            item("Next", x: 0.7, y: 0.05),
            item("Your Story", x: 0.2, y: 0.05)
        ]
        let ambiguousPost = [
            item("Preview", x: 0.8, y: 0.9),
            item("Post", x: 0.7, y: 0.05),
            item("Edit cover", x: 0.7, y: 0.7)
        ]
        precondition(identifyScreen(incompleteEditor) == .unknown)
        precondition(identifyScreen(ambiguousPost) == .unknown)

        let paths = CommandLine.arguments.dropFirst()
        guard paths.count == 5 else {
            fatalError("Provide the five ordered screenshots.")
        }
        let expected: [DraftScreen] = [.drafts, .editor, .postDetails, .preview, .unknown]
        for (path, screen) in zip(paths, expected) {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                fatalError("Cannot load screenshot: \(path)")
            }
            let observations = try recognizeText(in: image)
            let actual = identifyScreen(observations)
            guard actual == screen else {
                for item in observations {
                    print("\(item.text) \(item.bounds)")
                }
                throw NSError(domain: "ScreenRecognitionTests", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Expected \(screen.rawValue), got \(actual.rawValue)"])
            }
            print("\(screen.rawValue): OK")
        }
    }
}

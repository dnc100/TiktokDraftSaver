import CoreGraphics
import Foundation
import ImageIO

@main
struct ScrolledDraftsTests {
    static func main() throws {
        func item(_ text: String) -> RecognizedText {
            RecognizedText(text: text, bounds: CGRect(x: 0.1, y: 0.8, width: 0.2, height: 0.02))
        }

        let controls = [item("Select"), item("Sort by: File size"),
                        item("Uses effect"), item("Uses template")]
        let atTop = controls + [item("13 drafts")]
        let wrongCount = controls + [item("12 drafts")]
        let ambiguousCount = atTop + [item("12 drafts")]

        precondition(identifyScreen(controls) == .drafts)
        precondition(identifyScreen(Array(controls.dropLast())) == .unknown)
        let visible = try matchesDraftsList(atTop, expectedCount: 13, allowHiddenCount: false)
        let hiddenBeforeScroll = try matchesDraftsList(controls, expectedCount: 13, allowHiddenCount: false)
        let hiddenAfterScroll = try matchesDraftsList(controls, expectedCount: 13, allowHiddenCount: true)
        let changed = try matchesDraftsList(wrongCount, expectedCount: 13, allowHiddenCount: true)
        precondition(visible && !hiddenBeforeScroll && hiddenAfterScroll && !changed)
        do {
            _ = try matchesDraftsList(ambiguousCount, expectedCount: 13, allowHiddenCount: true)
            fatalError("Ambiguous draft count was accepted")
        } catch NavigationError.message {}

        guard CommandLine.arguments.count == 2,
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            fatalError("Provide the scrolled drafts screenshot.")
        }
        let observations = try recognizeText(in: image)
        let recognized = try matchesDraftsList(observations, expectedCount: 13, allowHiddenCount: true)
        guard recognized else {
            for observation in observations {
                print("\(observation.text) \(observation.bounds)")
            }
            fatalError("Could not recognize the scrolled drafts screenshot.")
        }
        print("Scrolled drafts recognition and count safeguards verified.")
    }
}

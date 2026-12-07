import Foundation

enum DurationReadError: LocalizedError {
    case missingOrAmbiguous

    var errorDescription: String? {
        "Could not confidently read a single draft duration from the trim screen."
    }
}

func readDraftDuration(_ observations: [RecognizedText]) throws -> Int {
    let pattern = #"(?<!\d)(\d{1,2}):([0-5]\d)\s*/\s*(\d{1,2}):([0-5]\d)(?!\d)"#
    let regex = try NSRegularExpression(pattern: pattern)
    var durations: [Int] = []
    for observation in observations {
        let text = observation.text
        let range = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: range) {
            let values = (1...4).compactMap { index -> Int? in
                guard let range = Range(match.range(at: index), in: text) else { return nil }
                return Int(text[range])
            }
            guard values.count == 4 else { continue }
            let elapsed = values[0] * 60 + values[1]
            let total = values[2] * 60 + values[3]
            if total > 0, elapsed <= total {
                durations.append(total)
            }
        }
    }
    guard durations.count == 1, let duration = durations.first else {
        throw DurationReadError.missingOrAmbiguous
    }
    return duration
}

func readTimeline(_ observations: [RecognizedText]) throws -> (seconds: Int, timerY: CGFloat) {
    let region = observations.filter {
        $0.bounds.midX < 0.5 && (0.3...0.6).contains($0.bounds.midY)
    }
    let toolNames = ["Edit", "Sound", "Text", "Effects", "Magic", "Captions", "Overlay", "Stickers"]
    let visibleTools = toolNames.filter { name in
        observations.contains {
            $0.bounds.midY < 0.15 && $0.text.localizedCaseInsensitiveContains(name)
        }
    }
    guard !visibleTools.isEmpty else { throw DurationReadError.missingOrAmbiguous }

    func normalized(_ text: String) -> String {
        String(text.filter { !$0.isWhitespace }).replacingOccurrences(of: "|", with: "/")
            .replacingOccurrences(of: "\\", with: "/")
    }
    // Prefer one observation holding the whole label, then fall back to a row split by OCR.
    for item in region {
        if let seconds = try? readDraftDuration([RecognizedText(text: normalized(item.text), bounds: item.bounds)]) {
            return (seconds, 1 - item.bounds.midY)
        }
    }
    let rows = Dictionary(grouping: region) { Int($0.bounds.midY * 100) }
    for row in rows.values {
        let joined = row.sorted { $0.bounds.minX < $1.bounds.minX }.map(\.text).joined()
        if let seconds = try? readDraftDuration([RecognizedText(text: normalized(joined), bounds: row[0].bounds)]) {
            return (seconds, 1 - row[0].bounds.midY)
        }
    }
    throw DurationReadError.missingOrAmbiguous
}

func fullscreenStatus(_ observations: [RecognizedText], expectedSeconds: Int,
                      requireZero: Bool) -> (seconds: Int, y: CGFloat)? {
    var elapsed: [(seconds: Int, y: CGFloat)] = []
    var totals: [Int] = []
    for item in observations where item.bounds.midY < 0.18 {
        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              let minutes = Int(parts[0]), let seconds = Int(parts[1]), seconds < 60 else { continue }
        let value = minutes * 60 + seconds
        if item.bounds.midX < 0.3 { elapsed.append((value, 1 - item.bounds.midY)) }
        if item.bounds.midX > 0.65 { totals.append(value) }
    }
    // Vision sometimes reads a short total such as 00:09 as 60:00; an hour-long
    // total is implausible for a draft, so it is treated as an unreadable label.
    guard elapsed.count == 1, totals.count == 1,
          totals[0] == expectedSeconds || totals[0] >= 3600,
          elapsed[0].seconds <= expectedSeconds,
          !requireZero || elapsed[0].seconds == 0 else { return nil }
    return elapsed[0]
}

func fullscreenElapsedY(_ observations: [RecognizedText], expectedSeconds: Int,
                        requireZero: Bool) -> CGFloat? {
    fullscreenStatus(observations, expectedSeconds: expectedSeconds, requireZero: requireZero)?.y
}

// The Next arrow shares a row with the back arrow, so its height locates the back button.
func timelineBackY(_ observations: [RecognizedText], timerY: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
    if let arrow = observations.first(where: {
        $0.bounds.midX > 0.85 && $0.bounds.midY > 0.88
            && ["→", "->", "➔", "➜"].contains($0.text.trimmingCharacters(in: .whitespaces))
    }) {
        return 1 - arrow.bounds.midY
    }
    return timerY - 0.94 * width / height
}

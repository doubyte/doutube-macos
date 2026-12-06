import Foundation

/// Tracks OCR text candidates across video frames and confirms burned-in hard subtitles
/// only when subtitle text changes across frames (filtering out static watermarks and logos).
public struct HardSubtitleTracker: Sendable {
    private var videoID = ""
    private var firstCandidate: String?
    private var confirmed = false

    public init() {}

    public mutating func reset(videoID: String = "") {
        self.videoID = videoID
        firstCandidate = nil
        confirmed = false
    }

    public mutating func recordSample(videoID: String, rawOCRText: String?, language: String = "auto") -> Bool {
        guard !videoID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if self.videoID != videoID { reset(videoID: videoID) }
        if confirmed { return false }

        guard let candidate = Self.normalizeSubtitleCandidate(rawOCRText, language: language) else { return false }
        guard let first = firstCandidate else {
            firstCandidate = candidate
            return false
        }

        // Require subtitle text to change across frames so static watermarks,
        // channel banners, or title cards do not trigger a false positive.
        if Self.computeSimilarity(first, candidate) >= 0.72 { return false }

        confirmed = true
        return true
    }

    public static func normalizeSubtitleCandidate(_ rawText: String?, language: String = "auto") -> String? {
        guard let rawText, !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var cjkCount = 0
        var latinCount = 0
        var letterCount = 0
        var output = ""
        output.reserveCapacity(rawText.count)
        for scalar in rawText.unicodeScalars {
            if isCJK(scalar) {
                cjkCount += 1
                letterCount += 1
                output.unicodeScalars.append(scalar)
            } else if (0x41...0x5A).contains(scalar.value) {
                latinCount += 1
                letterCount += 1
                output.unicodeScalars.append(UnicodeScalar(scalar.value + 32)!)
            } else if (0x61...0x7A).contains(scalar.value) {
                latinCount += 1
                letterCount += 1
                output.unicodeScalars.append(scalar)
            } else if language == "all" && CharacterSet.letters.contains(scalar) {
                letterCount += 1
                output.append(String(scalar).lowercased())
            }
        }
        switch language {
        case "zh", "ja", "ko":
            return cjkCount >= 3 ? output : nil
        case "en":
            return latinCount >= 8 ? output : nil
        case "all":
            return (cjkCount >= 3 || letterCount >= 8) ? output : nil
        default:
            return (cjkCount >= 3 || latinCount >= 8) ? output : nil
        }
    }

    public static func computeSimilarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1.0 }
        let charsA = Array(a)
        let charsB = Array(b)
        if charsA.count < 2 || charsB.count < 2 { return 0.0 }

        var bigrams: [String: Int] = [:]
        bigrams.reserveCapacity(charsA.count)
        for i in 0..<(charsA.count - 1) {
            let bg = String([charsA[i], charsA[i + 1]])
            bigrams[bg, default: 0] += 1
        }

        var overlap = 0
        for i in 0..<(charsB.count - 1) {
            let bg = String([charsB[i], charsB[i + 1]])
            if let count = bigrams[bg], count > 0 {
                overlap += 1
                bigrams[bg] = count - 1
            }
        }
        return (2.0 * Double(overlap)) / Double((charsA.count - 1) + (charsB.count - 1))
    }

    private static func isCJK(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v) ||
            (0x3400...0x4DBF).contains(v) ||
            (0x3040...0x30FF).contains(v) ||
            (0xAC00...0xD7AF).contains(v)
    }
}

import CryptoKit
import Foundation

public struct SponsorSegment: Codable, Equatable, Sendable {
    public let uuid: String
    public let category: String
    public let start: Double
    public let end: Double
    public let label: String

    public init(uuid: String, category: String, start: Double, end: Double) {
        self.uuid = uuid
        self.category = category
        self.start = start
        self.end = end
        self.label = Self.displayLabel(for: category)
    }

    public static func displayLabel(for category: String) -> String {
        switch category {
        case "sponsor": return "赞助商广告"
        case "selfpromo": return "自我推广"
        case "intro": return "片头"
        case "outro": return "片尾"
        case "interaction": return "求关注/互动"
        default: return "跳过片段"
        }
    }
}

public enum SponsorBlockCodec {
    public static func hashPrefix(for videoID: String) -> String {
        let digest = SHA256.hash(data: Data(videoID.utf8))
        return digest.prefix(2).map { String(format: "%02x", $0) }.joined()
    }

    public static func lookupURL(for videoID: String) -> URL? {
        guard YouTubeLink.validID(videoID) else { return nil }
        let prefix = hashPrefix(for: videoID)
        return URL(string: "https://sponsor.ajay.app/api/skipSegments/\(prefix)?categories=%5B%22sponsor%22%2C%22selfpromo%22%2C%22intro%22%2C%22outro%22%2C%22interaction%22%5D")
    }

    public static func parseResponse(_ data: Data, videoID: String) -> [SponsorSegment] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var result: [SponsorSegment] = []
        for entry in root {
            guard (entry["videoID"] as? String) == videoID,
                  let segments = entry["segments"] as? [[String: Any]] else { continue }
            for seg in segments {
                guard let bounds = seg["segment"] as? [Any], bounds.count >= 2,
                      let start = (bounds[0] as? NSNumber)?.doubleValue,
                      let end = (bounds[1] as? NSNumber)?.doubleValue,
                      start.isFinite, end.isFinite, end > start + 0.3 else { continue }
                let category = (seg["category"] as? String) ?? "sponsor"
                let uuid = (seg["UUID"] as? String) ?? UUID().uuidString
                result.append(SponsorSegment(uuid: uuid, category: category, start: start, end: end))
            }
        }
        return result.sorted { $0.start < $1.start }
    }

    public static func findSegmentToSkip(in segments: [SponsorSegment], at position: Double, skipped: Set<String>) -> SponsorSegment? {
        for segment in segments where !skipped.contains(segment.uuid) {
            if position >= segment.start && position < segment.end - 0.4 {
                return segment
            }
        }
        return nil
    }

    public static func json(_ segments: [SponsorSegment]) -> String {
        guard let data = try? JSONEncoder().encode(segments),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }
}

import Foundation

public enum YouTubeLink {
    public static func videoID(from input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if validID(value) { return value }
        let candidate = value.contains("://") ? value : "https://" + value
        guard let components = URLComponents(string: candidate),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""), components.user == nil,
              let host = components.host?.lowercased() else { return nil }
        let segments = components.path.split(separator: "/").map(String.init)
        var id: String?
        if ["youtu.be", "www.youtu.be"].contains(host), segments.count == 1 {
            id = segments.first
        } else if ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtube-nocookie.com", "www.youtube-nocookie.com"].contains(host) {
            if components.path == "/watch" { id = components.queryItems?.first(where: { $0.name == "v" })?.value }
            else if segments.count == 2, ["embed", "shorts", "live", "v"].contains(segments[0]) { id = segments[1] }
        }
        return id.flatMap { validID($0) ? $0 : nil }
    }
    public static func validID(_ id: String) -> Bool {
        id.utf8.count == 11 && id.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }
    }
    public static func startTime(from input: String) -> Double? {
        guard let url = URLComponents(string: input), let raw = url.queryItems?.first(where: { $0.name == "t" || $0.name == "start" })?.value else { return nil }
        if let seconds = Double(raw), seconds.isFinite, seconds >= 0 { return min(seconds, 359_999_999) }
        return ISO8601Duration.parse("PT" + raw.uppercased())
    }
}

public enum ISO8601Duration {
    public static func parse(_ text: String) -> Double? {
        let pattern = #"^P(?:(\d+(?:\.\d+)?)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), text != "P", text != "PT" else { return nil }
        let units: [Double] = [86400, 3600, 60, 1]
        var seconds = 0.0
        for index in 1...4 {
            if let range = Range(match.range(at: index), in: text), let number = Double(text[range]) { seconds += number * units[index - 1] }
        }
        return seconds.isFinite ? seconds : nil
    }
}


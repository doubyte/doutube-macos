import Foundation

public enum WebsitePage: String, CaseIterable, Hashable, Sendable {
    case home, subscriptions, history, watchLater, liked, playlists, account
    public var title: String {
        switch self {
        case .home: return "首页"
        case .subscriptions: return "订阅"
        case .history: return "观看记录"
        case .watchLater: return "稍后观看"
        case .liked: return "喜欢的视频"
        case .playlists: return "播放列表"
        case .account: return "账号"
        }
    }
    public var icon: String {
        switch self {
        case .home: return "house"
        case .subscriptions: return "rectangle.stack"
        case .history: return "clock.arrow.circlepath"
        case .watchLater: return "clock"
        case .liked: return "hand.thumbsup"
        case .playlists: return "list.bullet.rectangle"
        case .account: return "person.crop.circle"
        }
    }
    public var url: URL {
        let path: String
        switch self {
        case .home: path = "/"
        case .subscriptions: path = "/feed/subscriptions"
        case .history: path = "/feed/history"
        case .watchLater: path = "/playlist?list=WL"
        case .liked: path = "/playlist?list=LL"
        case .playlists: path = "/feed/playlists"
        case .account: path = "/account"
        }
        return URL(string: "https://www.youtube.com" + path)!
    }
}

public enum WebsiteNavigation: Equatable, Sendable { case internalPage, externalBrowser, blocked }

public enum WebsitePolicy {
    public static let switchAccountURL = URL(string: "https://accounts.google.com/AccountChooser?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F")!
    public static let signInURL = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F")!
    public static func secureHost(_ url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return nil }
        return url.host?.lowercased()
    }
    public static func isYouTube(_ url: URL) -> Bool {
        guard let host = secureHost(url) else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtu.be"
    }
    public static func isAuthentication(_ url: URL) -> Bool {
        guard let host = secureHost(url) else { return false }
        return host == "accounts.google.com" || host == "consent.google.com" ||
            (isYouTube(url) && ["/signin", "/signin/", "/ServiceLogin"].contains(url.path))
    }
    public static func canCustomize(_ url: URL) -> Bool {
        guard let host = secureHost(url), ["www.youtube.com", "youtube.com"].contains(host) else { return false }
        return !isAuthentication(url) && !url.path.hasPrefix("/s/") && !url.path.hasPrefix("/embed/")
    }
    public static func supportsContentDensity(_ url: URL?) -> Bool {
        guard let url, canCustomize(url) else { return false }
        return ["/", "/results", "/feed/subscriptions", "/feed/history", "/feed/playlists", "/playlist"].contains(url.path) ||
            url.path.hasPrefix("/channel/") || url.path.hasPrefix("/@")
    }
    public static func navigation(for url: URL) -> WebsiteNavigation {
        if url.absoluteString == "about:blank" { return .internalPage }
        guard secureHost(url) != nil else { return .blocked }
        if isYouTube(url) || isAuthentication(url) { return .internalPage }
        return .externalBrowser
    }
    public static func watch(_ id: String, time: Double? = nil) -> URL {
        guard YouTubeLink.validID(id), var components = URLComponents(string: "https://www.youtube.com/watch") else {
            return WebsitePage.home.url
        }
        components.queryItems = [URLQueryItem(name: "v", value: id)]
        if let time, time.isFinite, time >= 0 {
            components.queryItems?.append(URLQueryItem(name: "t", value: "\(Int(min(time, 359_999_999)))s"))
        }
        return components.url ?? WebsitePage.home.url
    }
    public static func searchOrNavigate(_ input: String) -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = YouTubeLink.videoID(from: text) { return watch(id, time: YouTubeLink.startTime(from: text)) }
        let candidate = text.contains("://") ? text : "https://" + text
        if let url = URL(string: candidate), isYouTube(url) { return url }
        return searchURL(text)
    }
    public static func searchQuery(_ url: URL?) -> String? {
        guard let url, url.path == "/results",
              let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQueryItems?.first(where: { $0.name == "search_query" })?.value else { return nil }
        // YouTube uses form encoding: raw '+' means space; %2B means a plus.
        return raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
    }
    private static func searchURL(_ query: String) -> URL {
        guard var parts = URLComponents(string: "https://www.youtube.com/results") else { return WebsitePage.home.url }
        parts.queryItems = [URLQueryItem(name: "search_query", value: query)]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url ?? WebsitePage.home.url
    }
    /// Only public destinations may be restored, never authentication URLs or arbitrary queries.
    public static func restorableURL(_ url: URL?) -> URL? {
        guard let url, isYouTube(url), !isAuthentication(url) else { return nil }
        if let id = YouTubeLink.videoID(from: url.absoluteString) { return watch(id) }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let query = searchQuery(url) {
            return searchURL(query)
        }
        if url.path == "/playlist", let list = items.first(where: { $0.name == "list" })?.value {
            guard var result = URLComponents(string: "https://www.youtube.com/playlist") else { return nil }
            result.queryItems = [URLQueryItem(name: "list", value: list)]; return result.url
        }
        if ["/", "/feed/subscriptions", "/feed/history", "/feed/playlists", "/account"].contains(url.path) {
            return URL(string: "https://www.youtube.com" + url.path)
        }
        if url.path.hasPrefix("/channel/UC") || url.path.hasPrefix("/@") {
            guard var result = URLComponents(string: "https://www.youtube.com") else { return nil }
            result.path = url.path; return result.url
        }
        return nil
    }
    public static func diagnosticAddress(_ url: URL?) -> String {
        guard let url, let host = url.host else { return "" }
        return "\(url.scheme ?? "https")://\(host)\(url.path)"
    }
}

public struct ShellPreferences: Codable, Equatable, Sendable {
    public var theme = "system"
    public var enhancedLayout = true
    public var theater = true
    public var focusByDefault = false
    public var quality = "auto"
    public var restoreLastPage = true
    public var density = "comfortable"
    public var cleanFeed = true
    public var sponsorBlock = true
    public var autoDisableCcOnHardSub = true
    public var hardSubLanguage = "auto"
    public init() {}
    private enum CodingKeys: String, CodingKey { case theme, enhancedLayout, theater, focusByDefault, quality, restoreLastPage, density, cleanFeed, sponsorBlock, autoDisableCcOnHardSub, hardSubLanguage }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "system"
        enhancedLayout = try c.decodeIfPresent(Bool.self, forKey: .enhancedLayout) ?? true
        theater = try c.decodeIfPresent(Bool.self, forKey: .theater) ?? true
        focusByDefault = try c.decodeIfPresent(Bool.self, forKey: .focusByDefault) ?? false
        quality = try c.decodeIfPresent(String.self, forKey: .quality) ?? "auto"
        restoreLastPage = try c.decodeIfPresent(Bool.self, forKey: .restoreLastPage) ?? true
        density = try c.decodeIfPresent(String.self, forKey: .density) ?? "comfortable"
        cleanFeed = try c.decodeIfPresent(Bool.self, forKey: .cleanFeed) ?? true
        sponsorBlock = try c.decodeIfPresent(Bool.self, forKey: .sponsorBlock) ?? true
        autoDisableCcOnHardSub = try c.decodeIfPresent(Bool.self, forKey: .autoDisableCcOnHardSub) ?? true
        hardSubLanguage = try c.decodeIfPresent(String.self, forKey: .hardSubLanguage) ?? "auto"
        validate()
    }
    public mutating func validate() {
        if !["comfortable", "compact"].contains(density) { density = "comfortable" }
        if !["system", "dark", "light"].contains(theme) { theme = "system" }
        if !["auto", "highest", "hd2160", "hd1440", "hd1080", "hd720"].contains(quality) { quality = "auto" }
        if !["auto", "zh", "en", "ja", "ko", "all"].contains(hardSubLanguage) { hardSubLanguage = "auto" }
    }
    public var json: String { String(data: (try? JSONEncoder().encode(self)) ?? Data("{}".utf8), encoding: .utf8) ?? "{}" }
}

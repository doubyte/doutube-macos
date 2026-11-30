import AppKit
import SwiftUI
import FrameCore

@MainActor
final class AppModel: ObservableObject {
    @Published var query = ""
    @Published var showLinkSheet = false
    @Published var showSignOutConfirm = false
    @Published var preferences: ShellPreferences {
        didSet {
            // Mutating a @Published value inside its observer writes it back and
            // re-enters didSet. Normalize a copy, with at most one correction.
            var validated = preferences
            validated.validate()
            if validated != preferences { preferences = validated; return }
            if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: preferencesKey) }
            website.apply(preferences)
        }
    }
    let website: WebsiteController
    private let preferencesKey: String
    private let defaults: UserDefaults
    private var started = false
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let args = ProcessInfo.processInfo.arguments
        let report = args.firstIndex(of: "--web-smoke-test").flatMap { args.indices.contains($0 + 1) ? URL(fileURLWithPath: args[$0 + 1]) : nil }
        preferencesKey = report == nil ? "shell-preferences-v4" : "test-shell-preferences-v4"
        let oldKey = report == nil ? "shell-preferences-v31" : "test-shell-preferences-v31"
        let upgrading = defaults.data(forKey: preferencesKey) == nil
        var preferences = (defaults.data(forKey: preferencesKey) ?? defaults.data(forKey: oldKey))
            .flatMap { try? JSONDecoder().decode(ShellPreferences.self, from: $0) } ?? ShellPreferences()
        if upgrading { preferences.enhancedLayout = true }
        preferences.validate()
        if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: preferencesKey) }
        self.preferences = preferences
        website = WebsiteController(preferences: preferences, defaults: defaults, testReport: report)
    }
    func start() {
        guard !started else { return }; started = true
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--account-check") { website.open(WebsitePage.account.url) }
        else if website.isTestProfile { website.open(WebsitePolicy.watch("M7lc1UVf-VE")) }
        else if preferences.restoreLastPage, let saved = defaults.string(forKey: "last-content-url-v3"),
                let url = WebsitePolicy.restorableURL(URL(string: saved)) { website.open(url) }
        else { website.open(WebsitePage.home.url) }
    }
    func navigate(_ page: WebsitePage) { website.navigate(page.url) }
    func submitQuery() {
        let input = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        website.navigate(WebsitePolicy.searchOrNavigate(input))
    }
}

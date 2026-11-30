import Foundation
import FrameCore

var count = 0
func expect(_ value: @autoclosure () -> Bool, _ message: String) {
    guard value() else { fatalError("FAIL: " + message) }; count += 1
}
func url(_ value: String) -> URL { URL(string: value)! }
let id = "M7lc1UVf-VE"
for link in [id, "https://youtu.be/\(id)", "https://www.youtube.com/watch?v=\(id)&list=x",
             "youtube.com/watch?v=\(id)", "https://m.youtube.com/watch?v=\(id)",
             "https://www.youtube.com/shorts/\(id)", "https://www.youtube.com/live/\(id)"] {
    expect(YouTubeLink.videoID(from: link) == id, "supported video link")
}
for link in ["https://youtube.com.evil.test/watch?v=\(id)", "https://youtube.com@evil.test/watch?v=\(id)",
             "javascript:alert(1)", "https://youtu.be/too-short", "https://youtu.be/\(id)/extra", "file:///watch?v=\(id)"] {
    expect(YouTubeLink.videoID(from: link) == nil, "reject false video host")
}
expect(YouTubeLink.startTime(from: "https://youtu.be/\(id)?t=1h2m3s") == 3723, "explicit time")
expect(YouTubeLink.startTime(from: "https://youtu.be/\(id)?t=-1") == nil, "negative time")
expect(WebsitePolicy.watch(id).absoluteString == "https://www.youtube.com/watch?v=\(id)", "omit resume override")
expect(WebsitePolicy.watch(id, time: 45).query == "v=\(id)&t=45s", "explicit time retained")
expect(WebsitePolicy.watch("bad") == WebsitePage.home.url, "invalid video fallback")
for source in ["https://www.youtube.com/", "https://youtube.com/watch?v=x", "https://m.youtube.com/", "https://youtu.be/\(id)",
               "https://accounts.google.com/ServiceLogin?continue=x", "https://accounts.google.com/v3/signin/identifier",
               "https://consent.google.com/", "https://www.youtube.com/account", "https://www.youtube.com:443/"] {
    expect(WebsitePolicy.navigation(for: url(source)) == .internalPage, "normal website account flow stays in app")
}
for source in ["http://youtube.com/", "https://www.youtube.com:444/", "https://user@youtube.com/", "https://u:p@youtube.com/",
               "file:///tmp/test", "javascript:alert(1)", "data:text/html,x", "https://accounts.google.com:8443/"] {
    expect(WebsitePolicy.navigation(for: url(source)) == .blocked, "unsafe navigation")
}
for source in ["https://youtube.com.evil.test/", "https://accounts.google.com.evil.test/", "https://google.com/", "https://example.com/"] {
    expect(WebsitePolicy.navigation(for: url(source)) == .externalBrowser, "external domain separation")
}
expect(WebsitePolicy.navigation(for: url("about:blank")) == .internalPage, "popup initial blank")
for source in ["https://accounts.google.com/", "https://consent.google.com/", "https://www.youtube.com/signin",
               "https://www.youtube.com/ServiceLogin", "https://www.youtube.com/embed/\(id)", "https://m.youtube.com/", "https://www.youtube.com:444/"] {
    expect(!WebsitePolicy.canCustomize(url(source)), "no script on authentication and embedded documents")
}
expect(WebsitePolicy.canCustomize(WebsitePage.home.url), "customize homepage")
expect(WebsitePolicy.canCustomize(WebsitePolicy.watch(id)), "customize normal player")
for source in ["https://www.youtube.com/", "https://www.youtube.com/results?search_query=Swift", "https://www.youtube.com/feed/subscriptions",
               "https://www.youtube.com/feed/history", "https://www.youtube.com/feed/playlists", "https://www.youtube.com/playlist?list=WL",
               "https://www.youtube.com/@example/videos", "https://www.youtube.com/channel/UCexample/videos"] {
    expect(WebsitePolicy.supportsContentDensity(url(source)), "content pages expose density control")
}
for source in ["https://www.youtube.com/account", "https://www.youtube.com/watch?v=\(id)", "https://accounts.google.com/", "https://evil.test/"] {
    expect(!WebsitePolicy.supportsContentDensity(url(source)), "unrelated pages do not expose a nonfunctional density control")
}
for source in ["https://accounts.google.com/v3/signin?code=secret&state=secret",
               "https://consent.google.com/?continue=secret", "https://www.youtube.com/signin?next=secret",
               "https://www.youtube.com/logout", "https://www.youtube.com/o/oauth2/auth?state=secret",
               "https://evil.test/watch?v=\(id)", "https://www.youtube.com:8443/watch?v=\(id)"] {
    expect(WebsitePolicy.restorableURL(url(source)) == nil, "never persist authentication URL")
}
expect(WebsitePolicy.restorableURL(url("https://www.youtube.com/watch?v=\(id)&t=40s&code=secret")) == WebsitePolicy.watch(id), "restore content without auth params/time")
expect(WebsitePolicy.restorableURL(url("https://www.youtube.com/playlist?list=WL&state=secret")) == WebsitePage.watchLater.url, "restore cloud list only")
expect(WebsitePolicy.restorableURL(url("https://www.youtube.com/feed/history?login_hint=secret")) == WebsitePage.history.url, "restore feed drops query")
expect(WebsitePolicy.restorableURL(url("https://www.youtube.com/@example/videos?state=x"))?.absoluteString == "https://www.youtube.com/@example/videos", "channel restore")
expect(WebsitePolicy.searchOrNavigate("  SwiftUI 中文 & macOS  ").query?.contains("search_query=") == true, "search encoding")
expect(WebsitePolicy.searchQuery(url("https://www.youtube.com/results?search_query=SwiftUI+macOS")) == "SwiftUI macOS", "website search form spacing")
expect(WebsitePolicy.searchQuery(WebsitePolicy.searchOrNavigate("C++ 中文")) == "C++ 中文", "literal plus search roundtrip")
expect(WebsitePolicy.searchQuery(url("https://www.youtube.com/results?search_query=C%2B%2B+Swift")) == "C++ Swift", "decode plus before percent encoding")
expect(WebsitePolicy.searchQuery(WebsitePolicy.restorableURL(url("https://www.youtube.com/results?search_query=SwiftUI+macOS&state=x"))) == "SwiftUI macOS", "restore website search without extra plus")
expect(WebsitePolicy.searchOrNavigate("https://youtu.be/\(id)?t=45") == WebsitePolicy.watch(id, time:45), "open explicit video")
let directPage = WebsitePolicy.searchOrNavigate("youtube.com/feed/subscriptions")
expect(WebsitePolicy.isYouTube(directPage) && directPage.path == "/feed/subscriptions", "input website path")
expect(WebsitePolicy.diagnosticAddress(url("https://accounts.google.com/signin?code=secret#secret")) == "https://accounts.google.com/signin", "diagnostics no auth query")
var prefs = ShellPreferences()
expect(prefs.enhancedLayout && prefs.cleanFeed && prefs.density == "comfortable", "visual styling enabled by default")
prefs.theme = "wrong"; prefs.quality = "invalid"; prefs.validate()
expect(prefs.theme == "system" && prefs.quality == "auto", "invalid prefs recover")
let encoded = try JSONEncoder().encode(prefs)
let restored = try JSONDecoder().decode(ShellPreferences.self, from: encoded)
expect(restored == prefs, "settings roundtrip")
let oldPreferences = try JSONDecoder().decode(ShellPreferences.self, from: Data(#"{"theme":"dark","enhancedLayout":false,"theater":false,"quality":"hd1080","restoreLastPage":false}"#.utf8))
expect(oldPreferences.theme == "dark" && oldPreferences.quality == "hd1080" && !oldPreferences.theater, "retain previous playback preferences")
expect(oldPreferences.density == "comfortable" && oldPreferences.cleanFeed, "new visual preference defaults for old settings")
expect(!oldPreferences.focusByDefault, "existing settings retain manual focus default")
var focusPreferences = oldPreferences; focusPreferences.focusByDefault = true
let restoredFocus = try JSONDecoder().decode(ShellPreferences.self, from: JSONEncoder().encode(focusPreferences))
expect(restoredFocus.focusByDefault, "default focus persists")
var invalidDensity = oldPreferences; invalidDensity.density = "invalid"; invalidDensity.validate()
expect(invalidDensity.density == "comfortable", "recover invalid card density")
expect(WebsitePage.allCases.count == 7 && !WebsitePage.allCases.contains(where: { $0.rawValue == "shorts" }), "no dedicated shorts feed")
for authURL in [WebsitePolicy.switchAccountURL, WebsitePolicy.signInURL] {
    expect(WebsitePolicy.navigation(for: authURL) == .internalPage, "account flow stays in-app")
    expect(WebsitePolicy.isAuthentication(authURL) && !WebsitePolicy.canCustomize(authURL), "account flow remains untouched auth page")
    expect(WebsitePolicy.restorableURL(authURL) == nil, "account flow never persisted as last page")
}
print("PASS: \(count) checks — unified website navigation, login/script boundaries, public URL restore, links and settings")

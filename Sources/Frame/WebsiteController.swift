import AppKit
import SwiftUI
import WebKit
import FrameCore

/// Default WebKit host, matching the successful raw control.
/// No navigation delegate, registered user scripts, native message bridge, UA override or cookie transfer.
@MainActor
final class WebsiteController: NSObject, ObservableObject, WKUIDelegate {
    @Published private(set) var currentURL: URL?
    @Published private(set) var title = "YouTube"
    @Published private(set) var loading = false
    @Published private(set) var presentationReady = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isVideo = false
    @Published private(set) var focusMode = false
    @Published private(set) var inNativeFullscreen = false
    @Published private(set) var statisticsVisible = false
    @Published private(set) var status = "正在连接 YouTube…"
    @Published private(set) var layoutDegraded = false
    @Published var error: String?
    @Published var notice: String?
    let webView: WKWebView
    let isTestProfile: Bool
    private var preferences: ShellPreferences
    private let defaults: UserDefaults
    private var observations: [NSKeyValueObservation] = []
    private var activeObserver: NSObjectProtocol?
    private var children: [ObjectIdentifier: PopupHost] = [:]
    private var timeout: Task<Void, Never>?
    private var poller: Task<Void, Never>?
    private var adapterInstalled = false
    private var adapterGeneration = 0
    private var unhealthyStreak = 0
    private var wasLoading = false
    private let reportURL: URL?
    private var report: [String: Any] = [:]
    private let shellScript: String
    private var pendingNavigation: URL?
    private var navigationDeadline: Task<Void, Never>?
    private var requestedURL: URL?
    private var sponsorBlockTask: Task<Void, Never>?
    private var lastSponsorBlockVideoID: String?
    private var cachedSponsorSegments: (videoID: String, segments: [SponsorSegment])?
    private var hardSubTracker = HardSubtitleTracker()
    private var hardSubTask: Task<Void, Never>?
    private var hardSubBusy = false
    private var hardSubLastPoll = Date.distantPast

    init(preferences: ShellPreferences, defaults: UserDefaults = .standard, testReport: URL? = nil) {
        self.preferences = preferences; self.defaults = defaults; reportURL = testReport; isTestProfile = testReport != nil
        #if SWIFT_PACKAGE
        let resources = Bundle.module
        #else
        let resources = Bundle.main
        #endif
        let rawScript = resources.url(forResource: "YouTubeShell", withExtension: "js", subdirectory: "Web")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let styles = resources.url(forResource: "Theme", withExtension: "css", subdirectory: "Web")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        shellScript = rawScript.isEmpty || styles.isEmpty ? "" : rawScript.replacingOccurrences(of: "__FRAME_STYLES__", with: Self.jsonString(styles))
        let config = WKWebViewConfiguration()
        // Production keeps every WKWebViewConfiguration default except HTML5 element fullscreen
        // (which Safari enables by default so YouTube's fullscreen button works).
        // Only smoke tests use a separate store; no authentication data is copied between stores.
        config.preferences.isElementFullscreenEnabled = true
        if testReport != nil, let storeID = UUID(uuidString: "DFB339C2-EE98-4FA8-B7F6-2E127A8C92F3") {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: storeID)
        }
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        updateCanvas(dark: preferences.theme == "dark" || (preferences.theme == "system" && NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua))
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        observations = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            webView.observe(\.title, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } },
            webView.observe(\.fullscreenState, options: [.old, .new]) { [weak self] _, change in
                Task { @MainActor in
                    guard let self else { return }
                    let state = change.newValue ?? self.webView.fullscreenState
                    self.inNativeFullscreen = (state == .enteringFullscreen || state == .inFullscreen)
                    if state == .notInFullscreen && change.oldValue != .notInFullscreen {
                        // Force WebKit/AppKit compositor to reattach the hardware video layer after exiting fullscreen.
                        if let container = self.webView.superview {
                            self.webView.frame = container.bounds
                        }
                        self.webView.isHidden = false
                        self.webView.needsLayout = true
                        self.webView.needsDisplay = true
                        self.webView.layoutSubtreeIfNeeded()
                        _ = try? await self.webView.evaluateJavaScript(Self.onYouTube("window.__frameShell?.refreshVideoSurface?.();"))
                    }
                }
            }
        ]
        if testReport != nil {
            report = ["version": "0.5", "profile": "isolated-test", "persistent": config.websiteDataStore.isPersistent,
                      "customUserAgent": !(webView.customUserAgent ?? "").isEmpty,
                      "registeredScripts": config.userContentController.userScripts.count,
                      "nativeNavigationDelegate": webView.navigationDelegate != nil,
                      "nativeMessageHandlers": 0, "shellResourcePresent": !shellScript.isEmpty]
            writeReport()
        }
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.readAdapterState() }
        }
        poller = Task { [weak self] in
            while !Task.isCancelled {
                let interval = self?.nextPollInterval() ?? .seconds(1)
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                if self.presentationReady && self.isWindowOccluded { continue }
                self.readAdapterState()
            }
        }
    }
    deinit {
        poller?.cancel()
        timeout?.cancel()
        navigationDeadline?.cancel()
        sponsorBlockTask?.cancel()
        hardSubTask?.cancel()
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
    }
    private var isWindowOccluded: Bool {
        if NSApp?.isHidden == true { return true }
        guard let window = webView.window else { return false }
        return !window.occlusionState.contains(.visible)
    }
    private func nextPollInterval() -> Duration {
        if !presentationReady { return .milliseconds(100) }
        if isWindowOccluded { return .seconds(5) }
        return isVideo ? .seconds(1) : .seconds(3)
    }
    var isAuthentication: Bool { currentURL.map(WebsitePolicy.isAuthentication) ?? false }

    func updateCanvas(dark: Bool) {
        webView.underPageBackgroundColor = NSColor(srgbRed: dark ? 0.071 : 0.961, green: dark ? 0.075 : 0.965, blue: dark ? 0.094 : 0.980, alpha: 1)
    }
    private func preparePresentation() {
        if preferences.enhancedLayout { presentationReady = false }
    }

    func open(_ url: URL) {
        // Only native commands are restricted to known destinations. Website navigations use WebKit defaults.
        guard WebsitePolicy.navigation(for: url) == .internalPage else { return }
        pendingNavigation = nil; navigationDeadline?.cancel()
        adapterInstalled = false; adapterGeneration += 1; unhealthyStreak = 0; layoutDegraded = false
        presentationReady = !preferences.enhancedLayout || WebsitePolicy.isAuthentication(url)
        error = nil; notice = nil; requestedURL = url
        webView.load(URLRequest(url: url)); beginTimeout()
    }
    func navigate(_ url: URL) {
        guard preferences.enhancedLayout, adapterInstalled,
              currentURL.map(WebsitePolicy.canCustomize) == true, WebsitePolicy.canCustomize(url),
              url.path != "/account", url.path != "/results" else { open(url); return }
        pendingNavigation = url
        preparePresentation()
        webView.evaluateJavaScript("window.__frameShell?.navigate(" + Self.jsonString(url.absoluteString) + ") ?? false") { [weak self] value, _ in
            Task { @MainActor in
                guard let self, self.pendingNavigation == url else { return }
                if (value as? Bool) != true { self.open(url); return }
                self.navigationDeadline?.cancel()
                self.navigationDeadline = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(15))
                    guard !Task.isCancelled, let self, self.pendingNavigation == url else { return }
                    self.open(url)
                }
            }
        }
    }
    func apply(_ preferences: ShellPreferences) {
        let wasEnhanced = self.preferences.enhancedLayout
        let sponsorChanged = self.preferences.sponsorBlock != preferences.sponsorBlock
        let hardSubLangChanged = self.preferences.hardSubLanguage != preferences.hardSubLanguage
        self.preferences = preferences
        if !preferences.autoDisableCcOnHardSub || hardSubLangChanged {
            hardSubTask?.cancel()
            hardSubTracker.reset()
        }
        guard let url = webView.url, WebsitePolicy.canCustomize(url), !webView.isLoading else { return }
        if wasEnhanced && !preferences.enhancedLayout {
            adapterInstalled = false; adapterGeneration += 1; focusMode = false; statisticsVisible = false
            unhealthyStreak = 0; layoutDegraded = false; notice = nil
            sponsorBlockTask?.cancel(); hardSubTask?.cancel(); hardSubTracker.reset()
            webView.reload() // A normal document load removes all runtime page customization.
        } else if preferences.enhancedLayout {
            if adapterInstalled {
                webView.evaluateJavaScript(Self.onYouTube("window.__frameShell?.setPreferences(" + preferences.json + ");"), completionHandler: nil)
                if sponsorChanged && preferences.sponsorBlock, let videoID = currentVideoID {
                    refreshSponsorBlock(for: videoID, force: true)
                }
            } else { installAdapterIfNeeded() }
        }
    }
    private func installAdapterIfNeeded() {
        guard preferences.enhancedLayout, !adapterInstalled, !webView.isLoading,
              let url = webView.url, WebsitePolicy.canCustomize(url) else { return }
        guard !shellScript.isEmpty else { error = "网页增强资源缺失，当前使用完整官网。"; presentationReady = true; return }
        adapterInstalled = true
        let generation = adapterGeneration
        // Runtime customization is user-controllable and runs only after a normal YouTube document finishes loading.
        // No user scripts or native messaging endpoints are registered in any document.
        let script = Self.onYouTubeAsync(shellScript + "\nwindow.__frameShell?.setPreferences(" + preferences.json + ");\nreturn await window.__frameShell?.whenReady();")
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { [weak self] result in
            Task { @MainActor in
                guard let self, generation == self.adapterGeneration, self.webView.url == url else { return }
                if case .failure = result {
                    self.adapterInstalled = false; self.presentationReady = true
                    self.notice = "网页增强暂未生效，可在设置中关闭后使用完整官网。"
                } else {
                    if case .success(let ready) = result { self.presentationReady = ready as? Bool == true }
                    self.report["runtimeAdapterInstalled"] = true; self.writeReport()
                    if let videoID = self.currentVideoID {
                        self.pushCachedOrFetchSponsorBlock(for: videoID)
                    }
                }
            }
        }
    }
    private var currentVideoID: String? {
        currentURL.flatMap { YouTubeLink.videoID(from: $0.absoluteString) }
    }
    private func pushCachedOrFetchSponsorBlock(for videoID: String) {
        guard preferences.enhancedLayout, preferences.sponsorBlock, !isTestProfile else { return }
        if let cached = cachedSponsorSegments, cached.videoID == videoID {
            pushSponsorSegments(videoID: videoID, segments: cached.segments)
        } else {
            refreshSponsorBlock(for: videoID, force: false)
        }
    }
    private func refreshSponsorBlock(for videoID: String, force: Bool) {
        guard preferences.enhancedLayout, preferences.sponsorBlock, !isTestProfile else { return }
        if !force && lastSponsorBlockVideoID == videoID { return }
        lastSponsorBlockVideoID = videoID
        sponsorBlockTask?.cancel()
        sponsorBlockTask = Task { [weak self] in
            let segments = await SponsorBlockClient.fetchSegments(for: videoID)
            guard !Task.isCancelled, let self, self.currentVideoID == videoID else { return }
            self.cachedSponsorSegments = (videoID, segments)
            self.pushSponsorSegments(videoID: videoID, segments: segments)
        }
    }
    private func pushSponsorSegments(videoID: String, segments: [SponsorSegment]) {
        guard preferences.enhancedLayout, adapterInstalled, currentVideoID == videoID else { return }
        let script = Self.onYouTube("window.__frameShell?.setSponsorSegments(\(Self.jsonString(videoID)), \(SponsorBlockCodec.json(segments)));")
        webView.evaluateJavaScript(script, completionHandler: nil)
    }
    private func pollHardSubtitleFrameIfNeeded() {
        guard preferences.enhancedLayout, preferences.autoDisableCcOnHardSub, adapterInstalled,
              isVideo, !hardSubBusy, !isTestProfile, !webView.isLoading,
              let videoID = currentVideoID,
              Date().timeIntervalSince(hardSubLastPoll) >= 2.4 else { return }
        hardSubLastPoll = Date()
        hardSubBusy = true
        let generation = adapterGeneration
        webView.evaluateJavaScript(Self.onYouTube("return window.__frameShell?.sampleHardSubtitleFrame?.() ?? null;")) { [weak self] value, _ in
            Task { @MainActor in
                guard let self else { return }
                guard generation == self.adapterGeneration,
                      self.currentVideoID == videoID,
                      let payload = value as? [String: Any],
                      let sampledID = payload["videoId"] as? String, sampledID == videoID else {
                    self.hardSubBusy = false
                    return
                }
                let language = self.preferences.hardSubLanguage
                if let base64 = payload["image"] as? String, !base64.isEmpty {
                    self.runHardSubOCR(videoID: videoID, generation: generation, language: language) {
                        await HardSubtitleOCRService.recognize(base64JPEG: base64, language: language)
                    }
                    return
                }
                if let rectDict = payload["fallbackRect"] as? [String: Any],
                   let x = (rectDict["x"] as? NSNumber)?.doubleValue,
                   let y = (rectDict["y"] as? NSNumber)?.doubleValue,
                   let w = (rectDict["width"] as? NSNumber)?.doubleValue,
                   let h = (rectDict["height"] as? NSNumber)?.doubleValue,
                   w >= 64, h >= 24 {
                    self.captureHardSubSnapshot(videoID: videoID, generation: generation, language: language, rect: CGRect(x: x, y: y, width: w, height: h))
                    return
                }
                self.hardSubBusy = false
            }
        }
    }
    private func captureHardSubSnapshot(videoID: String, generation: Int, language: String, rect: CGRect) {
        // Temporarily hide YouTube's DOM caption overlay for ~1 frame so takeSnapshot captures only burned-in video text.
        let hideJS = Self.onYouTube("document.querySelectorAll('.ytp-caption-window-container').forEach(e=>e.style.visibility='hidden');")
        let showJS = Self.onYouTube("document.querySelectorAll('.ytp-caption-window-container').forEach(e=>e.style.visibility='');")
        webView.evaluateJavaScript(hideJS) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, generation == self.adapterGeneration, self.currentVideoID == videoID else {
                    self?.hardSubBusy = false; return
                }
                let config = WKSnapshotConfiguration()
                config.rect = rect
                config.snapshotWidth = NSNumber(value: min(640, Int(rect.width)))
                config.afterScreenUpdates = true
                self.webView.takeSnapshot(with: config) { [weak self] image, _ in
                    Task { @MainActor in
                        guard let self else { return }
                        _ = try? await self.webView.evaluateJavaScript(showJS)
                        guard generation == self.adapterGeneration, self.currentVideoID == videoID,
                              let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                            self.hardSubBusy = false; return
                        }
                        self.runHardSubOCR(videoID: videoID, generation: generation, language: language) {
                            await HardSubtitleOCRService.recognize(cgImage: cgImage, language: language)
                        }
                    }
                }
            }
        }
    }
    private func runHardSubOCR(videoID: String, generation: Int, language: String, recognize: @escaping @Sendable () async -> String) {
        hardSubTask?.cancel()
        hardSubTask = Task { [weak self] in
            let recognized = await recognize()
            await MainActor.run {
                guard let self else { return }
                self.hardSubBusy = false
                guard !Task.isCancelled,
                      generation == self.adapterGeneration,
                      self.currentVideoID == videoID,
                      self.preferences.autoDisableCcOnHardSub else { return }
                if self.hardSubTracker.recordSample(videoID: videoID, rawOCRText: recognized, language: language) {
                    let script = Self.onYouTube("window.__frameShell?.onHardSubDetected(\(Self.jsonString(videoID)));")
                    self.webView.evaluateJavaScript(script, completionHandler: nil)
                }
            }
        }
    }
    private func readAdapterState() {
        guard preferences.enhancedLayout, adapterInstalled, !webView.isLoading,
              let url = webView.url, WebsitePolicy.canCustomize(url) else { return }
        let generation = adapterGeneration
        webView.evaluateJavaScript(Self.onYouTube("return window.__frameShell?.getState?.() ?? null;")) { [weak self] value, _ in
            Task { @MainActor in
                guard let self, self.webView.url == url, generation == self.adapterGeneration,
                      let body = value as? [String: Any] else { return }
                self.focusMode = body["focus"] as? Bool ?? false
                self.statisticsVisible = body["statistics"] as? Bool ?? false
                if body["ready"] as? Bool == true, let address = body["url"] as? String, URL(string: address) == url {
                    self.presentationReady = true
                    if let target = self.pendingNavigation, url.path == target.path && url.query == target.query {
                        self.pendingNavigation = nil; self.navigationDeadline?.cancel()
                    }
                    if body["healthy"] as? Bool == false {
                        self.unhealthyStreak += 1
                        if self.unhealthyStreak >= 5 && !self.layoutDegraded {
                            self.layoutDegraded = true
                            self.notice = "检测到 YouTube 页面结构可能已变更，如排版异常可切换为完整官网。"
                        }
                    } else {
                        self.unhealthyStreak = 0
                        if self.layoutDegraded { self.layoutDegraded = false }
                    }
                }
                self.report["visualTheme"] = body["theme"] as? String ?? ""
                self.report["cardDensity"] = body["density"] as? String ?? ""
                self.writeReport()
                if self.isVideo, let quality = body["quality"] as? String, quality.count < 24 {
                    self.status = "YouTube · \(quality) · \(self.focusMode ? "专注" : (body["theater"] as? Bool == true ? "影院" : "标准"))"
                }
                self.pollHardSubtitleFrameIfNeeded()
            }
        }
    }
    func reload() {
        preparePresentation()
        error = nil; adapterInstalled = false; adapterGeneration += 1
        if webView.url == nil, let requestedURL { open(requestedURL) }
        else { webView.reload(); beginTimeout() }
    }
    func back() { preparePresentation(); pendingNavigation = nil; navigationDeadline?.cancel(); webView.goBack() }
    func forward() { preparePresentation(); pendingNavigation = nil; navigationDeadline?.cancel(); webView.goForward() }
    func pause() { webView.pauseAllMediaPlayback(completionHandler: nil) }
    func toggleFocus() {
        guard preferences.enhancedLayout, adapterInstalled, isVideo,
              currentURL.map(WebsitePolicy.canCustomize) == true else { return }
        webView.evaluateJavaScript(Self.onYouTube("return window.__frameShell?.setFocusMode(" + (focusMode ? "false" : "true") + ") ?? null;")) { [weak self] value, _ in
            Task { @MainActor in
                if let active = value as? Bool { self?.focusMode = active }
            }
        }
    }
    func toggleStatistics() {
        guard preferences.enhancedLayout, adapterInstalled, isVideo,
              currentURL.map(WebsitePolicy.canCustomize) == true else { return }
        webView.evaluateJavaScript(Self.onYouTube("return window.__frameShell?.toggleStatistics() ?? null;")) { [weak self] value, _ in
            Task { @MainActor in
                if let visible = value as? Bool { self?.statisticsVisible = visible }
                else { self?.notice = "当前播放器暂不支持显示详细统计信息。" }
            }
        }
    }
    func openCurrentInBrowser() {
        NSWorkspace.shared.open(WebsitePolicy.restorableURL(currentURL) ?? WebsitePage.home.url)
    }
    func switchAccount() {
        open(WebsitePolicy.switchAccountURL)
    }
    func signOut(openSignIn: Bool = false) {
        let store = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let target = openSignIn ? WebsitePolicy.signInURL : WebsitePage.home.url
        webView.stopLoading()
        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            let accountRecords = records.filter { record in
                let name = record.displayName.lowercased()
                return name.contains("youtube") || name.contains("google") || name.contains("youtu.be") || name.contains("gstatic")
            }
            let finish: () -> Void = {
                Task { @MainActor in
                    guard let self else { return }
                    self.open(target)
                    self.notice = "已退出当前 YouTube 账号。"
                }
            }
            if accountRecords.isEmpty {
                store.removeData(ofTypes: types, modifiedSince: .distantPast, completionHandler: finish)
            } else {
                store.removeData(ofTypes: types, for: accountRecords, completionHandler: finish)
            }
        }
    }
    func matches(_ page: WebsitePage) -> Bool {
        guard let currentURL else { return false }
        return currentURL.path == page.url.path && currentURL.query == page.url.query
    }
    private func update() {
        let nowLoading = webView.isLoading
        if currentURL != webView.url, webView.url.map(WebsitePolicy.canCustomize) == true { preparePresentation() }
        if nowLoading && !wasLoading {
            adapterInstalled = false; adapterGeneration += 1
            status = "正在加载…"; error = nil
            presentationReady = !preferences.enhancedLayout
        }
        wasLoading = nowLoading
        let previousVideoID = currentVideoID
        currentURL = webView.url; title = webView.title ?? "YouTube"; loading = nowLoading
        canGoBack = webView.canGoBack; canGoForward = webView.canGoForward
        let newVideoID = currentVideoID
        isVideo = newVideoID != nil
        if !isVideo {
            focusMode = false; statisticsVisible = false
            sponsorBlockTask?.cancel(); lastSponsorBlockVideoID = nil; cachedSponsorSegments = nil
            hardSubTask?.cancel(); hardSubTracker.reset(); hardSubBusy = false
        } else if let newVideoID, newVideoID != previousVideoID {
            hardSubTask?.cancel(); hardSubTracker.reset(videoID: newVideoID); hardSubBusy = false; hardSubLastPoll = .distantPast
            refreshSponsorBlock(for: newVideoID, force: false)
        }
        if isAuthentication { status = "Google 官方账号页面"; presentationReady = true }
        else if !nowLoading, !adapterInstalled { status = "YouTube · 应用内会话" }
        if !nowLoading {
            timeout?.cancel()
            if !preferences.enhancedLayout || currentURL.map(WebsitePolicy.canCustomize) != true { presentationReady = true }
            installAdapterIfNeeded()
            report["loadingStopped"] = true
            report["address"] = WebsitePolicy.diagnosticAddress(currentURL)
            writeReport()
        }
        if preferences.restoreLastPage, let url = WebsitePolicy.restorableURL(currentURL) {
            defaults.set(url.absoluteString, forKey: isTestProfile ? "test-last-content-url-v3" : "last-content-url-v3")
        }
    }
    private func beginTimeout() {
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self, webView.isLoading else { return }
            error = "页面加载较慢，可刷新重试。"
        }
    }
    func webView(_ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Match the successful raw control: use the supplied configuration unchanged and preserve opener.
        let child = WKWebView(frame: .zero, configuration: configuration)
        child.uiDelegate = self
        let host = PopupHost(webView: child) { [weak self, weak child] in
            guard let child else { return }; self?.children.removeValue(forKey: ObjectIdentifier(child))
        }
        children[ObjectIdentifier(child)] = host; host.window.makeKeyAndOrderFront(nil)
        report["popupCount"] = children.count; writeReport()
        return child
    }
    func webViewDidClose(_ view: WKWebView) { if view !== webView { children[ObjectIdentifier(view)]?.window.close() } }
    func webView(_ view: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert(); alert.messageText = frame.securityOrigin.host; alert.informativeText = message; alert.addButton(withTitle: "好")
        if let window = view.window { alert.beginSheetModal(for: window) { _ in completionHandler() } }
        else { alert.runModal(); completionHandler() }
    }
    func webView(_ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert(); alert.messageText = frame.securityOrigin.host; alert.informativeText = message
        alert.addButton(withTitle: "确定"); alert.addButton(withTitle: "取消")
        if let window = view.window { alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) } }
        else { completionHandler(alert.runModal() == .alertFirstButtonReturn) }
    }
    private static func onYouTube(_ body: String) -> String {
        "(function(){if(window.top!==window||location.protocol!=='https:'||!['www.youtube.com','youtube.com'].includes(location.hostname)||/^\\/(signin|ServiceLogin|embed\\/|s\\/)/.test(location.pathname))return null;\n" + body + "\n})()"
    }
    private static func onYouTubeAsync(_ body: String) -> String {
        "if(window.top!==window||location.protocol!=='https:'||!['www.youtube.com','youtube.com'].includes(location.hostname)||/^\\/(signin|ServiceLogin|embed\\/|s\\/)/.test(location.pathname))return null;\n" + body
    }
    private static func jsonString(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let encoded = String(data: data, encoding: .utf8), encoded.count >= 2 else { return "\"\"" }
        return String(encoded.dropFirst().dropLast())
    }
    private func writeReport() {
        guard let reportURL else { return }
        do {
            try FileManager.default.createDirectory(at: reportURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: reportURL, options: .atomic)
        } catch {}
    }
}

@MainActor
private final class PopupHost: NSObject, NSWindowDelegate, ObservableObject {
    let webView: WKWebView
    let window: NSWindow
    @Published var address = ""
    private var observation: NSKeyValueObservation?
    private let closed: () -> Void
    init(webView: WKWebView, closed: @escaping () -> Void) {
        self.webView = webView; self.closed = closed
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 780),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "YouTube · 网页窗口"; window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 500, height: 600)
        window.delegate = self; window.center()
        window.contentView = NSHostingView(rootView: PopupContent(host: self))
        observation = webView.observe(\.url, options: [.new]) { [weak self] _, _ in Task { @MainActor in self?.update() } }
    }
    func update() { address = WebsitePolicy.diagnosticAddress(webView.url) }
    func windowWillClose(_ notification: Notification) {
        webView.stopLoading()
        window.contentView = nil // Break the hosting-view / observed-host ownership cycle.
        closed()
    }
}
private struct PopupContent: View {
    @ObservedObject var host: PopupHost
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "globe")
                Text(host.address.isEmpty ? "正在打开…" : host.address).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Spacer()
            }.padding(12)
            WebsiteView(webView: host.webView)
        }
    }
}
final class WebsiteContainerView: NSView {
    let webView: WKWebView
    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: .zero)
        attachWebViewIfNeeded()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
    func attachWebViewIfNeeded() {
        // Only resize/attach webView when it is not currently reparented into WKFullScreenWindowController.
        guard webView.fullscreenState == .notInFullscreen else { return }
        if webView.superview !== self {
            webView.removeFromSuperview()
            webView.translatesAutoresizingMaskIntoConstraints = true
            webView.autoresizingMask = [.width, .height]
            webView.frame = bounds
            addSubview(webView)
        } else if webView.frame != bounds {
            webView.frame = bounds
        }
    }
    override func layout() {
        super.layout()
        if webView.superview === self && webView.fullscreenState == .notInFullscreen {
            webView.frame = bounds
        }
    }
}
struct WebsiteView: NSViewRepresentable {
    let webView: WKWebView
    var visible = true
    func makeNSView(context: Context) -> WebsiteContainerView {
        let container = WebsiteContainerView(webView: webView)
        webView.isHidden = !visible
        return container
    }
    func updateNSView(_ container: WebsiteContainerView, context: Context) {
        // Keep SwiftUI from mutating webView.frame while WKWebView is in native element fullscreen.
        container.attachWebViewIfNeeded()
        if webView.fullscreenState == .notInFullscreen {
            webView.isHidden = !visible
        }
    }
}

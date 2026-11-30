import AppKit
import SwiftUI
import WebKit

// Control experiment: default WKWebView configuration, no scripts, no native bridge,
// no navigation delegate/filter, no UA changes, no imported website data.
@MainActor
final class Baseline: NSObject, ObservableObject, WKUIDelegate {
    let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    @Published var address = "正在打开 YouTube…"
    private var observation: NSKeyValueObservation?
    private var windows: [NSWindow] = []
    override init() {
        super.init()
        view.uiDelegate = self
        observation = view.observe(\.url, options: [.new]) { [weak self] view, _ in
            let url = view.url
            Task { @MainActor in self?.address = url.map { "\($0.scheme ?? "")://\($0.host ?? "")\($0.path)" } ?? "" }
        }
        // Record framework defaults instead of assuming optional getters return nil on every SDK.
        print("Baseline customUserAgent:", String(reflecting: view.customUserAgent))
        print("Baseline navigationDelegate:", view.navigationDelegate.map { String(reflecting: type(of: $0)) } ?? "nil")
        print("Baseline registeredScripts:", view.configuration.userContentController.userScripts.count)
        view.load(URLRequest(url: URL(string: "https://www.youtube.com/account")!))
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let child = WKWebView(frame: .zero, configuration: configuration)
        child.uiDelegate = self
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 800),
                              styleMask: [.titled,.closable,.resizable], backing: .buffered, defer: false)
        window.title = "WebKit 原始对照 · 网页窗口"
        window.isReleasedWhenClosed = false; window.contentView = child
        windows.append(window); window.center(); window.makeKeyAndOrderFront(nil)
        return child
    }
    func webViewDidClose(_ webView: WKWebView) { webView.window?.close() }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert(); alert.messageText = frame.securityOrigin.host; alert.informativeText = message
        if let window = webView.window { alert.beginSheetModal(for: window) { _ in completionHandler() } }
        else { alert.runModal(); completionHandler() }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert(); alert.messageText = frame.securityOrigin.host; alert.informativeText = message
        alert.addButton(withTitle: "确定"); alert.addButton(withTitle: "取消")
        if let window = webView.window { alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) } }
        else { completionHandler(alert.runModal() == .alertFirstButtonReturn) }
    }
}
struct NativeWebView: NSViewRepresentable {
    let view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
@main
struct BaselineApp: App {
    @StateObject private var baseline = Baseline()
    var body: some Scene {
        Window("WebKit 原始对照", id: "baseline") {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "lock")
                    Text(baseline.address).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Spacer()
                    Button("重新加载") { baseline.view.reload() }
                }.padding(12)
                NativeWebView(view: baseline.view)
            }.frame(minWidth: 740, minHeight: 720)
        }.defaultSize(width: 1000, height: 840)
    }
}

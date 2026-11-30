import AppKit
import SwiftUI
import FrameCore

@main
struct FrameApp: App {
    @NSApplicationDelegateAdaptor(FrameDelegate.self) private var delegate
    @StateObject private var model = AppModel()
    var body: some Scene {
        Window("DouTube", id: "main") {
            ContentView(model: model).frame(minWidth: 980, minHeight: 700)
                .preferredColorScheme(model.preferences.theme == "system" ? nil : (model.preferences.theme == "light" ? .light : .dark)).tint(.red)
                .onAppear { delegate.model = model }
        }.defaultSize(width: 1420, height: 980)
        .commands {
            CommandGroup(after: .newItem) {
                Button("打开 YouTube 视频链接…") { model.showLinkSheet = true }.keyboardShortcut("l", modifiers: .command)
            }
            CommandMenu("DouTube") {
                Button("账号 / 登录") { model.navigate(.account) }
                Button("切换账号…") { model.website.switchAccount() }
                Button("退出登录…") { model.showSignOutConfirm = true }
                Divider()
                Button("首页") { model.navigate(.home) }
                Button("观看记录") { model.navigate(.history) }
                Button("稍后观看") { model.navigate(.watchLater) }
                Divider()
                Button("后退") { model.website.back() }.keyboardShortcut("[", modifiers: .command)
                Button("前进") { model.website.forward() }.keyboardShortcut("]", modifiers: .command)
                Button("专注观看") { model.website.toggleFocus() }.disabled(!model.website.isVideo || !model.preferences.enhancedLayout)
                Button("详细统计信息") { model.website.toggleStatistics() }.disabled(!model.website.isVideo || !model.preferences.enhancedLayout)
                Button("在浏览器打开当前公开页面") { model.website.openCurrentInBrowser() }
            }
            CommandGroup(after: .toolbar) {
                Button("刷新") { model.website.reload() }.keyboardShortcut("r", modifiers: .command)
            }
        }
        Settings {
            SettingsView(model: model)
                .preferredColorScheme(model.preferences.theme == "system" ? nil : (model.preferences.theme == "light" ? .light : .dark)).tint(.red)
        }
    }
}
@MainActor
final class FrameDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { model?.website.pause() }
}

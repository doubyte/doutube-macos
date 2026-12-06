import SwiftUI
import FrameCore

struct SettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            Section("外观与播放") {
                Picker("主题", selection: $model.preferences.theme) {
                    Text("跟随系统").tag("system"); Text("深色").tag("dark"); Text("浅色").tag("light")
                }
                Toggle("启用网页增强", isOn: $model.preferences.enhancedLayout)
                Text("统一导航、卡片布局与网页配色。关闭后刷新并显示完整官网；账号登录页始终保留官方界面。").font(.caption).foregroundStyle(.secondary)
                Picker("内容密度", selection: $model.preferences.density) {
                    Text("舒适").tag("comfortable"); Text("紧凑").tag("compact")
                }.disabled(!model.preferences.enhancedLayout)
                Text("网格调整卡片大小，历史、搜索和视频列表调整缩略图与行距；列数随窗口宽度变化。").font(.caption).foregroundStyle(.secondary)
                Toggle("隐藏 Shorts 横条与推广横幅", isOn: $model.preferences.cleanFeed).disabled(!model.preferences.enhancedLayout)
                Toggle("SponsorBlock 自动跳过赞助 / 片头片尾", isOn: $model.preferences.sponsorBlock).disabled(!model.preferences.enhancedLayout)
                Text("在进度条标注赞助与片头片尾区间并自动跳过，跳过后可点击提示或按 Backspace 撤销。").font(.caption).foregroundStyle(.secondary)
                Toggle("检测到硬字幕时自动关闭 CC 字幕", isOn: $model.preferences.autoDisableCcOnHardSub).disabled(!model.preferences.enhancedLayout)
                Picker("硬字幕检测语言", selection: $model.preferences.hardSubLanguage) {
                    Text("自动（中 / 英 / 日 / 韩）").tag("auto")
                    Text("中文（简 / 繁）").tag("zh")
                    Text("English").tag("en")
                    Text("日本語").tag("ja")
                    Text("한국어").tag("ko")
                    Text("全部语言（自动识别）").tag("all")
                }.disabled(!model.preferences.enhancedLayout || !model.preferences.autoDisableCcOnHardSub)
                Text("播放开启 CC 字幕的视频时，使用 macOS 本地离线 Vision OCR 检测画面底部硬字幕，确认后自动关闭 CC 避免重叠（可随时一键恢复）。").font(.caption).foregroundStyle(.secondary)
                Toggle("新视频默认进入专注模式", isOn: $model.preferences.focusByDefault).disabled(!model.preferences.enhancedLayout)
                Text("对下一个打开的视频生效；可用工具栏按钮或 Esc 退出，当前视频不会反复自动进入。").font(.caption).foregroundStyle(.secondary)
                Toggle("新视频默认进入影院模式", isOn: $model.preferences.theater).disabled(!model.preferences.enhancedLayout || model.preferences.focusByDefault)
                Picker("默认画质", selection: $model.preferences.quality) {
                    Text("自动").tag("auto"); Text("最高可用").tag("highest"); Text("4K").tag("hd2160")
                    Text("1440p").tag("hd1440"); Text("1080p").tag("hd1080"); Text("720p").tag("hd720")
                }.disabled(!model.preferences.enhancedLayout)
                Text("画质取决于视频和设备；不支持的档位会向下选择。手动调整当前视频后不会反复覆盖。").font(.caption).foregroundStyle(.secondary)
                Toggle("启动时恢复上次内容页面", isOn: $model.preferences.restoreLastPage)
            }
            Section("YouTube 账号") {
                HStack(spacing: 10) {
                    Button("打开账号页面") { model.navigate(.account) }
                    Button("切换账号") { model.website.switchAccount() }
                    Button("退出登录", role: .destructive) { model.showSignOutConfirm = true }
                }
                Text("账号和播放使用同一个应用内 YouTube 会话，无需 API Key。当前请使用官网密码登录；1Password 通行密钥暂不可用。").font(.callout).foregroundStyle(.secondary)
                Link("管理 Google 第三方连接", destination: URL(string: "https://myaccount.google.com/connections")!)
                Text("旧版 API 凭据不再使用，也未自动删除；需要撤销旧授权时可在 Google 第三方连接中处理。").font(.caption).foregroundStyle(.secondary)
            }
            Section(Self.versionTitle) {
                Button("在浏览器打开当前公开页面") { model.website.openCurrentInBrowser() }
                Text("SwiftUI 原生外壳 · YouTube 网页深度适配。没有独立本地收藏或进度库。").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).padding(8).frame(width: 600, height: 660)
    }
    private static var versionTitle: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "0.5.3"
        if let stamp = info["DouTubeBuildStamp"] as? String, !stamp.isEmpty {
            return "DouTube \(short) (\(stamp))"
        }
        return "DouTube \(short)"
    }
}

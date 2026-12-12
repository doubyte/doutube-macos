import AppKit
import SwiftUI
import FrameCore

struct ContentView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var website: WebsiteController
    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var scheme
    @FocusState private var searchFocused: Bool
    @ViewState private var hovering: WebsitePage?
    @ViewState private var sidebarVisible = true
    @ViewState private var sidebarWidth: CGFloat = 120
    private var palette: FramePalette { FramePalette(dark: scheme == .dark) }
    init(model: AppModel) { self.model = model; website = model.website }
    var body: some View {
        HStack(spacing: 0) {
            if sidebarVisible {
                sidebar.frame(width: sidebarWidth)
                Rectangle().fill(palette.line).frame(width: 1)
            }
            VStack(spacing: 0) {
                if let error = website.error { message(error, warning: true) { website.error = nil } }
                if let notice = website.notice {
                    message(notice, warning: false, actionTitle: website.layoutDegraded && model.preferences.enhancedLayout ? "使用完整官网" : nil, action: {
                        model.preferences.enhancedLayout = false
                        website.notice = nil
                    }) { website.notice = nil }
                }
                if website.isAuthentication {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill").font(.caption)
                        Text(WebsitePolicy.diagnosticAddress(website.currentURL)).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Text("Google 账号 · 请使用密码登录（暂不支持 Passkey）").font(.caption).foregroundStyle(palette.muted)
                    }.padding(.horizontal, 26).padding(.vertical, 12)
                } else if !website.isVideo && !website.focusMode {
                    pageHeading
                }
                ZStack(alignment: .top) {
                    WebsiteView(webView: website.webView, visible: website.presentationReady)
                        .opacity(website.presentationReady ? 1 : 0)
                        .accessibilityLabel("YouTube 内容")
                    if !website.presentationReady { loadingContent }
                    if website.loading {
                        ProgressView().progressViewStyle(.linear).tint(palette.accent).frame(height: 2)
                    }
                }
                .background(palette.canvas)
                .clipShape(RoundedRectangle(cornerRadius: (website.isAuthentication || website.inNativeFullscreen) ? 0 : 14))
                .padding(.horizontal, (website.isAuthentication || website.inNativeFullscreen) ? 0 : 26)
                .padding(.top, (website.isVideo && !website.focusMode && !website.inNativeFullscreen) ? 18 : 0)
                .padding(.bottom, (website.isAuthentication || website.inNativeFullscreen) ? 0 : 20)
            }.background(palette.canvas)
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { website.back() } label: { Image(systemName: "chevron.left") }.disabled(!website.canGoBack).help("后退")
                Button { website.forward() } label: { Image(systemName: "chevron.right") }.disabled(!website.canGoForward).help("前进")
                Button { website.reload() } label: { Image(systemName: "arrow.clockwise") }.help("刷新 ⌘R")
            }
            ToolbarItem(placement: .principal) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .medium)).foregroundStyle(palette.muted)
                    TextField("搜索视频、频道，或粘贴链接", text: $model.query)
                        .font(.system(size: 13)).textFieldStyle(.plain).focused($searchFocused)
                        .onSubmit { model.submitQuery() }.accessibilityIdentifier("search-field")
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(palette.muted)
                    } else {
                        Text("⌘F").font(.system(size: 10, weight: .medium)).foregroundStyle(palette.muted.opacity(0.7))
                    }
                }.padding(.horizontal, 13).frame(height: 32)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.line))
                    .frame(minWidth: 280, idealWidth: 480, maxWidth: 560)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { website.toggleFocus() } label: {
                    Image(systemName: website.focusMode ? "arrow.down.right.and.arrow.up.left" : "rectangle.inset.filled")
                }.disabled(!website.isVideo || !model.preferences.enhancedLayout).help("专注观看")
                Button { website.toggleStatistics() } label: {
                    Image(systemName: "chart.bar.xaxis").foregroundStyle(website.statisticsVisible ? palette.accent : palette.muted)
                }.disabled(!website.isVideo || !model.preferences.enhancedLayout)
                    .help("详细统计信息").accessibilityLabel("详细统计信息")
            }
        }
        .sheet(isPresented: $model.showLinkSheet) { OpenLinkView(model: model) }
        .alert("退出当前 YouTube 账号？", isPresented: $model.showSignOutConfirm) {
            Button("退出并前往登录页", role: .destructive) { website.signOut(openSignIn: true) }
            Button("仅退出", role: .destructive) { website.signOut(openSignIn: false) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除 DouTube 应用内的 YouTube 和 Google 会话数据，不影响 Safari 或其他浏览器。")
        }
        .task { model.start() }
        .background(WindowStyling(dark: scheme == .dark, sidebarVisible: sidebarVisible,
            toggleSidebar: { sidebarVisible.toggle() }, sidebarWidthChanged: { sidebarWidth = $0 }))
        .onChange(of: scheme, initial: true) { _, value in website.updateCanvas(dark: value == .dark) }
        .background { Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).hidden() }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            DouTubeBrandImage().frame(width: 32, height: 32)
                .padding(.leading, 22).padding(.top, 16).padding(.bottom, 18)
            Text("浏览").font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.muted).padding(.horizontal, 24).padding(.bottom, 6)
            navigationRow(.home, label: "发现", icon: "square.grid.2x2")
            navigationRow(.subscriptions, label: "订阅", icon: "rectangle.stack")
            Text("资料").font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.muted).padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 6)
            navigationRow(.history, label: "历史", icon: "clock.arrow.circlepath")
            navigationRow(.watchLater, label: "稍后", icon: "clock")
            navigationRow(.liked, label: "喜欢", icon: "heart")
            navigationRow(.playlists, label: "列表", icon: "list.bullet.rectangle")
            Spacer(minLength: 20)
            VStack(alignment: .leading, spacing: 8) {
                Rectangle().fill(palette.line).frame(height: 1)
                    .padding(.horizontal, 20).padding(.bottom, 4)
                SidebarIconButton(icon: "person.crop.circle", label: "账号", selected: website.matches(.account), palette: palette) { model.navigate(.account) }.padding(.leading, 8)
                SidebarIconButton(icon: "gearshape", label: "设置", palette: palette) { openSettings() }.padding(.leading, 8)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 16)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(palette.sidebar)
    }
    private func navigationRow(_ page: WebsitePage, label: String, icon: String) -> some View {
        let selected = website.matches(page)
        return Button { model.navigate(page) } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? selectedIcon(icon) : icon).font(.system(size: 20, weight: selected ? .semibold : .regular)).frame(width: 24)
                Text(label).font(.system(size: 13, weight: selected ? .semibold : .medium)).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }.foregroundStyle(selected ? palette.accent : Color.primary.opacity(0.73))
                .padding(.horizontal, 12).frame(height: 42)
                .background(selected ? palette.accent.opacity(scheme == .dark ? 0.12 : 0.08) : hovering == page ? Color.primary.opacity(0.035) : .clear, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 2).onHover { hovering = $0 ? page : nil }
    }
    private func selectedIcon(_ icon: String) -> String {
        ["square.grid.2x2", "rectangle.stack", "heart"].contains(icon) ? icon + ".fill" : icon
    }
    private var pageHeading: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 7) {
                Text(heading.eyebrow).font(.system(size: 9, weight: .semibold)).tracking(1.8).foregroundStyle(palette.muted)
                Text(heading.title).font(.system(size: 28, weight: .bold)).tracking(-0.6)
                Text(heading.subtitle).font(.system(size: 12)).foregroundStyle(palette.muted).lineLimit(1)
            }
            Spacer()
            if website.matches(.account) {
                HStack(spacing: 8) {
                    Button { website.switchAccount() } label: {
                        Label("切换账号", systemImage: "person.2")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.line))
                    }.buttonStyle(.plain).help("打开 Google 官方账号选择与登录页面")
                    Button { model.showSignOutConfirm = true } label: {
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(palette.accent.opacity(scheme == .dark ? 0.14 : 0.09), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(palette.accent.opacity(0.25)))
                    }.buttonStyle(.plain).help("清除应用内登录会话")
                }
            } else if model.preferences.enhancedLayout && WebsitePolicy.supportsContentDensity(website.currentURL) {
                HStack(spacing: 2) {
                    densityButton("comfortable", icon: "square.grid.2x2", label: "舒适密度", help: "较大卡片与列表行；网格列数随窗口宽度调整")
                    densityButton("compact", icon: "square.grid.3x2", label: "紧凑密度", help: "较小卡片与列表行；同屏显示更多内容")
                }.padding(4).background(palette.surface, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(palette.line))
            }
        }.padding(.horizontal, 28).padding(.top, 27).padding(.bottom, 19)
    }
    private func densityButton(_ value: String, icon: String, label: String, help: String) -> some View {
        Button { model.preferences.density = value } label: {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).frame(width: 29, height: 25)
                .foregroundStyle(model.preferences.density == value ? Color.primary : palette.muted)
                .background(model.preferences.density == value ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).help(help).accessibilityLabel(label)
            .accessibilityValue(model.preferences.density == value ? "已选中" : "未选中")
    }
    private var heading: (eyebrow: String, title: String, subtitle: String) {
        let path = website.currentURL?.path ?? "/"
        if path == "/results" {
            let query = WebsitePolicy.searchQuery(website.currentURL) ?? model.query
            return ("SEARCH", "搜索结果", query)
        }
        if website.matches(.subscriptions) { return ("SUBSCRIPTIONS", "订阅动态", "关注频道的最新内容") }
        if website.matches(.history) { return ("YOUR LIBRARY", "观看记录", "继续探索你看过的内容") }
        if website.matches(.watchLater) { return ("YOUR LIBRARY", "稍后观看", "你在 YouTube 保存的稍后观看视频") }
        if website.matches(.liked) { return ("YOUR LIBRARY", "喜欢的视频", "你点赞过的 YouTube 视频") }
        if website.matches(.playlists) { return ("YOUR LIBRARY", "播放列表", "你的 YouTube 播放列表") }
        if path == "/" { return ("DISCOVER", "为你推荐", "发现感兴趣的视频与创作者") }
        if path == "/account" { return ("ACCOUNT", "账号", "管理你的 YouTube 账号") }
        return ("YOUTUBE", website.title.replacingOccurrences(of: " - YouTube", with: ""), "来自 YouTube")
    }
    private var loadingContent: some View {
        VStack(spacing: 24) {
            HStack(spacing: 10) {
                ForEach(0..<7) { index in RoundedRectangle(cornerRadius: 8).fill(palette.surface).frame(width: index == 0 ? 52 : 70, height: 30) }
                Spacer()
            }
            HStack(alignment: .top, spacing: 22) {
                ForEach(0..<3) { _ in
                    VStack(alignment: .leading, spacing: 13) {
                        RoundedRectangle(cornerRadius: 13).fill(palette.surface).aspectRatio(16/9, contentMode: .fit)
                        RoundedRectangle(cornerRadius: 4).fill(palette.surface).frame(height: 12)
                        RoundedRectangle(cornerRadius: 4).fill(palette.surface).frame(width: 120, height: 9)
                    }
                }
            }
            Spacer()
        }.padding(.top, 12).background(palette.canvas).accessibilityLabel("正在加载 YouTube 内容")
    }
    private func message(_ text: String, warning: Bool, actionTitle: String? = nil, action: (() -> Void)? = nil, dismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 9) {
            Image(systemName: warning ? "exclamationmark.triangle" : "info.circle").foregroundStyle(warning ? .orange : palette.muted)
            Text(text).font(.caption).textSelection(.enabled); Spacer()
            if let actionTitle, let action { Button(actionTitle, action: action) }
            if warning { Button("重试") { website.reload() } }
            Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.plain)
        }.padding(12).background(palette.surface)
    }
}
private struct SidebarIconButton: View {
    let icon: String
    let label: String
    var selected = false
    let palette: FramePalette
    let action: () -> Void
    @ViewState private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium))
                .foregroundStyle(hovered || selected ? palette.accent : palette.muted)
                .frame(width: 56, height: 44)
                .background(hovered || selected ? palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hovered ? palette.accent.opacity(0.2) : .clear))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            .onHover { hovered = $0 }.animation(.easeOut(duration: 0.12), value: hovered)
    }
}
struct OpenLinkView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var input = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("打开视频链接").font(.title2.weight(.semibold))
            TextField("https://www.youtube.com/watch?v=…", text: $input).textFieldStyle(.roundedBorder).focused($focused).onSubmit(open)
            HStack { Button("取消", role: .cancel) { dismiss() }; Spacer(); Button("打开", action: open).buttonStyle(.borderedProminent).disabled(YouTubeLink.videoID(from: input) == nil) }
        }.padding(26).frame(width: 520).onAppear { focused = true }
    }
    private func open() {
        guard let id = YouTubeLink.videoID(from: input) else { return }
        model.website.navigate(WebsitePolicy.watch(id, time: YouTubeLink.startTime(from: input))); dismiss()
    }
}

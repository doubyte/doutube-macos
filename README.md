# DouTube

面向 macOS 的非官方轻量级 YouTube 客户端，使用原生 Swift、SwiftUI 与 WebKit 构建。将原生桌面交互（侧栏、搜索、快捷键、专注观看）与 YouTube 官方网页结合，无需 Electron、无需 API Key。

> DouTube 与 YouTube、Google 无隶属或官方合作关系。

## 界面预览

以下为独立、未登录预览会话的真实截图，演示公开的 Apple Developer 视频内容。

**搜索与原生导航**

![匿名搜索结果与原生导航](docs/screenshots/search.jpg)

<details>
<summary>查看专注观看与设置</summary>

**专注观看**

![匿名会话中的专注观看](docs/screenshots/focus.jpg)

**外观与播放设置**

![独立预览会话的外观与播放设置](docs/screenshots/settings.jpg)

</details>

## 功能

- **原生导航**：发现、订阅、观看记录、稍后观看、喜欢的视频与播放列表。
- **搜索与链接**：搜索视频和频道，打开 YouTube 视频链接，支持前进、后退、刷新及快捷键。
- **官方内容与播放**：使用 YouTube 网页播放器，保留频道、评论、点赞和播放列表等网站功能。
- **专注观看**：支持手动切换专注模式，以及新视频默认进入专注或影院模式；可设置偏好画质。
- **SponsorBlock 自动跳过**：自动在进度条标注赞助商、片头、片尾与求关注区间并跳过，支持点击提示或按 `Backspace` 一键撤销。
- **硬字幕自动关闭 CC**：播放开启 CC 字幕的视频时，使用 macOS 本地离线 Vision OCR 检测底部硬字幕并自动关闭 CC 避免重叠，支持配置检测语言与一键恢复。
- **外观与密度**：支持浅色、深色和跟随系统，提供舒适、紧凑两档内容密度，适配网格与列表页面。
- **播放统计**：打开 YouTube 播放器的详细统计面板，查看分辨率、编码、掉帧和缓冲等信息。
- **账号管理**：在账号页、设置页与菜单栏提供原生「切换账号」和「退出登录」入口，管理应用内独立会话。
- **可选网页增强**：优化内容布局与页面切换，隐藏 Shorts 横条和推广横幅；支持运行时页面结构自检，检测到官网改版异常时可一键切换回完整官网。

## 登录与账号数据

- **账号密码登录：支持。** 在应用内的 YouTube 官方页面使用账号和密码登录，登录页顶部提供指引。
- **通行密钥（Passkey）登录：暂不支持。** 包括 1Password 通行密钥。
- **切换账号与退出登录：支持。** 切换账号直接打开 Google 官方账号选择页；退出登录仅清理 DouTube 应用内 WebKit 会话，不影响 Safari 或其他浏览器。
- 观看记录、稍后观看、点赞和播放列表使用 YouTube 账号数据；登录会话由 WebKit 保存在本机，应用不另建本地收藏或播放进度库。

## 技术设计

| 层次 | 实现与职责 |
| --- | --- |
| 原生界面 | SwiftUI 与 AppKit 管理窗口、侧栏、搜索、设置、快捷键与标题栏侧栏按钮 |
| 网页与播放 | 默认配置 `WKWebView` 承载 YouTube 官方内容、播放器和账号流程 |
| 内容适配 | `YouTubeShell.js` 与 `Theme.css` 仅在正常 YouTube 内容页运行；认证页保持原貌 |
| 状态与存储 | `AppModel` 与 `FrameCore` 管理路由、校验与偏好；`UserDefaults` 存设置，WebKit 持久会话 |

<details>
<summary>展开关键实现细节</summary>

- **默认 WebKit 登录基线**：生产环境保持 `WKWebViewConfiguration` 全默认，不改 User-Agent、不挂 `navigationDelegate`、不预注册用户脚本或消息桥接；正常弹窗沿用系统配置，认证页与子框架完全不注入脚本。
- **防闪烁与自适应轮询**：切页时隐藏原生 WebKit 表面并显示同主题骨架屏，经两帧 `requestAnimationFrame` 排版就绪并校验代次与地址后再揭示；原生状态轮询按活跃度退避（加载期 100ms、播放页 1s、列表页 3s、窗口遮挡/隐藏时暂停），JS 侧按 `requestAnimationFrame` 合帧处理 DOM 变更，并在播放页偏好收敛或页面隐藏时跳过冗余轮询。
- **DOM 适配与健康自检**：`YouTubeShell.js` 将选择器集中至注册表并上报关键宿主健康状态，持续异常时自动提示一键切回完整官网；页面结构依赖 YouTube 官网，需随网站更新维护。
- **原生窗口与隔离存储**：侧栏开关通过 AppKit `NSTitlebarAccessoryViewController` 置于红绿灯旁，独立于工具栏溢出机制；应用标识为 `app.doutube.mac`（内部模块名 `Frame` / `FrameCore`），退出登录仅清理该应用独立 WebKit 数据存储。

</details>

## 构建与运行

支持 **Apple Silicon、macOS 14 及以上版本**。构建需要 Xcode Command Line Tools，运行 JavaScript 检查需要 Node.js。

```bash
./build.sh
./test.sh
open dist/DouTube.app

# 可选：安装到应用程序目录
cp -R dist/DouTube.app /Applications/
```

构建输出 `dist/DouTube.app`、`dist/DouTube.zip` 和 `dist/SHA256SUMS`。默认使用 ad-hoc 开发签名，未公证。也可通过 GitHub Actions（推送 `v*` 标签或手动触发 `Release` 工作流）自动测试并打包发布 Release。

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘F` | 聚焦搜索 |
| `⌘L` | 打开视频链接 |
| `⌘R` | 刷新 |
| `⌘[` / `⌘]` | 后退 / 前进 |
| `⌘,` | 打开设置 |
| `Esc` | 退出专注模式 |
| `Backspace` | 撤销 SponsorBlock 自动跳过 |

## 源码结构

- `Sources/Frame/`：原生界面、WebKit 容器与网页适配资源（`Web/`、`Brand/`）。
- `Sources/FrameCore/`：页面路由、公开链接校验与偏好模型。
- `Resources/`：应用元数据（`Info.plist`）与应用图标（`DouTubeIcon.icns`）。
- `Tests/`：核心策略、设置持久化与网页适配自动化检查。
- `Prototypes/`：独立的标题栏布局与 WebKit 基线对照原型。
- `.github/workflows/`：macOS 自动测试与 Release 打包工作流。

## 声明与第三方素材

- 本项目为非官方客户端，与 YouTube、Google 无任何隶属关系；YouTube、Google 及其标识属于各自权利人。
- 应用图标与侧栏图标为 DouTube 原创设计，不再包含第三方 YouTube 商标素材。
- README 截图中的公开演示视频（含 Apple Developer WWDC 内容）及画面素材归相应权利人所有。
- 本项目暂未添加开源许可证（`LICENSE`）。

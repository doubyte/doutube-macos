import AppKit
import SwiftUI

typealias ProbeState<Value> = SwiftUI.State<Value>

@main struct CompactTitlebarProbe: App {
    @NSApplicationDelegateAdaptor(ProbeDelegate.self) private var delegate
    var body: some Scene {
        Window("紧凑标题栏验证", id: "probe") {
            ProbeView().frame(minWidth: 980, minHeight: 700).preferredColorScheme(.dark)
        }.defaultSize(width: 1180, height: 800)
    }
}
final class ProbeDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
struct ProbeView: View {
    @ProbeState private var visibility: NavigationSplitViewVisibility = .all
    @ProbeState private var width: CGFloat = 126
    @ProbeState private var summary = "等待标题栏布局"
    var body: some View {
        HStack(spacing: 0) {
            if visibility != .detailOnly {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "play.rectangle.fill").font(.system(size: 28)).foregroundStyle(.red).padding(16)
                ForEach(["发现", "订阅", "历史", "稍后", "喜欢", "列表"], id: \.self) { name in
                    HStack(spacing: 10) { Image(systemName: "clock").font(.system(size: 20)).frame(width: 24); Text(name).font(.system(size: 13)); Spacer(minLength: 0) }
                        .padding(.horizontal, 12).frame(height: 42).padding(.horizontal, 12)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "person.crop.circle").font(.system(size: 20)).frame(width: 56, height: 44)
                    Image(systemName: "gearshape").font(.system(size: 20)).frame(width: 56, height: 44)
                }.padding(.leading, 8).padding(.bottom, 16)
            }.frame(width: width).frame(maxHeight: .infinity).background(Color(nsColor: .windowBackgroundColor))
                Divider()
            }
            VStack(alignment: .leading, spacing: 20) {
                Text("原生标题栏布局验证").font(.title)
                Text(summary).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                HStack {
                    Button("窗口宽 980") { NSApp.windows.first(where: { $0.identifier?.rawValue == "probe" })?.setContentSize(NSSize(width: 980, height: 700)) }
                    Button("窗口宽 1420") { NSApp.windows.first(where: { $0.identifier?.rawValue == "probe" })?.setContentSize(NSSize(width: 1420, height: 800)) }
                }
                Spacer()
            }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(nsColor: .underPageBackgroundColor))
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {} label: { Image(systemName: "chevron.left") }
                Button {} label: { Image(systemName: "chevron.right") }
                Button {} label: { Image(systemName: "arrow.clockwise") }
            }
            ToolbarItem(placement: .principal) { TextField("搜索", text: .constant("")).frame(width: 340) }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {} label: { Image(systemName: "rectangle.inset.filled") }
                Button {} label: { Image(systemName: "chart.bar.xaxis") }
            }
        }
        .background(HeaderProbe(visible: visibility != .detailOnly, toggle: {
            visibility = visibility == .detailOnly ? .all : .detailOnly
        }, measured: { value, description in width = value; summary = description }))
    }
}
struct HeaderProbe: NSViewRepresentable {
    let visible: Bool
    let toggle: () -> Void
    let measured: (CGFloat, String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.toggle = toggle; context.coordinator.measured = measured
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            context.coordinator.configure(window, visible: visible)
        }
    }
    final class Coordinator: NSObject {
        var toggle: () -> Void = {}
        var measured: (CGFloat, String) -> Void = { _, _ in }
        weak var window: NSWindow?
        let accessory = NSTitlebarAccessoryViewController()
        let button = NSButton()
        var resizeToken: NSObjectProtocol?
        var lastSummary = ""
        override init() {
            super.init()
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
            button.bezelStyle = .texturedRounded; button.isBordered = true
            button.setButtonType(.momentaryPushIn); button.imagePosition = .imageOnly
            button.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil)
            button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            button.target = self; button.action = #selector(clicked)
            button.identifier = NSUserInterfaceItemIdentifier("probe-sidebar-toggle")
            button.translatesAutoresizingMaskIntoConstraints = false; container.addSubview(button)
            NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 26), button.heightAnchor.constraint(equalToConstant: 26),
                button.centerXAnchor.constraint(equalTo: container.centerXAnchor), button.centerYAnchor.constraint(equalTo: container.centerYAnchor)])
            accessory.view = container; accessory.layoutAttribute = .left
        }
        func configure(_ value: NSWindow, visible: Bool) {
            value.titleVisibility = .hidden; value.titlebarAppearsTransparent = true; value.toolbarStyle = .unifiedCompact
            if window !== value {
                window = value; value.addTitlebarAccessoryViewController(accessory)
                resizeToken = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: value, queue: .main) { [weak self] _ in self?.report() }
            }
            button.toolTip = visible ? "收起侧栏" : "展开侧栏"
            button.setAccessibilityLabel(visible ? "收起侧栏" : "展开侧栏")
            DispatchQueue.main.async { self.report() }
        }
        @objc func clicked() { toggle() }
        func report() {
            guard let window, let zoom = window.standardWindowButton(.zoomButton) else { return }
            let zoomFrame = zoom.convert(zoom.bounds, to: nil)
            let toggleFrame = button.convert(button.bounds, to: nil)
            let accessoryFrame = accessory.view.convert(accessory.view.bounds, to: nil)
            let proposed = max(120, ceil(toggleFrame.maxX + 8))
            let summary = "zoom: \(zoomFrame)\ntoggle: \(toggleFrame)\naccessory: \(accessoryFrame)\ngap: \(toggleFrame.minX - zoomFrame.maxX)\nsidebar target: \(proposed)\nwindow width: \(window.frame.width)"
            if summary != lastSummary { lastSummary = summary; measured(proposed, summary) }
            let report: [String: Any] = ["windowWidth": window.frame.width, "zoomMaxX": zoomFrame.maxX,
                "toggleMinX": toggleFrame.minX, "toggleMaxX": toggleFrame.maxX,
                "gap": toggleFrame.minX - zoomFrame.maxX, "sidebarTarget": proposed,
                "accessoryMinX": accessoryFrame.minX, "accessoryMaxX": accessoryFrame.maxX]
            let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("metrics.json")
            try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: url)
        }
        deinit { if let resizeToken { NotificationCenter.default.removeObserver(resizeToken) } }
    }
}

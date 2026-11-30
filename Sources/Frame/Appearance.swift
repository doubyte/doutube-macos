import AppKit
import SwiftUI

struct FramePalette {
    let dark: Bool
    var canvas: Color { Color(hex: dark ? 0x121318 : 0xF5F6FA) }
    var sidebar: Color { Color(hex: dark ? 0x1B1C23 : 0xECEEF4) }
    var surface: Color { Color(hex: dark ? 0x1D1F27 : 0xFFFFFF) }
    var line: Color { Color.primary.opacity(dark ? 0.065 : 0.075) }
    var muted: Color { Color(hex: dark ? 0x9295A4 : 0x858A9B) }
    var accent: Color { Color(hex: 0xF34D61) }
}
extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
    }
}
struct WindowStyling: NSViewRepresentable {
    let dark: Bool
    let sidebarVisible: Bool
    let toggleSidebar: () -> Void
    let sidebarWidthChanged: (CGFloat) -> Void
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.toggleSidebar = toggleSidebar
        coordinator.sidebarWidthChanged = sidebarWidthChanged
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.backgroundColor = NSColor(srgbRed: self.dark ? 0.071 : 0.961, green: self.dark ? 0.075 : 0.965, blue: self.dark ? 0.094 : 0.980, alpha: 1)
            window.toolbarStyle = .unifiedCompact
            coordinator.attach(to: window, sidebarVisible: sidebarVisible)
        }
    }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.detach() }

    final class Coordinator: NSObject {
        var toggleSidebar: () -> Void = {}
        var sidebarWidthChanged: (CGFloat) -> Void = { _ in }
        private weak var window: NSWindow?
        private let accessory = NSTitlebarAccessoryViewController()
        private let button = NSButton()
        private var resizeToken: NSObjectProtocol?
        private var reportedWidth: CGFloat = 0

        override init() {
            super.init()
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
            button.bezelStyle = .texturedRounded
            button.setButtonType(.momentaryPushIn)
            button.imagePosition = .imageOnly
            button.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil)
            button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            button.target = self
            button.action = #selector(toggle)
            button.identifier = NSUserInterfaceItemIdentifier("sidebar-toggle")
            button.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(button)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 26),
                button.heightAnchor.constraint(equalToConstant: 26),
                button.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                button.centerYAnchor.constraint(equalTo: container.centerYAnchor)
            ])
            // Public .left placement sits immediately after the native window controls,
            // outside NSToolbar's overflow and independent of the sidebar's width.
            accessory.view = container
            accessory.layoutAttribute = .left
        }
        func attach(to value: NSWindow, sidebarVisible: Bool) {
            if window !== value {
                detach()
                window = value
                value.addTitlebarAccessoryViewController(accessory)
                resizeToken = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: value, queue: .main) { [weak self] _ in
                    self?.measureWidth()
                }
            }
            let label = sidebarVisible ? "收起侧栏" : "展开侧栏"
            button.toolTip = label
            button.setAccessibilityLabel(label)
            DispatchQueue.main.async { [weak self] in self?.measureWidth() }
        }
        private func measureWidth() {
            guard window != nil, button.window != nil else { return }
            let frame = button.convert(button.bounds, to: nil)
            guard frame.width > 0 else { return }
            // 120 points retain the accepted 20-point icons, two-character labels and
            // padding. Wider system control geometry moves the sidebar edge with it.
            let width = max(120, ceil(frame.maxX + 8))
            if width != reportedWidth {
                reportedWidth = width
                sidebarWidthChanged(width)
            }
        }
        @objc private func toggle() { toggleSidebar() }
        func detach() {
            if let resizeToken { NotificationCenter.default.removeObserver(resizeToken) }
            resizeToken = nil
            if let window, let index = window.titlebarAccessoryViewControllers.firstIndex(where: { $0 === accessory }) {
                window.removeTitlebarAccessoryViewController(at: index)
            }
            window = nil
            reportedWidth = 0
        }
        deinit { if let resizeToken { NotificationCenter.default.removeObserver(resizeToken) } }
    }
}

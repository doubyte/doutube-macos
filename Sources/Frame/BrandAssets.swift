import AppKit
import SwiftUI

/// Original DouTube application artwork for native UI chrome and Light/Dark Dock icons.
enum BrandAssets {
    #if SWIFT_PACKAGE
    private static let resources = Bundle.module
    #else
    private static let resources = Bundle.main
    #endif
    static let sidebarRibbon = bundledImage("DouTubeRibbon", trimmed: true)
    static let lightAppIcon = bundledImage("DouTubeIconLight", trimmed: false)
    static let darkAppIcon = bundledImage("DouTubeIconDark", trimmed: false)

    @MainActor
    static func applyDockIcon(dark: Bool) {
        if let icon = dark ? darkAppIcon : lightAppIcon {
            NSApp?.applicationIconImage = icon
        }
    }

    private static func bundledImage(_ name: String, trimmed: Bool) -> NSImage? {
        guard let url = resources.url(forResource: name, withExtension: "png", subdirectory: "Brand") else { return nil }
        if trimmed { return try? image(at: url) }
        return NSImage(contentsOf: url)
    }

    /// Remove transparent outer padding while preserving the artwork's colors and proportions.
    static func image(at url: URL) throws -> NSImage {
        guard let source = NSBitmapImageRep(data: try Data(contentsOf: url))?.cgImage,
              let context = CGContext(data: nil, width: source.width, height: source.height,
                  bitsPerComponent: 8, bytesPerRow: source.width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { throw CocoaError(.fileReadCorruptFile) }
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var left = source.width, right = -1, top = source.height, bottom = -1
        for y in 0..<source.height {
            for x in 0..<source.width where bytes[y * context.bytesPerRow + x * 4 + 3] > 8 {
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
            }
        }
        guard right >= left, bottom >= top,
              let cropped = context.makeImage()?.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1))
        else { throw CocoaError(.fileReadCorruptFile) }
        return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
    }
}

struct DouTubeBrandImage: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if let image = BrandAssets.sidebarRibbon {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .shadow(color: Color(hex: 0xE03048).opacity(scheme == .dark ? 0.25 : 0.16), radius: 4, y: 1.5)
                .accessibilityLabel("DouTube")
        } else {
            Text("DouTube").font(.headline)
        }
    }
}

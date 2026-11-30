import AppKit
import SwiftUI

/// Official digital artwork, shared by the application icon and native branding.
enum BrandAssets {
    #if SWIFT_PACKAGE
    private static let resources = Bundle.module
    #else
    private static let resources = Bundle.main
    #endif
    static let icon = bundledImage("YouTubeIcon")
    static let darkLogo = bundledImage("YouTubeLogoDark")
    static let lightLogo = bundledImage("YouTubeLogoLight")

    private static func bundledImage(_ name: String) -> NSImage? {
        resources.url(forResource: name, withExtension: "png", subdirectory: "Brand")
            .flatMap { try? image(at: $0) }
    }

    /// Remove only transparent export padding; preserve the artwork's colors and proportions.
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
            for x in 0..<source.width where bytes[y * context.bytesPerRow + x * 4 + 3] != 0 {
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

struct YouTubeBrandImage: View {
    var iconOnly = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if let image = iconOnly ? BrandAssets.icon : (scheme == .dark ? BrandAssets.darkLogo : BrandAssets.lightLogo) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().accessibilityLabel("YouTube")
        } else {
            Text("YouTube")
        }
    }
}

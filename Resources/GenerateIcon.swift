import AppKit

func render(_ size: Int, artwork: NSImage) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(size) / 1024
    NSGraphicsContext.current!.imageInterpolation = .high
    let tile = NSRect(x: 70 * scale, y: 70 * scale, width: 884 * scale, height: 884 * scale)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: tile, xRadius: 200 * scale, yRadius: 200 * scale).fill()
    let width = 720 * scale
    let height = width * artwork.size.height / artwork.size.width
    artwork.draw(in: NSRect(x: (CGFloat(size) - width) / 2, y: (CGFloat(size) - height) / 2, width: width, height: height),
                 from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    return png
}
func chunk(_ type: String, _ payload: Data) -> Data {
    var result = Data(type.utf8)
    var length = UInt32(payload.count + 8).bigEndian
    withUnsafeBytes(of: &length) { result.append(contentsOf: $0) }
    result.append(payload)
    return result
}
@main
enum GenerateIcon {
    static func main() throws {
        guard CommandLine.arguments.count == 4 else { throw CocoaError(.fileReadInvalidFileName) }
        let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
        let artwork = try BrandAssets.image(at: URL(fileURLWithPath: CommandLine.arguments[3]))
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        var representations = Data()
        let types = [16: "icp4", 32: "icp5", 64: "icp6", 128: "ic07", 256: "ic08", 512: "ic09", 1024: "ic10"]
        for pixels in [16, 32, 64, 128, 256, 512, 1024] {
            let png = try render(pixels, artwork: artwork)
            try png.write(to: iconset.appendingPathComponent("preview-\(pixels).png"))
            representations.append(chunk(types[pixels]!, png))
        }
        // Standard PNG ICNS representations; no IconServices daemon is required.
        try chunk("icns", representations).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    }
}

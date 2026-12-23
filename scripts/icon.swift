// Genera Resources/AppIcon.icns: swift scripts/icon.swift && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
import AppKit

let folder = "build/AppIcon.iconset"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(size * scale)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let box = NSRect(x: 0, y: 0, width: px, height: px).insetBy(dx: px * 0.09, dy: px * 0.09)
        NSGradient(starting: .init(red: 0.15, green: 0.5, blue: 1, alpha: 1),
                   ending: .init(red: 0.05, green: 0.2, blue: 0.65, alpha: 1))!
            .draw(in: NSBezierPath(roundedRect: box, xRadius: px * 0.19, yRadius: px * 0.19), angle: -90)
        let config = NSImage.SymbolConfiguration(pointSize: px * 0.42, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        let symbol = NSImage(systemSymbolName: "shippingbox.fill", accessibilityDescription: nil)!
            .withSymbolConfiguration(config)!
        symbol.draw(in: NSRect(x: (px - symbol.size.width) / 2, y: (px - symbol.size.height) / 2,
                               width: symbol.size.width, height: symbol.size.height))
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name)"))
    }
}

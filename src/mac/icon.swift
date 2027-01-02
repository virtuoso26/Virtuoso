// Значок для macOS из src/logo.ico: поля и скруглённые углы, как у значков macOS.
// Вызывается из build-mac.sh: swift icon.swift logo.ico Virtuoso.iconset
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let icon = NSImage(contentsOfFile: arguments[1]) else {
    FileHandle.standardError.write(Data("icon.swift: нужны путь к logo.ico и папка .iconset\n".utf8))
    exit(1)
}
let folder = URL(fileURLWithPath: arguments[2])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        let side = CGFloat(pixels) * 824 / 1024, margin = (CGFloat(pixels) - side) / 2
        let square = NSRect(x: margin, y: margin, width: side, height: side)
        NSBezierPath(roundedRect: square, xRadius: side * 0.225, yRadius: side * 0.225).addClip()
        icon.draw(in: square)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}

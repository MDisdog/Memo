import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])

func drawIcon(size: Int) -> Data? {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = graphics.cgContext
    context.clear(CGRect(x: 0, y: 0, width: size, height: size))
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)

    let background = NSBezierPath(roundedRect: NSRect(x: 88, y: 88, width: 848, height: 848), xRadius: 188, yRadius: 188)
    NSColor(srgbRed: 0.14, green: 0.33, blue: 0.28, alpha: 1).setFill()
    background.fill()

    let note = NSBezierPath(roundedRect: NSRect(x: 328, y: 254, width: 368, height: 516), xRadius: 56, yRadius: 56)
    NSColor(srgbRed: 0.94, green: 0.97, blue: 0.92, alpha: 1).setFill()
    note.fill()

    NSColor(srgbRed: 0.34, green: 0.58, blue: 0.46, alpha: 1).setStroke()
    let lines = NSBezierPath()
    lines.lineWidth = 22
    lines.lineCapStyle = .round
    for (y, x) in [(628.0, 616.0), (522.0, 616.0), (416.0, 546.0)] {
        lines.move(to: NSPoint(x: 408, y: y))
        lines.line(to: NSPoint(x: x, y: y))
    }
    lines.stroke()
    return bitmap.representation(using: .png, properties: [:])
}

func bigEndianLength(_ bytes: Int) -> Data {
    var length = UInt32(bytes).bigEndian
    return withUnsafeBytes(of: &length) { Data($0) }
}

// An ICNS container stores PNG representations identified by four-character type codes.
var payload = Data()
for (size, type) in [(16, "icp4"), (32, "icp5"), (64, "icp6"), (128, "ic07"),
                     (256, "ic08"), (512, "ic09"), (1024, "ic10")] {
    guard let png = drawIcon(size: size) else {
        throw CocoaError(.fileWriteUnknown)
    }
    payload.append(contentsOf: type.utf8)
    payload.append(bigEndianLength(png.count + 8))
    payload.append(png)
}
var icon = Data("icns".utf8)
icon.append(bigEndianLength(payload.count + 8))
icon.append(payload)
try icon.write(to: output)

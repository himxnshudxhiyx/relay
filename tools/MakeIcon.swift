// Renders Relay's app icon (a white request arrow out, a mint response arrow
// back, on an indigo tile) into an .iconset folder.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/Relay.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func render(_ pixels: Int) -> Data {
    // An explicit bitmap, so each PNG is exactly the pixel size iconutil expects
    // regardless of the display's backing scale.
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    let s = CGFloat(pixels)
    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let tile = CGPath(roundedRect: rect, cornerWidth: s * 0.225, cornerHeight: s * 0.225, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: color(0x000000, 0.3))
    ctx.addPath(tile)
    ctx.setFillColor(color(0x5560E6))
    ctx.fillPath()
    ctx.restoreGState()

    // Indigo glass: lighter at the top-left, deeper at the bottom.
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [color(0x8A92FF), color(0x6A78FF), color(0x4A54D6)] as CFArray,
                              locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.maxY),
                           end: CGPoint(x: rect.midX + rect.width * 0.2, y: rect.minY),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()

    // A faint rim, brighter along the top edge.
    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    ctx.addPath(tile)
    ctx.setLineWidth(s * 0.008)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rim = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                         colors: [color(0xFFFFFF, 0.55), color(0xFFFFFF, 0.08)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(rim, start: CGPoint(x: rect.midX, y: rect.maxY),
                           end: CGPoint(x: rect.midX, y: rect.minY), options: [])
    ctx.restoreGState()

    ctx.setLineWidth(rect.width * 0.07)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let head = rect.width * 0.08
    func x(_ f: CGFloat) -> CGFloat { rect.minX + rect.width * f }
    func y(_ f: CGFloat) -> CGFloat { rect.maxY - rect.height * f }  // f measured from the top

    // Request: → in white, set a little left.
    ctx.setStrokeColor(color(0xFFFFFF))
    ctx.move(to: CGPoint(x: x(0.315), y: y(0.413)))
    ctx.addLine(to: CGPoint(x: x(0.66), y: y(0.413)))
    ctx.move(to: CGPoint(x: x(0.66) - head, y: y(0.413) + head))
    ctx.addLine(to: CGPoint(x: x(0.66), y: y(0.413)))
    ctx.addLine(to: CGPoint(x: x(0.66) - head, y: y(0.413) - head))
    ctx.strokePath()

    // Response: ← in mint, set a little right.
    ctx.setStrokeColor(color(0x7CF0B8))
    ctx.move(to: CGPoint(x: x(0.685), y: y(0.586)))
    ctx.addLine(to: CGPoint(x: x(0.343), y: y(0.586)))
    ctx.move(to: CGPoint(x: x(0.343) + head, y: y(0.586) + head))
    ctx.addLine(to: CGPoint(x: x(0.343), y: y(0.586)))
    ctx.addLine(to: CGPoint(x: x(0.343) + head, y: y(0.586) - head))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (size, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"),
                     (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"),
                     (512, "512x512"), (1024, "512x512@2x")] {
    try? render(size).write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
print("iconset written to \(out)")

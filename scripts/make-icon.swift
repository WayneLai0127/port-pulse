// swift scripts/make-icon.swift [output directory]
//
// Draws the app icon in every size macOS asks for. The PNGs are committed, so this only runs to change the drawing.
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "port-pulse/Assets.xcassets/AppIcon.appiconset")
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [red, green, blue, alpha])!
}

/// Draws on a 1024 point canvas, whatever the size in pixels.
func draw(pixels: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let isSmall = pixels <= 32

    // The usual macOS shape: 824 points wide, with room for the shadow.
    let body = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(pixels) / 1024), blur: 24 * CGFloat(pixels) / 1024, color: color(0, 0, 0, 0.35))
    context.addPath(body)
    context.setFillColor(color(0.10, 0.12, 0.16))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(body)
    context.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0.20, 0.23, 0.30), color(0.08, 0.09, 0.13)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // A light edge, so the shape does not disappear on dark backgrounds.
    context.addPath(body)
    context.setStrokeColor(color(1, 1, 1, 0.22))
    context.setLineWidth(max(10, 1024 / CGFloat(pixels)))
    context.strokePath()
    context.restoreGState()

    // One heartbeat that ends in the green dot of the menu bar item.
    let dot = CGPoint(x: 760, y: 512)
    let pulse = CGMutablePath()
    pulse.addLines(between: [
        CGPoint(x: 196, y: 512), CGPoint(x: 296, y: 512), CGPoint(x: 380, y: 720), CGPoint(x: 486, y: 304), CGPoint(x: 560, y: 512), dot,
    ])
    context.addPath(pulse)
    context.setStrokeColor(color(1, 1, 1))
    context.setLineWidth(isSmall ? 80 : 52)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.strokePath()

    let radius: CGFloat = isSmall ? 118 : 92
    let circle = CGRect(x: dot.x - radius, y: dot.y - radius, width: radius * 2, height: radius * 2)
    context.setFillColor(color(0.14, 0.16, 0.215))
    context.fillEllipse(in: circle.insetBy(dx: -30, dy: -30))
    context.setFillColor(color(0.36, 0.86, 0.40))
    context.fillEllipse(in: circle)
    return context.makeImage()!
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon-\(points)@\(scale)x.png"
        let png = NSBitmapImageRep(cgImage: draw(pixels: points * scale)).representation(using: .png, properties: [:])!
        try png.write(to: output.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("Contents.json"))

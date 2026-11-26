import AppKit
import CoreGraphics

// Draw both app icons from the same handheld artwork.
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ context: CGContext, _ path: CGPath, _ paint: CGColor) {
    context.setFillColor(paint)
    context.addPath(path)
    context.fillPath()
}

func gradient(_ context: CGContext, _ path: CGPath, _ start: UInt32, _ end: UInt32,
              from: CGPoint, to: CGPoint) {
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(CGGradient(colorsSpace: srgb, colors: [color(start), color(end)] as CFArray,
                                          locations: [0, 1])!, start: from, end: to,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}

func drawBackground(_ context: CGContext, in tile: CGPath) {
    gradient(context, tile, 0xc7c3ba, 0x8b837d, from: CGPoint(x: 16, y: 9), to: CGPoint(x: 90, y: 97))
}

func drawHandheld(_ context: CGContext, monochrome: Bool = false) {
    let shell = rounded(31, 24, 46, 60, 10)
    context.saveGState()
    let accent = color(monochrome ? 0xffffff : 0x0a84ff)
    if monochrome {
        fill(context, shell, accent)
        context.setBlendMode(.clear)
    } else {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: color(0x3b3432, alpha: 0.6))
        fill(context, shell, color(0xe7e4dc))
        context.restoreGState()
        gradient(context, shell, 0xf2f0e9, 0xc5c0b6, from: CGPoint(x: 33, y: 24), to: CGPoint(x: 71, y: 85))
    }

    fill(context, rounded(35, 29, 38, 32, 5), color(0x262223))
    fill(context, rounded(38, 70, 13, 4, 2), color(0x444140))
    fill(context, rounded(42.5, 65.5, 4, 13, 2), color(0x444140))
    for (x, y): (CGFloat, CGFloat) in [(66, 67), (61, 72), (71, 72), (66, 77)] {
        fill(context, CGPath(ellipseIn: CGRect(x: x - 1.7, y: y - 1.7, width: 3.4, height: 3.4),
                            transform: nil), accent)
    }

    context.setBlendMode(.normal)
    for (center, height) in [(44.5, 7.0), (49.25, 13), (54, 18), (58.75, 12), (63.5, 6)] {
        fill(context, rounded(center - 1.3, 45 - height / 2, 2.6, height, 1.3), accent)
    }
    context.restoreGState()
}

func png(size: Int, draw: (CGContext) -> Void) -> Data {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(size) / 108, y: CGFloat(size) / 108)
    context.translateBy(x: 0, y: 108)
    context.scaleBy(x: 1, y: -1)
    draw(context)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

func drawMacIcon(_ context: CGContext) {
    let tile = rounded(6, 6, 96, 96, 22)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -1.2), blur: 2.3, color: color(0x3b3432, alpha: 0.5))
    fill(context, tile, color(0x8b837d))
    context.restoreGState()
    drawBackground(context, in: tile)
    context.setStrokeColor(color(0xf1eee7, alpha: 0.45))
    context.setLineWidth(0.65)
    context.addPath(rounded(6.5, 6.5, 95, 95, 21.5))
    context.strokePath()
    drawHandheld(context)
}

func androidLayer(draw: (CGContext) -> Void) -> Data {
    png(size: 432) { context in
        // Map the Mac tile's 96 units to the 72-unit masked adaptive icon viewport.
        context.translateBy(x: 13.5, y: 13.5)
        context.scaleBy(x: 0.75, y: 0.75)
        draw(context)
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
let android = arguments.count == 2 && arguments[0] == "--android"
guard android || (arguments.count == 1 && arguments[0] != "--android"), let output = arguments.last else {
    fputs("Usage: swift scripts/render-mac-icon.swift <output.iconset>\n", stderr)
    fputs("       swift scripts/render-mac-icon.swift --android <drawable-xxxhdpi>\n", stderr)
    exit(64)
}
let directory = URL(fileURLWithPath: output, isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
if android {
    let background = androidLayer { context in
        drawBackground(context, in: CGPath(rect: CGRect(x: -18, y: -18, width: 144, height: 144), transform: nil))
    }
    try background.write(to: directory.appendingPathComponent("kpb_icon_background.png"))
    try androidLayer { drawHandheld($0) }.write(to: directory.appendingPathComponent("kpb_icon_foreground.png"))
    try androidLayer { drawHandheld($0, monochrome: true) }
        .write(to: directory.appendingPathComponent("kpb_icon_monochrome.png"))
} else {
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let suffix = scale == 2 ? "@2x" : ""
            try png(size: size * scale, draw: drawMacIcon)
                .write(to: directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
        }
    }
}

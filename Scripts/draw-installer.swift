// SPDX-License-Identifier: MIT

import AppKit

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: draw-installer.swift <output-png>\n", stderr)
    exit(1)
}

let width = 760
let height = 520
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: width * 4, space: rgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Sample a gently warped height field. Local slope keeps contour widths consistent.
func terrain(_ x: Double, _ y: Double) -> Double {
    let u = x + 15 * sin(y / 47 + x / 86) + 6 * cos(y / 22 - x / 50)
    let v = y + 19 * cos(x / 54 + y / 110) + 7 * sin(x / 24 + y / 48)
    return 2.6 * cos((u - 165) / 100) + 2.3 * cos((v - 165) / 90)
        + 1.7 * sin((u + v) / 93) + 1.2 * cos((u - v) / 85)
        + 0.42 * sin(u / 45 + v / 63)
}

let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
for row in 0..<height {
    for column in 0..<width {
        let x = Double(column), y = Double(row)
        let z = terrain(x, y)
        let slope = hypot(terrain(x + 1, y) - z, terrain(x, y + 1) - z)
        let distance = abs(z - z.rounded()) / max(0.001, slope)
        let line = max(0, min(1, 3.1 - distance))
        let dx = (x - 375) / 255, dy = (y - 266) / 163
        let glow = exp(-dx * dx - dy * dy)
        let offset = 4 * (row * width + column)
        pixels[offset] = UInt8(255 - 43 * glow - 14 * line)
        pixels[offset + 1] = UInt8(255 - 45 * glow - 20 * line)
        pixels[offset + 2] = UInt8(255 - 2 * glow - 3 * line)
        pixels[offset + 3] = 255
    }
}

context.translateBy(x: 0, y: CGFloat(height))
context.scaleBy(x: 1, y: -1)
context.saveGState()
context.setStrokeColor(CGColor(srgbRed: 0.25, green: 0.23, blue: 0.36, alpha: 0.56))
context.setLineWidth(1.8)
context.setLineDash(phase: 0, lengths: [7, 7])
context.addPath(CGPath(roundedRect: CGRect(x: 483, y: 209, width: 134, height: 114),
                       cornerWidth: 24, cornerHeight: 24, transform: nil))
context.strokePath()
context.restoreGState()

// Only the arrow and drop outline are painted. Finder supplies both icons and labels.
context.setLineCap(.round)
context.setLineJoin(.round)
context.setLineWidth(5.8)
context.move(to: CGPoint(x: 330, y: 258))
context.addCurve(to: CGPoint(x: 371, y: 248), control1: CGPoint(x: 346, y: 249), control2: CGPoint(x: 370, y: 240))
context.addCurve(to: CGPoint(x: 365, y: 281), control1: CGPoint(x: 370, y: 258), control2: CGPoint(x: 355, y: 278))
context.addCurve(to: CGPoint(x: 425, y: 269), control1: CGPoint(x: 375, y: 284), control2: CGPoint(x: 406, y: 271))
context.move(to: CGPoint(x: 402, y: 262))
context.addQuadCurve(to: CGPoint(x: 425, y: 269), control: CGPoint(x: 412, y: 267))
context.addQuadCurve(to: CGPoint(x: 412, y: 287), control: CGPoint(x: 416, y: 280))
context.replacePathWithStrokedPath()
context.clip()
let colors = [
    CGColor(srgbRed: 0.23, green: 0.77, blue: 0.76, alpha: 1),
    CGColor(srgbRed: 0.61, green: 0.55, blue: 0.84, alpha: 1),
    CGColor(srgbRed: 0.86, green: 0.49, blue: 0.71, alpha: 1),
    CGColor(srgbRed: 1, green: 0.66, blue: 0.31, alpha: 1)
]
let gradient = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
context.drawLinearGradient(gradient, start: CGPoint(x: 330, y: 273), end: CGPoint(x: 425, y: 252),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

guard let image = context.makeImage(),
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
    throw CocoaError(.fileWriteUnknown)
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)

// SPDX-License-Identifier: MIT

import AppKit

let width = 720
let height = 416
let canvas = NSRect(x: 0, y: 0, width: width, height: height)
let image = NSImage(size: canvas.size, flipped: false) { _ in
    func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    NSGradient(starting: color(0.96, 0.96, 1), ending: color(0.82, 0.86, 0.98))?
        .draw(in: canvas, angle: -55)

    // The quiet circular surfaces anchor the actual, draggable Finder icons.
    for center in [191.0, 529.0] {
        let plate = NSBezierPath(ovalIn: NSRect(x: center - 94, y: 98, width: 188, height: 188))
        color(1, 1, 1, alpha: 0.34).setFill()
        plate.fill()
        color(1, 1, 1, alpha: 0.78).setStroke()
        plate.lineWidth = 1.5
        plate.stroke()
    }

    let heading = "Install Babble" as NSString
    heading.draw(at: NSPoint(x: 47, y: 347), withAttributes: [
        .font: NSFont.systemFont(ofSize: 32, weight: .bold),
        .foregroundColor: color(0.13, 0.16, 0.28)
    ])
    let guidance = "Drag Babble into Applications." as NSString
    guidance.draw(at: NSPoint(x: 49, y: 320), withAttributes: [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium),
        .foregroundColor: color(0.29, 0.34, 0.49)
    ])

    let arrowPill = NSBezierPath(roundedRect: NSRect(x: 304, y: 168, width: 112, height: 64), xRadius: 32, yRadius: 32)
    color(0.77, 0.80, 0.96, alpha: 0.75).setFill()
    arrowPill.fill()
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 329, y: 200))
    arrow.line(to: NSPoint(x: 391, y: 200))
    arrow.move(to: NSPoint(x: 373, y: 218))
    arrow.line(to: NSPoint(x: 391, y: 200))
    arrow.line(to: NSPoint(x: 373, y: 182))
    arrow.lineWidth = 5.5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    color(0.26, 0.32, 0.71).setStroke()
    arrow.stroke()
    return true
}

guard CommandLine.arguments.count == 2,
      let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    throw CocoaError(.fileWriteUnknown)
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)

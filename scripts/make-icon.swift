// Draws SkySlip's app icon: a dark screen with the notch at the top and the
// four Daily section colours under it, the same mark as the blog's SkySlip page.
//
//   swift scripts/make-icon.swift <out.iconset>        every size macOS wants
//   swift scripts/make-icon.swift --png <out.png> <px> one square image
//
// scripts/make-icon.sh runs both and packs the iconset into Support/AppIcon.icns.
//
// Sizes below are fractions of the rounded square's side, taken from the
// page's CSS logo (.skyslip-icon), so the two stay the same shape.
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// The four section colours, left to right, as on the pill.
let wings: [UInt32] = [0x2C47D8, 0xF06A24, 0x5D2E86, 0xF3C53A]

func draw(_ size: CGFloat) {
    // Apple's icon grid: the rounded square is 824 of 1024, centred, with room for its shadow.
    let side = size * 824 / 1024
    let square = NSRect(x: (size - side) / 2, y: (size - side) / 2 + size * 0.01, width: side, height: side)
    let shape = NSBezierPath(roundedRect: square, xRadius: side * 0.225, yRadius: side * 0.225)
    // y-up: a point `f` of the side down from the square's top edge.
    func down(_ f: CGFloat) -> CGFloat { square.maxY - f * side }

    // The screen: a dark gradient running down and a little right (CSS 160deg), dark from 70%.
    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = size * 0.022
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.01)
    shadow.set()
    color(0x0D1117).setFill()
    shape.fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSGradient(colors: [color(0x2A3442), color(0x0D1117), color(0x0D1117)], atLocations: [0, 0.7, 1],
               colorSpace: .sRGB)!.draw(in: shape, angle: -70)

    // A faint edge, so the icon holds its shape on a dark Dock or desktop.
    NSGraphicsContext.current?.saveGraphicsState()
    shape.addClip()
    shape.lineWidth = max(1, side * 0.012)
    NSColor.white.withAlphaComponent(0.08).setStroke()
    shape.stroke()
    NSGraphicsContext.current?.restoreGraphicsState()

    // The notch: 52% wide, 15% tall, 20% down, with rounded bottom corners.
    let notch = NSRect(x: square.midX - side * 0.26, y: down(0.35), width: side * 0.52, height: side * 0.15)
    let r = side * 0.1
    let path = NSBezierPath()
    path.move(to: NSPoint(x: notch.minX, y: notch.maxY))
    path.line(to: NSPoint(x: notch.maxX, y: notch.maxY))
    path.line(to: NSPoint(x: notch.maxX, y: notch.minY + r))
    path.appendArc(withCenter: NSPoint(x: notch.maxX - r, y: notch.minY + r), radius: r, startAngle: 0, endAngle: -90, clockwise: true)
    path.line(to: NSPoint(x: notch.minX + r, y: notch.minY))
    path.appendArc(withCenter: NSPoint(x: notch.minX + r, y: notch.minY + r), radius: r, startAngle: -90, endAngle: -180, clockwise: true)
    path.close()
    NSColor.black.setFill()
    path.fill()
    path.lineWidth = max(1, side * 0.012)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    path.stroke()

    // The wings: four 11% squares, 4.5% apart, 12% under the notch.
    let d = side * 0.11, gap = side * 0.045
    let row = d * 4 + gap * 3
    for (i, hex) in wings.enumerated() {
        let rect = NSRect(x: square.midX - row / 2 + CGFloat(i) * (d + gap), y: down(0.47) - d, width: d, height: d)
        color(hex).setFill()
        NSBezierPath(roundedRect: rect, xRadius: d * 0.2, yRadius: d * 0.2).fill()
    }
}

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(CGFloat(px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--png", args.count == 3, let px = Int(args[2]) {
    try png(px).write(to: URL(fileURLWithPath: args[1]))
} else if args.count == 1 {
    let dir = URL(fileURLWithPath: args[0], isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        try png(points).write(to: dir.appendingPathComponent("icon_\(points)x\(points).png"))
        try png(points * 2).write(to: dir.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
    }
} else {
    FileHandle.standardError.write("usage: make-icon.swift <out.iconset> | --png <out.png> <px>\n".data(using: .utf8)!)
    exit(2)
}

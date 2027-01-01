// Draws the disk image background: swift tools/dmg/background.swift
// Finder prints icon names in black on a light background, so the plate under the icons is light.
import AppKit

let size = NSSize(width: 660, height: 400)

func color(_ hex: Int, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}

func draw(scale: Int) -> NSBitmapImageRep {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    image.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let bounds = NSRect(origin: .zero, size: size)
    NSGradient(colors: [color(0x632540), color(0x35162C)])!.draw(in: bounds, angle: -60)
    NSGradient(colors: [color(0xE16A64, 0.6), color(0xE16A64, 0)])!
        .draw(fromCenter: NSPoint(x: 90, y: 90), radius: 0, toCenter: NSPoint(x: 90, y: 90), radius: 360)
    NSGradient(colors: [color(0xF9BB80, 0.5), color(0xF9BB80, 0)])!
        .draw(fromCenter: NSPoint(x: 600, y: 330), radius: 0, toCenter: NSPoint(x: 600, y: 330), radius: 320)

    let plate = NSBezierPath(roundedRect: NSRect(x: 50, y: 82, width: 560, height: 236), xRadius: 32, yRadius: 32)
    color(0xFFF6EC, 0.86).setFill()
    plate.fill()

    let chevron = NSBezierPath()
    chevron.move(to: NSPoint(x: 318, y: 226))
    chevron.line(to: NSPoint(x: 342, y: 200))
    chevron.line(to: NSPoint(x: 318, y: 174))
    chevron.lineWidth = 8
    chevron.lineCapStyle = .round
    chevron.lineJoinStyle = .round
    color(0xE16A64).setStroke()
    chevron.stroke()
    return image
}

let data = NSBitmapImageRep.tiffRepresentationOfImageReps(in: [draw(scale: 1), draw(scale: 2)], using: .lzw, factor: 0)!
try! data.write(to: URL(fileURLWithPath: "tools/dmg/background.tiff"))

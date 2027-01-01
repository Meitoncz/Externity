import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Run from the repository root with: swift design/scene/build-scene.swift
let width = 3840
let height = 2160
let pixelCount = width * height
let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
let pq = CGColorSpace(name: CGColorSpace.itur_2100_PQ)!
let sdrWhite: Float = 163
let frame = CGRect(x: 0, y: 0, width: width, height: height)
let design = URL(fileURLWithPath: "design/scene", isDirectory: true)
let shipping = URL(fileURLWithPath: "App/Scene", isDirectory: true)
let sdrURL = shipping.appendingPathComponent("scene-sdr.heic")
let gainURL = shipping.appendingPathComponent("scene-gain.png")
let hdrURL = design.appendingPathComponent("scene-hdr.heic")

func readImage(_ url: URL) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fatalError("Cannot decode \(url.path)")
    }
    precondition(image.width == width && image.height == height, "Unexpected size: \(url.path)")
    return image
}

func saveImage(_ image: CGImage, to url: URL, type: UTType, quality: Double? = nil) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
        fatalError("Cannot create \(url.path)")
    }
    let properties = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
    CGImageDestinationAddImage(destination, image, properties)
    precondition(CGImageDestinationFinalize(destination), "Cannot export \(url.path)")
}

// Match PatternView's 8-bit P3 BGRA upload. Its sRGB texture applies this EOTF on sampling.
func rgbContext(_ image: CGImage) -> CGContext {
    let context = CGContext(data: nil, width: width, height: height,
                            bitsPerComponent: 8, bytesPerRow: width * 4, space: p3,
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.draw(image, in: frame)
    return context
}

let decode: [Float] = (0...255).map {
    let v = Float($0) / 255
    return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
}

func linearP3(_ pixels: UnsafePointer<UInt8>, _ index: Int) -> SIMD3<Float> {
    let p = pixels + index * 4
    return SIMD3(decode[Int(p[2])], decode[Int(p[1])], decode[Int(p[0])])
}

func luma(_ rgb: SIMD3<Float>) -> Float {
    0.22897456 * rgb.x + 0.69173852 * rgb.y + 0.07928691 * rgb.z
}

func smooth(_ low: Float, _ high: Float, _ value: Float) -> Float {
    let z = max(0, min(1, (value - low) / (high - low)))
    return z * z * (3 - 2 * z)
}

struct Oval {
    let x: Int
    let y: Int
    let rx: Int
    let ry: Int

    init(_ x: Int, _ y: Int, _ rx: Int, _ ry: Int) {
        self.x = x; self.y = y; self.rx = rx; self.ry = ry
    }

    func weight(atX px: Int, y py: Int) -> Float {
        let u = Float(px - x) / Float(rx)
        let v = Float(py - y) / Float(ry)
        return 1 - smooth(0, 1, u*u + v*v)
    }

    func visit(_ body: (Int, Int, Float) -> Void) {
        for py in max(0, y - ry)..<min(height, y + ry + 1) {
            for px in max(0, x - rx)..<min(width, x + rx + 1) {
                let weight = weight(atX: px, y: py)
                if weight > 0 { body(px, py, weight) }
            }
        }
    }
}

let shadowAndMidtoneLimit: Float = 0.34
let bulbs = [
    (glass: Oval(2738, 491, 37, 39), filament: Oval(2736, 492, 17, 24)),
    (glass: Oval(3160, 366, 39, 43), filament: Oval(3160, 366, 19, 26)),
    (glass: Oval(3662, 228, 44, 44), filament: Oval(3662, 227, 20, 28)),
]
let reflections: [(Oval, Float)] = [
    (Oval(3133, 1412, 42, 17), 0.36),
    (Oval(3530, 1562, 76, 35), 0.49),
    (Oval(3530, 1832, 116, 113), 0.55),
]

func buildGain(_ pixels: UnsafePointer<UInt8>) -> [UInt16] {
    var result = [UInt16](repeating: 0, count: pixelCount)
    func store(_ value: Float, _ index: Int) {
        result[index] = max(result[index], UInt16((min(1, value) * 65535).rounded()))
    }
    for (glass, filament) in bulbs {
        glass.visit { x, y, edge in
            let index = y * width + x
            let light = luma(linearP3(pixels, index))
            // An independent spatial core preserves a luminance gradient even in clipped source pixels.
            let core = filament.weight(atX: x, y: y)
            let glow = 0.34 * edge * smooth(shadowAndMidtoneLimit, 0.88, light)
            let hot = 0.66 * core * smooth(0.58, 0.96, light)
            store(glow + hot, index)
        }
    }
    for (glint, amount) in reflections {
        glint.visit { x, y, edge in
            let index = y * width + x
            store(amount * edge * smooth(shadowAndMidtoneLimit, 0.88, luma(linearP3(pixels, index))), index)
        }
    }
    Oval(3518, 963, 590, 52).visit { x, y, edge in
        let index = y * width + x
        let rgb = linearP3(pixels, index)
        let warm = smooth(0.045, 0.19, rgb.x - rgb.z)
        store(0.075 * edge * warm * smooth(0.40, 0.59, luma(rgb)), index)
    }
    return result
}

let grayBitmap = CGBitmapInfo.byteOrder16Little
func saveGain(_ gain: [UInt16]) {
    let data = gain.withUnsafeBytes { Data($0) }
    let source = CGDataProvider(data: data as CFData)!
    let image = CGImage(width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 16,
                        bytesPerRow: width * 2, space: CGColorSpaceCreateDeviceGray(),
                        bitmapInfo: grayBitmap, provider: source, decode: nil,
                        shouldInterpolate: false, intent: .defaultIntent)!
    saveImage(image, to: gainURL, type: .png)
}

func encodePQ(_ nits: Float) -> UInt16 {
    // SMPTE ST 2084, absolute luminance; 1.0 scene-linear means 163 cd/m² here.
    let p = powf(max(0, nits) / 10_000, 2610.0 / 16_384.0)
    let v = powf((3424.0 / 4096.0 + 2413.0 / 128.0 * p) / (1 + 2392.0 / 128.0 * p), 2523.0 / 32.0)
    return UInt16((min(v, 1) * 65535).rounded())
}

func rec2020(_ p3: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(0.75383303 * p3.x + 0.19859737 * p3.y + 0.04756960 * p3.z,
          0.04574385 * p3.x + 0.94177722 * p3.y + 0.01247893 * p3.z,
         -0.00121034 * p3.x + 0.01760172 * p3.y + 0.98360862 * p3.z)
}

func saveHDR(_ pixels: UnsafePointer<UInt8>, gain: [UInt16]) throws {
    let exposure = (0...65535).map { exp2f(4 * Float($0) / 65535) }
    var data = Data(count: pixelCount * 8)
    data.withUnsafeMutableBytes { raw in
        let dst = raw.bindMemory(to: UInt16.self)
        for i in 0..<pixelCount {
            let nits = rec2020(linearP3(pixels, i)) * (sdrWhite * exposure[Int(gain[i])])
            dst[i * 4] = encodePQ(nits.x)
            dst[i * 4 + 1] = encodePQ(nits.y)
            dst[i * 4 + 2] = encodePQ(nits.z)
            dst[i * 4 + 3] = 65535
        }
    }
    let image = CIImage(bitmapData: data, bytesPerRow: width * 8, size: frame.size, format: .RGBA16, colorSpace: pq)
    let context = CIContext(options: [.workingColorSpace: NSNull()])
    let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
    try context.writeHEIF10Representation(of: image, to: hdrURL, colorSpace: pq, options: [quality: 0.98])
}

func verifyGain(_ gain: [UInt16], pixels: UnsafePointer<UInt8>) {
    let image = readImage(gainURL)
    precondition(image.bitsPerComponent == 16 && image.bitsPerPixel == 16 && image.alphaInfo == .none)
    // Reproduce PatternView's no-conversion gray draw and verify every raw sample survives it.
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 16,
                            bytesPerRow: width * 2, space: image.colorSpace!, bitmapInfo: grayBitmap.rawValue)!
    context.draw(image, in: frame)
    let readback = context.data!.assumingMemoryBound(to: UInt16.self)
    var boosted = 0
    var nearPeak = 0
    var peakNits: Float = 0
    var highlightsByRegion = [Int](repeating: 0, count: 7)
    for i in gain.indices {
        let value = gain[i]
        precondition(readback[i] == value, "Gain altered by gray decode at \(i)")
        if value == 0 { continue }
        let x = i % width
        let y = i / width
        precondition(x > 2600, "Gain reached foreground / skin at \(x),\(y)")
        let light = luma(linearP3(pixels, i))
        precondition(light > shadowAndMidtoneLimit, "Gain reached a midtone or shadow at \(x),\(y)")
        boosted += 1
        if Float(value) / 65535 > 0.95 { nearPeak += 1 }
        peakNits = max(peakNits, sdrWhite * light * exp2f(4 * Float(value) / 65535))
        let region = y < 600 ? (x < 2900 ? 0 : x < 3400 ? 1 : 2) : y < 1050 ? 3 : y < 1500 ? 4 : y < 1700 ? 5 : 6
        highlightsByRegion[region] += 1
    }
    precondition(highlightsByRegion.allSatisfy { $0 > 0 }, "A selected source received no gain")
    precondition(nearPeak > 0 && nearPeak < pixelCount / 10_000 && peakNits > 2_000,
                 "Expected HDR-bright hot cores under 0.01% of the frame")
    print("\(boosted)/\(pixelCount) boosted pixels, \(nearPeak) above gain 0.95; peak \(Int(peakNits.rounded())) nits at 163-nit reference")
    print("Gain readback is exact; zero everywhere on left / skin and at P3 linear luma ≤ \(shadowAndMidtoneLimit).")
}

try FileManager.default.createDirectory(at: shipping, withIntermediateDirectories: true)
autoreleasepool {
    let converted = rgbContext(readImage(design.appendingPathComponent("upscaled.png")))
    saveImage(converted.makeImage()!, to: sdrURL, type: .heic, quality: 0.98)
}
// Author and validate against the decoded shipping HEIC, not against pre-encode samples.
let sdr = readImage(sdrURL)
precondition(sdr.colorSpace?.name == CGColorSpace.displayP3, "SDR HEIC lost its Display P3 profile")
let context = rgbContext(sdr)
let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
let gain = buildGain(pixels)
saveGain(gain)
verifyGain(gain, pixels: pixels)
try saveHDR(pixels, gain: gain)
_ = readImage(hdrURL)
let total = try [sdrURL, gainURL].reduce(0) { total, url in
    total + (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize!)
}
precondition(total < 15_000_000, "Shipping assets exceed 15 MB")
print("Shipping pair: \(total) bytes; 4K HDR HEIC decoded through ImageIO.")
withExtendedLifetime(context) {}

import AppKit
import ImageIO
import Metal
import QuartzCore
import SwiftUI

enum Pattern: Equatable {
    /// Checkerboard of `nits` against the brightest level macOS allows.
    case peak(nits: Double)
    /// The sample picture in SDR and HDR next to each other.
    case scene(saturation: Double)
    case blank
}

/// The sample picture: an SDR image and a map of how much brighter each pixel is in HDR.
private struct Scene {
    let sdr: any MTLTexture
    let gain: any MTLTexture

    init?(device: any MTLDevice) {
        guard let sdr = Self.texture("scene-sdr", "heic", space: CGColorSpace.displayP3, format: .bgra8Unorm_srgb, device),
              let gain = Self.texture("scene-gain", "png", space: nil, format: .r16Unorm, device) else { return nil }
        self.sdr = sdr
        self.gain = gain
    }

    private static func texture(
        _ name: String, _ type: String, space: CFString?, format: MTLPixelFormat, _ device: any MTLDevice
    ) -> (any MTLTexture)? {
        guard let url = Bundle.main.url(forResource: name, withExtension: type),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let isGain = format == .r16Unorm
        let bytesPerRow = image.width * (isGain ? 2 : 4)
        // Drawing the map in its own gray space keeps the stored values untouched.
        guard let space = space.flatMap({ CGColorSpace(name: $0) }) ?? image.colorSpace,
              let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: isGain ? 16 : 8,
                bytesPerRow: bytesPerRow, space: space,
                bitmapInfo: isGain
                    ? CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
                    : CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: image.width, height: image.height, mipmapped: true
        )
        guard let texture = device.makeTexture(descriptor: descriptor),
              let buffer = device.makeCommandQueue()?.makeCommandBuffer(),
              let encoder = buffer.makeBlitCommandEncoder() else { return nil }
        texture.replace(
            region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: data, bytesPerRow: bytesPerRow
        )
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        buffer.commit()
        return texture
    }
}

struct PatternView: NSViewRepresentable {
    let pattern: Pattern
    let peakNits: Double

    func makeNSView(context: Context) -> PatternLayerView { PatternLayerView() }

    func updateNSView(_ view: PatternLayerView, context: Context) {
        view.pattern = pattern
        view.peakNits = peakNits
        view.render()
    }
}

final class PatternLayerView: NSView {
    var pattern = Pattern.blank
    var peakNits = 100.0

    private let metalLayer = CAMetalLayer()
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    private let scene: Scene?
    private var headroom = 1.0
    private var timer: Timer?

    private struct Uniforms {
        var layout = SIMD4<Float>()
        var levels = SIMD4<Float>()
    }

    init() {
        let device = MTLCreateSystemDefaultDevice()!
        let library = device.makeDefaultLibrary()!
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "patternVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "patternFragment")
        descriptor.colorAttachments[0].pixelFormat = .rgba16Float
        queue = device.makeCommandQueue()!
        pipeline = try! device.makeRenderPipelineState(descriptor: descriptor)
        scene = Scene(device: device)
        super.init(frame: .zero)
        metalLayer.device = device
        metalLayer.pixelFormat = .rgba16Float
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        // No edrMetadata: with it macOS would tone map the pattern and hide the real limit.
        metalLayer.wantsExtendedDynamicRangeContent = true
        layer = metalLayer
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        // Headroom ramps up after HDR content appears and follows the brightness setting.
        timer = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let current = self.window?.screen?.maximumExtendedDynamicRangeColorComponentValue,
                      current != self.headroom else { return }
                self.render()
            }
        }
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        render()
    }

    func render() {
        guard let screen = window?.screen, bounds.width > 0, bounds.height > 0 else { return }
        headroom = screen.maximumExtendedDynamicRangeColorComponentValue
        metalLayer.contentsHeadroom = max(screen.maximumPotentialExtendedDynamicRangeColorComponentValue, 1)
        let size = convertToBacking(bounds).size
        metalLayer.contentsScale = window!.backingScaleFactor
        metalLayer.drawableSize = size

        var uniforms = Uniforms()
        // The current headroom corresponds to the peak, so this turns nits into layer values.
        // Never brighter than the fixed squares, or the checkerboard would come back inverted.
        func level(_ nits: Double) -> Float { Float(min(nits / peakNits, 1) * headroom) }
        switch pattern {
        case let .peak(nits):
            uniforms.layout = SIMD4(0, 0, Float(size.width), Float(size.height))
            uniforms.levels = SIMD4(Float(headroom), level(nits), 0, 0)
        case let .scene(saturation) where scene != nil:
            uniforms.layout = SIMD4(1, 0, Float(size.width), Float(size.height))
            uniforms.levels = SIMD4(0, 0, Float(saturation), Float(headroom))
        case .scene, .blank:
            uniforms.layout.x = 2
        }

        guard let drawable = metalLayer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(scene?.sdr, index: 0)
        encoder.setFragmentTexture(scene?.gain, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

import AppKit
import Metal
import QuartzCore

/// The same fields in the same order as `Sheet` in the shader.
struct Sheet {
    var paper = SIMD4<Float>()
    var plastic = SIMD4<Float>()
    var view = SIMD2<Float>()
    var origin = SIMD2<Float>()
    var size = SIMD2<Float>()
    var tip = SIMD2<Float>()
    var picture = SIMD2<Float>()
    var radius: Float = 12
    var roll: Float = 0
    var lift: Float = 1
    var pin: Float = 0
    var hasPin: Float = 0
    var hasPad: Float = 1
    var opacity: Float = 1
    var scale: Float = 2
    var shade: Float = 1

    init(_ look: Look) {
        paper = look.paperVector
        plastic = look.pin.vector
    }
}

/// The same fields in the same order as `Ball` in the shader.
struct Ball {
    var paper = SIMD4<Float>()
    var view = SIMD2<Float>()
    var center = SIMD2<Float>()
    var size = SIMD2<Float>()
    var place = SIMD2<Float>()
    var sheet = SIMD2<Float>(1, 1)
    var radius: Float = 17
    var crumple: Float = 0
    var spin: Float = 0
    var opacity: Float = 1
    var seed: Float = 0
    var unused: Float = 0

    init(_ look: Look) { paper = look.paperVector }
}

extension Look {
    var paperVector: SIMD4<Float> {
        var vector = paper.vector
        vector.w = ruling.number
        return vector
    }
}

/// The same fields in the same order as `Plush` in the shader. In here y points up from the creature's feet.
struct Plush: Equatable {
    var fur = SIMD4<Float>()
    var cloth = SIMD4<Float>()
    var inkwell = SIMD4<Float>()
    var view = SIMD2<Float>()
    var feet = SIMD2<Float>()
    var gaze = SIMD2<Float>()
    var left = SIMD2<Float>()
    var right = SIMD2<Float>()
    var tip = SIMD2<Float>()
    var scale: Float = 2
    var squash: Float = 1
    var lean: Float = 0
    var open: Float = 1
    var happy: Float = 0
    var pen: Float = 0
    var kind: Float = 1
    var outfit: Float = 0
    var height: Float = 0
    var wag: Float = 0
    var lie: Float = 0
    var perk: Float = 0
    var breath: Float = 0
    var twitch: Float = 0
}

/// Draws paper with Metal. Nil on a Mac where that is not possible; the note is then plain yellow.
@MainActor
final class PaperRenderer {
    static let shared = PaperRenderer()
    /// Whether this Mac can draw it at all. If so, `shared` has to be there.
    nonisolated static var canDraw: Bool { MTLCreateSystemDefaultDevice() != nil }
    static let format = MTLPixelFormat.bgra8Unorm
    private static let samples = 4
    /// Two triangles for each cell of the shader's grid.
    private static let ballVertices = 44 * 44 * 6

    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let sheets: any MTLRenderPipelineState
    private let balls: any MTLRenderPipelineState
    private let creatures: any MTLRenderPipelineState
    /// Puts the creature on top of what is already drawn.
    private let creaturesAbove: any MTLRenderPipelineState
    private let nearest: any MTLDepthStencilState
    private let blank: any MTLTexture

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: paperShader + creatureShader, options: nil) else { return nil }
        func pipeline(_ name: String, samples: Int, isAbove: Bool = false) -> (any MTLRenderPipelineState)? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "\(name)Vertex")
            descriptor.fragmentFunction = library.makeFunction(name: "\(name)Fragment")
            descriptor.colorAttachments[0].pixelFormat = Self.format
            if isAbove, let color = descriptor.colorAttachments[0] {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one
                color.sourceAlphaBlendFactor = .one
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            descriptor.rasterSampleCount = samples
            if samples > 1 { descriptor.depthAttachmentPixelFormat = .depth32Float }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        let one = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: 1, height: 1, mipmapped: false)
        guard let sheets = pipeline("sheet", samples: 1), let balls = pipeline("ball", samples: Self.samples),
              let creatures = pipeline("plush", samples: 1), let creaturesAbove = pipeline("plush", samples: 1, isAbove: true),
              let nearest = device.makeDepthStencilState(descriptor: depth), let blank = device.makeTexture(descriptor: one)
        else { return nil }
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt32(0)], bytesPerRow: 4)
        self.device = device
        self.queue = queue
        self.sheets = sheets
        self.balls = balls
        self.creatures = creatures
        self.creaturesAbove = creaturesAbove
        self.nearest = nearest
        self.blank = blank
    }

    func texture(_ picture: CGImage) -> (any MTLTexture)? {
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8,
                                      bytesPerRow: picture.width * 4, space: space, bitmapInfo: info) else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: picture.width,
                                                                  height: picture.height, mipmapped: false)
        guard let bytes = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, picture.width, picture.height), mipmapLevel: 0, withBytes: bytes,
                        bytesPerRow: picture.width * 4)
        return texture
    }

    /// The creature lies on top of a sheet that is turned over below it.
    func draw(_ sheet: Sheet, words: (any MTLTexture)? = nil, holder: (creature: Plush, corner: CGPoint)? = nil, in layer: CAMetalLayer) {
        present(in: layer) { target in
            {
                self.encode(sheet, words, Self.pass(target), $0)
                self.encode(holder, over: target, $0)
            }
        }
    }

    /// The creature stands in front of a ball it holds. `corner` is the top left of its picture, in points.
    func draw(_ ball: Ball, words: (any MTLTexture)?, holder: (creature: Plush, corner: CGPoint)? = nil, in layer: CAMetalLayer) {
        present(in: layer) { target in
            { self.encode(ball, words, holder, target, $0) }
        }
    }

    private func encode(_ ball: Ball, _ words: (any MTLTexture)?, _ holder: (creature: Plush, corner: CGPoint)?,
                        _ target: any MTLTexture, _ buffer: any MTLCommandBuffer) {
        guard let pass = ballPass(target) else { return }
        encode(ball, words, pass, buffer)
        encode(holder, over: target, buffer)
    }

    private func encode(_ holder: (creature: Plush, corner: CGPoint)?, over target: any MTLTexture, _ buffer: any MTLCommandBuffer) {
        guard let holder else { return }
        let above = Self.pass(target)
        above.colorAttachments[0].loadAction = .load
        encode(holder.creature, above, buffer, at: holder.corner)
    }

    func draw(_ creature: Plush, in layer: CAMetalLayer) {
        present(in: layer) { target in
            let pass = Self.pass(target)
            return { self.encode(creature, pass, $0) }
        }
    }

    private func encode(_ creature: Plush, _ pass: MTLRenderPassDescriptor, _ buffer: any MTLCommandBuffer,
                        at corner: CGPoint? = nil) {
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var creature = creature
        encoder.setRenderPipelineState(corner == nil ? creatures : creaturesAbove)
        if let corner {
            let scale = Double(creature.scale)
            encoder.setViewport(MTLViewport(originX: (corner.x * scale).rounded(), originY: (corner.y * scale).rounded(),
                                            width: Double(creature.view.x) * scale, height: Double(creature.view.y) * scale,
                                            znear: 0, zfar: 1))
        }
        encoder.setVertexBytes(&creature, length: MemoryLayout<Plush>.stride, index: 0)
        encoder.setFragmentBytes(&creature, length: MemoryLayout<Plush>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encode(_ sheet: Sheet, _ words: (any MTLTexture)?, _ pass: MTLRenderPassDescriptor, _ buffer: any MTLCommandBuffer) {
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var sheet = sheet
        if words == nil { sheet.picture = .zero }
        encoder.setRenderPipelineState(sheets)
        encoder.setVertexBytes(&sheet, length: MemoryLayout<Sheet>.stride, index: 0)
        encoder.setFragmentBytes(&sheet, length: MemoryLayout<Sheet>.stride, index: 0)
        encoder.setFragmentTexture(words ?? blank, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    private func encode(_ ball: Ball, _ words: (any MTLTexture)?, _ pass: MTLRenderPassDescriptor, _ buffer: any MTLCommandBuffer) {
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var ball = ball
        encoder.setRenderPipelineState(balls)
        encoder.setDepthStencilState(nearest)
        encoder.setVertexBytes(&ball, length: MemoryLayout<Ball>.stride, index: 0)
        encoder.setFragmentBytes(&ball, length: MemoryLayout<Ball>.stride, index: 0)
        encoder.setFragmentTexture(words ?? blank, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Self.ballVertices)
        encoder.endEncoding()
    }

    private static func pass(_ target: any MTLTexture) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        return pass
    }

    private func ballPass(_ target: any MTLTexture) -> MTLRenderPassDescriptor? {
        func buffer(_ format: MTLPixelFormat) -> (any MTLTexture)? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: target.width,
                                                                      height: target.height, mipmapped: false)
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = Self.samples
            descriptor.usage = .renderTarget
            descriptor.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = buffer(Self.format), let depth = buffer(.depth32Float) else { return nil }
        let pass = Self.pass(color)
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        return pass
    }

    /// Shown together with the window's other changes, so the paper never lags behind a resized window.
    private func present(in layer: CAMetalLayer, _ prepare: (any MTLTexture) -> (any MTLCommandBuffer) -> Void) {
        guard layer.drawableSize.width >= 1, layer.drawableSize.height >= 1,
              let drawable = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        prepare(drawable.texture)(buffer)
        buffer.commit()
        buffer.waitUntilScheduled()
        drawable.present()
    }

    // MARK: Pictures

    func picture(of sheet: Sheet, words: (any MTLTexture)? = nil) -> CGImage? {
        picture(sheet.view, sheet.scale) { target, buffer in self.encode(sheet, words, Self.pass(target), buffer) }
    }

    func picture(of creature: Plush) -> CGImage? {
        picture(creature.view, creature.scale) { target, buffer in self.encode(creature, Self.pass(target), buffer) }
    }

    func picture(of ball: Ball, words: (any MTLTexture)? = nil, holder: (creature: Plush, corner: CGPoint)? = nil,
                 scale: Float = 2) -> CGImage? {
        picture(ball.view, scale) { target, buffer in self.encode(ball, words, holder, target, buffer) }
    }

    private func picture(_ size: SIMD2<Float>, _ scale: Float, _ draw: (any MTLTexture, any MTLCommandBuffer) -> Void) -> CGImage? {
        let width = Int(size.x * scale), height = Int(size.y * scale)
        guard width > 0, height > 0 else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = device.makeTexture(descriptor: descriptor), let buffer = queue.makeCommandBuffer() else { return nil }
        draw(target, buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(bytes) as CFData)
        else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)
    }
}

/// A view that Metal draws in.
class MetalView: NSView {
    let metal = CAMetalLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        metal.device = PaperRenderer.shared?.device
        metal.pixelFormat = PaperRenderer.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = false
        metal.presentsWithTransaction = true
        metal.framebufferOnly = true
        // A picture for another size keeps its place and is never stretched.
        metal.contentsGravity = .topLeft
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer { metal }

    /// Clicks are for the words above the paper, never for the paper.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var scale: CGFloat { window?.backingScaleFactor ?? 2 }

    func fitDrawable() {
        metal.contentsScale = scale
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if metal.drawableSize != size { metal.drawableSize = size }
    }
}

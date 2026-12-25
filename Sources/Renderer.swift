import AppKit
import Metal
import QuartzCore

private struct SceneUniforms {
    var projection: M4
    var spin: M4
    var view: V4
    var pass: V4
    var accent: V4
}

final class Surfaces {
    let color: MTLTexture
    let smooth: MTLTexture
    let depth: MTLTexture
    init(_ device: MTLDevice, _ width: Int, _ height: Int, _ count: Int) throws {
        func allocate(_ format: MTLPixelFormat, _ samples: Int, _ label: String) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            d.storageMode = .private
            d.usage = samples == 1 ? [.shaderRead, .renderTarget] : [.renderTarget]
            if samples > 1 {
                d.textureType = .type2DMultisample
                d.sampleCount = samples
            }
            guard let tex = device.makeTexture(descriptor: d) else { throw Failure.reason("无法分配 Metal 渲染缓冲区") }
            tex.label = label
            return tex
        }
        color = try allocate(.bgra8Unorm, 1, "Silhouette")
        smooth = try allocate(.bgra8Unorm, count, "Coat")
        depth = try allocate(.depth32Float, count, "Depth")
    }
}

final class Renderer {
    let model: Model
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let mesh: MTLBuffer
    private let palette: MTLBuffer
    private let coat: MTLRenderPipelineState
    private let contour: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let samples: Int
    private var surfaces: Surfaces?
    private let throttle = DispatchSemaphore(value: 2)

    init(_ model: Model) throws {
        self.model = model
        guard let gpu = MTLCreateSystemDefaultDevice(), let q = gpu.makeCommandQueue() else {
            throw Failure.reason("这台 Mac 无法初始化 Metal")
        }
        device = gpu
        queue = q
        let count = gpu.supportsTextureSampleCount(4) ? 4 : 2
        samples = count
        let shader = try String(contentsOf: model.directory.appendingPathComponent("Coat.metal"), encoding: .utf8)
        let library = try gpu.makeLibrary(source: shader, options: nil)
        func pipe(_ vertex: String, _ fragment: String, _ samples: Int) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.label = fragment
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            d.rasterSampleCount = samples
            if samples > 1 { d.depthAttachmentPixelFormat = .depth32Float }
            return try gpu.makeRenderPipelineState(descriptor: d)
        }
        coat = try pipe("shapeVertex", "coat", count)
        contour = try pipe("coverVertex", "contour", 1)
        let ds = MTLDepthStencilDescriptor()
        ds.depthCompareFunction = .lessEqual
        ds.isDepthWriteEnabled = true
        let tones = model.metadata.materials.flatMap { $0.tones.map { V4(V3($0), 1) } }
        guard let depth = gpu.makeDepthStencilState(descriptor: ds),
            let vbo = model.mesh.withUnsafeBytes({
                gpu.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
            }),
            let colors = gpu.makeBuffer(
                bytes: tones, length: tones.count * MemoryLayout<V4>.stride, options: .storageModeShared)
        else { throw Failure.reason("无法加载 Doxie 网格或色板") }
        mesh = vbo
        palette = colors
        depthState = depth
    }

    func encode(target: MTLTexture, pose: [M4], camera: Camera, line: Float, wire: Bool) throws -> MTLCommandBuffer {
        if surfaces?.color.width != target.width || surfaces?.color.height != target.height {
            surfaces = try Surfaces(device, target.width, target.height, samples)
        }
        guard let buf = surfaces, let cmd = queue.makeCommandBuffer() else { throw Failure.reason("GPU 命令队列不可用") }
        let scene = MTLRenderPassDescriptor()
        let base = scene.colorAttachments[0]!
        base.texture = buf.smooth
        base.loadAction = .clear
        base.clearColor = MTLClearColorMake(0, 0, 0, 0)
        base.resolveTexture = buf.color
        base.storeAction = .multisampleResolve
        scene.depthAttachment.texture = buf.depth
        scene.depthAttachment.loadAction = .clear
        scene.depthAttachment.clearDepth = 1
        scene.depthAttachment.storeAction = .dontCare
        guard let draw = cmd.makeRenderCommandEncoder(descriptor: scene) else { throw Failure.reason("无法建立几何通道") }
        var uniforms = SceneUniforms(
            projection: camera.matrix, spin: rz(camera.angle),
            view: V4(0, -cos(camera.elevation), sin(camera.elevation), 0), pass: V4(line, 0, 0, wire ? 1 : 0),
            accent: camera.accent)
        let bytes = MemoryLayout<SceneUniforms>.stride
        draw.setRenderPipelineState(coat)
        draw.setDepthStencilState(depthState)
        draw.setFrontFacing(.counterClockwise)
        draw.setCullMode(.back)
        draw.setVertexBuffer(mesh, offset: 0, index: 0)
        pose.withUnsafeBytes { data in
            draw.setVertexBytes(data.baseAddress!, length: data.count, index: 1)
        }
        draw.setVertexBytes(&uniforms, length: bytes, index: 2)
        draw.setFragmentBuffer(palette, offset: 0, index: 0)
        draw.setFragmentBytes(&uniforms, length: bytes, index: 1)
        func triangles() {
            draw.drawIndexedPrimitives(
                type: .triangle, indexCount: model.metadata.indices, indexType: .uint32, indexBuffer: mesh,
                indexBufferOffset: model.vertexBytes)
        }
        triangles()
        if wire {
            uniforms.pass.w = 2
            draw.setFragmentBytes(&uniforms, length: bytes, index: 1)
            draw.setTriangleFillMode(.lines)
            draw.setDepthBias(-0.0002, slopeScale: -1.3, clamp: -0.001)
            triangles()
        }
        draw.endEncoding()
        let final = MTLRenderPassDescriptor()
        final.colorAttachments[0].texture = target
        final.colorAttachments[0].loadAction = .dontCare
        final.colorAttachments[0].storeAction = .store
        guard let out = cmd.makeRenderCommandEncoder(descriptor: final) else { throw Failure.reason("无法建立轮廓通道") }
        out.setRenderPipelineState(contour)
        out.setFragmentTexture(buf.color, index: 0)
        out.setFragmentBytes(&uniforms, length: bytes, index: 0)
        out.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        out.endEncoding()
        return cmd
    }

    @discardableResult
    func display(
        _ layer: CAMetalLayer, _ pose: [M4], _ camera: Camera, line: Float, wire: Bool = false,
        stats: ((MTLCommandBuffer) -> Void)? = nil
    ) throws -> Bool {
        guard throttle.wait(timeout: .now()) == .success else { return false }
        guard let drawable = layer.nextDrawable() else {
            throttle.signal()
            return false
        }
        do {
            let cmd = try encode(target: drawable.texture, pose: pose, camera: camera, line: line, wire: wire)
            let gate = throttle
            cmd.addCompletedHandler { command in
                gate.signal()
                stats?(command)
            }
            cmd.present(drawable)
            cmd.commit()
            return true
        } catch {
            throttle.signal()
            throw error
        }
    }

    func picture(_ pose: [M4], _ camera: Camera, width: Int, height: Int, line: Float, wire: Bool = false) throws
        -> CGImage
    {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.storageMode = .shared
        d.usage = [.renderTarget]
        guard let target = device.makeTexture(descriptor: d) else { throw Failure.reason("无法创建预览图像") }
        let cmd = try encode(target: target, pose: pose, camera: camera, line: line, wire: wire)
        cmd.commit()
        cmd.waitUntilCompleted()
        if let err = cmd.error { throw err }
        var bytes = Data(count: width * height * 4)
        bytes.withUnsafeMutableBytes {
            target.getBytes(
                $0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        guard let provider = CGDataProvider(data: bytes as CFData),
            let cg = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)],
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw Failure.reason("无法读取预览图像") }
        return cg
    }
}

func savePNG(_ image: CGImage, _ url: URL) throws {
    guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw Failure.reason("无法编码 PNG")
    }
    try png.write(to: url, options: .atomic)
}

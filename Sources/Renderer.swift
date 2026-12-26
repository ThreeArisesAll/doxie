import AppKit
import Metal
import QuartzCore

private struct SceneUniforms {
    var projection: M4
    var spin: M4
    var view: V4
    var pass: V4
    var accent: V4
    var accentStyle: V4
    var tile: V4
    var sprite: V4
    var motion: V4
    var canvas: V4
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
    private let anime: MTLRenderPipelineState
    private let contour: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let samples: Int
    private var surfaces: Surfaces?
    private let throttle = DispatchSemaphore(value: 2)
    private(set) var activePack: CharacterPack?
    private var atlasTexture: MTLTexture?
    private var player = SpritePlayback()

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
        anime = try pipe("coverVertex", "anime", count)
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

    func setCharacter(_ pack: CharacterPack?) throws {
        guard let pack, pack.kind == "anime2d", let a = pack.anime2d else {
            activePack = nil
            atlasTexture = nil
            player = SpritePlayback()
            return
        }
        let url = pack.root.appendingPathComponent(a.atlas)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw Failure.reason("无法加载角色图集 \(url.lastPathComponent)") }
        let w = cg.width
        let h = cg.height
        var rgba = Data(count: w * h * 4)
        rgba.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let td = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        td.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: td) else { throw Failure.reason("无法创建角色纹理") }
        rgba.withUnsafeBytes { buf in
            tex.replace(
                region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: buf.baseAddress!, bytesPerRow: w * 4)
        }
        activePack = pack
        atlasTexture = tex
        player = SpritePlayback()
    }

    func encode(
        target: MTLTexture, pose: [M4], camera: Camera, line: Float, wire: Bool, motion: Motion? = nil
    ) throws -> MTLCommandBuffer {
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
        let perf = activePack?.perf ?? .standard
        var accent = camera.accent
        var tileU = V4.zero
        var spriteU = V4.zero
        var motionU = V4(1, 0, 0, 0)
        var canvasU = V4(activePack?.ground_anchor_y ?? 0.9, 0, 0, 1)
        var effectiveLine = line
        if let pack = activePack, let a = pack.anime2d, let tex = atlasTexture {
            let m = motion ?? Motion()
            let (frameIdx, flip) = player.frame(m, a)
            let cw = 1 / Float(a.cols)
            let ch = 1 / Float(a.rows)
            tileU = V4(Float(frameIdx % a.cols) * cw, Float(frameIdx / a.cols) * ch, cw, ch)
            let px = Float(target.height) / (2 * camera.radius)
            let anchor = camera.pixel(.zero, width: target.width, height: target.height)
            let dir: Float = player.left ? -1 : 1
            let spriteSize = px * 3.22
            let spriteW = (flip ? -1 : 1) * Float(a.tile_height) / Float(a.tile_width)
            let fm = a.frame_meta?[String(frameIdx)]
            let supX = fm?.support_uv?.first ?? 0.5
            let supY = fm?.support_uv?.last ?? pack.ground_anchor_y
            canvasU = V4(supY, 0.5 / Float(a.tile_width), 0.5 / Float(a.tile_height), 1)
            let anchorAdj = anchor + V2((0.5 - supX) / spriteW * spriteSize, 0)
            spriteU = V4(anchorAdj.x, anchorAdj.y, spriteSize, spriteW)
            motionU = V4(
                1 + 0.012 * sin(m.clock * 2.67) + 0.058 * m.lift - perf.tap_squash * m.impact + 0.03 * m.recoil,
                -perf.bounce_amp * m.travel * abs(sin(m.phase * tau)),
                dir * (perf.brake_tilt * m.brake - perf.run_lean * m.travel - 0.05 * m.reach)
                    + 0.19 * m.crash * sin(m.clock * 16),
                0.023 * m.crash * sin(m.clock * 35))
            effectiveLine *= a.outline_width_scale
            let sinceContact = m.tapTime - Motion.pawContact
            if sinceContact >= 0 && sinceContact < 0.136 {
                let contact: V2
                if let uv = fm?.contact_uv, uv.count == 2 {
                    let dx0 = uv[0] - 0.5
                    let dy0 = uv[1] - canvasU.x
                    let py = dy0 * motionU.x + motionU.y
                    let pxOff = dx0 / spriteW + motionU.z * dy0 + motionU.w
                    contact = anchorAdj + V2(pxOff, py) * spriteSize
                } else {
                    contact = anchorAdj + V2(dir * 0.29, -0.12) * spriteSize
                }
                accent = V4(contact.x, contact.y, px * 0.78, sinceContact / 0.136)
            } else {
                accent = .zero
            }
            var uniforms = SceneUniforms(
                projection: camera.matrix, spin: rz(camera.angle),
                view: V4(0, -cos(camera.elevation), sin(camera.elevation), 0),
                pass: V4(effectiveLine, 0, 0, 0), accent: accent, accentStyle: perf.accentUniform,
                tile: tileU, sprite: spriteU, motion: motionU, canvas: canvasU)
            let bytes = MemoryLayout<SceneUniforms>.stride
            draw.setRenderPipelineState(anime)
            draw.setFragmentTexture(tex, index: 0)
            draw.setFragmentBytes(&uniforms, length: bytes, index: 0)
            draw.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            draw.endEncoding()
            let final = MTLRenderPassDescriptor()
            final.colorAttachments[0].texture = target
            final.colorAttachments[0].loadAction = .dontCare
            final.colorAttachments[0].storeAction = .store
            guard let out = cmd.makeRenderCommandEncoder(descriptor: final) else {
                throw Failure.reason("无法建立轮廓通道")
            }
            out.setRenderPipelineState(contour)
            out.setFragmentTexture(buf.color, index: 0)
            out.setFragmentBytes(&uniforms, length: bytes, index: 0)
            out.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            out.endEncoding()
            return cmd
        }
        var uniforms = SceneUniforms(
            projection: camera.matrix, spin: rz(camera.angle),
            view: V4(0, -cos(camera.elevation), sin(camera.elevation), 0), pass: V4(effectiveLine, 0, 0, wire ? 1 : 0),
            accent: accent, accentStyle: perf.accentUniform,
            tile: tileU, sprite: spriteU, motion: motionU, canvas: canvasU)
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
        motion: Motion? = nil, stats: ((MTLCommandBuffer) -> Void)? = nil
    ) throws -> Bool {
        guard throttle.wait(timeout: .now()) == .success else { return false }
        guard let drawable = layer.nextDrawable() else {
            throttle.signal()
            return false
        }
        do {
            let cmd = try encode(
                target: drawable.texture, pose: pose, camera: camera, line: line, wire: wire, motion: motion)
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

    func picture(
        _ pose: [M4], _ camera: Camera, width: Int, height: Int, line: Float, wire: Bool = false,
        motion: Motion? = nil
    ) throws -> CGImage {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.storageMode = .shared
        d.usage = [.renderTarget]
        guard let target = device.makeTexture(descriptor: d) else { throw Failure.reason("无法创建预览图像") }
        let cmd = try encode(target: target, pose: pose, camera: camera, line: line, wire: wire, motion: motion)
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

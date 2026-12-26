import AppKit
import Metal
import QuartzCore

final class Glass: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    func host(_ stage: CALayer, scale: CGFloat) {
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.layer = stage
        view.wantsLayer = true
        view.focusRingType = .none
        view.setAccessibilityElement(false)
        stage.isOpaque = false
        stage.masksToBounds = true
        stage.contentsScale = scale
        contentView = view
    }
    func ensure(point p: CGPoint, margin: CGFloat, screen: CGRect) -> CGRect {
        let box = frame
        let lo = box.insetBy(dx: margin, dy: margin)
        if !lo.contains(p) {
            let x = max(screen.minX, min(screen.maxX - box.width, (p.x - box.width / 2).rounded()))
            let y = max(screen.minY, min(screen.maxY - box.height, (p.y - box.height / 2).rounded()))
            let origin = CGPoint(x: x, y: y)
            if box.origin != origin { setFrameOrigin(origin) }
        }
        return frame
    }
    init(_ rect: NSRect) {
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Doxie"
        isReleasedWhenClosed = false
        collectionBehavior = [
            .canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .canJoinAllApplications,
        ]
        hasShadow = false
        backgroundColor = .clear
        isOpaque = false
        isMovable = false
        isMovableByWindowBackground = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        canHide = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        isRestorable = false
        acceptsMouseMovedEvents = false
        becomesKeyOnlyIfNeeded = true
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) - 1)
        worksWhenModal = true
        setAccessibilityElement(false)
    }
}

extension CAMetalLayer {
    func prepare(_ gpu: MTLDevice) {
        device = gpu
        isOpaque = false
        pixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        backgroundColor = NSColor.clear.cgColor
        framebufferOnly = true
        displaySyncEnabled = true
        allowsNextDrawableTimeout = true
        maximumDrawableCount = 3
    }
}

final class MetalCanvas: NSView {
    let surface = CAMetalLayer()
    override func makeBackingLayer() -> CALayer { surface }
    override var isOpaque: Bool { false }
    init(frame: CGRect, device: MTLDevice) {
        super.init(frame: frame)
        surface.prepare(device)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        focusRingType = .none
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    func resolution(_ scale: CGFloat) {
        let pixels = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if surface.drawableSize != pixels || surface.contentsScale != scale {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.contentsScale = scale
            surface.drawableSize = pixels
            CATransaction.commit()
        }
    }
}

struct Tile {
    var frame: CGRect
    var camera: Camera
    static func layout(screen: CGRect, center: V2, size: Float, yaw: Float) -> Tile? {
        let side = CGFloat(ceil(size * 7.44 / 2) * 2)
        let midX = CGFloat(center.x)
        let midY = CGFloat(center.y + cos(pitch) * 1.03 * size)
        let proposed = CGRect(x: midX - side / 2, y: midY - side / 2, width: side, height: side)
        guard proposed.intersects(screen) else { return nil }
        let x = max(screen.minX, min(screen.maxX - side, proposed.minX.rounded()))
        let y = max(screen.minY, min(screen.maxY - side, proposed.minY.rounded()))
        let frame = CGRect(x: x, y: y, width: side, height: side)
        var camera = Camera(angle: yaw, radius: Float(side) / (2 * size))
        camera.offset = V2(Float((midX - frame.midX) * 2 / side), Float((midY - frame.midY) * 2 / side))
        return Tile(frame: frame, camera: camera)
    }
}

final class Overlay {
    let panel: Glass
    private let layer = CAMetalLayer()
    private let stage = CALayer()
    let screen: NSScreen
    private let renderer: Renderer
    init(_ screen: NSScreen, _ renderer: Renderer) {
        self.screen = screen
        self.renderer = renderer
        let side = CGSize(width: min(512, screen.frame.width), height: min(448, screen.frame.height))
        panel = Glass(CGRect(origin: screen.frame.origin, size: side))
        panel.host(stage, scale: screen.backingScaleFactor)
        layer.contentsScale = screen.backingScaleFactor
        layer.prepare(renderer.device)
        stage.addSublayer(layer)
    }
    func visibility(_ opacity: Float) {
        if abs(panel.alphaValue - CGFloat(opacity)) > 0.004 { panel.alphaValue = CGFloat(opacity) }
    }
    func hide() {
        if panel.isVisible { panel.orderOut(nil) }
    }
    func teardown() {
        panel.orderOut(nil)
        panel.close()
    }
    func show(_ tile: Tile, _ bones: [M4], _ motion: Motion, _ size: Float, stats: ((MTLCommandBuffer) -> Void)?) throws
        -> Bool
    {
        let f = tile.frame
        let p = CGPoint(x: f.midX, y: f.midY)
        let box = panel.ensure(point: p, margin: f.width * 0.5, screen: screen.frame)
        let local = f.offsetBy(dx: -box.origin.x, dy: -box.origin.y)
        if layer.frame != local {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let dimension = f.width * screen.backingScaleFactor
            if dimension != layer.drawableSize.width {
                layer.drawableSize = CGSize(width: dimension, height: dimension)
            }
            layer.frame = local
            CATransaction.commit()
        }
        let scale = Float(screen.backingScaleFactor)
        var camera = tile.camera
        if renderer.activePack == nil {
            let sinceContact = motion.tapTime - Motion.pawContact
            if sinceContact >= 0 && sinceContact < 0.136 {
                let paw = motion.paw > 0 ? "Paw.L" : "Paw.R"
                let idx = renderer.model.ids[paw]!
                let toe = bones[idx].point(V3(1.187, 0.296 * motion.paw, 0.032))
                let dims = layer.drawableSize
                let pixel = camera.pixel(toe, width: Int(dims.width), height: Int(dims.height))
                camera.accent = V4(pixel.x, pixel.y, size * scale * 0.78, sinceContact / 0.136)
            }
        }
        let ok = try renderer.display(
            layer, bones, camera, line: max(1.46, size * 0.118) * scale, motion: motion, stats: stats)
        if ok && !panel.isVisible { panel.orderFrontRegardless() }
        return ok
    }
}

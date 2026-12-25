import AppKit
import QuartzCore

extension Action {
    var label: String {
        switch self {
        case .idle: return "站立"
        case .walk: return "行走"
        case .trot: return "小跑"
        case .run: return "奔跑"
        case .turn: return "转向"
        case .brake: return "刹停"
        case .sit: return "坐下"
        case .tapL: return "左爪"
        case .tapR: return "右爪"
        }
    }
}

func drawRig(_ context: CGContext, _ model: Model, _ matrices: [M4], _ camera: Camera, _ rect: CGRect) {
    let projection = camera.matrix
    func screen(_ p: V3) -> CGPoint {
        let q = projection.point(p)
        return CGPoint(x: rect.midX + CGFloat(q.x) * rect.width / 2, y: rect.midY + CGFloat(q.y) * rect.height / 2)
    }
    context.saveGState()
    context.setLineJoin(.round)
    context.setLineCap(.round)
    let width = max(1.0, rect.height / 440)
    for (i, b) in model.metadata.bones.enumerated() where i > 0 {
        let aa = screen(matrices[i].point(b.a))
        let bb = screen(matrices[i].point(b.b))
        let left = b.name.hasSuffix(".L")
        let right = b.name.hasSuffix(".R")
        let kind = left ? 0x00a8b1 : (right ? 0xfa5940 : 0xffb622)
        if b.parent > 0 {
            let parent = model.metadata.bones[b.parent]
            let p = screen(matrices[b.parent].point(parent.a))
            let q = screen(matrices[b.parent].point(parent.b))
            let nearer = hypot(p.x - aa.x, p.y - aa.y) < hypot(q.x - aa.x, q.y - aa.y) ? p : q
            context.setLineDash(phase: 0, lengths: [3 * width, 2.5 * width])
            context.setLineWidth(width)
            context.setStrokeColor(NSColor(hex: 0x364250).withAlphaComponent(0.52).cgColor)
            context.move(to: nearer)
            context.addLine(to: aa)
            context.strokePath()
            context.setLineDash(phase: 0, lengths: [])
        }
        let l = max(0.01, hypot(aa.x - bb.x, aa.y - bb.y))
        let w = min(width * 4.1, l * 0.13)
        let joint = CGPoint(x: aa.x * 0.79 + bb.x * 0.21, y: aa.y * 0.79 + bb.y * 0.21)
        let dx = (bb.y - aa.y) * w / l
        let dy = (aa.x - bb.x) * w / l
        context.move(to: aa)
        context.addLine(to: CGPoint(x: joint.x + dx, y: joint.y + dy))
        context.addLine(to: bb)
        context.addLine(to: CGPoint(x: joint.x - dx, y: joint.y - dy))
        context.closePath()
        context.setLineWidth(width * 0.82)
        context.setStrokeColor(NSColor(hex: 0x231a28).cgColor)
        context.setFillColor(NSColor(hex: kind).cgColor)
        context.drawPath(using: .fillStroke)
        context.setFillColor(NSColor(hex: 0xfffaf2).cgColor)
        context.addEllipse(in: CGRect(x: aa.x - width * 2, y: aa.y - width * 2, width: width * 4, height: width * 4))
        context.drawPath(using: .fillStroke)
    }
    context.restoreGState()
}

private final class RigCanvas: NSView {
    var bones = [M4]()
    var camera = Camera()
    var model: Model?
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let m = model, !bones.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        drawRig(ctx, m, bones, camera, bounds)
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class Workbench: NSView {
    private let renderer: Renderer
    private let skeleton: Skeleton
    private let surface: MetalCanvas
    private let joints = RigCanvas()
    private var last = CACurrentMediaTime()
    private var link: CADisplayLink?
    private var mode = 0
    private var selected = 1
    private var playing = true
    private var orbiting = true
    private var ink = true
    private var yaw: Float = -0.73
    private var tilt = pitch
    private var zoom: Float = 2.24
    private var phase: Float = 0
    private let text = NSColor(hex: 0x241f2c)
    private let subdued = NSColor(hex: 0x656373)
    private let back = NSColor(hex: 0xf3f0e9)
    private var movie: CGRect { CGRect(x: 16, y: 104, width: bounds.width - 32, height: max(1, bounds.height - 183)) }
    private let views = ["着色", "网格", "骨骼"]
    private var active: Action { Action.allCases[selected] }
    init(_ renderer: Renderer, frame: CGRect) {
        self.renderer = renderer
        self.skeleton = Skeleton(renderer.model)
        self.surface = MetalCanvas(frame: .zero, device: renderer.device)
        super.init(frame: frame)
        focusRingType = .none
        joints.model = renderer.model
        addSubview(surface)
        addSubview(joints)
    }
    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    override func layout() {
        super.layout()
        surface.frame = movie
        joints.frame = movie
        surface.resolution(window?.backingScaleFactor ?? 2)
        needsDisplay = true
    }
    func start() {
        link = window?.displayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }
    func stop() {
        link?.invalidate()
        link = nil
    }
    private func button(_ idx: Int) -> CGRect {
        let w = (bounds.width - 72) / CGFloat(Action.allCases.count)
        return CGRect(x: 36 + CGFloat(idx) * w + 2, y: 51, width: w - 4, height: 33)
    }
    private func viewButton(_ idx: Int) -> CGRect {
        CGRect(x: bounds.width - 240 + CGFloat(idx) * 69, y: bounds.height - 59, width: 64, height: 31)
    }
    private func title(
        _ str: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor,
        _ weight: NSFont.Weight = .regular, center: Bool = false
    ) {
        let a = NSAttributedString(
            string: str, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
        let w = a.size()
        a.draw(at: CGPoint(x: center ? x - w.width / 2 : x, y: y - w.height * 0.5))
    }
    private func capsule(_ s: String, _ r: CGRect, _ open: Bool) {
        (open ? text : NSColor(hex: 0xe7e3db)).setFill()
        NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
        title(s, r.midX, r.midY, 13, open ? .white : text, .medium, center: true)
    }
    override func draw(_ dirtyRect: NSRect) {
        back.setFill()
        bounds.fill()
        let header = bounds.height - 39
        title("Biscuit", 36, header, 24, text, .bold)
        title("实时角色检查", 132, header - 1, 14, subdued, .medium)
        let md = renderer.model.metadata
        title("\(md.vertices) 顶点   /   \(md.indices/3) 三角面   /   \(md.bones.count) 骨骼", 36, header - 26, 12, subdued)
        for (i, name) in views.enumerated() { capsule(name, viewButton(i), mode == i) }
        for (i, item) in Action.allCases.enumerated() { capsule(item.label, button(i), selected == i) }
        title(
            "拖动环绕   ·   滚轮缩放   ·   空格播放 / 暂停   ·   R 自动旋转   ·   C 描边   ·   ← → 逐帧   ·   1–9 切换动作", bounds.midX, 25, 12,
            subdued, .regular, center: true)
        if !playing { title("暂停", bounds.width - 76, 105, 13, text, .semibold) }
    }
    @objc private func tick() {
        let now = CACurrentMediaTime()
        let dt = Float(min(0.08, now - last))
        last = now
        if playing { phase = (phase + dt * 60 / Float(active.duration)).truncatingRemainder(dividingBy: 1) }
        if orbiting { yaw = wrapped(yaw + dt * 0.47) }
        guard surface.bounds.height > 0 else { return }
        let m = active.sample(phase)
        let bones = skeleton.solve(m, lock: false)
        let aspect = Float(movie.width / movie.height)
        let camera = Camera(
            angle: yaw + m.yaw, elevation: tilt, radius: max(zoom, zoom * 1.49 / aspect), aspect: aspect)
        joints.isHidden = mode != 2
        surface.alphaValue = mode == 2 ? 0.43 : 1
        if mode == 2 {
            joints.camera = camera
            joints.bones = bones
            joints.needsDisplay = true
        }
        let edge = ink && mode == 0 ? Float(movie.height) * 0.0168 * Float(window?.backingScaleFactor ?? 1) : 0
        do { _ = try renderer.display(surface.surface, bones, camera, line: edge, wire: mode == 1) } catch {
            stop()
            NSApp.presentError(error)
        }
    }
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        for i in Action.allCases.indices where button(i).contains(p) {
            selected = i
            phase = 0
            playing = true
        }
        for i in views.indices where viewButton(i).contains(p) { mode = i }
        if movie.contains(p) { orbiting = false }
        needsDisplay = true
    }
    override func mouseDragged(with e: NSEvent) {
        orbiting = false
        yaw = wrapped(yaw - Float(e.deltaX) * 0.011)
        tilt = clamp(tilt + Float(e.deltaY) * 0.008, -1.563, 1.563)
    }
    override func scrollWheel(with e: NSEvent) {
        zoom = clamp(zoom - Float(e.scrollingDeltaY) * 0.012, 0.85, 4.2)
    }
    override func keyDown(with e: NSEvent) {
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if let i = Int(ch), (1...9).contains(i) {
            selected = i - 1
            phase = 0
            playing = true
        } else if e.keyCode == 123 || e.keyCode == 124 {
            playing = false
            phase = (phase + 1 + (e.keyCode == 124 ? 1 : -1) / Float(active.duration)).truncatingRemainder(
                dividingBy: 1)
        } else {
            switch ch {
            case " ": playing.toggle()
            case "r": orbiting.toggle()
            case "c": ink.toggle()
            case "w": mode = mode == 1 ? 0 : 1
            case "b": mode = mode == 2 ? 0 : 2
            case "q", "\u{1b}": window?.performClose(nil)
            default: break
            }
        }
        needsDisplay = true
    }
}

final class Studio: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let board: Workbench
    private let window: NSWindow
    init(_ url: URL) throws {
        let r = try Renderer(Model(url))
        let rect = CGRect(x: 0, y: 0, width: 920, height: 688)
        window = NSWindow(
            contentRect: rect, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
            defer: false)
        board = Workbench(r, frame: rect)
        super.init()
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.title = "Doxie   /   3D"
        window.contentMinSize = CGSize(width: 700, height: 520)
        window.contentView = board
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(board)
        NSApp.activate(ignoringOtherApps: true)
        board.start()
    }
    func windowWillClose(_ notification: Notification) {
        board.stop()
        NSApp.terminate(nil)
    }
}

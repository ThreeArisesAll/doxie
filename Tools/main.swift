import AppKit
import CoreGraphics

let resources = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let model = try Model(resources)
let renderer = try Renderer(model)
let rig = Skeleton(model)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let files = FileManager.default
try files.createDirectory(at: output, withIntermediateDirectories: true)
func canvas(_ w: Int, _ h: Int) -> CGContext {
    let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    return ctx
}

func renderIcon() throws {
    var motion = Action.sit.sample(0.735)
    motion.sit = 0.74
    motion.look = 0.102
    motion.alert = 0.91
    motion.clock = 0.47
    motion.travel = 0.34
    let bones = rig.solve(motion, lock: false)
    let face = bones[model.ids["Head"]!].point(V3(1.73, 0, 1.49))
    let camera = Camera(angle: -1.965, elevation: 0.311, radius: 1.579, center: face + V3(-0.02, 0, -0.24))
    let dog = try renderer.picture(bones, camera, width: 1536, height: 1536, line: 21)
    let img = canvas(1536, 1536)
    img.scaleBy(x: 1.5, y: 1.5)
    let background = CGRect(x: 97, y: 97, width: 830, height: 830)
    let path = CGPath(roundedRect: background, cornerWidth: 189, cornerHeight: 189, transform: nil)
    img.addPath(path)
    img.clip()
    let gradient = CGGradient(
        colorsSpace: space, colors: [NSColor(hex: 0xffe3a7).cgColor, NSColor(hex: 0xffb562).cgColor] as CFArray,
        locations: [0, 1])!
    img.drawLinearGradient(
        gradient, start: CGPoint(x: 412, y: 885), end: CGPoint(x: 645, y: 109),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    img.draw(dog, in: CGRect(x: -13, y: -15, width: 1024, height: 1024))
    img.translateBy(x: 238, y: 300)
    Pointer.paintBall(radius: 110, in: img)
    let large = img.makeImage()!
    try savePNG(large, output.appendingPathComponent("portrait.png"))
    let iconset = output.appendingPathComponent("Doxie.iconset")
    try files.createDirectory(at: iconset, withIntermediateDirectories: true)
    for dimension in [16, 32, 128, 256, 512] {
        for scale in 1...2 {
            let size = dimension * scale
            let c = canvas(size, size)
            c.draw(large, in: CGRect(x: 0, y: 0, width: size, height: size))
            let name = "icon_\(dimension)x\(dimension)" + (scale == 2 ? "@2x" : "") + ".png"
            try savePNG(c.makeImage()!, iconset.appendingPathComponent(name))
        }
    }
}
try renderIcon()

func renderProof() throws {
    let c = canvas(2160, 1590)
    c.setFillColor(NSColor(hex: 0xf7f4ed).cgColor)
    c.fill(CGRect(x: 0, y: 0, width: 2160, height: 1590))
    let gc = NSGraphicsContext(cgContext: c, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    defer { NSGraphicsContext.restoreGraphicsState() }
    func text(
        _ content: String, _ x: CGFloat, _ y: CGFloat, _ scale: CGFloat, _ color: Int = 0x241d2a, _ bold: Bool = false,
        _ center: Bool = false
    ) {
        let s = NSAttributedString(
            string: content,
            attributes: [
                .font: NSFont.systemFont(ofSize: scale, weight: bold ? .bold : .medium),
                .foregroundColor: NSColor(hex: color),
            ])
        let span = s.size()
        s.draw(at: CGPoint(x: center ? x - span.width / 2 : x, y: y - span.height / 2))
    }
    func rule(_ y: CGFloat) {
        c.setFillColor(NSColor(hex: 0xd8d1c5).cgColor)
        c.fill(CGRect(x: 76, y: y, width: 2008, height: 2))
    }
    func preview(
        _ area: CGRect, _ clip: Action, _ phase: Float, _ angle: Float, _ elevation: Float, _ radius: Float,
        _ mode: Int = 0, _ ball: Bool = false
    ) throws {
        let m = clip.sample(phase)
        let bones = rig.solve(m, lock: false)
        let camera = Camera(angle: angle, elevation: elevation, radius: radius, aspect: Float(area.width / area.height))
        let image = try renderer.picture(
            bones, camera, width: Int(area.width), height: Int(area.height),
            line: mode == 0 ? Float(area.height) * 0.021 : 0, wire: mode == 1)
        c.saveGState()
        if mode == 2 { c.setAlpha(0.39) }
        c.draw(image, in: area)
        c.restoreGState()
        if mode == 2 { drawRig(c, model, bones, camera, area) }
        if ball {
            let p = camera.matrix.point(V3(2.144, 0, 0.015))
            c.saveGState()
            c.translateBy(
                x: area.midX + CGFloat(p.x) * area.width * 0.5, y: area.midY + CGFloat(p.y) * area.height * 0.5)
            Pointer.paintBall(radius: area.height * 0.054, in: c)
            c.restoreGState()
        }
    }
    text("Doxie", 76, 1499, 81, 0x241d2a, true)
    text("Biscuit   /   黑棕腊肠犬", 346, 1489, 36)
    let md = model.metadata
    text(
        "\(md.vertices.formatted()) 个顶点      \((md.indices/3).formatted()) 个三角面      \(md.bones.count) 根骨骼", 1700, 1492,
        29, 0x5c545a, false, true)
    c.setFillColor(NSColor(hex: 0xe8e3d9).cgColor)
    c.fill(CGRect(x: 0, y: 899, width: 2160, height: 515))
    for i in 0...2 {
        let x = CGFloat(389 + i * 691)
        try preview(CGRect(x: x - 343, y: 964, width: 686, height: 434), .trot, 0.17, -0.60, 0.38, 1.99, i)
        text(["Metal 实时着色", "三角网格", "骨骼与蒙皮"][i], x, 951, 30, 0x241d2a, true, true)
    }
    text("同一姿态的五个视角", 76, 839, 35, 0x241d2a, true)
    let degrees = [-155, -90, -32, 40, 125]
    for (i, a) in degrees.enumerated() {
        let x = CGFloat(260 + i * 410)
        try preview(
            CGRect(x: x - 200, y: 491, width: 400, height: 312), .walk, 0.09, Float(a) * Float.pi / 180, pitch, 2.38)
        text("\(a)°", x, 485, 26, 0x675c62, false, true)
    }
    rule(433)
    text("左前爪拍击", 76, 378, 35, 0x241d2a, true)
    let times = [0, 92, 162, 228, 348]
    for (i, t) in times.enumerated() {
        let x = CGFloat(260 + i * 410)
        try preview(
            CGRect(x: x - 200, y: 72, width: 400, height: 278), .tapL, Float(t) * 0.06 / 26, -1.347, pitch, 2.69, 0,
            true)
        text(["注视", "抬爪", "落地", "回弹", "复位"][i] + "   \(t) ms", x, 47, 24, 0x62565b, false, true)
    }
    try savePNG(c.makeImage()!, output.appendingPathComponent("Doxie-3D.png"))
}
try renderProof()

try exportActions(model, output.appendingPathComponent("Actions.json"))

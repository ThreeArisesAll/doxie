import AppKit

let args = Array(CommandLine.arguments.dropFirst())
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let resource = Bundle.main.resourceURL!
do {
    if args.contains("--studio") {
        app.setActivationPolicy(.regular)
        let studio = try Studio(resource)
        app.delegate = studio
        withExtendedLifetime(studio) { app.run() }
        exit(0)
    }
    if let idx = args.firstIndex(of: "--render-proof"), idx + 1 < args.count {
        let outDir = URL(fileURLWithPath: args[idx + 1], isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let model = try Model(resource)
        let renderer = try Renderer(model)
        let skeleton = Skeleton(model)
        let packs = CharacterPack.discover(near: resource)
        let cell = 384
        for pack in packs {
            try renderer.setCharacter(pack.id == "biscuit" ? nil : pack)
            let shots: [(Action, Float, Float, Bool)] = [
                (.idle, 0.24, -0.35, false),
                (.walk, 0.25, 0.0, false),
                (.run, 0.15, 0.0, false),
                (.walk, 0.25, 1.57, false),
                (.brake, 0.37, 0.0, false),
                (.sit, 0.81, -0.45, false),
                (.tapL, 0.42, -0.25, false),
                (.tapR, 0.42, -0.25, false),
                (.idle, 0.35, 0.0, true),
            ]
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let ctx = CGContext(
                data: nil, width: cell * 3, height: cell * 3, bitsPerComponent: 8, bytesPerRow: cell * 3 * 4,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw Failure.reason("无法创建 Metal 拼图画布") }
            for (i, shot) in shots.enumerated() {
                var m = shot.0.sample(shot.1)
                m.yaw = shot.2
                if shot.3 && pack.supportsCrash { m.crash = 1.0 }
                let bones = skeleton.solve(m)
                var cam = Camera(angle: shot.2, radius: pack.supportsCrash ? 2.42 : 3.55)
                if pack.id == "biscuit" {
                    let since = m.tapTime - Motion.pawContact
                    if since >= 0 && since < 0.136 {
                        let paw = m.paw > 0 ? "Paw.L" : "Paw.R"
                        let toe = bones[model.ids[paw]!].point(V3(1.187, 0.296 * m.paw, 0.032))
                        let px = cam.pixel(toe, width: cell, height: cell)
                        cam.accent = V4(px.x, px.y, Float(cell) / (2 * cam.radius) * 0.78, since / 0.136)
                    }
                }
                let img = try renderer.picture(bones, cam, width: cell, height: cell, line: 6, wire: false, motion: m)
                let col = i % 3
                let row = 2 - (i / 3)
                ctx.draw(img, in: CGRect(x: col * cell, y: row * cell, width: cell, height: cell))
            }
            if let composed = ctx.makeImage() {
                try savePNG(composed, outDir.appendingPathComponent("\(pack.id)_metal_proof.png"))
            }
            print("MAC_PROOF \(pack.id)")
        }
        exit(0)
    }
    let lockPath = FileManager.default.temporaryDirectory.appendingPathComponent("studio.biscuit.Doxie.lock").path
    let lockFD = open(lockPath, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
    defer { close(lockFD) }
    var tracePath: String?
    #if DOXIE_DIAGNOSTICS
        if args.first == "--trace" && args.count == 2 { tracePath = args[1] }
    #endif
    let companion = try Companion(resource, tracePath: tracePath)
    app.delegate = companion
    withExtendedLifetime(companion) { app.run() }
} catch {
    let message = "Doxie 无法启动。\n" + String(describing: error)
    FileHandle.standardError.write(Data((message + "\n").utf8))
    if args.isEmpty {
        let alert = NSAlert()
        alert.messageText = "无法启动 Doxie"
        alert.informativeText = String(describing: error)
        alert.runModal()
    }
    exit(1)
}

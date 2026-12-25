import AppKit
import simd

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let seconds = Double(CommandLine.arguments[2]) ?? 30
let screen = NSScreen.screens[0]
let model = try Model(directory)
let renderer = try Renderer(model)
let solver = Skeleton(model)
let chase = Chase()
chase.stages = [Stage(screen.frame)]
let image = Pointer.standard.artwork(13)
let ball = BallTile(screen)
let overlay = Overlay(screen, renderer)
let start = CACurrentMediaTime()
let monitor = BallCursor()
var link: CADisplayLink?
func summary(_ a: [Double]) -> [String: Double] {
    if a.isEmpty { return [:] }
    let v = a.sorted()
    return [
        "median": v[v.count / 2], "p95": v[Int(Double(v.count - 1) * 0.95)], "p99": v[Int(Double(v.count - 1) * 0.99)],
        "max": v.last!,
    ]
}
final class Timing: NSObject {
    var drive: Timer?
    var last = 0.0
    var previousProbe = 0.0
    var times = [Double]()
    var checks = [Double]()
    var placements = [Double]()
    var submits = [Double]()
    var miss = 0
    var events = 0
    var t0 = 0.0
    var cpu0 = 0.0
    func cpu() -> Double {
        var r = rusage()
        getrusage(RUSAGE_SELF, &r)
        return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) * 1e-6
    }
    func point(_ t: Double) -> V2 {
        V2(Float(screen.frame.midX + 510 * cos(1.73 * t)), Float(screen.frame.midY + 243 * sin(2.97 * t)))
    }
    @objc func frame() {
        let now = CACurrentMediaTime()
        let t = now - start
        let dt = now - last
        last = now
        if t0 == 0 && t > 1 {
            cpu0 = cpu()
            t0 = now
        }
        if t0 != 0 && now - t0 >= seconds { finish() }
        let p = point(t)
        chase.advance(cursor: p, dt: Float(dt))
        let m = chase.pose
        let matrices = solver.solve(m)
        let tile = Tile.layout(screen: screen.frame, center: chase.center, size: chase.size, yaw: m.yaw)!
        let then = CACurrentMediaTime()
        do {
            if try !overlay.show(tile, matrices, m, chase.size, stats: nil) { miss += 1 }
        } catch { fatalError(String(describing: error)) }
        if t0 != 0 {
            times.append(dt * 1000)
            submits.append((CACurrentMediaTime() - then) * 1000)
        }
    }
    func mouseSample() {
        let now = CACurrentMediaTime()
        let p = point(now - start)
        if now - previousProbe > 0.012 {
            monitor.sample(now, force: false)
            previousProbe = now
        }
        let probe = CACurrentMediaTime()
        ball.place(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)), screen: screen, image: image)
        if t0 != 0 {
            checks.append((probe - now) * 1000)
            placements.append((CACurrentMediaTime() - probe) * 1000)
            events += 1
        }
    }
    func finish() -> Never {
        let wall = CACurrentMediaTime() - t0
        let data: [String: Any] = [
            "frames": times.count,
            "seconds": wall,
            "fps": Double(times.count) / wall,
            "missedDrawable": miss,
            "events": events,
            "cpuPercentSingleCore": (cpu() - cpu0) * 100 / wall,
            "dtMs": summary(times),
            "sendMs": summary(submits),
            "probeMs": summary(checks),
            "ballMs": summary(placements),
        ]
        let result = try! JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: result, as: UTF8.self))
        link?.invalidate()
        drive?.invalidate()
        ball.teardown()
        overlay.teardown()
        exit(0)
    }
    func go() {
        ball.panel.alphaValue = 0.001
        overlay.panel.alphaValue = 0.001
        last = CACurrentMediaTime()
        chase.reset(point(0))
        link = screen.displayLink(target: self, selector: #selector(frame))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
        let poll = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.mouseSample() }
        RunLoop.main.add(poll, forMode: .common)
        drive = poll
    }
}
let runner = Timing()
runner.go()
app.run()

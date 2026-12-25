import AVFoundation
import CoreGraphics
import Foundation
import simd

let source = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
let model = try Model(source)
let skeleton = Skeleton(model)
var errors = [String]()
func check(_ passed: Bool, _ why: String) {
    if !passed {
        errors.append(why)
        print("FAIL \(why)")
    }
}
func stats(_ input: [Float]) -> String {
    let a = input.sorted()
    if a.isEmpty { return "—" }
    return [0, 0.5, 0.95, 1].map { String(format: "%.4f", a[Int(Double(a.count - 1) * $0)]) }.joined(separator: " / ")
}
func skin(_ v: Vertex, _ bones: [M4]) -> V3 {
    var p = V3.zero
    for j in 0..<4 where v.weights[j] > 0 {
        p += bones[Int(v.joints[j])].point(v.point.xyz) * v.weights[j]
    }
    return p
}
print("Mesh", model.metadata.vertices, "triangles", model.metadata.indices / 3, "bones", model.metadata.bones.count)
let weightsOK = model.vertices { vertices in
    vertices.allSatisfy { v in
        abs(v.weights.sum() - 1) < 0.00001 && v.joints.max() < model.metadata.bones.count
            && abs(simd_length(v.normal.xyz) - 1) < 0.003 && v.point.w < Float(model.metadata.materials.count)
    }
}
check(weightsOK, "skin weights, joint indices, materials, vertex normals")
let indicesOK = model.mesh.withUnsafeBytes { raw in
    UnsafeRawBufferPointer(rebasing: raw[model.vertexBytes...]).bindMemory(to: UInt32.self).allSatisfy {
        Int($0) < model.metadata.vertices
    }
}
check(indicesOK, "mesh topology")
var minZ: Float = 2
var maxCoordinate: Float = 0
for clip in Action.allCases {
    var minHeight = Float(20)
    var maximum = Float(0)
    var danger = 0
    var point = V3.zero
    var extent: Float = 0
    var maxPaw: Float = 0
    for n in 0...30 {
        let motion = clip.sample(Float(n) / 30)
        let pose = skeleton.solve(motion, lock: false)
        let pts = model.vertices { $0.map { skin($0, pose) } }
        for (j, p) in pts.enumerated() {
            if p.z < minHeight {
                minHeight = p.z
                danger = j
                point = p
            }
            extent = max(extent, simd_length(V3(p.x, p.y, p.z - 1.03)))
            maximum = max(maximum, p.z)
        }
        let h = pose[model.ids["Paw.L"]!].point(model.start("Paw.L")).z
        maxPaw = max(maxPaw, h)
    }
    let v = model.vertices { $0[danger] }
    let joint = model.metadata.bones[Int(v.joints.x)].name
    print(clip.rawValue, "z", minHeight, maximum, "foot", maxPaw, "radius", extent, "low", joint, v.point.xyz, point)
    minZ = min(minZ, minHeight)
    maxCoordinate = max(maxCoordinate, extent)
    check(minHeight > -0.075, clip.rawValue + " ground")
    check(extent < 3.59, clip.rawValue + " bounds")
}
print("Distances are screen pt, feet are in model units. Entries are min / median / p95 / max.")
for speed: Float in [20, 48, 89, 142, 252, 420, 720, 1100, 2000] {
    let c = Chase()
    let dt: Float = 1 / 60
    let p = V2(100, 300)
    c.reset(p)
    skeleton.reset()
    var lag = [Float]()
    var strides = [Float]()
    var slip = [Float]()
    var distance = [Float]()
    var prior = V2.zero
    var first: Float = 0
    var finish: Float = 0
    var gait = Gait.idle
    var frames = 0
    var fast = Float(0)
    for n in 1...420 {
        let t = Float(n) * dt
        let target = p + V2(min(4, t) * speed, 0)
        c.advance(cursor: target, dt: dt)
        let m = c.pose
        _ = skeleton.solve(m)
        if n >= 90 && n <= 240 {
            fast += simd_length(project(c.velocity))
            frames += 1
            gait = m.gait
            lag.append(simd_distance(c.center, target))
            strides.append(m.stride)
            slip += skeleton.feet.filter { $0.planted && $0.error > 0.000001 }.map { $0.error }
            distance += skeleton.feet.filter { $0.planted }.map { $0.error }
        }
        if n > 240 && first == 0 && simd_distance(prior, c.center) < 0.045 { first = t - 4 }
        if n > 240 && finish == 0 && m.sit > 0.98 { finish = t - 4 }
        prior = c.center
    }
    let expected: Gait = speed < 60 ? .walk : (speed < 170 ? .trot : .run)
    print(
        "Line", speed, gait.rawValue, "chase", fast / Float(frames), "lag", stats(lag), "stride", stats(strides),
        "contact", stats(distance), "outliers", slip.count, "stop", first, "sit", finish)
    check(distance.max() ?? 0 < 0.011, "ground lock \(speed)")
    check(gait == expected, "pace \(speed)")
    check(abs(fast / Float(frames) - speed) < speed * 0.09, "line speed \(speed)")
    check(c.sleeping && first > 0 && first < 0.72 && finish < 2.25, "settle \(speed)")
}
let single = Stage(CGRect(x: 0, y: 0, width: 1728, height: 1117))
let secondary = Stage(CGRect(x: -1920, y: -300, width: 1920, height: 1080))
let high = Stage(CGRect(x: 0, y: 1117, width: 1300, height: 840))
for stages in [[single], [single, secondary, high]] {
    for target in [
        V2(0, 0), V2(1, 1116), V2(1727, 0), V2(1727, 1116), V2(783, 1116), V2(972, 1), V2(2, 573), V2(1727, 537),
        V2(700, 670), V2(-25, 300), V2(-1912, 440), V2(630, 1220),
    ] where stages.contains(where: { $0.contains(target) }) {
        let c = Chase()
        c.stages = stages
        c.reset(V2(570, 340))
        for i in 0...300 {
            c.advance(cursor: target, dt: 1 / 60)
            if i == 8 { c.tap(left: true) }
        }
        print(
            stages.count, "target", target, "rest", c.restTime, "pos", c.center, "yaw", c.pose.yaw, "leash",
            simd_distance(c.center, target))
        check(c.sleeping && stages.contains(where: { $0.contains(c.center) }), "stage \(target)")
        let matrices = skeleton.solve(c.pose, lock: false)
        let spin = rz(c.pose.yaw)
        var outside: Float = 0
        model.vertices { vertices in
            for v in vertices {
                let p = spin.point(skin(v, matrices))
                let q = c.center + V2(p.x, p.y * groundY + p.z * cos(pitch)) * c.size
                let overflow = stages.map { max($0.low.x - q.x, $0.low.y - q.y, q.x - $0.high.x, q.y - $0.high.y) }
                    .min()!
                outside = max(outside, overflow)
            }
        }
        check(outside < 0.5, "silhouette outside stage \(target) by \(outside)")

    }
}
do {
    let c = Chase()
    c.stages = [single]
    c.reset(V2(485, 470))
    var yaw = Float(0)
    var spin = Float(0)
    var twist = Float(0)
    var peakStep = Float(0)
    var turns = 0
    var samples = [Float]()
    for n in 1...720 {
        let t = Float(n) / 60
        c.advance(cursor: V2(855, 485) + unit(t * tau / 4) * 193, dt: 1 / 60)
        let m = c.pose
        if n > 240 {
            let step = wrapped(m.yaw - yaw)
            spin += step
            peakStep = max(abs(step), peakStep)
            twist = max(twist, abs(m.bend))
            if step < -0.02 { turns += 1 }
            samples.append(simd_length(project(c.velocity)))
        }
        yaw = m.yaw
    }
    print(
        "Circle", spin / tau, "laps", "bend", twist, "peak per frame", peakStep, "reverse", turns, "movement",
        stats(samples))
    check(abs(spin / tau - 2) < 0.10 && peakStep < 0.35 && twist > 0.04, "circle")
}
do {
    let c = Chase()
    c.reset(V2(0, 0))
    var jitter = Float(0)
    var maxBend = Float(0)
    var hit = 0
    for n in 1...660 {
        let x = Float(n <= 480 ? abs(n % 120 - 60) : 60)
        let p = V2(500 + x * 5, 575)
        if n < 448 && n % 3 == 0 {
            c.tap(left: n % 2 == 0)
            if c.pose.tapTime < 0.12 { hit += 1 }
        }
        let old = c.pose.yaw
        c.advance(cursor: p, dt: 1 / 60)
        let m = c.pose
        maxBend = max(maxBend, abs(m.bend))
        jitter = max(jitter, abs(wrapped(m.yaw - old)))
        check(m.yaw.isFinite && m.origin.x.isFinite && m.origin.y.isFinite, "finite pose")
    }
    print("Reversals", jitter, maxBend, "rapid input", hit, c.action.rawValue)
    check(hit == 149 && c.sleeping && maxBend > 0.60 && jitter < 0.4, "tap reversal stress")
}
do {
    var peakError: Float = 0
    var cases = 0
    let displays: [(CGRect, Int)] = [
        (CGRect(x: 0, y: 0, width: 1728, height: 1117), 2), (CGRect(x: -1920, y: -300, width: 1920, height: 1080), 1),
        (CGRect(x: 0, y: 1117, width: 1300, height: 840), 2),
    ]
    for scale: Float in [15, 21, 28, 37] {
        for r in -150...150 {
            let point = V2(Float(r) * 0.894 + 0.37, 530.4)
            let north = V2(528.708, 1117 + 0.91 * Float(r))
            for center in [point, north] {
                for (display, backing) in displays {
                    guard let tile = Tile.layout(screen: display, center: center, size: scale, yaw: 0.231) else {
                        continue
                    }
                    let side = Int(tile.frame.width) * backing
                    let pixel = tile.camera.pixel(.zero, width: side, height: side)
                    let projected = V2(
                        Float(tile.frame.minX) + pixel.x / Float(backing),
                        Float(tile.frame.maxY) - pixel.y / Float(backing))
                    peakError = max(peakError, simd_distance(projected, center))
                    cases += 1
                }
            }
        }
    }
    print("Mixed display projections", cases, "max pt", peakError)
    check(peakError < 0.001 && cases > 2500, "Retina display seams")
}
do {
    for fps: Float in [24, 30, 60, 90, 120, 144] {
        let c = Chase()
        let dt: Float = 1 / fps
        c.reset(V2(460, 450))
        var impacts = 0
        var lastImpact: Float = 0
        var bad = false
        for n in 1...Int(fps * 10) {
            let t = Float(n) * dt
            let target = V2(480 + 143 * cos(min(7, t) * 3.1), 420 + 193 * sin(min(7, t) * 2.19))
            if n % max(1, Int(fps * 0.14)) == 0 && t < 6 { c.tap(left: n % 2 == 0) }
            c.advance(cursor: target, dt: dt)
            let m = c.pose
            if m.impact > 0.19 && lastImpact <= 0.19 { impacts += 1 }
            lastImpact = m.impact
            let mesh = skeleton.solve(m)
            if !mesh.allSatisfy({ $0.columns.3.x.isFinite && $0.columns.3.z.isFinite }) { bad = true }
        }
        print("Clock", Int(fps), "contact pulses", impacts, "settled", c.sleeping)
        check(impacts > 20 && !bad && c.sleeping, "time step \(fps)")
    }
}
do {
    let path = source.appendingPathComponent("Sounds")
    for name in ["PawLeft", "PawRight", "Woof", "WoofLight"] {
        let file = try AVAudioFile(forReading: path.appendingPathComponent(name + ".wav"))
        let format = file.processingFormat
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        let peak = samples.map { abs($0) }.max() ?? 0
        let onset = Double(samples.firstIndex { abs($0) > 0.008 } ?? samples.count) / format.sampleRate
        check(format.channelCount == 1 && format.sampleRate == 48_000, "effect format \(name)")
        check(peak > 0.15 && peak < 0.85 && onset < 0.025, "effect level and onset \(name)")
        check(samples.first == 0 && samples.last == 0, "effect edges \(name)")
    }
}
for fps: Float in [24, 30, 60, 90, 120, 144] {
    let c = Chase()
    let dt = 1 / fps
    var point = V2(420, 260)
    var heard = [ChaseCue]()
    var firstStrike: Float = 0
    var time: Float = 0
    c.reset(point)
    c.onCue = { cue in
        if firstStrike == 0 { firstStrike = time }
        heard.append(cue)
    }
    func move(_ seconds: Float, _ speed: Float = 0) {
        for _ in 0..<Int((seconds * fps).rounded()) {
            time += dt
            point.x += dt * speed
            c.advance(cursor: point, dt: dt)
        }
    }
    c.tap(left: true)
    move(0.6)
    check(heard == [.tap(left: true)], "one left impact at \(fps)")
    check(firstStrike >= Motion.pawContact && firstStrike < Motion.pawContact + dt + 0.001, "impact sync at \(fps)")
    c.tap(left: false)
    move(0.05)
    c.tap(left: true)
    move(0.7)
    check(heard == [.tap(left: true), .tap(left: false), .tap(left: true)], "queued tap order at \(fps)")
    heard.removeAll()
    c.tap(left: false)
    c.reset(point)
    move(2)
    point.x += 1480
    move(1)
    check(heard.isEmpty, "no bark on a single pointer jump at \(fps)")
    for speed: Float in [40, 120, 260, 395] { move(1, speed) }
    check(heard.isEmpty, "no stale tap or slow bark at \(fps)")
    move(7, 770)
    check(heard == [.bark], "one bark in sustained sprint at \(fps)")
    move(1)
    c.tap(left: false)
    move(0.9, 820)
    check(heard.filter { $0 == .bark }.count == 2 && heard.contains(.tap(left: false)), "tap during sprint at \(fps)")
    move(0.7)
    move(0.8, 920)
    check(heard.count == 3, "bark cooldown at \(fps)")
    move(3.0)
    move(0.8, 920)
    check(heard.count == 4 && heard.last == .bark, "bark rearmed at \(fps)")
    print("Sound", Int(fps), "Hz, first strike", firstStrike, "s, cues", heard.count)
}
if !errors.isEmpty {
    print("Checks failed", errors)
    exit(1)
}
print("PASS")

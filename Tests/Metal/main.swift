import AppKit
import Metal
import QuartzCore
import simd

let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources"
let duration = Double(CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "60") ?? 60
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let model = try Model(URL(fileURLWithPath: path))
let renderer = try Renderer(model)
let skeleton = Skeleton(model)
let chase = Chase()
chase.stages = [Stage(CGRect(x: 0, y: 0, width: 1728, height: 1117))]
let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 316, height: 316, mipmapped: false)
spec.storageMode = .private
spec.usage = .renderTarget
guard let target = renderer.device.makeTexture(descriptor: spec) else { fatalError("Metal") }
var frames = 0
var misses = 0
var last = CACurrentMediaTime()
var times = [Double]()
var gpu = [Double]()
var cpu = [Double]()
var durations = [Double]()
var peak = 0
var first = 0
func resident() -> Int {
    var basic = mach_task_basic_info()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: basic) / 4)
    let status = withUnsafeMutablePointer(to: &basic) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &n)
        }
    }
    return status == KERN_SUCCESS ? Int(basic.resident_size / 1024) : 0
}
func process() -> Double {
    var r = rusage()
    getrusage(RUSAGE_SELF, &r)
    return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) * 1e-6
}
func stats(_ a: [Double]) -> [String: Double] {
    let v = a.sorted()
    return [
        "median": v[v.count / 2], "p95": v[Int(Double(v.count - 1) * 0.95)], "p99": v[Int(Double(v.count - 1) * 0.99)],
        "max": v.last!,
    ]
}
func run(_ elapsed: Double, _ dt: Double) throws {
    let start = CACurrentMediaTime()
    let angle = Float(elapsed) * 1.72
    let p = V2(870 + 482 * cos(angle), 560 + 304 * sin(angle * 1.87))
    if frames % 122 == 41 { chase.tap(left: frames % 244 == 41) }
    chase.advance(cursor: p, dt: Float(dt))
    let motion = chase.pose
    let bones = skeleton.solve(motion)
    let camera = Camera(angle: motion.yaw, radius: 158 / 42)
    let cmd = try renderer.encode(target: target, pose: bones, camera: camera, line: 4.956, wire: false)
    cmd.commit()
    cpu.append((CACurrentMediaTime() - start) * 1000)
    cmd.waitUntilCompleted()
    if let e = cmd.error { throw e }
    gpu.append((cmd.gpuEndTime - cmd.gpuStartTime) * 1000)
    times.append(dt * 1000)
    durations.append((CACurrentMediaTime() - start) * 1000)
}
for i in 0..<45 {
    try autoreleasepool { try run(Double(i) / 60, 1 / 60) }
    frames += 1
}
first = resident()
peak = first
times = []
cpu = []
gpu = []
durations = []
frames = 0
let start = CACurrentMediaTime()
let consumed = process()
last = start
var next = start + 1 / 60
while CACurrentMediaTime() - start < duration {
    let before = CACurrentMediaTime()
    if before < next { Thread.sleep(forTimeInterval: next - before) }
    let now = CACurrentMediaTime()
    try autoreleasepool { try run(now - start, now - last) }
    last = now
    frames += 1
    next += 1 / 60
    if frames % 30 == 0 { peak = max(peak, resident()) }
    if next + 1 / 60 < now {
        misses += 1
        next = now + 1 / 60
    }
}
let wall = CACurrentMediaTime() - start
let used = process() - consumed
let data: [String: Any] = [
    "hardware": renderer.device.name,
    "description": "Offscreen Metal render, synchronized readback fence, 316 × 316 px, 4x MSAA on supported devices",
    "elapsedSeconds": wall,
    "frames": frames,
    "fps": Double(frames) / wall,
    "resyncs": misses,
    "cpuPercentSingleCore": 100 * used / wall,
    "initialKiB": first,
    "finalKiB": resident(),
    "peakSampleKiB": peak,
    "frameIntervalMs": stats(times),
    "gpuMs": stats(gpu),
    "cpuEncodeMs": stats(cpu),
    "fullFenceMs": stats(durations),
]
print(
    String(
        data: try JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)!
)

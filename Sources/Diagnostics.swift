import AppKit
import Foundation
import Metal
import simd

final class Trace {
    private let output: FileHandle
    private var gpu: Double = 0
    private var failures = 0
    private var pending = ""
    private var lastWrite = 0.0
    private var lastFrame = 0.0
    private let start = CACurrentMediaTime()
    private let lock = NSLock()
    private var left = 0
    private var right = 0
    private var count = 0
    private var pendingClick: Double?

    init?(_ path: String?) {
        guard let path, FileManager.default.createFile(atPath: path, contents: nil),
            let file = FileHandle(forWritingAtPath: path)
        else { return nil }
        output = file
        pending =
            "time,delta,cursorX,cursorY,anchorX,anchorY,speed,mouseSpeed,yaw,bend,phase,gait,action,sit,tap,side,left,right,kind,switches,rendered,previousGPUms,gpuErrors,frame,distancePT,buttonToFrameMS,windowID\n"
    }
    func submitted(_ cmd: MTLCommandBuffer) {
        lock.lock()
        gpu = (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
        if cmd.status == .error { failures += 1 }
        lock.unlock()
    }
    func click(_ isLeft: Bool, at time: Double) {
        if isLeft { left += 1 } else { right += 1 }
        pendingClick = time
    }
    func frame(_ cursor: V2, _ chase: Chase, _ ball: BallCursor, _ drawn: Bool, _ window: Int, now: Double) {
        let t = now - start
        let m = chase.pose
        let lag = simd_distance(chase.center, cursor)
        lock.lock()
        let milliseconds = gpu
        let errors = failures
        lock.unlock()
        let response = pendingClick.map { max(0, now - $0) * 1000 } ?? -1
        if drawn { pendingClick = nil }
        let numeric: [Float] = [
            Float(t), Float(t - lastFrame), cursor.x, cursor.y, chase.center.x, chase.center.y,
            simd_length(project(chase.velocity)), chase.mouseSpeed, m.yaw, m.bend, m.phase,
        ]
        let row = numeric.map { String($0) }.joined(separator: ",")
        let event = "\(m.gait.rawValue),\(m.action.rawValue),\(m.sit),\(m.tapTime),\(m.paw),\(left),\(right)"
        let extra =
            "\(ball.lastKind?.rawValue ?? -1),\(ball.switches),\(drawn ? 1:0),\(milliseconds),\(errors),\(count),\(lag),\(response),\(window)"
        pending += row + "," + event + "," + extra + "\n"
        lastFrame = t
        count += 1
        if t - lastWrite > 0.38 {
            flush()
            lastWrite = t
        }
    }
    func flush() {
        if pending.isEmpty { return }
        try? output.write(contentsOf: Data(pending.utf8))
        pending = ""
    }
    deinit {
        flush()
        try? output.close()
    }
}

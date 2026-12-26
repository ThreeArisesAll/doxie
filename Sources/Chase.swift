import CoreGraphics
import Foundation
import simd

enum Gait: String, CaseIterable {
    case idle = "Idle"
    case walk = "Walk"
    case trot = "Trot"
    case run = "Run"
}

enum ChaseCue: Equatable {
    case tap(left: Bool)
    case bark
    case crash
}

private struct Sprint {
    private var fastTime: Float = 0
    private var slowTime: Float = 0
    private var cooldown: Float = 0
    private var barked = false

    mutating func update(_ motion: Motion, speed: Float, mouseSpeed: Float, dt: Float) -> Bool {
        cooldown = max(0, cooldown - dt)
        let running = motion.gait == .run
        slowTime = running && speed > 280 && mouseSpeed > 200 ? 0 : slowTime + dt
        if slowTime >= 0.4 { barked = false }
        guard !barked, running, motion.run > 0.55, speed >= 460, mouseSpeed >= 380 else {
            fastTime = 0
            return false
        }
        fastTime += min(dt, 1 / 30)
        guard fastTime >= 0.08 else { return false }
        barked = true
        guard cooldown <= 0 else { return false }
        cooldown = 4
        return true
    }
}

enum Action: String, CaseIterable {
    case idle = "Idle"
    case walk = "Walk"
    case trot = "Trot"
    case run = "Run"
    case turn = "Turn"
    case brake = "Brake"
    case sit = "Sit"
    case tapL = "Tap Left"
    case tapR = "Tap Right"
}

struct Stage {
    var low: V2
    var high: V2
    init(_ rect: CGRect) {
        low = V2(Float(rect.minX), Float(rect.minY))
        high = V2(Float(rect.maxX), Float(rect.maxY))
    }
    func contains(_ p: V2) -> Bool {
        p.x >= low.x && p.y >= low.y && p.x < high.x && p.y < high.y
    }
    func inset(_ p: V2, _ radius: Float, facing: V2) -> V2 {
        let x = radius * (0.924 + 1.966 * abs(facing.x))
        let top = radius * (2.56 + 0.80 * abs(facing.y))
        let bottom = radius * (0.27 + 1.007 * abs(facing.y))
        return V2(clamp(p.x, low.x + x, high.x - x), clamp(p.y, low.y + bottom, high.y - top))
    }
}

struct Motion {
    static let pawContact: Float = 0.147
    var clock: Float = 0
    var phase: Float = 0
    var gait: Gait = .idle
    var stride: Float = 0
    var travel: Float = 0
    var trot: Float = 0
    var run: Float = 0
    var stretch: Float = 0
    var brake: Float = 0
    var sit: Float = 0
    var bend: Float = 0
    var look: Float = 0
    var bank: Float = 0
    var ears: Float = 0
    var wag: Float = 0
    var alert: Float = 0
    var tapTime: Float = 1
    var paw: Float = 1
    var yaw: Float = 0
    var crash: Float = 0
    var origin = V2.zero
    var target = V2(1.96, 0)
    var moving: Bool { travel > 0.012 || abs(bend) > 0.035 || crash > 0 }
    var action: Action {
        if tapTime < 0.32 { return paw > 0 ? .tapL : .tapR }
        if sit > 0.35 { return .sit }
        if brake > 0.32 { return .brake }
        if abs(bend) > 0.4 { return .turn }
        return Action(rawValue: gait.rawValue) ?? .idle
    }
    var blink: Float {
        let t = clock.truncatingRemainder(dividingBy: 13.8)
        return max(
            hump(2.40, 2.466, 2.56, t), hump(5.9, 5.97, 6.105, t), hump(6.15, 6.21, 6.335, t),
            hump(10.85, 10.917, 11.036, t))
    }
    var lift: Float { hump(-0.012, 0.102, 0.164, tapTime) }
    var impact: Float { hump(0.119, 0.164, 0.231, tapTime) }
    var recoil: Float { hump(0.176, 0.235, 0.343, tapTime) }
    var reach: Float { smooth(0.095, 0.163, tapTime) * smooth(0.315, 0.190, tapTime) }
}

final class Chase {
    var onCue: ((ChaseCue) -> Void)?
    private var sprint = Sprint()
    var size: Float = 21
    var pace: Float = 1
    var responseScale: Float = 1
    var sprintScale: Float = 1
    var sitDelay: Float = 0.68
    var crashEasterEgg = false
    var stages: [Stage] = []
    private var elapsedTime: Double = 0
    private var crashCool: Float = 0
    private var clickHistory: [Double] = []
    private var reversalHistory: [Double] = []
    private var lastFastDir = V2.zero
    private(set) var pose = Motion()
    private(set) var mouseSpeed: Float = 0
    private(set) var restTime: Float = 0
    private(set) var mouseRest: Float = 0
    private(set) var velocity = V2.zero
    private(set) var acceleration = V2.zero
    private var filteredMouse = V2.zero
    private var previous = V2.zero
    private var position = V2.zero
    private var ready = false
    private var sitProgress: Float = 0
    private var angularSpeed: Float = 0
    private var hipHeading: Float = 0
    private var earSpeed: Float = 0
    private var energy: Float = 0
    private var pauseAge: Float = 1
    private var queuedPaw: Float = 0
    private var inputHeading: Float = 0
    private var brakingSide: Float = 1
    private var hasStepped = false
    var center: V2 { project(position) }
    var resting: Bool { mouseRest > 0.6 && restTime > 0.47 && pose.tapTime > 0.41 && !pose.moving }
    var sleeping: Bool { resting && pose.sit > 0.99 && restTime > 2.3 }
    var action: Action { pose.action }

    func reset(_ cursor: V2) {
        ready = true
        previous = cursor
        filteredMouse = .zero
        velocity = .zero
        acceleration = .zero
        mouseSpeed = 0
        mouseRest = 0
        restTime = 0
        sitProgress = 0
        angularSpeed = 0
        earSpeed = 0
        pauseAge = 1
        energy = 0
        queuedPaw = 0
        sprint = Sprint()
        crashCool = 0
        clickHistory.removeAll()
        reversalHistory.removeAll()
        lastFastDir = .zero
        pose = Motion()
        let stage = stages.first(where: { $0.contains(cursor) })
        let side: Float = (stage?.high.x ?? 100000) - cursor.x < size * 4.9 ? 1 : -1
        pose.yaw = atan2(-0.68, side * 0.766)
        var desired = cursor - project(unit(pose.yaw) * size * 2.02)
        if let s = stage { desired = s.inset(desired, size, facing: unit(pose.yaw)) }
        position = unproject(desired)
        let delta = unproject(cursor) - position
        pose.yaw = atan2(delta.y, delta.x)
        hipHeading = pose.yaw
        inputHeading = pose.yaw
        brakingSide = side
        pose.origin = position / size
        pose.target = rotate(delta / size, -pose.yaw)
        hasStepped = false
    }

    private func recordExtreme(click: Bool) {
        guard crashEasterEgg, crashCool <= 0 else { return }
        let window = click ? 1.2 : 1.1
        let limit = click ? 8 : 6
        if click {
            clickHistory = clickHistory.filter { elapsedTime - $0 <= window }
            clickHistory.append(elapsedTime)
            if clickHistory.count >= limit {
                crashCool = 6
                onCue?(.crash)
            }
        } else {
            reversalHistory = reversalHistory.filter { elapsedTime - $0 <= window }
            reversalHistory.append(elapsedTime)
            if reversalHistory.count >= limit {
                crashCool = 6
                onCue?(.crash)
            }
        }
    }

    func tap(left: Bool) {
        recordExtreme(click: true)
        let sign: Float = left ? 1 : -1
        if pose.tapTime < 0.167 {
            queuedPaw = sign
            pose.tapTime = max(0.088, pose.tapTime)
        } else {
            queuedPaw = 0
            pose.tapTime = pose.tapTime < 0.34 ? 0.035 : 0
            pose.paw = sign
        }
        pose.alert = 1
        energy = max(energy, 0.95)
        restTime = 0
        pauseAge = 0
    }

    func advance(cursor: V2, dt raw: Float) {
        if !ready {
            reset(cursor)
            return
        }
        let dt = clamp(raw, 0.0005, 0.223)
        let from = previous
        let input = (cursor - from) / dt
        previous = cursor
        let length = simd_length(input)
        elapsedTime += Double(dt)
        if length > 1400 {
            let d = input / length
            if simd_dot(d, lastFastDir) < -0.8 { recordExtreme(click: false) }
            lastFastDir = d
        }
        crashCool = max(0, crashCool - dt)
        let ct = 6 - crashCool
        pose.crash = crashCool > 0 ? smooth(0, 0.14, ct) * smooth(2.4, 1.95, ct) : 0
        let active = length > 3.5 && simd_distance_squared(from, cursor) > 0.0005
        mouseRest = active ? 0 : mouseRest + dt
        let mag = min(length, 4500)
        let coef = damp(length > mouseSpeed ? 24 : 14, dt)
        mouseSpeed = mix(mouseSpeed, mag, coef)
        filteredMouse = mix(filteredMouse, input * (mag / max(length, 0.0001)), coef)
        let count = max(1, Int(ceil(dt * 120)))
        let delta = dt / Float(count)
        for n in 1...count {
            integrate(cursor: mix(from, cursor, Float(n) / Float(count)), dt: delta)
        }
        let pursuitSpeed = mouseRest < 0.05 ? mouseSpeed : 0
        if sprint.update(pose, speed: simd_length(project(velocity)), mouseSpeed: pursuitSpeed, dt: dt) {
            onCue?(.bark)
        }
    }

    private func integrate(cursor: V2, dt: Float) {
        pose.clock += dt
        if pose.clock > 1380 { pose.clock -= 1380 }
        if queuedPaw != 0 && pose.tapTime >= 0.18 {
            pose.paw = queuedPaw
            queuedPaw = 0
            pose.tapTime = 0.031
        }
        let before = pose.tapTime
        pose.tapTime = min(1, before + dt * (queuedPaw == 0 ? 1 : 1.6))
        if before < Motion.pawContact && pose.tapTime >= Motion.pawContact {
            onCue?(.tap(left: pose.paw > 0))
        }
        pauseAge += dt
        let ball = unproject(cursor)
        let relative = (ball - position) / size
        let dist = simd_length(relative)
        let towards = dist > 0.09 ? relative / dist : unit(pose.yaw)
        let stage = stages.first(where: { $0.contains(cursor) })
        var forward = towards
        let proximity = smooth(5.4, 1.8, dist)
        let heading = atan2(towards.y, towards.x)
        let intent = unproject(filteredMouse)
        if simd_length_squared(intent) > 16 {
            let inputAngle = atan2(intent.y, intent.x)
            let turn = wrapped(inputAngle - inputHeading)
            inputHeading = wrapped(inputHeading + turn * damp(6.9, dt))
        }
        let anticipation = smooth(5, 23, mouseSpeed) * smooth(7.3, 2.0, dist) * smooth(0.19, 0.012, mouseRest)
        let lead = clamp(wrapped(inputHeading - heading), -1.06, 1.06)
        forward = rotate(forward, lead * 0.63 * anticipation)
        if mouseRest < 0.065 {
            if abs(towards.x) > 0.065 { brakingSide = towards.x > 0 ? 1 : -1 }
            if let stage {
                if stage.high.x - cursor.x < size * 4.6 { brakingSide = 1 }
                if cursor.x - stage.low.x < size * 4.6 { brakingSide = -1 }
            }
        } else if towards.y > 0.33 {
            let settle = smooth(0.065, 0.315, mouseRest) * smooth(10, 3.8, dist)
            let desired: Float = brakingSide > 0 ? 0.333 : Float.pi - 0.333
            let residual = wrapped(desired - atan2(forward.y, forward.x))
            forward = rotate(forward, residual * settle)
        }
        if let bounds = stage, proximity > 0 {
            let origin = cursor - project(forward * 2 * size)
            let safe = bounds.inset(origin, size, facing: forward)
            let shifted = unproject(cursor - safe) / size
            if simd_length_squared(shifted) > 0.025 {
                let bias = clamp(simd_length(origin - safe) / (size * 0.84)) * proximity
                let blend = mix(forward, simd_normalize(shifted), bias)
                if simd_length_squared(blend) > 0.02 { forward = simd_normalize(blend) }
            }
        }
        let back = smooth(0.61, 0.985, forward.y)
        let nose = 2.00 + 0.155 * abs(forward.y) + 0.24 * smooth(0.10, 0.66, forward.y)
        let standOff = nose + 3.98 * back
        var goal = ball - forward * (size * standOff)
        if let bounds = stage {
            let point = project(goal)
            let nearEdge = simd_length(bounds.inset(point, size, facing: forward) - point)
            if nearEdge > 0.01 {
                let other = stages.contains { !$0.contains(cursor) && $0.contains(point) }
                if !other { goal = unproject(bounds.inset(point, size, facing: forward)) }
            }
        }
        let delta = goal - position
        let gap = simd_length(delta)
        let dogSpeed = simd_length(project(velocity))
        let difference = wrapped(atan2(towards.y, towards.x) - pose.yaw)
        let demand = abs(difference)
        let steerSpeed = mix(9.8, 18.5, smooth(60, 650, max(dogSpeed, mouseSpeed)))
        let targetOmega = clamp(difference * 16.0, -steerSpeed, steerSpeed)
        angularSpeed = mix(angularSpeed, targetOmega, damp(30, dt))
        let angle = angularSpeed * dt
        pose.yaw = wrapped(pose.yaw + (abs(angle) > demand && angle * difference > 0 ? difference : angle))
        hipHeading = wrapped(hipHeading + wrapped(pose.yaw - hipHeading) * damp(10, dt))
        let arc = clamp(wrapped(pose.yaw - hipHeading), -0.94, 0.94)
        pose.bend = mix(pose.bend, arc, damp(25, dt))
        pose.look = mix(pose.look, clamp(0.7 * difference + 0.32 * arc, -0.83, 0.83), damp(32, dt))
        pose.bank = mix(pose.bank, clamp(angularSpeed * 0.095, -1, 1), damp(13, dt))
        let error = project(delta)
        let screenGap = simd_length(error)
        let ahead = simd_dot(filteredMouse, project(forward)) / max(simd_length(project(forward)), 0.01)
        let carry = max(0, ahead) * 0.46 * smooth(0.1, 7, screenGap)
        let effPace = pace * mix(responseScale, sprintScale, pose.run)
        let gain = effPace * (13.8 + 4.1 * smooth(40, 410, screenGap))
        let speedLimit = effPace * (690 + screenGap * 6.0)
        let steering = mix(1, 0.34, smooth(0.55, 2.7, demand))
        let desiredSpeed = min(speedLimit, screenGap * gain + carry) * steering
        var desired = delta * (desiredSpeed / max(0.06, screenGap))
        if gap < 0.17 && mouseRest > 0.08 { desired = .zero }
        let accel: Float = desiredSpeed < dogSpeed ? 29 : 19
        let maxAccel = effPace * (13400 + screenGap * 173)
        var impulse = (desired - velocity) * damp(accel, dt)
        impulse *= min(1, maxAccel * dt / max(0.001, simd_length(impulse)))
        acceleration = mix(acceleration, impulse / dt, damp(19, dt))
        velocity += impulse
        if mouseRest > 0.04 && gap < 0.43 && simd_length(velocity) < 10 {
            velocity = .zero
            position = goal
        } else {
            position += velocity * dt
        }
        let realSpeed = simd_length(project(velocity))
        let span = simd_length(velocity) / size
        let effort = realSpeed * 0.77 + mouseSpeed * 0.23 + min(90, screenGap * 0.8)
        let edge = smooth(5, 32, realSpeed)
        let turning = min(70, abs(angularSpeed) * 9)
        let drive = max(effort, turning)
        switch pose.gait {
        case .idle: if drive > 6 { pose.gait = .walk }
        case .walk:
            if drive < 2.5 { pose.gait = .idle } else if drive > 75 { pose.gait = .trot }
        case .trot:
            if drive < 55 { pose.gait = .walk } else if drive > 210 { pose.gait = .run }
        case .run: if drive < 163 { pose.gait = .trot }
        }
        let walking = pose.gait != .idle
        let trotting = pose.gait == .trot || pose.gait == .run
        let running = pose.gait == .run
        let intensity = max(smooth(1.8, 19, realSpeed), smooth(0.42, 4.1, abs(angularSpeed)) * 0.77)
        pose.travel = mix(pose.travel, walking ? intensity : 0, damp(walking ? 26 : 15, dt))
        pose.trot = mix(pose.trot, trotting ? 1 : 0, damp(12, dt))
        pose.run = mix(pose.run, running ? 1 : 0, damp(13, dt))
        pose.stretch = mix(pose.stretch, smooth(176, 630, drive), damp(10, dt))
        let strideLen = mix(mix(1.04, 1.69, pose.trot), 3.32, pose.run)
        let frequency = clamp(span / strideLen, 1.36 + pose.trot * 0.84, 4.15 + pose.run * 2.24)
        let cycle = max(frequency, 2.55 * smooth(0.8, 6, abs(angularSpeed)))
        if !walking { hasStepped = false }
        if walking && !hasStepped && pose.travel < 0.08 {
            pose.phase = 0.856
            hasStepped = true
        }
        pose.phase = (pose.phase + cycle * dt * clamp(pose.travel * 3.8)).truncatingRemainder(dividingBy: 1)
        pose.stride = mix(pose.stride, min(23.5, span / cycle), damp(32, dt))
        let decel = clamp(-simd_dot(project(acceleration), project(velocity)) / max(realSpeed, 1) / 3900)
        let brake = decel * smooth(38, 185, realSpeed) * max(smooth(75, 0, screenGap), smooth(0.5, 2.7, demand))
        pose.brake = mix(pose.brake, brake, damp(brake > pose.brake ? 29 : 8.4, dt))
        let earGoal = clamp(-simd_dot(project(acceleration), project(unit(pose.yaw))) / 4200, -1, 1) * edge
        earSpeed += ((earGoal - pose.ears) * 286 - earSpeed * 19) * dt
        pose.ears += earSpeed * dt
        if mouseRest > 0.085 && realSpeed < 1.8 && demand < 0.08 && pauseAge > 0.3 {
            restTime += dt
        } else {
            restTime = 0
        }
        if restTime > sitDelay { sitProgress = min(1, sitProgress + dt / 0.47) }
        if mouseRest < 0.07 || realSpeed > 8 || pauseAge < 0.24 { sitProgress = max(0, sitProgress - dt / 0.20) }
        pose.sit = smooth(0, 1, sitProgress)
        energy = mix(energy, max(0.10, pose.travel * 0.76), damp(2.4, dt))
        pose.wag = energy
        pose.alert = max(pose.alert * exp(-5.6 * dt), smooth(40, 400, mouseSpeed))
        pose.origin = position / size
        pose.target = rotate((ball - position) / size, -pose.yaw)
    }
}

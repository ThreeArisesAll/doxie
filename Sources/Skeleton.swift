import Foundation
import simd

struct Contact {
    var planted = false
    var world = V2.zero
    var error: Float = 0
    var lift: Float = 0
}

final class Skeleton {
    let model: Model
    private(set) var feet = [Contact](repeating: Contact(), count: 4)
    private var matrices: [M4]
    private var lastClock: Float = -1
    init(_ model: Model) {
        self.model = model
        matrices = model.rest
    }

    func reset() {
        feet = Array(repeating: Contact(), count: 4)
        lastClock = -1
    }

    private subscript(_ name: String) -> M4 {
        get { matrices[model.ids[name]!] }
        set { matrices[model.ids[name]!] = newValue }
    }

    func solve(_ m: Motion, lock: Bool = true) -> [M4] {
        let t = m.clock
        let phi = tau * m.phase
        let sit = m.sit
        let gait = m.travel * (1 - sit)
        let go = gait * m.run
        let bounce = cos(phi * 2 - 1.2)
        let gather = cos(phi + 0.26)
        let air = gait * mix(0.045 + 0.028 * m.trot, 0.103, m.run)
        let up = air * mix(-bounce, gather + 0.43, m.run)
        let breathing = sin(t * 2.67) * 0.016 + sin(t * 5.34 - 0.57) * 0.004
        let sway = sin(phi - 0.58) * gait * (1 - m.run) * 0.046
        let tap = m.lift
        let slap = m.impact
        let spring = m.recoil
        let reach = m.reach
        let brace = m.brake
        let twist = m.bend
        let lean = 0.178 * m.bank * smooth(0.08, 0.54, gait)
        let stretch = (0.080 + 0.066 * m.stretch) * gather * go
        let frontYaw = twist * 0.278 - m.paw * tap * 0.095
        let rearYaw = twist * -0.72
        let pivot = 0.074 * tap - 0.290 * reach + 0.067 * brace
        let weightShift = m.paw * (-0.102 * tap - 0.063 * slap)
        let foreZ = up + breathing - 0.138 * slap + 0.078 * spring + 0.076 * tap - 0.143 * brace + 0.297 * sit
        let aftZ = up * 0.78 + 0.037 * sin(phi + 0.27) * gait + 0.052 * brace - 0.471 * sit
        let front = V3(0.962 + stretch - pivot - 0.245 * sit, twist * 0.127 + sway + weightShift, 0.865 + foreZ)
        let rear = V3(-0.963 - stretch + 0.725 * sit - 0.047 * brace, twist * 0.35 - sway * 0.63, 0.865 + aftZ)
        let mid =
            mix(rear, front, 0.5) + V3(0, -0.158 * twist, 0.046 * (1 - gather) * go + breathing * 0.48 - 0.083 * sit)
        let frontBasis = rz(frontYaw) * ry(0.08 * brace + 0.076 * slap - 0.652 * sit) * rx(-lean)
        let rearBasis = rz(rearYaw) * ry(-0.105 * sit + 0.08 * go * gather) * rx(-0.49 * lean)
        let chest = transform(V3(0.962, 0, 0.865), front, frontBasis)
        let hips = transform(V3(-0.963, 0, 0.865), rear, rearBasis * scale(1, 1 + 0.075 * sit, 1 - 0.20 * sit))
        self["Chest"] = chest
        self["Pelvis"] = hips
        let spineSlope = atan2(front.z - rear.z, front.x - rear.x)
        let length = simd_distance(front, rear) / 1.925
        let midRotation = rz(twist * -0.15) * ry(-spineSlope) * rx(-0.7 * lean)
        let waistScale = scale(length, 1 - 0.28 * stretch, 1 - 0.14 * sit - 0.34 * stretch)
        self["Loin"] = transform(V3(0, 0, 0.865), mid, midRotation * waistScale)
        let ribCenter = mix(mid, front, 0.5) + V3(0, -0.036 * twist, 0.013 * breathing)
        self["Ribs"] = transform(
            V3(0.481, 0, 0.865), ribCenter, rz(0.115 * twist) * ry(-spineSlope * 1.22) * rx(-lean) * waistScale)
        let neckPivot = model.start("Neck")
        let neckBase = chest.point(neckPivot)
        let nod = 0.059 * go * sin(phi + 0.67) + 0.033 * gait * bounce
        let neckYaw = frontYaw + m.look * 0.47
        let neckPitch = nod + 0.14 * slap + 0.107 * brace - 0.051 * tap - 0.772 * sit
        let neckBasis = rz(neckYaw) * ry(neckPitch) * rx(-0.91 * lean)
        let neck = transform(neckPivot, neckBase, neckBasis * scale(1, 1, 1 + 0.38 * sit))
        self["Neck"] = neck
        let tag = model.start("Tag")
        self["Tag"] = transform(
            tag, neck.point(tag), neckBasis * ry(-0.16 * gait * sin(phi) - 0.40 * m.ears + 0.28 * sit))
        let quiet = 1 - smooth(0.03, 0.45, gait)
        let curiosity =
            quiet * (0.046 * sin(t * 1.76) + 0.12 * hump(2.9, 3.66, 4.5, t.truncatingRemainder(dividingBy: 8.1)))
        let interest = 0.055 * sin(t * 1.88) - 0.11 * cos(m.yaw) * sit
        let headYaw = m.look + twist * 0.127 + quiet * interest - m.paw * (0.257 * tap + 0.316 * reach)
        let headPitch =
            0.101 + 0.048 * quiet * sin(t * 2.45) + nod + 0.152 * slap + 0.113 * brace - 0.143 * tap - 0.084 * spring
            + 0.071 * sit
        let roll = curiosity - 0.73 * lean + 0.12 * tap * m.paw
        let nudge = V3(
            0.065 * go + 0.020 * m.alert + 0.017 * slap, 0,
            breathing * 1.27 + 0.052 * spring + 0.030 * go * sin(phi - 0.5))
        let anchor = model.start("Head")
        let headPos = neck.point(anchor) + nudge
        let headSpace = rz(headYaw) * ry(headPitch) * rx(roll)
        let head = transform(anchor, headPos, headSpace * scale(1.06, 1.06, 1.06))
        self["Head"] = head
        let pant = clamp(0.12 + gait * 0.52 + 0.39 * go + 0.19 * sit + 0.13 * sin(t * 4.62))
        let jaw = head * around(model.start("Mouth"), ry(0.146 * pant))
        self["Mouth"] = jaw
        let lick = model.start("Lick")
        let out = 0.27 + 0.73 * smooth(0.12, 0.68, pant)
        self["Lick"] =
            jaw
            * around(
                lick,
                ry(0.123 * sin(t * 8.0) * pant - 0.15 * (1 - out)) * scale(0.69 + 0.31 * out, 0.71 + 0.29 * out, out))
        for (side, s) in [("L", Float(1)), ("R", Float(-1))] {
            let lid = "Blink." + side
            let eye = "Eye." + side
            let brow = "Brow." + side
            let blink = max(m.blink, slap * 0.41)
            let blinkBasis = scale(1, 1, 1 - 0.927 * blink)
            let focus = V3(-0.009 * m.look * s, 0.026 * m.look, -0.011 * m.alert)
            self[lid] = head * around(model.start(lid), blinkBasis)
            self[eye] = self[lid] * shift(focus)
            self[brow] =
                head
                * shift(V3(0, 0, 0.028 * m.alert - 0.048 * blink + 0.027 * tap * s * m.paw + 0.011 * sin(2.1 * t + s)))
            let flap = gait * (0.085 + 0.146 * m.run) * mix(sin(2 * phi - 0.93), sin(phi - 0.93), m.run)
            let stream = 0.31 * gait + 0.34 * go + 0.20 * m.stretch - 0.41 * m.ears
            let earSwing = stream + flap + 0.159 * tap - 0.245 * slap + 0.093 * spring
            let flare = 0.024 + 0.105 * go + 0.063 * abs(flap) + 0.185 * slap
            let ear = "Ear." + side
            let tip = "Flop." + side
            let earTurn = rz(-0.205 * m.look - 0.053 * twist) * rx(s * flare - 0.115 * m.bank) * ry(earSwing * 0.56)
            self[ear] = head * around(model.start(ear), earTurn)
            let trail = earSwing * 0.57 + 0.109 * gait * sin(phi - 2.03) + 0.046 * sin(t * 3.09 + s) + 0.218 * spring
            self[tip] =
                self[ear]
                * around(model.start(tip), rz(-0.136 * twist) * rx(s * flare * 0.57 - 0.147 * m.bank) * ry(trail))
        }
        tail(m, hips)
        let stable = lock && m.clock >= lastClock && m.clock - lastClock < 0.18
        for i in 0..<4 {
            leg(i, m, i < 2 ? chest : hips, i < 2 ? frontYaw : rearYaw, stable)
        }
        lastClock = m.clock
        return matrices
    }

    private func tail(_ m: Motion, _ hips: M4) {
        let t = m.clock
        var previous = hips
        let names = ["Tail.00", "Tail.01", "Tail.02", "Tail.03", "Tail.04", "Tail.05"]
        for i in 0..<6 {
            let id = names[i]
            let j = model.joint(id)
            let k = Float(i)
            let p = previous.point(j.a)
            let basis = j.b - j.a
            let lift = atan2(basis.z, -basis.x)
            let wag = sin(t * 6.25 - k * 0.39) * 0.21 + (sin(t * 13.5 - k * 0.43) * 0.54 + 0.19) * m.wag
            let yaw = -m.bend * (0.92 + k * 0.094) + wag * (0.47 + 0.21 * k) + m.sit * (0.22 + 0.15 * k)
            let rest = clamp((0.122 - p.z) / max(0.10, simd_length(basis)), -0.78, 0.12)
            var a = lift + 0.132 * sin(t * 3.15 - k * 0.39) + 0.12 * m.travel * sin(m.phase * tau - k * 0.4)
            a -= (0.07 + k * 0.184) * m.run * m.travel
            a += (m.brake * 0.47 - m.impact * 0.26) * (1 - k * 0.09)
            a = mix(a, asin(rest) + 0.048 * sin(t * 2.87 + k), m.sit)

            let matrix = transform(j.a, p, rz(yaw) * ry(a - lift))
            self[id] = matrix
            previous = matrix

        }
    }

    private func leg(_ i: Int, _ m: Motion, _ frame: M4, _ yaw: Float, _ stable: Bool) {
        let front = i < 2
        let left = i % 2 == 0
        let sign: Float = left ? 1 : -1
        let suffix = left ? ".L" : ".R"
        let upper = (front ? "Arm" : "Thigh") + suffix
        let lower = (front ? "Radius" : "Shin") + suffix
        let ankle = "Hock" + suffix
        let paw = (front ? "Paw" : "Foot") + suffix
        let a = model.start(upper)
        let b = model.start(lower)
        let c = model.start(paw)
        let joint = frame.point(a)
        let walk: [Float] = [0, 0.5, 0.23, 0.73]
        let trot: [Float] = [0, 0.5, 0.5, 1]
        let run: [Float] = [0, 0.072, 0.414, 1.296]
        let offset = mix(mix(walk[i], trot[i], m.trot), run[i], m.run)
        let phase = (m.phase + offset).truncatingRemainder(dividingBy: 1)
        let duty = min(mix(mix(0.632, 0.476, m.trot), 0.294 - 0.097 * m.stretch, m.run), 1.13 / max(0.1, m.stride))
        let swing = clamp((phase - duty) / (1 - duty))
        let weight = m.travel * (1 - m.sit)
        let lift = sin(swing * Float.pi) * weight
        let range = min(0.59, m.stride * duty * 0.5) * weight
        let stance = 1 - 2 * min(1, phase / duty)
        let drive = phase < duty ? stance : (-cos(swing * Float.pi) - 0.26 * sin(tau * swing))
        var travel = drive * range
        travel += (-0.30 * sin(tau * swing)) * m.run * weight
        let reachPhase = cos((m.phase + 0.013) * tau) * m.run * weight
        travel += (front ? 0.366 : -0.341) * reachPhase
        travel += (front ? 0.232 : -0.131) * m.brake
        let pivotStep = clamp(abs(m.bank) * 2.1)
        let z = lift * (0.154 + 0.102 * m.trot + 0.047 * m.run + 0.052 * pivotStep)
        let splay = sign * (0.019 * lift + 0.064 * m.brake + 0.027 * pivotStep)
        let direction = unit(yaw)
        let ref = V2(c.x, c.y)
        let base = joint.xy + rotate(V2(c.x - a.x, splay), yaw)
        var foot = V3(mix(ref, base, 0.97) + direction * travel, c.z + z)
        var tilt = lift * (0.25 * cos(swing * Float.pi) + 0.12 + 0.33 * m.run * (front ? -1 : 1))
        var swivel = yaw * 0.91 + sign * (0.035 + 0.035 * lift)
        let activeTap = front && m.paw == sign && m.tapTime < 0.342
        if front {
            foot = mix(foot, V3(0.923, sign * 0.278, c.z), m.sit)
            if activeTap {
                let raise = m.lift
                let torsion = m.reach
                let extensionX = clamp(m.target.x - 0.119, 1.38, 2.005)
                let extensionY = clamp(m.target.y * 0.53 + sign * 0.043, -0.56, 0.56)
                let focus = mix(foot, V3(1.270, sign * 1.103, 1.035), raise)
                foot = mix(focus, V3(extensionX, extensionY, c.z + 0.041 * m.recoil), torsion)
                foot.z = max(c.z, foot.z + 0.083 * m.recoil)
                tilt = mix(tilt, -0.503, raise) * (1 - torsion)
                swivel += sign * 0.445 * raise - sign * 0.269 * torsion
            } else if m.tapTime < 0.31 {
                foot.x += 0.15 * m.reach
                foot.y += sign * 0.038 * m.lift
            }
        } else {
            let seated = V3(0.232, sign * 0.428, c.z)
            foot = mix(foot, seated, m.sit)
            swivel += sign * m.sit * 0.35
            tilt *= 1 - m.sit
        }
        let contact = phase < duty && weight > 0.18 && m.sit < 0.06 && !activeTap && m.tapTime > 0.32
        let world = m.origin + rotate(foot.xy, m.yaw)
        let last = feet[i]
        if stable && contact && last.planted {
            let goal = rotate(last.world - m.origin, -m.yaw)
            let error = simd_distance(base, goal)
            let cap = mix(0.942, 0.673, smooth(0.19, 0.95, abs(m.bank)))
            let adapt = smooth(cap, cap * 1.25, error)
            let held = mix(goal, foot.xy, adapt)
            foot.x = held.x
            foot.y = held.y
        }
        let w = m.origin + rotate(foot.xy, m.yaw)
        feet[i] = Contact(
            planted: contact, world: contact ? w : world,
            error: stable && contact && last.planted ? simd_distance(last.world, w) : 0, lift: foot.z - c.z)
        let plane = V3(direction, 0)
        let pole = plane * (front ? -1 : 1) + V3(0, sign * 0.116, 0)
        let land = rz(swivel) * ry(tilt)
        self[paw] = transform(c, foot, land)
        var end = foot
        var d = c
        if !front {
            d = model.start(ankle)
            let hockVector = V3(
                rotate(V2(-0.065 - 0.071 * m.sit - 0.056 * lift, 0), yaw), 0.138 - 0.081 * m.sit - 0.042 * lift)
            end = foot + hockVector
            self[ankle] = alignSegment(d, c, end, foot)
        }
        let link = end - joint
        let h = max(simd_length(link), 0.0001)
        let axis = link / h
        let length1 = simd_distance(a, b)
        let length2 = simd_distance(b, d)
        let factor = max(1, h / ((length1 + length2) * 0.987))
        let l1 = length1 * factor
        let l2 = length2 * factor
        let along = clamp((h * h + l1 * l1 - l2 * l2) / (2 * h), -l1, l1)
        let away = sqrt(max(0, l1 * l1 - along * along))
        var bend = pole - axis * simd_dot(pole, axis)
        if simd_length_squared(bend) < 0.001 { bend = V3(0, sign, 0) }
        var knee = joint + axis * along + simd_normalize(bend) * away
        if !front {
            knee = mix(knee, V3(0.200, sign * 0.391, 0.434), m.sit)
        }
        let baseRotation = rz(yaw)
        func fit(_ r: V3, _ s: V3, _ t: V3, _ u: V3) -> M4 {
            let aligned = baseRotation.vector(s - r)
            return alignSegment(.zero, aligned, t, u) * baseRotation * shift(-r)
        }
        self[upper] = fit(a, b, joint, knee)
        self[lower] = fit(b, d, knee, end)
    }
}

import Foundation
import simd

extension Action {
    var duration: Int {
        switch self {
        case .walk: return 32
        case .trot: return 19
        case .run: return 14
        case .turn: return 84
        case .brake: return 46
        case .sit: return 102
        case .tapL, .tapR: return 26
        case .idle: return 204
        }
    }

    func sample(_ u: Float) -> Motion {
        var m = Motion()
        let t = u * Float(duration) / 60
        m.clock = t
        m.phase = u.truncatingRemainder(dividingBy: 1)
        m.wag = 0.33
        switch self {
        case .idle: break
        case .walk:
            m.travel = 1
            m.stride = 1.027
            m.gait = .walk
        case .trot:
            m.travel = 1
            m.stride = 1.58
            m.trot = 1
            m.gait = .trot
        case .run:
            m.travel = 1
            m.stride = 3.51
            m.trot = 1
            m.run = 1
            m.stretch = 0.93
            m.wag = 0.61
            m.gait = .run
        case .turn:
            m.travel = 0.99
            m.trot = 0.82
            m.stride = 1.49
            m.phase = (u * 4).truncatingRemainder(dividingBy: 1)
            m.bend = 0.87 * sin(tau * u)
            m.look = 0.64 * sin(tau * u + 0.24)
            m.bank = m.bend
            m.yaw = 1.7 * sin(u * Float.pi)
            m.gait = .trot
        case .brake:
            m.travel = smooth(0.68, 0.17, u)
            m.stride = 2.87 * m.travel
            m.trot = 1
            m.run = smooth(0.49, 0.09, u)
            m.phase = (1 - pow(1 - clamp(u * 1.43), 2)) * 1.99
            m.phase = m.phase.truncatingRemainder(dividingBy: 1)
            m.brake = hump(0.045, 0.37, 0.84, u)
            m.ears = m.brake - 0.25 * hump(0.48, 0.77, 1, u)
        case .sit:
            m.sit = smooth(0.08, 0.42, u)
            m.wag = 0.21
        case .tapL, .tapR:
            m.tapTime = t
            m.paw = self == .tapL ? 1 : -1
            m.alert = exp(-t * 4.1)
            m.wag = 0.73
        }
        return m
    }
}

struct Keyframe: Encodable {
    let frame: Int
    let matrices: [[Float]]
}

func exportActions(_ model: Model, _ file: URL) throws {
    let solver = Skeleton(model)
    var actions = [String: [Keyframe]]()
    for clip in Action.allCases {
        var keys = [Keyframe]()
        for i in 0...clip.duration {
            let m = clip.sample(Float(i) / Float(clip.duration))
            let bones = solver.solve(m, lock: false).map { (rz(m.yaw) * $0).array }
            keys.append(Keyframe(frame: i + 1, matrices: bones))
        }
        actions[clip.rawValue] = keys
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    try encoder.encode(actions).write(to: file, options: .atomic)
}

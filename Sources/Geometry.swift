import Foundation
import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>
typealias M4 = simd_float4x4
let identity = matrix_identity_float4x4
let tau = Float.pi * 2
let pitch: Float = .pi * 29 / 180
let groundY = sin(pitch)

func clamp(_ x: Float, _ a: Float = 0, _ b: Float = 1) -> Float { min(b, max(a, x)) }
func mix<T: SIMD>(_ a: T, _ b: T, _ x: Float) -> T where T.Scalar == Float { a + (b - a) * x }
func mix(_ a: Float, _ b: Float, _ x: Float) -> Float { a + (b - a) * x }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clamp((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}
func hump(_ a: Float, _ peak: Float, _ b: Float, _ x: Float) -> Float {
    smooth(a, peak, x) * smooth(b, peak, x)
}
func wrapped(_ x: Float) -> Float { atan2(sin(x), cos(x)) }
func damp(_ k: Float, _ dt: Float) -> Float { 1 - exp(-k * dt) }
func unit(_ a: Float) -> V2 { V2(cos(a), sin(a)) }
func rotate(_ xy: V2, _ a: Float) -> V2 { V2(xy.x * cos(a) - xy.y * sin(a), xy.x * sin(a) + xy.y * cos(a)) }
func project(_ p: V2) -> V2 { V2(p.x, p.y * groundY) }
func unproject(_ p: V2) -> V2 { V2(p.x, p.y / groundY) }

extension SIMD3 where Scalar == Float {
    var xy: V2 { V2(x, y) }
    init(_ a: [Float]) { self.init(a[0], a[1], a[2]) }
}
extension SIMD4 where Scalar == Float {
    var xyz: V3 { V3(x, y, z) }
}
extension simd_float4x4 {
    func point(_ p: V3) -> V3 { (self * V4(p, 1)).xyz }
    func vector(_ p: V3) -> V3 { (self * V4(p, 0)).xyz }
    var array: [Float] { (0..<4).flatMap { c in (0..<4).map { r in self[c][r] } } }
}
func shift(_ v: V3) -> M4 {
    var m = identity
    m.columns.3 = V4(v, 1)
    return m
}
func scale(_ x: Float, _ y: Float, _ z: Float) -> M4 { M4(diagonal: V4(x, y, z, 1)) }
func rx(_ angle: Float) -> M4 { M4(simd_quatf(angle: angle, axis: V3(1, 0, 0))) }
func ry(_ angle: Float) -> M4 { M4(simd_quatf(angle: angle, axis: V3(0, 1, 0))) }
func rz(_ angle: Float) -> M4 { M4(simd_quatf(angle: angle, axis: V3(0, 0, 1))) }
func around(_ pivot: V3, _ rotation: M4) -> M4 { shift(pivot) * rotation * shift(-pivot) }
func transform(_ rest: V3, _ to: V3, _ rotation: M4) -> M4 { shift(to) * rotation * shift(-rest) }
func alignSegment(_ a: V3, _ b: V3, _ c: V3, _ d: V3) -> M4 {
    let original = b - a
    let target = d - c
    let u = simd_normalize(original)
    let v = simd_length_squared(target) < 0.000001 ? u : simd_normalize(target)
    let q = M4(simd_quatf(from: u, to: v))
    let s = simd_length(target) / simd_length(original) - 1
    var stretch = identity
    stretch.columns.0 += V4(u * s * u.x, 0)
    stretch.columns.1 += V4(u * s * u.y, 0)
    stretch.columns.2 += V4(u * s * u.z, 0)
    return transform(a, c, q * stretch)
}

enum Failure: Error, CustomStringConvertible {
    case reason(String)
    var description: String {
        switch self {
        case .reason(let message): return message
        }
    }
}

struct Joint: Decodable {
    let name: String
    let parent: Int
    let head: [Float]
    let tip: [Float]
    var a: V3 { V3(head) }
    var b: V3 { V3(tip) }
}

struct Material: Decodable {
    let name: String
    let tones: [[Float]]
}

struct ModelInfo: Decodable {
    let version: Int
    let vertices: Int
    let indices: Int
    let bones: [Joint]
    let materials: [Material]
}

struct Vertex {
    var point: V4
    var normal: V4
    var weights: V4
    var joints: SIMD4<UInt32>
}

final class Model {
    let metadata: ModelInfo
    let mesh: Data
    let ids: [String: Int]
    let vertexBytes: Int
    let directory: URL
    init(_ url: URL) throws {
        directory = url
        metadata = try JSONDecoder().decode(
            ModelInfo.self, from: Data(contentsOf: url.appendingPathComponent("Doxie.json")))
        ids = Dictionary(uniqueKeysWithValues: metadata.bones.enumerated().map { ($0.element.name, $0.offset) })
        mesh = try Data(contentsOf: url.appendingPathComponent("Doxie.mesh"), options: .mappedIfSafe)
        vertexBytes = MemoryLayout<Vertex>.stride * metadata.vertices
        guard metadata.version == 1, metadata.bones.count <= 64, mesh.count == vertexBytes + metadata.indices * 4,
            metadata.indices % 3 == 0
        else {
            throw Failure.reason("模型或骨骼数据不完整")
        }
    }
    func joint(_ id: String) -> Joint { metadata.bones[ids[id]!] }
    func start(_ id: String) -> V3 { joint(id).a }
    var rest: [M4] { Array(repeating: identity, count: metadata.bones.count) }
    func vertices<T>(_ body: (UnsafeBufferPointer<Vertex>) -> T) -> T {
        mesh.withUnsafeBytes { bytes in
            body(
                UnsafeBufferPointer(
                    start: bytes.baseAddress!.assumingMemoryBound(to: Vertex.self), count: metadata.vertices))
        }
    }
}

struct Camera {
    var angle: Float = 0
    var elevation: Float = pitch
    var radius: Float = 3.6
    var center = V3(0, 0, 1.03)
    var aspect: Float = 1
    var offset = V2.zero
    var accent = V4.zero
    var matrix: M4 {
        let depth = Float(0.070)
        let flatten = M4(
            columns: (
                V4(1 / (radius * aspect), 0, 0, 0), V4(0, sin(elevation) / radius, depth * cos(elevation), 0),
                V4(0, cos(elevation) / radius, -depth * sin(elevation), 0), V4(0, 0, 0.5, 1)
            ))
        return shift(V3(offset, 0)) * flatten * rz(angle) * shift(-center)
    }
    func pixel(_ p: V3, width: Int, height: Int) -> V2 {
        let q = matrix.point(p)
        return V2((q.x + 1) * Float(width) * 0.5, (1 - q.y) * Float(height) * 0.5)
    }
}

struct BilingualLabel: Decodable {
    let en: String
    let zh: String
    func text(chinese: Bool) -> String { chinese ? zh : en }
}

struct CursorPropInfo: Decodable {
    let kind: String
    let icon: String?
    let label: BilingualLabel?
}

struct ClipInfo: Decodable {
    let frames: [Int]
    let fps: Float
    let loop: Bool
}

struct FrameMetaInfo: Decodable {
    let contact_uv: [Float]?
    let support_uv: [Float]?
}

struct CharacterPerformance: Decodable {
    var response_scale: Float
    var sprint_scale: Float
    var bounce_amp: Float
    var brake_tilt: Float
    var run_lean: Float
    var tap_squash: Float
    var sit_delay: Float
    var accent_color: [Float]
    var accent_style: String

    static let standard = CharacterPerformance(
        response_scale: 1, sprint_scale: 1, bounce_amp: 0.04, brake_tilt: 0.13,
        run_lean: 0.08, tap_squash: 0.09, sit_delay: 0.68,
        accent_color: [0.133, 0.084, 0.14], accent_style: "rays")

    enum CodingKeys: String, CodingKey {
        case response_scale, sprint_scale, bounce_amp, brake_tilt, run_lean, tap_squash, sit_delay, accent_color, accent_style
    }

    init(
        response_scale: Float, sprint_scale: Float, bounce_amp: Float, brake_tilt: Float,
        run_lean: Float, tap_squash: Float, sit_delay: Float, accent_color: [Float], accent_style: String
    ) {
        self.response_scale = response_scale
        self.sprint_scale = sprint_scale
        self.bounce_amp = bounce_amp
        self.brake_tilt = brake_tilt
        self.run_lean = run_lean
        self.tap_squash = tap_squash
        self.sit_delay = sit_delay
        self.accent_color = accent_color
        self.accent_style = accent_style
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CharacterPerformance.standard
        response_scale = clamp(try c.decodeIfPresent(Float.self, forKey: .response_scale) ?? d.response_scale, 0.4, 2.0)
        sprint_scale = clamp(try c.decodeIfPresent(Float.self, forKey: .sprint_scale) ?? d.sprint_scale, 0.5, 2.0)
        bounce_amp = clamp(try c.decodeIfPresent(Float.self, forKey: .bounce_amp) ?? d.bounce_amp, 0.0, 0.12)
        brake_tilt = clamp(try c.decodeIfPresent(Float.self, forKey: .brake_tilt) ?? d.brake_tilt, 0.0, 0.35)
        run_lean = clamp(try c.decodeIfPresent(Float.self, forKey: .run_lean) ?? d.run_lean, 0.0, 0.25)
        tap_squash = clamp(try c.decodeIfPresent(Float.self, forKey: .tap_squash) ?? d.tap_squash, 0.0, 0.22)
        sit_delay = clamp(try c.decodeIfPresent(Float.self, forKey: .sit_delay) ?? d.sit_delay, 0.2, 3.0)
        let col = try c.decodeIfPresent([Float].self, forKey: .accent_color) ?? d.accent_color
        accent_color = col.count == 3 && col.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 } ? col : d.accent_color
        accent_style = try c.decodeIfPresent(String.self, forKey: .accent_style) ?? d.accent_style
    }

    var styleId: Float {
        switch accent_style {
        case "ring": return 1
        case "arc": return 2
        case "fan": return 3
        case "hex": return 4
        case "star4": return 5
        case "slash": return 6
        case "moon": return 7
        default: return 0
        }
    }
    var accentUniform: V4 {
        V4(accent_color[0], accent_color[1], accent_color[2], styleId)
    }
}

struct AtlasInfo: Decodable {
    let atlas: String
    let tile_width: Int
    let tile_height: Int
    let cols: Int
    let rows: Int
    let facing_default: String
    let outline_width_scale: Float
    let states: [String: ClipInfo]
    let frame_meta: [String: FrameMetaInfo]?
}

struct CharacterPack: Decodable {
    let schema_version: Int
    let id: String
    let group: String
    let group_label: BilingualLabel
    let group_order: Int
    let order: Int
    let name: BilingualLabel
    let subtitle: BilingualLabel?
    let kind: String
    let scale: Float
    let ground_anchor_y: Float
    let cursor_prop: CursorPropInfo
    let sounds: [String: String]?
    let performance: CharacterPerformance?
    let anime2d: AtlasInfo?
    var root: URL = URL(fileURLWithPath: ".")

    enum CodingKeys: String, CodingKey {
        case schema_version, id, group, group_label, group_order, order, name, subtitle, kind, scale,
            ground_anchor_y, cursor_prop, sounds, performance, anime2d
    }

    var perf: CharacterPerformance { performance ?? .standard }
    var supportsCrash: Bool { anime2d?.states["crash"] != nil }

    static func biscuit(_ resources: URL) -> CharacterPack {
        CharacterPack(
            schema_version: 1, id: "biscuit", group: "original",
            group_label: BilingualLabel(en: "Original", zh: "原版"), group_order: 0, order: 0,
            name: BilingualLabel(en: "Biscuit", zh: "饼干"), subtitle: nil,
            kind: "mesh3d", scale: 1, ground_anchor_y: 0.9,
            cursor_prop: CursorPropInfo(kind: "tennis_ball", icon: nil, label: nil),
            sounds: nil, performance: .standard, anime2d: nil, root: resources)
    }

    static func discover(near resources: URL) -> [CharacterPack] {
        var list = [CharacterPack.biscuit(resources)]
        var seen = Set<String>()
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Doxie/Characters")
        let candidates = [
            resources.appendingPathComponent("Characters"),
            resources.deletingLastPathComponent().appendingPathComponent("Characters"),
            URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Characters"),
            appSupport,
        ].compactMap { $0 }
        for dir in candidates {
            let canon = dir.standardizedFileURL.resolvingSymlinksInPath().path
            if !seen.insert(canon).inserted { continue }
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for folder in items {
                let manifest = folder.appendingPathComponent("character.json")
                guard fm.fileExists(atPath: manifest.path),
                    let data = try? Data(contentsOf: manifest),
                    var pack = try? JSONDecoder().decode(CharacterPack.self, from: data),
                    pack.schema_version == 1, pack.kind == "anime2d", let atlas = pack.anime2d,
                    atlas.cols > 0, atlas.rows > 0, atlas.states["idle"] != nil,
                    fm.fileExists(atPath: folder.appendingPathComponent(atlas.atlas).path)
                else { continue }
                pack.root = folder
                if !list.contains(where: { $0.id == pack.id }) { list.append(pack) }
            }
        }
        list.sort { ($0.group_order, $0.order, $0.id) < ($1.group_order, $1.order, $1.id) }
        return list
    }

    static func resolve(_ list: [CharacterPack], saved: String) -> CharacterPack {
        if let found = list.first(where: { $0.id == saved }) { return found }
        if saved.hasSuffix("_3d") {
            let base = String(saved.dropLast(3))
            if let found = list.first(where: { $0.id == base }) { return found }
        }
        return list.first!
    }
}

struct SpritePlayback {
    var left = false
    var back = false
    var state = "idle"
    var start: Float = 0
    var lastTap: Float = 1

    mutating func frame(_ m: Motion, _ a: AtlasInfo) -> (Int, Bool) {
        if cos(m.yaw) < -0.15 { left = true } else if cos(m.yaw) > 0.15 { left = false }
        if m.travel > 0.15 {
            if !back && sin(m.yaw) > 0.65 { back = true } else if back && sin(m.yaw) < 0.52 { back = false }
        } else {
            back = false
        }
        let key: String
        if m.crash > 0.05 {
            key = "crash"
        } else if m.tapTime < 0.32 {
            key = m.paw > 0 ? "tap_l" : "tap_r"
        } else if m.sit > 0.35 {
            key = "sit"
        } else if m.brake > 0.32 {
            key = "brake"
        } else if back {
            key = "back_walk"
        } else {
            switch m.gait {
            case .idle: key = "idle"
            case .walk: key = "walk"
            case .trot: key = "trot"
            case .run: key = "run"
            }
        }
        if state != key || m.clock < start || m.tapTime < lastTap {
            state = key
            start = m.clock
        }
        lastTap = m.tapTime
        let clip = a.states[key] ?? a.states["idle"]!
        let idx: Int
        if ["walk", "trot", "run", "back_walk"].contains(key) && clip.frames.count >= 2 {
            let ph = m.phase.truncatingRemainder(dividingBy: 1)
            let norm = ph < 0 ? ph + 1 : ph
            idx = min(clip.frames.count - 1, Int(norm * Float(clip.frames.count)))
        } else {
            let n = max(0, Int((m.clock - start) * clip.fps))
            idx = clip.loop ? (n % clip.frames.count) : min(clip.frames.count - 1, n)
        }
        return (clip.frames[idx], left != (a.facing_default == "left"))
    }
}

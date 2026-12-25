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

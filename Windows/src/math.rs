use crate::Result;
pub use glam::{vec2, vec3, vec4, Mat4 as M4, Vec2 as V2, Vec3 as V3, Vec4 as V4};
use serde::Deserialize;
pub use std::f32::consts::{PI, TAU};
use std::{fs, path::Path};
pub const PITCH: f32 = PI * 29. / 180.;
pub const GROUND_Y: f32 = 0.4848096;
pub fn mix<
    T: Copy + std::ops::Sub<Output = T> + std::ops::Mul<f32, Output = T> + std::ops::Add<Output = T>,
>(
    a: T,
    b: T,
    x: f32,
) -> T {
    a + (b - a) * x
}
pub fn sat(x: f32) -> f32 {
    x.clamp(0., 1.)
}
pub fn smooth(a: f32, b: f32, x: f32) -> f32 {
    let t = sat((x - a) / (b - a));
    t * t * (3. - 2. * t)
}
pub fn hump(a: f32, p: f32, b: f32, x: f32) -> f32 {
    smooth(a, p, x) * smooth(b, p, x)
}
pub fn wrapped(x: f32) -> f32 {
    x.sin().atan2(x.cos())
}
pub fn damp(k: f32, dt: f32) -> f32 {
    1. - (-k * dt).exp()
}
pub fn unit(a: f32) -> V2 {
    vec2(a.cos(), a.sin())
}
pub fn rotate(p: V2, a: f32) -> V2 {
    unit(a).rotate(p)
}
pub fn project(p: V2) -> V2 {
    vec2(p.x, p.y * GROUND_Y)
}
pub fn unproject(p: V2) -> V2 {
    vec2(p.x, p.y / GROUND_Y)
}
pub fn shift(v: V3) -> M4 {
    M4::from_translation(v)
}
pub fn scale(x: f32, y: f32, z: f32) -> M4 {
    M4::from_scale(vec3(x, y, z))
}
pub fn rx(x: f32) -> M4 {
    M4::from_rotation_x(x)
}
pub fn ry(x: f32) -> M4 {
    M4::from_rotation_y(x)
}
pub fn rz(x: f32) -> M4 {
    M4::from_rotation_z(x)
}
pub fn around(a: V3, r: M4) -> M4 {
    transform(a, a, r)
}
pub fn transform(a: V3, b: V3, r: M4) -> M4 {
    shift(b) * r * shift(-a)
}
pub fn align_segment(a: V3, b: V3, c: V3, d: V3) -> M4 {
    let u = (b - a).normalize();
    let e = d - c;
    let v = if e.length_squared() < 0.000001 {
        u
    } else {
        e.normalize()
    };
    let q = M4::from_quat(glam::Quat::from_rotation_arc(u, v));
    let w = (u * (e.length() / (b - a).length() - 1.)).extend(0.);
    let mut stretch = M4::IDENTITY;
    stretch.x_axis += w * u.x;
    stretch.y_axis += w * u.y;
    stretch.z_axis += w * u.z;
    transform(a, c, q * stretch)
}
#[derive(Deserialize, Clone)]
pub struct Joint {
    pub name: String,
    pub parent: i32,
    #[serde(rename = "head")]
    pub a: V3,
    #[serde(rename = "tip")]
    pub b: V3,
}
#[derive(Deserialize)]
pub struct Material {
    #[serde(rename = "name")]
    _name: String,
    pub tones: [[f32; 3]; 4],
}
#[derive(Deserialize)]
pub struct Meta {
    version: u32,
    vertices: usize,
    indices: usize,
    pub bones: Vec<Joint>,
    pub materials: Vec<Material>,
}
#[repr(C)]
#[derive(Copy, Clone, bytemuck::Pod, bytemuck::Zeroable)]
pub struct Vertex {
    pub point: V4,
    pub normal: V4,
    pub weights: V4,
    pub joints: [u32; 4],
}
pub struct Model {
    pub meta: Meta,
    pub vertices: Vec<Vertex>,
    pub indices: Vec<u32>,
}
impl Model {
    pub fn load(json: &Path, mesh: &Path) -> Result<Self> {
        let meta: Meta = serde_json::from_slice(&fs::read(json)?)?;
        let n = meta.vertices;
        if meta.version != 1
            || !(1..=64).contains(&meta.bones.len())
            || !(1..=512).contains(&meta.materials.len())
            || !(1..=2_000_000).contains(&n)
            || meta.indices == 0
            || meta.indices % 3 != 0
            || meta.indices > 12_000_000
            || meta.bones.iter().enumerate().any(|(i, b)| {
                !b.a.is_finite()
                    || !b.b.is_finite()
                    || b.a.distance(b.b) < 0.00001
                    || b.parent < -1
                    || b.parent >= i as i32
                    || meta.bones[..i].iter().any(|j| j.name == b.name)
            })
        {
            return Err("invalid metadata".into());
        }
        let raw = fs::read(mesh)?;
        if raw.len() != n * 64 + meta.indices * 4 {
            return Err("mesh length".into());
        }
        let vertices: Vec<Vertex> = raw[..n * 64]
            .chunks_exact(64)
            .map(bytemuck::pod_read_unaligned)
            .collect();
        let indices: Vec<u32> = raw[n * 64..]
            .chunks_exact(4)
            .map(bytemuck::pod_read_unaligned)
            .collect();
        if indices.iter().any(|&i| i as usize >= n)
            || !vertices.iter().all(|v| {
                v.point.is_finite()
                    && v.point.w >= 0.
                    && v.point.w.fract() == 0.
                    && v.point.w < meta.materials.len() as f32
                    && v.normal.is_finite()
                    && (v.normal.truncate().length() - 1.).abs() < 0.003
                    && v.weights.min_element() >= 0.
                    && (v.weights.element_sum() - 1.).abs() < 0.00001
                    && v.joints.iter().all(|&i| (i as usize) < meta.bones.len())
            })
        {
            return Err("invalid skin or topology".into());
        }
        Ok(Self {
            meta,
            vertices,
            indices,
        })
    }
}
#[derive(Clone, Copy)]
pub struct Camera {
    pub angle: f32,
    pub elevation: f32,
    pub radius: f32,
    pub center: V3,
    pub aspect: f32,
    pub offset: V2,
}
impl Default for Camera {
    fn default() -> Self {
        Self {
            angle: 0.,
            elevation: PITCH,
            radius: 3.6,
            center: vec3(0., 0., 1.03),
            aspect: 1.,
            offset: V2::ZERO,
        }
    }
}
impl Camera {
    pub fn matrix(self) -> M4 {
        let (s, c) = self.elevation.sin_cos();
        let r = self.radius;
        shift(self.offset.extend(0.))
            * M4::from_cols(
                V4::X / (r * self.aspect),
                vec4(0., s / r, 0.07 * c, 0.),
                vec4(0., c / r, -0.07 * s, 0.),
                vec4(0., 0., 0.5, 1.),
            )
            * rz(self.angle)
            * shift(-self.center)
    }
    pub fn pixel(self, p: V3, w: u32, h: u32) -> V2 {
        let q = self.matrix().transform_point3(p);
        vec2((q.x + 1.) * w as f32 * 0.5, (1. - q.y) * h as f32 * 0.5)
    }
}
pub mod f32_ops {
    pub fn abs(x: f32) -> f32 {
        x.abs()
    }
    pub fn atan2(x: f32, y: f32) -> f32 {
        x.atan2(y)
    }
    pub fn exp(x: f32) -> f32 {
        x.exp()
    }
    pub fn max(x: f32, y: f32) -> f32 {
        x.max(y)
    }
    pub fn min(x: f32, y: f32) -> f32 {
        x.min(y)
    }
    pub fn sin(x: f32) -> f32 {
        x.sin()
    }
    pub fn cos(x: f32) -> f32 {
        x.cos()
    }
    pub fn asin(x: f32) -> f32 {
        x.asin()
    }
    pub fn sqrt(x: f32) -> f32 {
        x.sqrt()
    }
    pub fn clamp(x: f32, a: f32, b: f32) -> f32 {
        x.max(a).min(b)
    }
}

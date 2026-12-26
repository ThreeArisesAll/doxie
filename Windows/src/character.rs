use crate::{chase::*, math::*, skeleton::*, Result};
use serde::Deserialize;
use std::{
    collections::HashMap,
    env, fs,
    path::{Component, Path, PathBuf},
};
#[derive(Deserialize, Clone)]
pub struct Label {
    pub en: String,
    pub zh: String,
}
impl Label {
    pub fn get(&self, zh: bool) -> &str {
        if zh {
            &self.zh
        } else {
            &self.en
        }
    }
}
#[derive(Deserialize, Clone)]
pub struct Prop {
    pub kind: String,
    pub icon: Option<String>,
    pub label: Option<Label>,
}
#[derive(Deserialize, Clone)]
pub struct Clip {
    pub frames: Vec<u32>,
    pub fps: f32,
    #[serde(rename = "loop")]
    pub looping: bool,
}
#[derive(Deserialize, Clone)]
pub struct FrameMeta {
    #[serde(default)]
    pub contact_uv: Option<[f32; 2]>,
    #[serde(default)]
    pub support_uv: Option<[f32; 2]>,
}
fn d_one() -> f32 {
    1.
}
fn d_bounce() -> f32 {
    0.04
}
fn d_brake() -> f32 {
    0.13
}
fn d_lean() -> f32 {
    0.08
}
fn d_squash() -> f32 {
    0.09
}
fn d_sit() -> f32 {
    0.68
}
fn d_accent_color() -> [f32; 3] {
    [0.133, 0.084, 0.14]
}
fn d_accent_style() -> String {
    "rays".into()
}
#[derive(Deserialize, Clone)]
pub struct Performance {
    #[serde(default = "d_one")]
    pub response_scale: f32,
    #[serde(default = "d_one")]
    pub sprint_scale: f32,
    #[serde(default = "d_bounce")]
    pub bounce_amp: f32,
    #[serde(default = "d_brake")]
    pub brake_tilt: f32,
    #[serde(default = "d_lean")]
    pub run_lean: f32,
    #[serde(default = "d_squash")]
    pub tap_squash: f32,
    #[serde(default = "d_sit")]
    pub sit_delay: f32,
    #[serde(default = "d_accent_color")]
    pub accent_color: [f32; 3],
    #[serde(default = "d_accent_style")]
    pub accent_style: String,
}
impl Default for Performance {
    fn default() -> Self {
        Self {
            response_scale: d_one(),
            sprint_scale: d_one(),
            bounce_amp: d_bounce(),
            brake_tilt: d_brake(),
            run_lean: d_lean(),
            tap_squash: d_squash(),
            sit_delay: d_sit(),
            accent_color: d_accent_color(),
            accent_style: d_accent_style(),
        }
    }
}
impl Performance {
    pub fn style_id(&self) -> f32 {
        match self.accent_style.as_str() {
            "ring" => 1.,
            "arc" => 2.,
            "fan" => 3.,
            "hex" => 4.,
            "star4" => 5.,
            "slash" => 6.,
            "moon" => 7.,
            _ => 0.,
        }
    }
}
#[derive(Deserialize, Clone)]
pub struct Atlas {
    pub atlas: String,
    pub tile_width: u32,
    pub tile_height: u32,
    pub cols: u32,
    pub rows: u32,
    pub facing_default: String,
    pub outline_width_scale: f32,
    pub states: HashMap<String, Clip>,
    #[serde(default)]
    pub frame_meta: HashMap<u32, FrameMeta>,
}
#[derive(Deserialize, Clone)]
pub struct Mesh {
    pub rig: String,
    pub mesh: String,
    pub meta: String,
    pub center_z: f32,
    pub radius_scale: f32,
    pub outline_width_scale: f32,
    pub tap_contact_bone_left: String,
    pub tap_contact_bone_right: String,
    pub tap_contact_offset: V3,
}
#[derive(Deserialize, Clone)]
pub struct Character {
    pub schema_version: u32,
    pub id: String,
    pub group: String,
    pub group_label: Label,
    pub group_order: i32,
    pub order: i32,
    pub name: Label,
    pub subtitle: Option<Label>,
    pub kind: String,
    pub scale: f32,
    pub ground_anchor_y: f32,
    pub cursor_prop: Prop,
    #[serde(default)]
    pub sounds: HashMap<String, String>,
    #[serde(default)]
    pub performance: Performance,
    pub anime2d: Option<Atlas>,
    pub mesh3d: Option<Mesh>,
    #[serde(skip)]
    pub root: PathBuf,
}
pub struct Image {
    pub w: u32,
    pub h: u32,
    pub data: Vec<u8>,
}
impl Image {
    pub fn load(p: &Path) -> Result<Self> {
        let mut decoder = png::Decoder::new(fs::File::open(p)?);
        decoder.set_transformations(png::Transformations::normalize_to_color8());
        let mut r = decoder.read_info()?;
        if r.output_buffer_size() > 128 * 1024 * 1024 {
            return Err("PNG too large".into());
        }
        let mut data = vec![0; r.output_buffer_size()];
        let info = r.next_frame(&mut data)?;
        if info.color_type != png::ColorType::Rgba {
            return Err("expected RGBA".into());
        }
        for p in data.chunks_exact_mut(4) {
            for i in 0..3 {
                p[i] = ((p[i] as u16 * p[3] as u16 + 127) / 255) as u8
            }
        }
        Ok(Self {
            w: info.width,
            h: info.height,
            data,
        })
    }
}
pub fn png(path: &Path, w: u32, h: u32, data: &[u8]) -> Result<()> {
    let mut e = png::Encoder::new(std::io::BufWriter::new(fs::File::create(path)?), w, h);
    e.set_color(png::ColorType::Rgba);
    e.set_depth(png::BitDepth::Eight);
    e.write_header()?.write_image_data(data)?;
    Ok(())
}
pub fn appdir() -> PathBuf {
    PathBuf::from(env::var_os("APPDATA").unwrap_or_default()).join("Doxie")
}
pub fn resources() -> PathBuf {
    let exe = env::current_exe().unwrap();
    exe.ancestors()
        .skip(1)
        .map(|p| p.join("Resources"))
        .chain([PathBuf::from("Resources")])
        .find(|p| p.join("Doxie.mesh").is_file())
        .unwrap_or_else(|| "Resources".into())
}
impl Character {
    pub fn biscuit() -> Self {
        let mut c:Self=serde_json::from_str(r#"{"schema_version":1,"id":"biscuit","group":"original","group_label":{"en":"Original","zh":"原版"},"group_order":0,"order":0,"name":{"en":"Biscuit","zh":"饼干"},"kind":"mesh3d","scale":1,"ground_anchor_y":0.9,"cursor_prop":{"kind":"tennis_ball"},"mesh3d":{"rig":"quadruped_doxie","mesh":"Doxie.mesh","meta":"Doxie.json","center_z":1.03,"radius_scale":1,"outline_width_scale":1,"tap_contact_bone_left":"Paw.L","tap_contact_bone_right":"Paw.R","tap_contact_offset":[0,0,0]}}"#).unwrap();
        c.root = resources();
        c
    }
    pub fn model(&self) -> Result<Model> {
        let m = self.mesh3d.as_ref().ok_or("missing mesh3d")?;
        let a = Model::load(&self.root.join(&m.meta), &self.root.join(&m.mesh))?;
        let names: &[&str] = match m.rig.as_str() {
            "quadruped_doxie" => &DOG,
            "biped_chibi" => &BIPED,
            _ => return Err("unknown rig".into()),
        };
        if !a
            .meta
            .bones
            .iter()
            .map(|j| j.name.as_str())
            .eq(names.iter().copied())
            || !names.contains(&m.tap_contact_bone_left.as_str())
            || !names.contains(&m.tap_contact_bone_right.as_str())
            || a.meta.bones.iter().skip(1).any(|j| j.parent < 0)
        {
            return Err("rig mismatch".into());
        }
        Ok(a)
    }
    pub fn supports_crash(&self) -> bool {
        self.mesh3d.as_ref().is_some_and(|m| m.rig == "biped_chibi")
            || self
                .anime2d
                .as_ref()
                .is_some_and(|a| a.states.contains_key("crash"))
    }
    pub fn read(root: PathBuf) -> Result<Self> {
        let mut c: Self = serde_json::from_slice(&fs::read(root.join("character.json"))?)?;
        c.root = root;
        let valid = |p: &str| {
            !p.is_empty()
                && p.split(['/', '\\']).all(|x| !x.contains(':'))
                && Path::new(p)
                    .components()
                    .all(|x| matches!(x, Component::Normal(_) | Component::CurDir))
        };
        if c.schema_version != 1
            || c.id.is_empty()
            || !c
                .id
                .bytes()
                .all(|x| x.is_ascii_alphanumeric() || b"_-".contains(&x))
            || !(0.05..=5.).contains(&c.scale)
            || !(0.0..=1.).contains(&c.ground_anchor_y)
            || !matches!(
                c.cursor_prop.kind.as_str(),
                "badge" | "onigiri" | "star" | "tennis_ball" | "custom"
            )
            || !c.sounds.values().all(|p| valid(p))
            || c.cursor_prop.icon.as_ref().is_some_and(|p| !valid(p))
        {
            return Err("bad manifest".into());
        }
        match (&c.kind[..], &c.mesh3d, &c.anime2d) {
            ("mesh3d", Some(m), None)
                if valid(&m.mesh)
                    && valid(&m.meta)
                    && m.radius_scale > 0.
                    && m.outline_width_scale > 0. =>
            {
                c.model()?;
            }
            ("anime2d", None, Some(a))
                if valid(&a.atlas)
                    && a.cols > 0
                    && a.rows > 0
                    && a.outline_width_scale > 0.
                    && matches!(&a.facing_default[..], "left" | "right") =>
            {
                let img = Image::load(&c.root.join(&a.atlas))?;
                if a.cols.checked_mul(a.tile_width) != Some(img.w)
                    || a.rows.checked_mul(a.tile_height) != Some(img.h)
                    || !a.states.contains_key("idle")
                    || a.states.values().any(|s| {
                        s.frames.is_empty()
                            || s.fps <= 0.
                            || s.frames.iter().any(|&i| i >= a.cols * a.rows)
                    })
                {
                    return Err("bad atlas or frames".into());
                }
            }
            _ => return Err("bad backend".into()),
        }
        c.performance.response_scale = c.performance.response_scale.clamp(0.4, 2.0);
        c.performance.sprint_scale = c.performance.sprint_scale.clamp(0.5, 2.0);
        c.performance.bounce_amp = c.performance.bounce_amp.clamp(0.0, 0.12);
        c.performance.brake_tilt = c.performance.brake_tilt.clamp(0.0, 0.35);
        c.performance.run_lean = c.performance.run_lean.clamp(0.0, 0.25);
        c.performance.tap_squash = c.performance.tap_squash.clamp(0.0, 0.22);
        c.performance.sit_delay = c.performance.sit_delay.clamp(0.2, 3.0);
        if !c.performance.accent_color.iter().all(|v| v.is_finite() && (0.0..=1.0).contains(v)) {
            c.performance.accent_color = d_accent_color();
        }
        Ok(c)
    }
}
pub fn resolve_id<'a>(list: &'a [Character], saved: &str) -> &'a str {
    if let Some(c) = list.iter().find(|c| c.id == saved) {
        return &c.id;
    }
    if let Some(base) = saved.strip_suffix("_3d") {
        if let Some(c) = list.iter().find(|c| c.id == base) {
            return &c.id;
        }
    }
    "biscuit"
}
pub fn scan(paths: Vec<PathBuf>) -> Vec<Character> {
    let mut list = vec![Character::biscuit()];
    let mut visited = std::collections::HashSet::new();
    for dir in paths {
        if !visited.insert(dir.canonicalize().unwrap_or_else(|_| dir.clone())) {
            continue;
        }
        for f in fs::read_dir(dir).into_iter().flatten().flatten() {
            let path = f.path();
            if !path.join("character.json").is_file() {
                continue;
            }
            match Character::read(path.clone()) {
                Ok(c) => {
                    if !list.iter().any(|v| v.id == c.id) {
                        list.push(c)
                    }
                }
                Err(e) => eprintln!("Skipping {}: {e}", path.display()),
            }
        }
    }
    list.sort_by(|a, b| (a.group_order, a.order, &a.id).cmp(&(b.group_order, b.order, &b.id)));
    list
}
pub fn discover() -> Vec<Character> {
    let e = env::current_exe().unwrap();
    let p = e.parent().unwrap();
    scan(vec![
        p.join("Characters"),
        p.join("../Characters"),
        PathBuf::from("Characters"),
        resources().parent().unwrap().join("Characters"),
        appdir().join("Characters"),
    ])
}
#[derive(Default)]
pub struct Playback {
    pub left: bool,
    back: bool,
    state: &'static str,
    start: f32,
    last_tap: f32,
}
impl Playback {
    pub fn frame(&mut self, m: Motion, a: &Atlas) -> (u32, bool) {
        if m.yaw.cos() < -0.15 {
            self.left = true
        } else if m.yaw.cos() > 0.15 {
            self.left = false
        }
        if m.travel > 0.15 {
            if !self.back && m.yaw.sin() > 0.65 {
                self.back = true
            } else if self.back && m.yaw.sin() < 0.52 {
                self.back = false
            }
        } else {
            self.back = false
        }
        let key = if m.crash > 0.05 {
            "crash"
        } else if m.tap_time < 0.32 {
            if m.paw > 0. {
                "tap_l"
            } else {
                "tap_r"
            }
        } else if m.sit > 0.35 {
            "sit"
        } else if m.brake > 0.32 {
            "brake"
        } else if self.back {
            "back_walk"
        } else {
            match m.gait {
                Gait::Idle => "idle",
                Gait::Walk => "walk",
                Gait::Trot => "trot",
                Gait::Run => "run",
            }
        };
        if self.state != key || m.clock < self.start || m.tap_time < self.last_tap {
            self.state = key;
            self.start = m.clock
        }
        self.last_tap = m.tap_time;
        let s = a.states.get(key).unwrap_or(&a.states["idle"]);
        let idx = if matches!(key, "walk" | "trot" | "run" | "back_walk") && s.frames.len() >= 2 {
            let phase = m.phase.rem_euclid(1.0);
            ((phase * s.frames.len() as f32) as usize).min(s.frames.len() - 1)
        } else {
            let n = ((m.clock - self.start) * s.fps) as usize;
            if s.looping {
                n % s.frames.len()
            } else {
                n.min(s.frames.len() - 1)
            }
        };
        (s.frames[idx], self.left != (a.facing_default == "left"))
    }
}

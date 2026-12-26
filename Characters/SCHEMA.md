# Doxie Multi-Character Dual-Engine Plugin Schema (`v1`)

This schema defines the drop-in character pack format under `Characters/<id>/character.json` so both `mesh3d` (real-time GPU skinned cel-shaded 3D meshes) and `anime2d` (multi-view 2.5D high-resolution anime sprite atlases) share one unified physics engine (`Chase`), one unified sticker-contour & tap-accent post-process pass (`coat.hlsl`), one cursor prop system, and one `--studio` inspector.

## Directory Discovery

1. Built-in default character: `biscuit` (`mesh3d`, `rig: "quadruped_doxie"`), loaded directly from upstream `Resources/Doxie.mesh`, `Resources/Doxie.json`, and `Resources/Sounds/*.wav`.
2. External character packs: scanned from:
   - `<exe_dir>/Characters/*/character.json`
   - `<repo_root>/Characters/*/character.json`
   - `%APPDATA%/Doxie/Characters/*/character.json`
3. Characters are sorted by `(group_order, order, id)`. Built-in `biscuit` has `group_order: 0, order: 0`.

## Top-Level Manifest (`character.json`)

```json
{
  "schema_version": 1,
  "id": "workercat",
  "group": "workercat",
  "group_label": { "en": "Worker Cat", "zh": "打工猫" },
  "group_order": 10,
  "order": 1,
  "name": { "en": "Worker Cat (Anime)", "zh": "打工猫 · 极丧侠" },
  "subtitle": { "en": "0.1% Battery Anime Edition", "zh": "0.1%电量动漫版" },
  "kind": "anime2d",
  "scale": 1.0,
  "ground_anchor_y": 0.90,
  "cursor_prop": {
    "kind": "badge",
    "icon": "cursor_prop.png",
    "label": { "en": "Blank ID Badge", "zh": "空白工牌" }
  },
  "sounds": {
    "tap_left": "sounds/tap_left.wav",
    "tap_right": "sounds/tap_right.wav",
    "sprint": "sounds/sprint.wav",
    "sprint_alt": "sounds/sprint_alt.wav",
    "crash": "sounds/crash.wav"
  }
}
```

- `kind`: `"mesh3d"` or `"anime2d"`.
- `cursor_prop.kind`: `"tennis_ball"` | `"badge"` | `"onigiri"` | `"star"` | `"custom"`. If `icon` is provided, the engine loads the RGBA PNG for the cursor overlay/custom cursor; otherwise it renders the built-in procedural prop vector.
- `sounds`: optional relative WAV paths (48 kHz mono 16-bit PCM recommended). Non-Biscuit packs remain silent on missing entries instead of falling back to dog barks.
- `performance` *(optional v1 extension)*: per-character motion & accent personality (`response_scale`, `sprint_scale`, `bounce_amp`, `brake_tilt`, `run_lean`, `tap_squash`, `sit_delay`, `accent_color: [r, g, b]`, `accent_style: "rays" | "ring" | "arc" | "fan" | "hex" | "star4" | "slash" | "moon"`).
- `anime2d.frame_meta` *(optional v1 extension)*: per-tile metadata keyed by tile index (`contact_uv: [u, v]` for exact tap-effect placement at hand/weapon/fan/shield tip; `support_uv: [u, v]`).

## Backend 1: `anime2d` (Multi-View 2.5D Sticker Engine)

```json
"anime2d": {
  "atlas": "atlas.png",
  "tile_width": 512,
  "tile_height": 512,
  "cols": 4,
  "rows": 3,
  "facing_default": "right",
  "outline_width_scale": 1.0,
  "states": {
    "idle":      { "frames": [0],    "fps": 4,  "loop": true },
    "walk":      { "frames": [1, 2], "fps": 7,  "loop": true },
    "trot":      { "frames": [1, 2, 3], "fps": 10, "loop": true },
    "run":       { "frames": [3, 4], "fps": 12, "loop": true },
    "back_walk": { "frames": [5, 6], "fps": 9,  "loop": true },
    "brake":     { "frames": [7],    "fps": 6,  "loop": false },
    "sit":       { "frames": [8],    "fps": 4,  "loop": true },
    "tap_l":     { "frames": [9],    "fps": 12, "loop": false },
    "tap_r":     { "frames": [10],   "fps": 12, "loop": false },
    "crash":     { "frames": [11],   "fps": 6,  "loop": true }
  }
}
```

### Canonical 4×3 Atlas Tile Layout (`2048×1536`, each tile `512×512` true RGBA)

| Index | Row, Col | State | View & Pose |
| :---: | :---: | :--- | :--- |
| 0 | 0, 0 | `idle` | Front 3/4 view, calm signature standing pose |
| 1 | 0, 1 | `walk_a` | Right-facing 3/4 side view, walk stride A |
| 2 | 0, 2 | `walk_b` | Right-facing 3/4 side view, walk stride B |
| 3 | 0, 3 | `run_a` | Right-facing side view, fast dash leaning forward A |
| 4 | 1, 0 | `run_b` | Right-facing side view, fast dash airborne stride B |
| 5 | 1, 1 | `back_a` | Rear 3/4 view (chasing up-screen), stride A |
| 6 | 1, 2 | `back_b` | Rear 3/4 view (chasing up-screen), stride B |
| 7 | 1, 3 | `brake` | Right-facing skidding stop / lean-back brake pose |
| 8 | 2, 0 | `sit` | Front 3/4 view sitting/resting idle pose |
| 9 | 2, 1 | `tap_l` | Front/right 3/4 view left hand/paw batting or slamming forward |
| 10 | 2, 2 | `tap_r` | Front/right 3/4 view right hand/paw batting or slamming forward |
| 11 | 2, 3 | `crash` | Front view 2D overload / 0.1%-battery / server-busy comedic crash pose |

- All tiles must be clean transparent RGBA PNGs with feet/base aligned consistently around `ground_anchor_y` (~`0.90` of tile height) and uniform character scale across all 12 tiles.
- Horizontal mirroring (`flip_x`) is applied automatically when the character faces left (`cos(yaw) < 0`); `back_walk` activates automatically when chasing strongly upward (`sin(yaw) > 0.65` in screen-up coordinates).
- Procedural secondary motion (breathing scale, stride hop, velocity forward lean, brake recoil, squash-and-stretch on tap, wobble on crash) is applied on top of sprite playback in real time, then passed through the exact same `contour` sticker-outline and 5-ray impact accent shader as `mesh3d`.

## Backend 2: `mesh3d` (Real-Time GPU Skinned 3D Cel-Shaded Engine)

```json
"mesh3d": {
  "rig": "biped_chibi",
  "mesh": "model.mesh",
  "meta": "model.json",
  "center_z": 1.15,
  "radius_scale": 1.0,
  "outline_width_scale": 1.0,
  "tap_contact_bone_left": "Hand.L",
  "tap_contact_bone_right": "Hand.R",
  "tap_contact_offset": [0.22, 0.0, 0.0]
}
```

### Binary Mesh & JSON Format

Identical to upstream `Doxie.mesh` & `Doxie.json` (`version: 1`):
- Vertex stride: `64` bytes (`<12f4I`): `pos.xyz`, `material_id (f32)`, `normal.xyz`, `pad (0.0)`, `weights[4]`, `bone_ids[4]`.
- Index buffer: immediately follows vertices, `indices * 4` bytes (`<I` triangle list, CCW front face).
- Materials: array of `{ "name": string, "tones": [[r,g,b], [r,g,b], [r,g,b], [r,g,b]] }` (4-stop cel shading ramp: `low`, `base`, `high`, `edge`).
- Max bones: `64`. Coordinate space: `+X` forward, `+Y` left, `+Z` up, ground plane at `Z = 0`.

### Supported `rig` Solvers

1. `quadruped_doxie`: Exact 40-bone dachshund rig from upstream `Skeleton.swift`.
2. `biped_chibi`: Standardized 26-bone 2.8-head-tall chibi anime rig:

| # | Bone | Parent | Rest Head `(x,y,z)` | Rest Tip `(x,y,z)` | Purpose |
| :-: | :--- | :--- | :--- | :--- | :--- |
| 0 | `Root` | `-1` | `(0, 0, 0)` | `(0, 0, 0.25)` | Ground origin |
| 1 | `Pelvis` | `Root` | `(0, 0, 0.68)` | `(0, 0, 0.92)` | Hips / bounce |
| 2 | `Torso` | `Pelvis` | `(0, 0, 0.92)` | `(0, 0, 1.25)` | Waist bend |
| 3 | `Chest` | `Torso` | `(0, 0, 1.25)` | `(0, 0, 1.45)` | Ribcage / arms root |
| 4 | `Neck` | `Chest` | `(0, 0, 1.45)` | `(0, 0, 1.56)` | Neck |
| 5 | `Head` | `Neck` | `(0, 0, 1.56)` | `(0, 0, 2.28)` | Chibi head (~0.82 height) |
| 6 | `Ahoge` | `Head` | `(0, 0, 2.25)` | `(0, 0, 2.55)` | Top hair tuft / dandelion puff / crown |
| 7 | `HairBack` | `Head` | `(-0.28, 0, 1.95)` | `(-0.58, 0, 1.35)` | Ponytail / back hair / cape spring |
| 8 | `Ear.L` | `Head` | `(0, 0.36, 2.08)` | `(0, 0.52, 2.38)` | Left ear / fin / horn |
| 9 | `Ear.R` | `Head` | `(0, -0.36, 2.08)` | `(0, -0.52, 2.38)` | Right ear / fin / horn |
| 10 | `Blink.L` | `Head` | `(0.34, 0.16, 1.84)` | `(0.42, 0.16, 1.84)` | Left eye blink |
| 11 | `Blink.R` | `Head` | `(0.34, -0.16, 1.84)` | `(0.42, -0.16, 1.84)` | Right eye blink |
| 12 | `Badge` | `Chest` | `(0.22, 0, 1.32)` | `(0.24, 0, 1.02)` | Lanyard ID badge / collar charm / scarf |
| 13 | `Tail.00` | `Pelvis` | `(-0.22, 0, 0.72)` | `(-0.55, 0, 0.78)` | Tail segment 0 |
| 14 | `Tail.01` | `Tail.00` | `(-0.55, 0, 0.78)` | `(-0.85, 0, 0.98)` | Tail segment 1 |
| 15 | `Tail.02` | `Tail.01` | `(-0.85, 0, 0.98)` | `(-1.05, 0, 1.28)` | Tail segment 2 |
| 16 | `Arm.L` | `Chest` | `(0, 0.26, 1.34)` | `(0, 0.34, 1.06)` | Left upper arm |
| 17 | `Forearm.L` | `Arm.L` | `(0, 0.34, 1.06)` | `(0.08, 0.34, 0.80)` | Left forearm |
| 18 | `Hand.L` | `Forearm.L` | `(0.08, 0.34, 0.80)` | `(0.20, 0.34, 0.72)` | Left hand / paw |
| 19 | `Arm.R` | `Chest` | `(0, -0.26, 1.34)` | `(0, -0.34, 1.06)` | Right upper arm |
| 20 | `Forearm.R` | `Arm.R` | `(0, -0.34, 1.06)` | `(0.08, -0.34, 0.80)` | Right forearm |
| 21 | `Hand.R` | `Forearm.R` | `(0.08, -0.34, 0.80)` | `(0.20, -0.34, 0.72)` | Right hand / paw |
| 22 | `Thigh.L` | `Pelvis` | `(0, 0.14, 0.68)` | `(0, 0.15, 0.36)` | Left thigh |
| 23 | `Shin.L` | `Thigh.L` | `(0, 0.15, 0.36)` | `(0, 0.15, 0.10)` | Left shin |
| 24 | `Foot.L` | `Shin.L` | `(0, 0.15, 0.10)` | `(0.16, 0.15, 0.03)` | Left foot |
| 25 | `Thigh.R` | `Pelvis` | `(0, -0.14, 0.68)` | `(0, -0.15, 0.36)` | Right thigh |
| 26 | `Shin.R` | `Thigh.R` | `(0, -0.15, 0.36)` | `(0, -0.15, 0.10)` | Right shin |
| 27 | `Foot.R` | `Shin.R` | `(0, -0.15, 0.10)` | `(0.16, -0.15, 0.03)` | Right foot |

*(Note: 28 bones total including both L/R pairs — indices 0..27. Any optional bone such as `Tail.*` or `Ear.*` may have zero vertex weights when unused by a character.)*

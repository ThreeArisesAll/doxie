use crate::{
    chase::Motion,
    math::{f32_ops::*, *},
};
pub const DOG: [&str; 40] = [
    "Root", "Loin", "Pelvis", "Ribs", "Chest", "Neck", "Head", "Mouth", "Lick", "Tag", "Tail.00",
    "Tail.01", "Tail.02", "Tail.03", "Tail.04", "Tail.05", "Ear.L", "Flop.L", "Blink.L", "Eye.L",
    "Brow.L", "Arm.L", "Radius.L", "Paw.L", "Thigh.L", "Shin.L", "Hock.L", "Foot.L", "Ear.R",
    "Flop.R", "Blink.R", "Eye.R", "Brow.R", "Arm.R", "Radius.R", "Paw.R", "Thigh.R", "Shin.R",
    "Hock.R", "Foot.R",
];
pub const BIPED: [&str; 28] = [
    "Root",
    "Pelvis",
    "Torso",
    "Chest",
    "Neck",
    "Head",
    "Ahoge",
    "HairBack",
    "Ear.L",
    "Ear.R",
    "Blink.L",
    "Blink.R",
    "Badge",
    "Tail.00",
    "Tail.01",
    "Tail.02",
    "Arm.L",
    "Forearm.L",
    "Hand.L",
    "Arm.R",
    "Forearm.R",
    "Hand.R",
    "Thigh.L",
    "Shin.L",
    "Foot.L",
    "Thigh.R",
    "Shin.R",
    "Foot.R",
];
#[derive(Default, Clone, Copy)]
pub struct Contact {
    pub planted: bool,
    pub world: V2,
    pub error: f32,
    pub lift: f32,
}
pub struct QuadrupedDoxie {
    pub feet: [Contact; 4],
    bones: [M4; 40],
    last_clock: f32,
}
impl Default for QuadrupedDoxie {
    fn default() -> Self {
        Self {
            feet: Default::default(),
            bones: [M4::IDENTITY; 40],
            last_clock: -1.,
        }
    }
}
impl QuadrupedDoxie {
    pub fn solve(&mut self, joints: &[Joint], m: Motion, lock: bool) -> &[M4] {
        let t = m.clock;
        let phi = TAU * m.phase;
        let sit = m.sit;
        let gait = m.travel * (1.0 - sit);
        let go = gait * m.run;
        let bounce = cos(phi * 2.0 - 1.2);
        let gather = cos(phi + 0.26);
        let air = gait * mix(0.045 + 0.028 * m.trot, 0.103, m.run);
        let up = air * mix(-bounce, gather + 0.43, m.run);
        let breathing = sin(t * 2.67) * 0.016 + sin(t * 5.34 - 0.57) * 0.004;
        let sway = sin(phi - 0.58) * gait * (1.0 - m.run) * 0.046;
        let tap = m.lift();
        let slap = m.impact();
        let spring = m.recoil();
        let reach = m.reach();
        let brace = m.brake;
        let twist = m.bend;
        let lean = 0.178 * m.bank * smooth(0.08, 0.54, gait);
        let stretch = (0.080 + 0.066 * m.stretch) * gather * go;
        let front_yaw = twist * 0.278 - m.paw * tap * 0.095;
        let rear_yaw = twist * -0.72;
        let pivot = 0.074 * tap - 0.290 * reach + 0.067 * brace;
        let weight_shift = m.paw * (-0.102 * tap - 0.063 * slap);
        let fore_z = up + breathing - 0.138 * slap + 0.078 * spring + 0.076 * tap - 0.143 * brace
            + 0.297 * sit;
        let aft_z = up * 0.78 + 0.037 * sin(phi + 0.27) * gait + 0.052 * brace - 0.471 * sit;
        let front = vec3(
            0.962 + stretch - pivot - 0.245 * sit,
            twist * 0.127 + sway + weight_shift,
            0.865 + fore_z,
        );
        let rear = vec3(
            -0.963 - stretch + 0.725 * sit - 0.047 * brace,
            twist * 0.35 - sway * 0.63,
            0.865 + aft_z,
        );
        let mid = mix(rear, front, 0.5)
            + vec3(
                0.0,
                -0.158 * twist,
                0.046 * (1.0 - gather) * go + breathing * 0.48 - 0.083 * sit,
            );
        let front_basis = rz(front_yaw) * ry(0.08 * brace + 0.076 * slap - 0.652 * sit) * rx(-lean);
        let rear_basis = rz(rear_yaw) * ry(-0.105 * sit + 0.08 * go * gather) * rx(-0.49 * lean);
        let chest = transform(vec3(0.962, 0.0, 0.865), front, front_basis);
        let hips = transform(
            vec3(-0.963, 0.0, 0.865),
            rear,
            rear_basis * scale(1.0, 1.0 + 0.075 * sit, 1.0 - 0.20 * sit),
        );
        self.bones[4] = chest;
        self.bones[2] = hips;
        let spine_slope = atan2(front.z - rear.z, front.x - rear.x);
        let length = V3::distance(front, rear) / 1.925;
        let mid_rotation = rz(twist * -0.15) * ry(-spine_slope) * rx(-0.7 * lean);
        let waist_scale = scale(
            length,
            1.0 - 0.28 * stretch,
            1.0 - 0.14 * sit - 0.34 * stretch,
        );
        self.bones[1] = transform(vec3(0.0, 0.0, 0.865), mid, mid_rotation * waist_scale);
        let rib_center = mix(mid, front, 0.5) + vec3(0.0, -0.036 * twist, 0.013 * breathing);
        self.bones[3] = transform(
            vec3(0.481, 0.0, 0.865),
            rib_center,
            rz(0.115 * twist) * ry(-spine_slope * 1.22) * rx(-lean) * waist_scale,
        );
        let neck_pivot = joints[5].a;
        let neck_base = chest.transform_point3(neck_pivot);
        let nod = 0.059 * go * sin(phi + 0.67) + 0.033 * gait * bounce;
        let neck_yaw = front_yaw + m.look * 0.47;
        let neck_pitch = nod + 0.14 * slap + 0.107 * brace - 0.051 * tap - 0.772 * sit;
        let neck_basis = rz(neck_yaw) * ry(neck_pitch) * rx(-0.91 * lean);
        let neck = transform(
            neck_pivot,
            neck_base,
            neck_basis * scale(1.0, 1.0, 1.0 + 0.38 * sit),
        );
        self.bones[5] = neck;
        let tag = joints[9].a;
        self.bones[9] = transform(
            tag,
            neck.transform_point3(tag),
            neck_basis * ry(-0.16 * gait * sin(phi) - 0.40 * m.ears + 0.28 * sit),
        );
        let quiet = 1.0 - smooth(0.03, 0.45, gait);
        let curiosity = quiet * (0.046 * sin(t * 1.76) + 0.12 * hump(2.9, 3.66, 4.5, t % 8.1));
        let interest = 0.055 * sin(t * 1.88) - 0.11 * cos(m.yaw) * sit;
        let head_yaw =
            m.look + twist * 0.127 + quiet * interest - m.paw * (0.257 * tap + 0.316 * reach);
        let head_pitch = 0.101 + 0.048 * quiet * sin(t * 2.45) + nod + 0.152 * slap + 0.113 * brace
            - 0.143 * tap
            - 0.084 * spring
            + 0.071 * sit;
        let roll = curiosity - 0.73 * lean + 0.12 * tap * m.paw;
        let nudge = vec3(
            0.065 * go + 0.020 * m.alert + 0.017 * slap,
            0.0,
            breathing * 1.27 + 0.052 * spring + 0.030 * go * sin(phi - 0.5),
        );
        let anchor = joints[6].a;
        let head_pos = neck.transform_point3(anchor) + nudge;
        let head_space = rz(head_yaw) * ry(head_pitch) * rx(roll);
        let head = transform(anchor, head_pos, head_space * scale(1.06, 1.06, 1.06));
        self.bones[6] = head;
        let pant = sat(0.12 + gait * 0.52 + 0.39 * go + 0.19 * sit + 0.13 * sin(t * 4.62));
        let jaw = head * around(joints[7].a, ry(0.146 * pant));
        self.bones[7] = jaw;
        let lick = joints[8].a;
        let out = 0.27 + 0.73 * smooth(0.12, 0.68, pant);
        self.bones[8] = jaw
            * around(
                lick,
                ry(0.123 * sin(t * 8.0) * pant - 0.15 * (1.0 - out))
                    * scale(0.69 + 0.31 * out, 0.71 + 0.29 * out, out),
            );
        for (ear, s) in [(16, 1.), (28, -1.)] {
            let (tip, lid, eye, brow) = (ear + 1, ear + 2, ear + 3, ear + 4);
            let blink = max(m.blink(), slap * 0.41);
            let blink_basis = scale(1.0, 1.0, 1.0 - 0.927 * blink);
            let focus = vec3(-0.009 * m.look * s, 0.026 * m.look, -0.011 * m.alert);
            self.bones[lid] = head * around(joints[lid].a, blink_basis);
            self.bones[eye] = self.bones[lid] * shift(focus);
            self.bones[brow] = head
                * shift(vec3(
                    0.0,
                    0.0,
                    0.028 * m.alert - 0.048 * blink
                        + 0.027 * tap * s * m.paw
                        + 0.011 * sin(2.1 * t + s),
                ));
            let flap =
                gait * (0.085 + 0.146 * m.run) * mix(sin(2.0 * phi - 0.93), sin(phi - 0.93), m.run);
            let stream = 0.31 * gait + 0.34 * go + 0.20 * m.stretch - 0.41 * m.ears;
            let ear_swing = stream + flap + 0.159 * tap - 0.245 * slap + 0.093 * spring;
            let flare = 0.024 + 0.105 * go + 0.063 * abs(flap) + 0.185 * slap;

            let ear_turn = rz(-0.205 * m.look - 0.053 * twist)
                * rx(s * flare - 0.115 * m.bank)
                * ry(ear_swing * 0.56);
            self.bones[ear] = head * around(joints[ear].a, ear_turn);
            let trail = ear_swing * 0.57
                + 0.109 * gait * sin(phi - 2.03)
                + 0.046 * sin(t * 3.09 + s)
                + 0.218 * spring;
            self.bones[tip] = self.bones[ear]
                * around(
                    joints[tip].a,
                    rz(-0.136 * twist) * rx(s * flare * 0.57 - 0.147 * m.bank) * ry(trail),
                );
        }
        self.tail(joints, m, hips);
        let stable = lock && m.clock >= self.last_clock && m.clock - self.last_clock < 0.18;
        for i in 0..4 {
            self.leg(
                joints,
                i,
                m,
                if i < 2 { chest } else { hips },
                if i < 2 { front_yaw } else { rear_yaw },
                stable,
            );
        }
        self.last_clock = m.clock;
        &self.bones
    }

    fn tail(&mut self, joints: &[Joint], m: Motion, hips: M4) {
        let t = m.clock;
        let mut previous = hips;
        for i in 0..6 {
            let id = 10 + i;
            let j = &joints[id];
            let k = i as f32;
            let p = previous.transform_point3(j.a);
            let basis = j.b - j.a;
            let lift = atan2(basis.z, -basis.x);
            let wag =
                sin(t * 6.25 - k * 0.39) * 0.21 + (sin(t * 13.5 - k * 0.43) * 0.54 + 0.19) * m.wag;
            let yaw =
                -m.bend * (0.92 + k * 0.094) + wag * (0.47 + 0.21 * k) + m.sit * (0.22 + 0.15 * k);
            let rest = clamp((0.122 - p.z) / max(0.10, V3::length(basis)), -0.78, 0.12);
            let mut a = lift
                + 0.132 * sin(t * 3.15 - k * 0.39)
                + 0.12 * m.travel * sin(m.phase * TAU - k * 0.4);
            a -= (0.07 + k * 0.184) * m.run * m.travel;
            a += (m.brake * 0.47 - m.impact() * 0.26) * (1.0 - k * 0.09);
            a = mix(a, asin(rest) + 0.048 * sin(t * 2.87 + k), m.sit);

            let matrix = transform(j.a, p, rz(yaw) * ry(a - lift));
            self.bones[id] = matrix;
            previous = matrix;
        }
    }

    fn leg(&mut self, joints: &[Joint], i: usize, m: Motion, frame: M4, yaw: f32, stable: bool) {
        let front = i < 2;
        let left = i % 2 == 0;
        let sign = if left { 1.0 } else { -1.0 };
        let upper = if left { 21 } else { 33 } + if front { 0 } else { 3 };
        let lower = upper + 1;
        let ankle = upper + 2;
        let paw = if front { ankle } else { ankle + 1 };
        let a = joints[upper].a;
        let b = joints[lower].a;
        let c = joints[paw].a;
        let joint = frame.transform_point3(a);
        let walk = [0.0, 0.5, 0.23, 0.73];
        let trot = [0.0, 0.5, 0.5, 1.0];
        let run = [0.0, 0.072, 0.414, 1.296];
        let offset = mix(mix(walk[i], trot[i], m.trot), run[i], m.run);
        let phase = (m.phase + offset) % 1.0;
        let duty = min(
            mix(mix(0.632, 0.476, m.trot), 0.294 - 0.097 * m.stretch, m.run),
            1.13 / max(0.1, m.stride),
        );
        let swing = sat((phase - duty) / (1.0 - duty));
        let weight = m.travel * (1.0 - m.sit);
        let lift = sin(swing * PI) * weight;
        let range = min(0.59, m.stride * duty * 0.5) * weight;
        let stance = 1.0 - 2.0 * min(1.0, phase / duty);
        let drive = if phase < duty {
            stance
        } else {
            -cos(swing * PI) - 0.26 * sin(TAU * swing)
        };
        let mut travel = drive * range;
        travel += (-0.30 * sin(TAU * swing)) * m.run * weight;
        let reach_phase = cos((m.phase + 0.013) * TAU) * m.run * weight;
        travel += (if front { 0.366 } else { -0.341 }) * reach_phase;
        travel += (if front { 0.232 } else { -0.131 }) * m.brake;
        let pivot_step = sat(abs(m.bank) * 2.1);
        let z = lift * (0.154 + 0.102 * m.trot + 0.047 * m.run + 0.052 * pivot_step);
        let splay = sign * (0.019 * lift + 0.064 * m.brake + 0.027 * pivot_step);
        let direction = unit(yaw);
        let rest_xy = vec2(c.x, c.y);
        let base = joint.truncate() + rotate(vec2(c.x - a.x, splay), yaw);
        let mut foot = (mix(rest_xy, base, 0.97) + direction * travel).extend(c.z + z);
        let mut tilt = lift
            * (0.25 * cos(swing * PI) + 0.12 + 0.33 * m.run * (if front { -1.0 } else { 1.0 }));
        let mut swivel = yaw * 0.91 + sign * (0.035 + 0.035 * lift);
        let active_tap = front && m.paw == sign && m.tap_time < 0.342;
        if front {
            foot = mix(foot, vec3(0.923, sign * 0.278, c.z), m.sit);
            if active_tap {
                let raise = m.lift();
                let torsion = m.reach();
                let extension_x = clamp(m.target.x - 0.119, 1.38, 2.005);
                let extension_y = clamp(m.target.y * 0.53 + sign * 0.043, -0.56, 0.56);
                let focus = mix(foot, vec3(1.270, sign * 1.103, 1.035), raise);
                foot = mix(
                    focus,
                    vec3(extension_x, extension_y, c.z + 0.041 * m.recoil()),
                    torsion,
                );
                foot.z = max(c.z, foot.z + 0.083 * m.recoil());
                tilt = mix(tilt, -0.503, raise) * (1.0 - torsion);
                swivel += sign * 0.445 * raise - sign * 0.269 * torsion;
            } else if m.tap_time < 0.31 {
                foot.x += 0.15 * m.reach();
                foot.y += sign * 0.038 * m.lift();
            }
        } else {
            let seated = vec3(0.232, sign * 0.428, c.z);
            foot = mix(foot, seated, m.sit);
            swivel += sign * m.sit * 0.35;
            tilt *= 1.0 - m.sit;
        }
        let contact =
            phase < duty && weight > 0.18 && m.sit < 0.06 && !active_tap && m.tap_time > 0.32;
        let world = m.origin + rotate(foot.truncate(), m.yaw);
        let last = self.feet[i];
        if stable && contact && last.planted {
            let goal = rotate(last.world - m.origin, -m.yaw);
            let error = base.distance(goal);
            let cap = mix(0.942, 0.673, smooth(0.19, 0.95, abs(m.bank)));
            let adapt = smooth(cap, cap * 1.25, error);
            let held = mix(goal, foot.truncate(), adapt);
            foot.x = held.x;
            foot.y = held.y;
        }
        let w = m.origin + rotate(foot.truncate(), m.yaw);
        self.feet[i] = Contact {
            planted: contact,
            world: if contact { w } else { world },
            error: if stable && contact && last.planted {
                last.world.distance(w)
            } else {
                0.
            },
            lift: foot.z - c.z,
        };
        debug_assert!(self.feet[i].error.is_finite() && self.feet[i].lift.is_finite());
        let plane = direction.extend(0.);
        let pole = plane * (if front { -1.0 } else { 1.0 }) + vec3(0.0, sign * 0.116, 0.0);
        let land = rz(swivel) * ry(tilt);
        self.bones[paw] = transform(c, foot, land);
        let mut end = foot;
        let mut d = c;
        if !front {
            d = joints[ankle].a;
            let hock_vector = rotate(vec2(-0.065 - 0.071 * m.sit - 0.056 * lift, 0.0), yaw)
                .extend(0.138 - 0.081 * m.sit - 0.042 * lift);
            end = foot + hock_vector;
            self.bones[ankle] = align_segment(d, c, end, foot);
        }
        let link = end - joint;
        let h = max(V3::length(link), 0.0001);
        let axis = link / h;
        let length1 = V3::distance(a, b);
        let length2 = V3::distance(b, d);
        let factor = max(1.0, h / ((length1 + length2) * 0.987));
        let l1 = length1 * factor;
        let l2 = length2 * factor;
        let along = clamp((h * h + l1 * l1 - l2 * l2) / (2.0 * h), -l1, l1);
        let away = sqrt(max(0.0, l1 * l1 - along * along));
        let mut bend = pole - axis * V3::dot(pole, axis);
        if V3::length_squared(bend) < 0.001 {
            bend = vec3(0.0, sign, 0.0)
        }
        let mut knee = joint + axis * along + V3::normalize(bend) * away;
        if !front {
            knee = mix(knee, vec3(0.200, sign * 0.391, 0.434), m.sit);
        }
        let base_rotation = rz(yaw);
        let fit = |r: V3, s: V3, t: V3, u: V3| {
            let aligned = base_rotation.transform_vector3(s - r);
            align_segment(V3::ZERO, aligned, t, u) * base_rotation * shift(-r)
        };
        self.bones[upper] = fit(a, b, joint, knee);
        self.bones[lower] = fit(b, d, knee, end);
    }
}

#[derive(Default)]
pub struct BipedChibi {
    feet: [Contact; 2],
    last: f32,
    spring: [f32; 8],
    velocity: [f32; 8],
}
impl BipedChibi {
    pub fn solve(&mut self, j: &[Joint], m: Motion, lock: bool) -> [M4; 28] {
        let mut b = [M4::IDENTITY; 28];
        let t = m.clock;
        let dt = t - self.last;
        self.last = t;
        let stable = lock && dt > 0. && dt < 0.18;
        let phase = m.phase * TAU;
        let g = m.travel * (1. - m.sit);
        let hop = g * (0.023 + 0.054 * m.run) * (1. - cos(phase * 2.));
        let sway = m.bank * 0.17 + 0.035 * sin(t * 2.) + m.crash * 0.29 * sin(t * 14.);
        let lean = g * (0.1 + 0.14 * m.run) - 0.34 * m.brake + 0.29 * m.reach() - 0.14 * m.lift();
        let pelvis = vec3(
            -0.10 * m.sit,
            0.03 * g * sin(phase),
            0.68 + hop - 0.49 * m.sit - 0.095 * m.impact() - 0.055 * m.brake,
        );
        b[1] = transform(j[1].a, pelvis, rz(-0.22 * m.bend));
        b[2] = b[1]
            * around(
                j[1].a,
                ry(lean) * rx(-sway) * scale(1., 1., 1. + 0.018 * sin(t * 2.67)),
            );
        b[3] = b[2]
            * around(
                j[2].a,
                rz(m.bend * 0.52 - 0.15 * g * cos(phase) - 0.21 * m.paw * m.reach()),
            );
        b[4] = b[3] * around(j[4].a, ry(-0.55 * lean));
        b[5] = b[4]
            * around(
                j[5].a,
                rz(m.look)
                    * rx(sway * 0.46 + m.crash * 0.23 * cos(t * 11.))
                    * ry(0.05 * sin(t * 2.) + 0.16 * m.impact()),
            );
        for (k, i) in [6, 7, 8, 9, 12, 13, 14, 15].into_iter().enumerate() {
            let lag = k as f32 * 0.43;
            let target = 0.08 * sin(3. * t - lag)
                + g * (0.17 * sin(phase - lag) + 0.16 * m.run)
                + m.ears * 0.28
                - 0.3 * m.impact()
                + 0.23 * m.recoil()
                + m.crash * 0.2 * sin(t * 16. - lag);
            if stable {
                let n = (dt * 120.).ceil() as usize;
                let h = dt / n as f32;
                for _ in 0..n {
                    self.velocity[k] +=
                        h * ((target - self.spring[k]) * 310. - self.velocity[k] * 18.);
                    self.spring[k] += h * self.velocity[k];
                }
            } else {
                self.spring[k] = target;
                self.velocity[k] = 0.
            }
            let v = self.spring[k];
            let r = match i {
                6 => ry(-v) * rx(sway),
                8 | 9 => rx(if i == 8 { v } else { -v }),
                13..=15 => rz(0.18 * sin(t * 6. - lag) * m.wag + v * 0.55) * ry(v * 0.35),
                _ => ry(v),
            };
            b[i] = b[j[i].parent as usize] * around(j[i].a, r);
        }
        for side in 0..2 {
            let s = 1. - 2. * side as f32;
            let a = 16 + side * 3;
            let l = a + 6;
            b[10 + side] = b[5] * around(j[10 + side].a, scale(1., 1., 1. - 0.94 * m.blink()));
            let p = (m.phase + 0.5 * side as f32) % 1.;
            let duty = (0.6 - 0.1 * m.trot - 0.18 * m.run).min(0.51 / m.stride.max(0.1));
            let u = sat((p - duty) / (1. - duty));
            let stride = if p < duty {
                1. - 2. * p / duty
            } else {
                -cos(PI * u)
            };
            let mut foot = j[l + 2].a
                + vec3(
                    0.5 * m.stride * duty * stride * g + 0.21 * m.brake + 0.48 * m.sit,
                    s * 0.065 * (m.brake + m.sit),
                    sin(PI * u) * g * (0.115 + 0.12 * m.run),
                );
            let planted = p < duty && g > 0.18 && m.sit < 0.06;
            let last = self.feet[side];
            if planted && stable && last.planted {
                let goal = rotate(last.world - m.origin, -m.yaw);
                foot = mix(goal.extend(foot.z), foot, smooth(0.36, 0.53, goal.length()));
            }
            self.feet[side] = Contact {
                planted,
                world: m.origin + rotate(foot.truncate(), m.yaw),
                ..Default::default()
            };
            let hip = b[1].transform_point3(j[l].a);
            let d = foot - hip;
            let axis = d.normalize_or_zero();
            let pole = (V3::X - axis * axis.x).normalize_or_zero();
            let knee = hip
                + d * 0.53
                + pole
                    * (0.29f32.powi(2) - d.length_squared() * 0.25)
                        .max(0.001)
                        .sqrt();
            b[l] = align_segment(j[l].a, j[l + 1].a, hip, knee);
            b[l + 1] = align_segment(j[l + 1].a, j[l + 2].a, knee, foot);
            b[l + 2] = transform(j[l + 2].a, foot, ry(-0.2 * m.brake - 0.22 * m.sit));
            let hit = if m.paw == s { 1. } else { 0. };
            let swing = g * (0.5 + 0.48 * m.run) * cos(p * TAU);
            let wind = hit * m.lift();
            let strike = hit * m.reach();
            b[a] = b[3]
                * around(
                    j[a].a,
                    rx(s * (0.13 + 0.94 * m.brake + 0.51 * wind + 0.28 * m.crash))
                        * ry(swing - 1.21 * wind - 0.86 * strike - 0.33 * m.sit),
                );
            b[a + 1] = b[a]
                * around(
                    j[a + 1].a,
                    ry(-0.49 * g - 0.82 * wind + 0.54 * strike - 0.52 * hit * m.recoil()),
                );
            b[a + 2] = b[a + 1] * around(j[a + 2].a, ry(0.53 * strike));
        }
        b
    }
}

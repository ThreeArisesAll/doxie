use crate::math::f32_ops::*;
use crate::math::*;
pub const CONTACT: f32 = 0.147;
#[derive(Default, PartialEq, Eq, Debug, Clone, Copy)]
pub enum Gait {
    #[default]
    Idle,
    Walk,
    Trot,
    Run,
}
#[derive(PartialEq, Eq, Debug, Clone, Copy)]
pub enum ChaseCue {
    Tap(bool),
    Bark,
    Crash,
}
#[derive(Default, Clone, Copy)]
pub struct Motion {
    pub gait: Gait,
    pub origin: V2,
    pub target: V2,
    pub clock: f32,
    pub phase: f32,
    pub stride: f32,
    pub travel: f32,
    pub trot: f32,
    pub run: f32,
    pub stretch: f32,
    pub brake: f32,
    pub sit: f32,
    pub bend: f32,
    pub look: f32,
    pub bank: f32,
    pub ears: f32,
    pub wag: f32,
    pub alert: f32,
    pub tap_time: f32,
    pub paw: f32,
    pub yaw: f32,
    pub crash: f32,
}
impl Motion {
    pub fn new() -> Self {
        Self {
            paw: 1.,
            tap_time: 1.,
            target: vec2(1.96, 0.),
            ..Default::default()
        }
    }

    pub fn action(self) -> Action {
        if self.crash > 0.05 {
            Crash
        } else if self.tap_time < 0.32 {
            if self.paw > 0. {
                TapL
            } else {
                TapR
            }
        } else if self.sit > 0.35 {
            Sit
        } else if self.brake > 0.32 {
            Brake
        } else if self.bend.abs() > 0.4 {
            Turn
        } else {
            match self.gait {
                Gait::Idle => Idle,
                Gait::Walk => Walk,
                Gait::Trot => Trot,
                Gait::Run => Run,
            }
        }
    }
    pub fn blink(self) -> f32 {
        let t = self.clock % 13.8;
        hump(2.40, 2.466, 2.56, t)
            .max(hump(5.9, 5.97, 6.105, t))
            .max(hump(6.15, 6.21, 6.335, t))
            .max(hump(10.85, 10.917, 11.036, t))
    }
    pub fn lift(self) -> f32 {
        hump(-0.012, 0.102, 0.164, self.tap_time)
    }
    pub fn impact(self) -> f32 {
        hump(0.119, 0.164, 0.231, self.tap_time)
    }
    pub fn recoil(self) -> f32 {
        hump(0.176, 0.235, 0.343, self.tap_time)
    }
    pub fn reach(self) -> f32 {
        smooth(0.095, 0.163, self.tap_time) * smooth(0.315, 0.19, self.tap_time)
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    Idle,
    Walk,
    Trot,
    Run,
    Turn,
    Brake,
    Sit,
    TapL,
    TapR,
    Crash,
}
use Action::*;
pub const ACTIONS: [Action; 10] = [Idle, Walk, Trot, Run, Turn, Brake, Sit, TapL, TapR, Crash];
impl Action {
    pub fn duration(self) -> f32 {
        [204., 32., 19., 14., 84., 46., 102., 26., 26., 144.][self as usize]
    }
    pub fn sample(self, u: f32) -> Motion {
        let t = u * self.duration() / 60.;
        let mut m = Motion {
            clock: t,
            phase: u % 1.,
            wag: 0.33,
            ..Motion::new()
        };
        match self {
            Idle => {}
            Walk | Trot | Run => {
                m.travel = 1.;
                m.stride = [0., 1.027, 1.58, 3.51][self as usize];
                m.gait = [Gait::Idle, Gait::Walk, Gait::Trot, Gait::Run][self as usize];
                if self != Walk {
                    m.trot = 1.
                }
                if self == Run {
                    m.run = 1.;
                    m.stretch = 0.93;
                    m.wag = 0.61
                }
            }
            Turn => {
                m.travel = 0.99;
                m.trot = 0.82;
                m.stride = 1.49;
                m.phase = (u * 4.) % 1.;
                m.bend = 0.87 * (TAU * u).sin();
                m.look = 0.64 * (TAU * u + 0.24).sin();
                m.bank = m.bend;
                m.yaw = 1.7 * (u * PI).sin();
                m.gait = Gait::Trot
            }
            Brake => {
                m.travel = smooth(0.68, 0.17, u);
                m.stride = 2.87 * m.travel;
                m.trot = 1.;
                m.run = smooth(0.49, 0.09, u);
                m.phase = ((1. - (1. - sat(u * 1.43)).powi(2)) * 1.99) % 1.;
                m.brake = hump(0.045, 0.37, 0.84, u);
                m.ears = m.brake - 0.25 * hump(0.48, 0.77, 1., u)
            }
            Sit => {
                m.sit = smooth(0.08, 0.42, u);
                m.wag = 0.21
            }
            TapL | TapR => {
                m.tap_time = t;
                m.paw = if self == TapL { 1. } else { -1. };
                m.alert = exp(-t * 4.1);
                m.wag = 0.73
            }
            Crash => m.crash = overload(t),
        }
        m
    }
}
#[derive(Clone, Copy, Debug)]
pub struct Stage {
    pub low: V2,
    pub high: V2,
}
impl Stage {
    pub fn rect(x: f32, y: f32, w: f32, h: f32) -> Self {
        let low = vec2(x, y);
        Self {
            low,
            high: low + vec2(w, h),
        }
    }
    pub fn contains(&self, p: V2) -> bool {
        p.cmpge(self.low).all() && p.cmplt(self.high).all()
    }
    pub fn inset(&self, p: V2, r: f32, f: V2) -> V2 {
        let x = r * (0.924 + 1.966 * f.x.abs());
        vec2(
            clamp(p.x, self.low.x + x, self.high.x - x),
            clamp(
                p.y,
                self.low.y + r * (0.27 + 1.007 * f.y.abs()),
                self.high.y - r * (2.56 + 0.80 * f.y.abs()),
            ),
        )
    }
}
#[derive(Default)]
struct Sprint {
    fast: f32,
    slow: f32,
    cool: f32,
    barked: bool,
}
impl Sprint {
    fn update(&mut self, m: Motion, s: f32, v: f32, dt: f32) -> bool {
        self.cool = max(0., self.cool - dt);
        let run = m.gait == Gait::Run;
        self.slow = if run && s > 280. && v > 200. {
            0.
        } else {
            self.slow + dt
        };
        if self.slow >= 0.4 {
            self.barked = false
        }
        if self.barked || !run || m.run <= 0.55 || s < 460. || v < 380. {
            self.fast = 0.;
            return false;
        }
        self.fast += min(dt, 1. / 30.);
        if self.fast < 0.08 {
            return false;
        }
        self.barked = true;
        if self.cool > 0. {
            return false;
        }
        self.cool = 4.;
        true
    }
}
fn overload(t: f32) -> f32 {
    smooth(0., 0.14, t) * smooth(2.4, 1.95, t)
}
#[derive(Default)]
pub struct Chase {
    pub pose: Motion,
    pub cues: Vec<ChaseCue>,
    pub crash_easter_egg: bool,
    sprint: Sprint,
    ready: bool,
    previous: V2,
    last_fast: V2,
    time: f64,
    cool: f32,
    clicks: Vec<f64>,
    reversals: Vec<f64>,
    pub queued_paw: f32,
    pub pause_age: f32,
    pub size: f32,
    pub position: V2,
    pub stages: Vec<Stage>,
    pub filtered_mouse: V2,
    pub input_heading: f32,
    pub mouse_speed: f32,
    pub mouse_rest: f32,
    pub braking_side: f32,
    pub velocity: V2,
    pub pace: f32,
    pub response_scale: f32,
    pub sprint_scale: f32,
    pub sit_delay: f32,
    pub angular_speed: f32,
    pub hip_heading: f32,
    pub acceleration: V2,
    pub has_stepped: bool,
    pub ear_speed: f32,
    pub rest_time: f32,
    pub sit_progress: f32,
    pub energy: f32,
}
impl Chase {
    pub fn new() -> Self {
        Self {
            size: 21.,
            pace: 1.,
            response_scale: 1.,
            sprint_scale: 1.,
            sit_delay: 0.68,
            pose: Motion::new(),
            ..Default::default()
        }
    }
    pub fn center(&self) -> V2 {
        project(self.position)
    }
    pub fn resting(&self) -> bool {
        let m = self.pose;
        self.mouse_rest > 0.6
            && self.rest_time > 0.47
            && m.tap_time > 0.41
            && m.travel <= 0.012
            && abs(m.bend) <= 0.035
            && m.crash == 0.
    }
    pub fn sleeping(&self) -> bool {
        self.resting() && self.pose.sit > 0.99 && self.rest_time > 2.3
    }
    pub fn reset(&mut self, p: V2) {
        *self = Self {
            stages: std::mem::take(&mut self.stages),
            size: self.size,
            pace: self.pace,
            response_scale: self.response_scale,
            sprint_scale: self.sprint_scale,
            sit_delay: self.sit_delay,
            crash_easter_egg: self.crash_easter_egg,
            ready: true,
            previous: p,
            pause_age: 1.,
            ..Self::new()
        };
        let stage = self.stages.iter().find(|s| s.contains(p));
        self.braking_side = if stage.map_or(100000., |s| s.high.x) - p.x < self.size * 4.9 {
            1.
        } else {
            -1.
        };
        let f = unit(atan2(-0.68, self.braking_side * 0.766));
        let d = p - project(f * self.size * 2.02);
        self.position = unproject(stage.map_or(d, |s| s.inset(d, self.size, f)));
        let delta = unproject(p) - self.position;
        let a = atan2(delta.y, delta.x);
        self.pose.yaw = a;
        self.hip_heading = a;
        self.input_heading = a;
        self.pose.origin = self.position / self.size;
        self.pose.target = rotate(delta / self.size, -a)
    }
    fn extreme(&mut self, click: bool) {
        if !self.crash_easter_egg || self.cool > 0. {
            return;
        }
        let (list, window, count) = if click {
            (&mut self.clicks, 1.2, 8)
        } else {
            (&mut self.reversals, 1.1, 6)
        };
        list.retain(|&x| self.time - x <= window);
        list.push(self.time);
        if list.len() >= count {
            self.cool = 6.;
            self.cues.push(ChaseCue::Crash)
        }
    }
    pub fn tap(&mut self, left: bool) {
        self.extreme(true);
        let sign = if left { 1. } else { -1. };
        let m = &mut self.pose;
        if m.tap_time < 0.167 {
            self.queued_paw = sign;
            m.tap_time = max(0.088, m.tap_time)
        } else {
            self.queued_paw = 0.;
            m.tap_time = if m.tap_time < 0.34 { 0.035 } else { 0. };
            m.paw = sign
        }
        m.alert = 1.;
        self.energy = max(self.energy, 0.95);
        self.rest_time = 0.;
        self.pause_age = 0.
    }
    pub fn advance(&mut self, p: V2, dt: f32) {
        if !self.ready {
            self.reset(p);
            return;
        }
        let dt = dt.clamp(0.0005, 0.223);
        let from = self.previous;
        let input = (p - from) / dt;
        self.previous = p;
        let speed = input.length();
        self.time += dt as f64;
        if speed > 1400. {
            let d = input / speed;
            if d.dot(self.last_fast) < -0.8 {
                self.extreme(false)
            }
            self.last_fast = d
        }
        self.cool = max(0., self.cool - dt);
        self.pose.crash = overload(6. - self.cool);
        self.mouse_rest = if speed > 3.5 && from.distance_squared(p) > 0.0005 {
            0.
        } else {
            self.mouse_rest + dt
        };
        let mag = min(speed, 4500.);
        let coef = damp(if speed > self.mouse_speed { 24. } else { 14. }, dt);
        self.mouse_speed = mix(self.mouse_speed, mag, coef);
        self.filtered_mouse = mix(
            self.filtered_mouse,
            input * (mag / max(speed, 0.0001)),
            coef,
        );
        let n = (dt * 120.).ceil() as u32;
        for i in 1..=n {
            self.integrate(mix(from, p, i as f32 / n as f32), dt / n as f32)
        }
        if self.sprint.update(
            self.pose,
            project(self.velocity).length(),
            if self.mouse_rest < 0.05 {
                self.mouse_speed
            } else {
                0.
            },
            dt,
        ) {
            self.cues.push(ChaseCue::Bark)
        }
    }
    fn integrate(&mut self, cursor: V2, dt: f32) {
        let pose = &mut self.pose;
        pose.clock += dt;
        if pose.clock > 1380.0 {
            pose.clock -= 1380.0
        }
        if self.queued_paw != 0.0 && pose.tap_time >= 0.18 {
            pose.paw = self.queued_paw;
            self.queued_paw = 0.0;
            pose.tap_time = 0.031;
        }
        let before = pose.tap_time;
        pose.tap_time = min(
            1.,
            before + dt * if self.queued_paw == 0. { 1. } else { 1.6 },
        );
        if before < CONTACT && pose.tap_time >= CONTACT {
            self.cues.push(ChaseCue::Tap(pose.paw > 0.));
        }
        self.pause_age += dt;
        let ball = unproject(cursor);
        let relative = (ball - self.position) / self.size;
        let dist = V2::length(relative);
        let towards = if dist > 0.09 {
            relative / dist
        } else {
            unit(pose.yaw)
        };
        let stage = self.stages.iter().find(|s| s.contains(cursor));
        let mut forward = towards;
        let proximity = smooth(5.4, 1.8, dist);
        let heading = atan2(towards.y, towards.x);
        let intent = unproject(self.filtered_mouse);
        if V2::length_squared(intent) > 16.0 {
            let input_angle = atan2(intent.y, intent.x);
            let turn = wrapped(input_angle - self.input_heading);
            self.input_heading = wrapped(self.input_heading + turn * damp(6.9, dt));
        }
        let anticipation = smooth(5.0, 23.0, self.mouse_speed)
            * smooth(7.3, 2.0, dist)
            * smooth(0.19, 0.012, self.mouse_rest);
        let lead = clamp(wrapped(self.input_heading - heading), -1.06, 1.06);
        forward = rotate(forward, lead * 0.63 * anticipation);
        if self.mouse_rest < 0.065 {
            if abs(towards.x) > 0.065 {
                self.braking_side = if towards.x > 0.0 { 1.0 } else { -1.0 }
            };
            if let Some(stage) = stage {
                if stage.high.x - cursor.x < self.size * 4.6 {
                    self.braking_side = 1.0
                }
                if cursor.x - stage.low.x < self.size * 4.6 {
                    self.braking_side = -1.0
                }
            }
        } else if towards.y > 0.33 {
            let settle = smooth(0.065, 0.315, self.mouse_rest) * smooth(10.0, 3.8, dist);
            let desired = if self.braking_side > 0.0 {
                0.333
            } else {
                PI - 0.333
            };
            let residual = wrapped(desired - atan2(forward.y, forward.x));
            forward = rotate(forward, residual * settle);
        }
        if let Some(bounds) = stage.filter(|_| proximity > 0.) {
            let origin = cursor - project(forward * 2.0 * self.size);
            let safe = bounds.inset(origin, self.size, forward);
            let shifted = unproject(cursor - safe) / self.size;
            if V2::length_squared(shifted) > 0.025 {
                let bias = sat(V2::length(origin - safe) / (self.size * 0.84)) * proximity;
                let blend = mix(forward, V2::normalize(shifted), bias);
                if V2::length_squared(blend) > 0.02 {
                    forward = V2::normalize(blend)
                }
            }
        }
        let back = smooth(0.61, 0.985, forward.y);
        let nose = 2.00 + 0.155 * abs(forward.y) + 0.24 * smooth(0.10, 0.66, forward.y);
        let stand_off = nose + 3.98 * back;
        let mut goal = ball - forward * (self.size * stand_off);
        if let Some(bounds) = stage {
            let point = project(goal);
            let near_edge = V2::length(bounds.inset(point, self.size, forward) - point);
            if near_edge > 0.01 {
                let other = self
                    .stages
                    .iter()
                    .any(|s| !s.contains(cursor) && s.contains(point));
                if !other {
                    goal = unproject(bounds.inset(point, self.size, forward))
                }
            }
        }
        let delta = goal - self.position;
        let gap = V2::length(delta);
        let dog_speed = V2::length(project(self.velocity));
        let difference = wrapped(atan2(towards.y, towards.x) - pose.yaw);
        let demand = abs(difference);
        let steer_speed = mix(
            9.8,
            18.5,
            smooth(60.0, 650.0, max(dog_speed, self.mouse_speed)),
        );
        let target_omega = clamp(difference * 16.0, -steer_speed, steer_speed);
        self.angular_speed = mix(self.angular_speed, target_omega, damp(30.0, dt));
        let angle = self.angular_speed * dt;
        pose.yaw = wrapped(
            pose.yaw
                + if abs(angle) > demand && angle * difference > 0. {
                    difference
                } else {
                    angle
                },
        );
        self.hip_heading =
            wrapped(self.hip_heading + wrapped(pose.yaw - self.hip_heading) * damp(10.0, dt));
        let arc = clamp(wrapped(pose.yaw - self.hip_heading), -0.94, 0.94);
        pose.bend = mix(pose.bend, arc, damp(25.0, dt));
        pose.look = mix(
            pose.look,
            clamp(0.7 * difference + 0.32 * arc, -0.83, 0.83),
            damp(32.0, dt),
        );
        pose.bank = mix(
            pose.bank,
            clamp(self.angular_speed * 0.095, -1.0, 1.0),
            damp(13.0, dt),
        );
        let error = project(delta);
        let screen_gap = V2::length(error);
        let ahead = V2::dot(self.filtered_mouse, project(forward))
            / max(V2::length(project(forward)), 0.01);
        let carry = max(0.0, ahead) * 0.46 * smooth(0.1, 7.0, screen_gap);
        let eff_pace = self.pace * mix(self.response_scale, self.sprint_scale, pose.run);
        let gain = eff_pace * (13.8 + 4.1 * smooth(40.0, 410.0, screen_gap));
        let speed_limit = eff_pace * (690.0 + screen_gap * 6.0);
        let steering = mix(1.0, 0.34, smooth(0.55, 2.7, demand));
        let desired_speed = min(speed_limit, screen_gap * gain + carry) * steering;
        let mut desired = delta * (desired_speed / max(0.06, screen_gap));
        if gap < 0.17 && self.mouse_rest > 0.08 {
            desired = V2::ZERO
        }
        let accel = if desired_speed < dog_speed {
            29.0
        } else {
            19.0
        };
        let max_accel = eff_pace * (13400.0 + screen_gap * 173.0);
        let mut impulse = (desired - self.velocity) * damp(accel, dt);
        impulse *= min(1.0, max_accel * dt / max(0.001, V2::length(impulse)));
        self.acceleration = mix(self.acceleration, impulse / dt, damp(19.0, dt));
        self.velocity += impulse;
        if self.mouse_rest > 0.04 && gap < 0.43 && V2::length(self.velocity) < 10.0 {
            self.velocity = V2::ZERO;
            self.position = goal;
        } else {
            self.position += self.velocity * dt;
        }
        let real_speed = V2::length(project(self.velocity));
        let span = V2::length(self.velocity) / self.size;
        let effort = real_speed * 0.77 + self.mouse_speed * 0.23 + min(90.0, screen_gap * 0.8);
        let edge = smooth(5.0, 32.0, real_speed);
        let turning = min(70.0, abs(self.angular_speed) * 9.0);
        let drive = max(effort, turning);
        match pose.gait {
            Gait::Idle => {
                if drive > 6.0 {
                    pose.gait = Gait::Walk
                }
            }
            Gait::Walk => {
                if drive < 2.5 {
                    pose.gait = Gait::Idle
                } else if drive > 75.0 {
                    pose.gait = Gait::Trot
                }
            }
            Gait::Trot => {
                if drive < 55.0 {
                    pose.gait = Gait::Walk
                } else if drive > 210.0 {
                    pose.gait = Gait::Run
                }
            }
            Gait::Run => {
                if drive < 163.0 {
                    pose.gait = Gait::Trot
                }
            }
        }
        let walking = pose.gait != Gait::Idle;
        let trotting = pose.gait == Gait::Trot || pose.gait == Gait::Run;
        let running = pose.gait == Gait::Run;
        let intensity = max(
            smooth(1.8, 19.0, real_speed),
            smooth(0.42, 4.1, abs(self.angular_speed)) * 0.77,
        );
        pose.travel = mix(
            pose.travel,
            if walking { intensity } else { 0. },
            damp(if walking { 26. } else { 15. }, dt),
        );
        pose.trot = mix(pose.trot, trotting as u8 as f32, damp(12., dt));
        pose.run = mix(pose.run, running as u8 as f32, damp(13., dt));
        pose.stretch = mix(pose.stretch, smooth(176.0, 630.0, drive), damp(10.0, dt));
        let stride_len = mix(mix(1.04, 1.69, pose.trot), 3.32, pose.run);
        let frequency = clamp(
            span / stride_len,
            1.36 + pose.trot * 0.84,
            4.15 + pose.run * 2.24,
        );
        let cycle = max(frequency, 2.55 * smooth(0.8, 6.0, abs(self.angular_speed)));
        if !walking {
            self.has_stepped = false
        }
        if walking && !self.has_stepped && pose.travel < 0.08 {
            pose.phase = 0.856;
            self.has_stepped = true;
        }
        pose.phase = (pose.phase + cycle * dt * sat(pose.travel * 3.8)) % 1.0;
        pose.stride = mix(pose.stride, min(23.5, span / cycle), damp(32.0, dt));
        let decel = sat(-V2::dot(project(self.acceleration), project(self.velocity))
            / max(real_speed, 1.0)
            / 3900.0);
        let brake = decel
            * smooth(38.0, 185.0, real_speed)
            * max(smooth(75.0, 0.0, screen_gap), smooth(0.5, 2.7, demand));
        pose.brake = mix(
            pose.brake,
            brake,
            damp(if brake > pose.brake { 29.0 } else { 8.4 }, dt),
        );
        let ear_goal = clamp(
            -V2::dot(project(self.acceleration), project(unit(pose.yaw))) / 4200.0,
            -1.0,
            1.0,
        ) * edge;
        self.ear_speed += ((ear_goal - pose.ears) * 286.0 - self.ear_speed * 19.0) * dt;
        pose.ears += self.ear_speed * dt;
        if self.mouse_rest > 0.085 && real_speed < 1.8 && demand < 0.08 && self.pause_age > 0.3 {
            self.rest_time += dt;
        } else {
            self.rest_time = 0.0;
        }
        if self.rest_time > self.sit_delay {
            self.sit_progress = min(1.0, self.sit_progress + dt / 0.47)
        }
        if self.mouse_rest < 0.07 || real_speed > 8.0 || self.pause_age < 0.24 {
            self.sit_progress = max(0.0, self.sit_progress - dt / 0.20)
        }
        pose.sit = smooth(0.0, 1.0, self.sit_progress);
        self.energy = mix(self.energy, max(0.10, pose.travel * 0.76), damp(2.4, dt));
        pose.wag = self.energy;
        pose.alert = max(
            pose.alert * exp(-5.6 * dt),
            smooth(40.0, 400.0, self.mouse_speed),
        );
        pose.origin = self.position / self.size;
        pose.target = rotate((ball - self.position) / self.size, -pose.yaw);
    }
}

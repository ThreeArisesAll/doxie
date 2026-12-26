use crate::{chase::*, math::*, overlay::Tile, skeleton::*};
fn biscuit() -> Model {
    Model::load(
        "../Resources/Doxie.json".as_ref(),
        "../Resources/Doxie.mesh".as_ref(),
    )
    .unwrap()
}
fn skin(v: &Vertex, b: &[M4]) -> V3 {
    (0..4)
        .filter(|&i| v.weights[i] > 0.)
        .map(|i| b[v.joints[i] as usize].transform_point3(v.point.truncate()) * v.weights[i])
        .sum()
}
#[test]
fn geometry() {
    let a = biscuit();
    let j = &a.meta.bones;
    assert!(j.iter().map(|x| x.name.as_str()).eq(DOG));
    assert_eq!(std::mem::size_of::<Vertex>(), 64);
    assert!(a
        .vertices
        .iter()
        .all(|v| (v.weights.element_sum() - 1.).abs() < 0.00001
            && v.joints.iter().all(|&i| (i as usize) < j.len())
            && (v.normal.truncate().length() - 1.).abs() < 0.003
            && v.point.w < a.meta.materials.len() as f32));
    assert!(a.indices.iter().all(|&i| (i as usize) < a.vertices.len()));
    let mut q = QuadrupedDoxie::default();
    for action in &ACTIONS[..9] {
        for n in 0..=30 {
            let b = q.solve(j, action.sample(n as f32 / 30.), false);
            for v in &a.vertices {
                let p = skin(v, b);
                assert!(
                    p.z > -0.075 && p.distance(V3::Z * 1.03) < 3.59,
                    "{action:?} {n} {p:?}"
                )
            }
        }
    }
}
#[test]
fn lines() {
    let a = biscuit();
    for speed in [20., 48., 89., 142., 252., 420., 720., 1100., 2000.] {
        let mut c = Chase::new();
        let mut q = QuadrupedDoxie::default();
        let p = vec2(100., 300.);
        c.reset(p);
        let (mut fast, mut first, mut finish, mut gait, mut prior) =
            (0., 0., 0., Gait::Idle, V2::ZERO);
        for n in 1..=420 {
            let dt = 1. / 60.;
            let t = n as f32 * dt;
            c.advance(p + V2::X * t.min(4.) * speed, dt);
            q.solve(&a.meta.bones, c.pose, true);
            if (90..=240).contains(&n) {
                fast += project(c.velocity).length();
                gait = c.pose.gait;
                assert!(q.feet.iter().all(|f| !f.planted || f.error < 0.011))
            }
            if n > 240 && first == 0. && prior.distance(c.center()) < 0.045 {
                first = t - 4.
            }
            if n > 240 && finish == 0. && c.pose.sit > 0.98 {
                finish = t - 4.
            }
            prior = c.center()
        }
        assert_eq!(
            gait,
            if speed < 60. {
                Gait::Walk
            } else if speed < 170. {
                Gait::Trot
            } else {
                Gait::Run
            }
        );
        assert!((fast / 151. - speed).abs() < speed * 0.09);
        assert!(c.sleeping() && first > 0. && first < 0.72 && finish > 0. && finish < 2.25)
    }
}
fn stages() -> [Stage; 3] {
    [
        Stage::rect(0., 0., 1728., 1117.),
        Stage::rect(-1920., -300., 1920., 1080.),
        Stage::rect(0., 1117., 1300., 840.),
    ]
}
#[test]
fn boundaries() {
    let a = biscuit();
    for k in [1, 3] {
        let screens = &stages()[..k];
        for (x, y) in [
            (0, 0),
            (1, 1116),
            (1727, 0),
            (1727, 1116),
            (783, 1116),
            (972, 1),
            (2, 573),
            (1727, 537),
            (700, 670),
            (-25, 300),
            (-1912, 440),
            (630, 1220),
        ] {
            let p = vec2(x as f32, y as f32);
            if !screens.iter().any(|s| s.contains(p)) {
                continue;
            }
            let mut c = Chase::new();
            c.stages = screens.to_vec();
            c.reset(vec2(570., 340.));
            for i in 0..=300 {
                c.advance(p, 1. / 60.);
                if i == 8 {
                    c.tap(true)
                }
            }
            assert!(c.sleeping() && screens.iter().any(|s| s.contains(c.center())));
            let mut rig = QuadrupedDoxie::default();
            let b = rig.solve(&a.meta.bones, c.pose, false);
            for v in &a.vertices {
                let r = rz(c.pose.yaw).transform_point3(skin(v, b));
                let q = c.center() + vec2(r.x, r.y * GROUND_Y + r.z * PITCH.cos()) * c.size;
                assert!(screens
                    .iter()
                    .any(|s| (s.low - q).max(q - s.high).max_element() < 0.5))
            }
        }
    }
}
#[test]
fn circle() {
    let mut c = Chase::new();
    c.stages = vec![stages()[0]];
    c.reset(vec2(485., 470.));
    let (mut yaw, mut spin, mut peak, mut bend) = (0., 0., 0f32, 0f32);
    for i in 1..=720 {
        c.advance(
            vec2(855., 485.) + unit(i as f32 / 60. * TAU / 4.) * 193.,
            1. / 60.,
        );
        if i > 240 {
            let d = wrapped(c.pose.yaw - yaw);
            spin += d;
            peak = peak.max(d.abs());
            bend = bend.max(c.pose.bend.abs())
        }
        yaw = c.pose.yaw
    }
    assert!((spin / TAU - 2.).abs() < 0.1 && peak < 0.35 && bend > 0.04)
}
#[test]
fn reversals() {
    let mut c = Chase::new();
    c.reset(V2::ZERO);
    let (mut hits, mut bend) = (0, 0f32);
    for n in 1i32..=660 {
        let x = if n <= 480 { (n % 120 - 60).abs() } else { 60 };
        if n < 448 && n % 3 == 0 {
            c.tap(n % 2 == 0);
            if c.pose.tap_time < 0.12 {
                hits += 1
            }
        }
        let yaw = c.pose.yaw;
        c.advance(vec2(500. + x as f32 * 5., 575.), 1. / 60.);
        bend = bend.max(c.pose.bend.abs());
        assert!(wrapped(c.pose.yaw - yaw).abs() < 0.4 && c.pose.origin.is_finite())
    }
    assert!(hits == 149 && c.sleeping() && bend > 0.60)
}
#[test]
fn seams() {
    let mut cases = 0;
    for size in [15., 21., 28., 37.] {
        for r in -150..=150 {
            let r = r as f32;
            for p in [
                vec2(r * 0.894 + 0.37, 530.4),
                vec2(528.708, 1117. + 0.91 * r),
            ] {
                for (s, d) in stages().into_iter().zip([2, 1, 2]) {
                    if let Some(t) = Tile::layout(s, p, size, 0.231) {
                        let n = (t.frame.high.x - t.frame.low.x) as u32 * d;
                        let v = t.camera.pixel(V3::ZERO, n, n) / d as f32;
                        assert!(
                            vec2(t.frame.low.x + v.x, t.frame.high.y - v.y).distance(p) < 0.001
                        );
                        cases += 1
                    }
                }
            }
        }
    }
    assert!(cases > 2500)
}
const FPS: [f32; 6] = [24., 30., 60., 90., 120., 144.];
#[test]
fn clocks() {
    let a = biscuit();
    let mut rig = QuadrupedDoxie::default();
    for hz in FPS {
        let mut c = Chase::new();
        c.reset(vec2(460., 450.));
        let (mut last, mut count) = (0., 0);
        let dt = 1. / hz;
        for i in 1..=(hz * 10.) as i32 {
            let t = i as f32 * dt;
            let u = t.min(7.);
            if i % (hz * 0.14) as i32 == 0 && t < 6. {
                c.tap(i % 2 == 0)
            }
            c.advance(
                vec2(
                    480. + 143. * (u * 3.1).cos(),
                    420. + 193. * (u * 2.19).sin(),
                ),
                dt,
            );
            if c.pose.impact() > 0.19 && last <= 0.19 {
                count += 1
            }
            last = c.pose.impact();
            assert!(rig
                .solve(&a.meta.bones, c.pose, true)
                .iter()
                .all(|x| x.is_finite()))
        }
        assert!(c.sleeping() && count > 20)
    }
}
#[test]
fn cues() {
    use ChaseCue::*;
    for hz in FPS {
        let mut c = Chase::new();
        let mut p = vec2(420., 260.);
        c.reset(p);
        let dt = 1. / hz;
        let mut first = 0.;
        macro_rules! go {
            ($t:expr,$v:expr) => {
                for i in 1..=($t * hz).round() as i32 {
                    p.x += dt * $v;
                    c.advance(p, dt);
                    if first == 0. && !c.cues.is_empty() {
                        first = i as f32 * dt
                    }
                }
            };
        }
        c.tap(true);
        go!(0.6, 0.);
        assert_eq!(c.cues, [Tap(true)]);
        assert!((CONTACT..CONTACT + dt + 0.001).contains(&first));
        c.tap(false);
        go!(0.05, 0.);
        c.tap(true);
        go!(0.7, 0.);
        assert_eq!(c.cues, [Tap(true), Tap(false), Tap(true)]);
        c.cues.clear();
        c.tap(false);
        c.reset(p);
        go!(2., 0.);
        p.x += 1480.;
        go!(1., 0.);
        assert!(c.cues.is_empty());
        for s in [40., 120., 260., 395.] {
            go!(1., s)
        }
        assert!(c.cues.is_empty());
        go!(7., 770.);
        assert_eq!(c.cues, [Bark]);
        go!(1., 0.);
        c.tap(false);
        go!(0.9, 820.);
        assert!(c.cues.contains(&Tap(false)) && c.cues.iter().filter(|&&x| x == Bark).count() == 2);
        go!(0.7, 0.);
        go!(0.8, 920.);
        assert_eq!(c.cues.len(), 3);
        go!(3., 0.);
        go!(0.8, 920.);
        assert_eq!(c.cues.len(), 4);
        assert_eq!(c.cues.last(), Some(&Bark))
    }
}
include!("extra.rs");

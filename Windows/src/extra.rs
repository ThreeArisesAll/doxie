use crate::{audio::wav, character::*, renderer::*};
#[test]
fn biped_bounds() {
    let j: Vec<Joint> = serde_json::from_str(include_str!("../fixtures/biped.json")).unwrap();
    assert!(j.iter().map(|x| x.name.as_str()).eq(BIPED));
    let mut rig = BipedChibi::default();
    for action in ACTIONS {
        for n in 0..=60 {
            let b = rig.solve(&j, action.sample(n as f32 / 60.), true);
            for (joint, r) in j.iter().zip(b) {
                assert!(r.is_finite());
                for p in [joint.a, joint.b] {
                    let q = r.transform_point3(p);
                    assert!(
                        q.z > -0.075 && q.distance(V3::Z * 1.15) < 3.59,
                        "{action:?} {} {q:?}",
                        joint.name
                    )
                }
            }
        }
    }
}
#[test]
fn extreme_inputs() {
    for clicks in [false, true] {
        let mut c = Chase::new();
        c.crash_easter_egg = true;
        c.reset(V2::ZERO);
        for n in 0..16 {
            if clicks {
                c.tap(true)
            }
            c.advance(
                if clicks || n % 2 == 1 {
                    V2::ZERO
                } else {
                    V2::X * 200.
                },
                0.08,
            );
            if n < 6 {
                assert_eq!(c.pose.crash, 0.)
            }
        }
        assert_eq!(c.cues.iter().filter(|&&x| x == ChaseCue::Crash).count(), 1);
        assert!(c.pose.crash > 0.9);
        for _ in 0..80 {
            c.advance(V2::ZERO, 0.08)
        }
        assert_eq!(c.pose.crash, 0.)
    }
}
#[test]
fn waves() {
    for name in ["PawLeft", "PawRight", "Woof", "WoofLight"] {
        let s = wav(&resources().join(format!("Sounds/{name}.wav"))).unwrap();
        let peak = s.iter().map(|x| x.abs()).fold(0f32, f32::max);
        assert!(
            peak > 0.15 && peak < 0.85 && s.iter().position(|x| x.abs() > 0.008).unwrap() < 1200
        );
        assert_eq!(s[0], 0.);
        assert_eq!(s.last(), Some(&0.))
    }
}
#[test]
fn packs_and_gpu() {
    use std::fs;
    let dir = std::path::PathBuf::from("target").join(format!("fixtures-{}", std::process::id()));
    let tmp = dir.join("sprite");
    fs::create_dir_all(&tmp).unwrap();
    let mut data = vec![0u8; 64 * 64 * 4];
    for y in 14..51 {
        for x in 16..48 {
            let i = (y * 64 + x) * 4;
            data[i..i + 4].copy_from_slice(&[210, 20, 50, 255])
        }
    }
    png(&tmp.join("atlas.png"), 64, 64, &data).unwrap();
    let mut value = serde_json::json!({"schema_version":1,"id":"sprite","group":"tests","group_label":{"en":"test","zh":"测试"},"group_order":1,"order":1,"name":{"en":"sprite","zh":"测试"},"kind":"anime2d","scale":1,"ground_anchor_y":0.9,"cursor_prop":{"kind":"badge"},"anime2d":{"atlas":"atlas.png","tile_width":64,"tile_height":64,"cols":1,"rows":1,"facing_default":"right","outline_width_scale":1,"states":{"idle":{"frames":[0],"fps":4,"loop":true}}}});
    fs::write(tmp.join("character.json"), value.to_string()).unwrap();
    let bad = dir.join("bad");
    fs::create_dir_all(&bad).unwrap();
    fs::write(bad.join("character.json"), "{}").unwrap();
    let tmp = dir.join("mesh");
    fs::create_dir_all(&tmp).unwrap();
    value["kind"] = "mesh3d".into();
    value["id"] = "mesh".into();
    value["anime2d"] = serde_json::Value::Null;
    value["mesh3d"] = serde_json::json!({"rig":"biped_chibi","mesh":"m.mesh","meta":"m.json","center_z":1.15,"radius_scale":1,"outline_width_scale":1,"tap_contact_bone_left":"Hand.L","tap_contact_bone_right":"Hand.R","tap_contact_offset":[0.22,0,0]});
    fs::write(tmp.join("character.json"), value.to_string()).unwrap();
    let bones: serde_json::Value =
        serde_json::from_str(include_str!("../fixtures/biped.json")).unwrap();
    fs::write(tmp.join("m.json"),serde_json::json!({"version":1,"vertices":3,"indices":3,"bones":bones,"materials":[{"name":"test","tones":[[1,0,0],[1,0,0],[1,0,0],[1,0,0]]}]}).to_string()).unwrap();
    let mut bytes = vec![];
    for p in [V4::ZERO, V4::X, V4::Z] {
        bytes.extend_from_slice(bytemuck::bytes_of(&Vertex {
            point: p,
            normal: -V4::Y,
            weights: V4::X,
            joints: [0; 4],
        }))
    }
    bytes.extend_from_slice(bytemuck::cast_slice(&[0u32, 1, 2]));
    fs::write(tmp.join("m.mesh"), bytes).unwrap();
    let list = scan(vec![dir.clone(), dir.clone()]);
    assert!(list
        .iter()
        .map(|c| c.id.as_str())
        .eq(["biscuit", "mesh", "sprite"]));
    let f = Frame {
        camera: Camera::default(),
        line: 6.,
        wire: false,
        opacity: 1.,
        motion: Motion::new(),
    };
    for i in [0, 2] {
        let mut r = Renderer::new(&list[i]).unwrap();
        let image = r.render_to_rgba(320, 320, f).unwrap();
        let raw = r.render_to_rgba(320, 320, Frame { line: 0., ..f }).unwrap();
        assert!(
            raw.chunks_exact(4)
                .filter(|p| p[3] == 255 && p[0] > 40)
                .count()
                > 500
        );
        assert!(
            image
                .chunks_exact(4)
                .zip(raw.chunks_exact(4))
                .filter(|(p, q)| p.iter().all(|&x| x > 240) && q[3] == 0)
                .count()
                > 100
        );
        let hit = r
            .render_to_rgba(
                320,
                320,
                Frame {
                    motion: Action::TapL.sample(0.4),
                    ..f
                },
            )
            .unwrap();
        assert_ne!(image, hit);
        if i == 0 {
            let wire = r
                .render_to_rgba(320, 320, Frame { wire: true, ..f })
                .unwrap();
            assert!(
                wire.chunks_exact(4)
                    .filter(|p| p[3] == 255 && p[2] > p[0])
                    .count()
                    > 500
            );
            assert_ne!(image, wire)
        }
    }
    fs::remove_dir_all(dir).unwrap()
}

#[test]
fn state_priority_and_mirror_dead_band() {
    let a:Atlas=serde_json::from_value(serde_json::json!({"atlas":"atlas.png","tile_width":512,"tile_height":512,"cols":4,"rows":3,"facing_default":"right","outline_width_scale":1,"states":{}})).unwrap();
    let mut atlas = a;
    for (i, key) in [
        "idle",
        "walk",
        "trot",
        "run",
        "back_walk",
        "brake",
        "sit",
        "tap_l",
        "tap_r",
        "crash",
    ]
    .iter()
    .enumerate()
    {
        atlas.states.insert(
            key.to_string(),
            Clip {
                frames: vec![i as u32],
                fps: 4.,
                looping: true,
            },
        );
    }
    let mut player = Playback::default();
    let mut m = Motion::new();
    assert_eq!(player.frame(m, &atlas), (0, false));
    m.yaw = PI;
    m.gait = Gait::Run;
    m.travel = 1.;
    assert_eq!(player.frame(m, &atlas), (3, true));
    m.yaw = PI / 2.;
    assert_eq!(player.frame(m, &atlas), (4, true));
    m.brake = 1.;
    assert_eq!(player.frame(m, &atlas).0, 5);
    m.sit = 1.;
    assert_eq!(player.frame(m, &atlas).0, 6);
    m.tap_time = 0.1;
    assert_eq!(player.frame(m, &atlas).0, 7);
    m.paw = -1.;
    assert_eq!(player.frame(m, &atlas).0, 8);
    m.crash = 1.;
    m.yaw = 0.;
    assert_eq!(player.frame(m, &atlas), (9, false));
}

#[test]
fn performance_and_legacy_3d_migration() {
    let mut list = vec![Character::biscuit()];
    let mut c = Character::biscuit();
    c.id = "claude".into();
    list.push(c);
    assert_eq!(resolve_id(&list, "claude_3d"), "claude");
    assert_eq!(resolve_id(&list, "missing_3d"), "biscuit");
    let p: Performance = serde_json::from_str(
        r#"{"response_scale":1.23,"sprint_scale":1.35,"bounce_amp":0.06,"accent_style":"star4","accent_color":[0.59,0.45,0.96]}"#,
    )
    .unwrap();
    assert_eq!(p.style_id(), 5.);
    assert!((p.response_scale - 1.23).abs() < 1e-5);
}

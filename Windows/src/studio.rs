use crate::{character::*, chase::*, math::*, renderer::*, Result};
use std::{fs, path::Path};
pub fn proof(dir: &Path, list: &[Character]) -> Result<()> {
    fs::create_dir_all(dir)?;
    let n = 384u32;
    let mut all = Vec::new();
    for ch in list {
        let mut r = Renderer::new(ch)?;
        let mut page = vec![0; (n * n * 4 * 9) as usize];
        for (i, (action, t, angle)) in [
            (Action::Idle, 0.24, -0.35),
            (Action::Walk, 0.25, 0.0),
            (Action::Run, 0.15, 0.0),
            (Action::Walk, 0.25, 1.57),
            (Action::Brake, 0.37, 0.0),
            (Action::Sit, 0.81, -0.45),
            (Action::TapL, 0.42, -0.25),
            (Action::TapR, 0.42, -0.25),
            (Action::Crash, 0.35, 0.0),
        ]
        .into_iter()
        .enumerate()
        {
            let mut m = action.sample(t);
            m.yaw = angle;
            let camera = r.camera(Camera {
                angle,
                radius: if ch.supports_crash() { 2.42 } else { 3.55 },
                ..Default::default()
            });
            let p = r.render_to_rgba(
                n,
                n,
                Frame {
                    camera,
                    line: 6.,
                    wire: i == 2 && r.model.is_some(),
                    opacity: 1.,
                    motion: m,
                },
            )?;
            if !p.chunks_exact(4).any(|p| p[3] > 127) {
                return Err(format!("empty proof {}", ch.id).into());
            }
            if i == 0 {
                all.push(p.clone())
            }
            blit(&mut page, &p, n as usize, i, 3);
        }
        png(
            &dir.join(format!("{}_proof.png", ch.id)),
            n * 3,
            n * 3,
            &page,
        )?;
        println!("{}", ch.id)
    }
    if all.len() > 1 {
        let cols = all.len().min(4);
        let rows = all.len().div_ceil(cols);
        let mut sheet = vec![0; cols * rows * (n * n * 4) as usize];
        for (i, p) in all.iter().enumerate() {
            blit(&mut sheet, p, n as usize, i, cols)
        }
        png(
            &dir.join("all_characters_d3d11.png"),
            n * cols as u32,
            n * rows as u32,
            &sheet,
        )?
    }
    Ok(())
}
fn blit(to: &mut [u8], from: &[u8], n: usize, i: usize, cols: usize) {
    for (y, row) in from.chunks_exact(n * 4).enumerate() {
        let start = ((i / cols * n + y) * cols + i % cols) * n * 4;
        to[start..start + n * 4].copy_from_slice(row)
    }
}
use windows::{
    core::{w, Interface, HSTRING},
    Win32::{
        Foundation::*,
        Graphics::{
            Dxgi::{Common::*, *},
            Gdi::*,
        },
        UI::{Input::KeyboardAndMouse::*, WindowsAndMessaging::*},
    },
};
unsafe extern "system" fn window(h: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
    match msg {
        WM_DESTROY => {
            PostQuitMessage(0);
            LRESULT(0)
        }
        WM_ERASEBKGND => LRESULT(1),
        WM_DPICHANGED => {
            let r = &*(lp.0 as *const RECT);
            let _ = SetWindowPos(
                h,
                None,
                r.left,
                r.top,
                r.right - r.left,
                r.bottom - r.top,
                SWP_NOACTIVATE | SWP_NOZORDER,
            );
            LRESULT(0)
        }
        _ => DefWindowProcW(h, msg, wp, lp),
    }
}
unsafe fn chain(r: &Renderer, h: HWND, w: u32, height: u32) -> Result<IDXGISwapChain1> {
    let dev: IDXGIDevice = r.device.cast()?;
    let factory: IDXGIFactory2 = dev.GetAdapter()?.GetParent()?;
    Ok(factory.CreateSwapChainForHwnd(
        &r.device,
        h,
        &DXGI_SWAP_CHAIN_DESC1 {
            Width: w,
            Height: height,
            Format: BGRA,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            BufferUsage: DXGI_USAGE_RENDER_TARGET_OUTPUT,
            BufferCount: 1,
            SwapEffect: DXGI_SWAP_EFFECT_DISCARD,
            Flags: DXGI_SWAP_CHAIN_FLAG_GDI_COMPATIBLE.0 as u32,
            ..Default::default()
        },
        None,
        None,
    )?)
}
pub fn run(list: &[Character], mut index: usize) -> Result<()> {
    unsafe {
        crate::application::class(w!("DoxieStudio"), Some(window))?;
        let mut r = Renderer::new(&list[index])?;
        let h = CreateWindowExW(
            WINDOW_EX_STYLE(0),
            w!("DoxieStudio"),
            w!("Doxie Studio"),
            WS_OVERLAPPEDWINDOW,
            CW_USEDEFAULT,
            CW_USEDEFAULT,
            960,
            720,
            None,
            None,
            None,
            None,
        )?;
        let _ = ShowWindow(h, SW_SHOWNOACTIVATE);
        let (mut wire, mut rig, mut ink, mut play, mut orbit) = (false, false, true, true, true);
        let (mut yaw, mut tilt, mut zoom, mut phase) = (-0.73, PITCH, 2.24f32, 0f32);
        let mut action = Action::Walk;
        let mut drag = None::<V2>;
        let mut last = std::time::Instant::now();
        let mut swap = None::<IDXGISwapChain1>;
        let mut dims = (0, 0);
        let mut title = String::new();
        let zh = crate::settings::Settings::load().language == "zh-Hans";
        loop {
            let mut msg = MSG::default();
            while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                let pos = vec2(
                    msg.lParam.0 as i16 as f32,
                    (msg.lParam.0 >> 16) as i16 as f32,
                );
                match msg.message {
                    WM_QUIT => return Ok(()),
                    WM_LBUTTONDOWN => {
                        SetCapture(h);
                        drag = Some(pos);
                        orbit = false
                    }
                    WM_LBUTTONUP => {
                        let _ = ReleaseCapture();
                        drag = None
                    }
                    WM_MOUSEMOVE if msg.wParam.0 & 1 != 0 => {
                        if let Some(p) = drag {
                            yaw = wrapped(yaw - (pos.x - p.x) * 0.011);
                            tilt = (tilt + (pos.y - p.y) * 0.008).clamp(-1.563, 1.563);
                            drag = Some(pos)
                        }
                    }
                    WM_MOUSEWHEEL => {
                        zoom = (zoom - (msg.wParam.0 >> 16) as i16 as f32 * 0.0012).clamp(0.85, 4.2)
                    }
                    WM_KEYDOWN => {
                        let k = msg.wParam.0;
                        match k {
                            27 | 81 => {
                                DestroyWindow(h)?;
                                return Ok(());
                            }
                            87 => wire = !wire,
                            66 => rig = !rig,
                            67 => ink = !ink,
                            82 => orbit = !orbit,
                            32 => play = !play,
                            48..=57 => {
                                action = ACTIONS[(k - 39) % 10];
                                phase = 0.;
                                play = true
                            }
                            37 | 39 => {
                                play = false;
                                orbit = false;
                                phase = (phase + if k == 39 { 1. } else { -1. } / action.duration())
                                    .rem_euclid(1.)
                            }
                            219 | 221 => {
                                index = (index + if k == 219 { list.len() - 1 } else { 1 })
                                    % list.len();
                                swap.take();
                                r = Renderer::new(&list[index])?;
                                phase = 0.
                            }
                            _ => {}
                        }
                    }
                    _ => {}
                }
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            let mut rect = RECT::default();
            GetClientRect(h, &mut rect)?;
            if IsIconic(h).as_bool() || rect.right < 2 || rect.bottom < 2 {
                WaitMessage()?;
                continue;
            }
            let (w, height) = (rect.right as u32, rect.bottom as u32);
            if dims != (w, height) || swap.is_none() {
                swap.take();
                swap = Some(chain(&r, h, w, height)?);
                dims = (w, height)
            }
            let swap = swap.as_ref().unwrap();
            let now = std::time::Instant::now();
            let dt = (now - last).as_secs_f32().min(0.08);
            last = now;
            if play {
                phase = (phase + dt * 60. / action.duration()) % 1.
            }
            if orbit {
                yaw = wrapped(yaw + dt * 0.47)
            }
            let mut m = action.sample(phase);
            m.yaw += yaw;
            let aspect = w as f32 / height as f32;
            let c = r.camera(Camera {
                angle: m.yaw,
                elevation: tilt,
                aspect,
                radius: zoom.max(zoom * 1.49 / aspect),
                ..Default::default()
            });
            r.solve(m, false);
            let target = swap.GetBuffer(0)?;
            r.draw(
                &target,
                w,
                height,
                Frame {
                    camera: c,
                    line: if ink { height as f32 * 0.0168 } else { 0. },
                    wire,
                    opacity: if rig { -0.55 } else { -1. },
                    motion: m,
                },
            )?;
            let surface: IDXGISurface1 = target.cast()?;
            let dc = surface.GetDC(false)?;
            let model = &list[index];
            let label = model.name.get(zh);
            let text = format!(
                "Doxie Studio   /   {label}   /   {action:?}   {}",
                if play { "" } else { "Ⅱ" }
            );
            if text != title {
                let _ = SetWindowTextW(h, &HSTRING::from(text.as_str()));
                title = text
            }
            let old = SelectObject(dc, GetStockObject(DEFAULT_GUI_FONT));
            if rig {
                if let Some(a) = &r.model {
                    for (i, j) in a.meta.bones.iter().enumerate().skip(1) {
                        let p = |v| c.pixel(r.bones()[i].transform_point3(v), w, height);
                        let (a, b) = (p(j.a), p(j.b));
                        let col = if j.name.ends_with(".L") {
                            0xb1a800
                        } else if j.name.ends_with(".R") {
                            0x4059fa
                        } else {
                            0x22b6ff
                        };
                        let pen = CreatePen(PS_SOLID, 3, COLORREF(col));
                        let prev = SelectObject(dc, pen.into());
                        let (x, y) = (a.x as i32, a.y as i32);
                        let _ = MoveToEx(dc, x, y, None);
                        let _ = LineTo(dc, b.x as i32, b.y as i32);
                        let _ = Ellipse(dc, x - 3, y - 3, x + 3, y + 3);
                        SelectObject(dc, prev);
                        let _ = DeleteObject(pen.into());
                    }
                }
            }
            SetBkMode(dc, TRANSPARENT);
            SetTextColor(dc, COLORREF(0xe8e8e8));
            let subtitle = model.subtitle.as_ref().map_or("", |s| s.get(zh));
            let meta = if let Some(a) = &r.model {
                format!(
                    "{} vertices   /   {} triangles   /   {} bones",
                    a.vertices.len(),
                    a.indices.len() / 3,
                    a.meta.bones.len()
                )
            } else {
                "Anime 2.5D".to_owned()
            };
            let _ = TextOutW(
                dc,
                20,
                17,
                &format!("{meta}     {subtitle}")
                    .encode_utf16()
                    .collect::<Vec<_>>(),
            );
            let help = if zh {
                "1–9 动作    0 过载    W 网格    B 骨骼    C 描边    R 环绕    空格 播放    ← → 逐帧    [ ] 角色"
            } else {
                "1–9 Actions    0 Crash    W Wire    B Bones    C Contour    R Orbit    Space Play    ← → Step    [ ] Character"
            };
            let _ = TextOutW(
                dc,
                20,
                height as i32 - 34,
                &help.encode_utf16().collect::<Vec<_>>(),
            );
            SelectObject(dc, old);
            surface.ReleaseDC(None)?;
            swap.Present(1, DXGI_PRESENT(0)).ok()?;
            if !play && !orbit {
                WaitMessage()?
            }
        }
    }
}

#[test]
fn hidden_studio_swapchain() -> Result<()> {
    unsafe {
        crate::application::class(w!("DoxieTestStudio"), Some(window))?;
        let h = CreateWindowExW(
            WINDOW_EX_STYLE(0),
            w!("DoxieTestStudio"),
            w!("Doxie"),
            WS_OVERLAPPEDWINDOW,
            0,
            0,
            320,
            320,
            None,
            None,
            None,
            None,
        )?;
        let mut r = Renderer::new(&Character::biscuit())?;
        let swap = chain(&r, h, 320, 320)?;
        let target = swap.GetBuffer(0)?;
        r.solve(Motion::new(), false);
        r.draw(
            &target,
            320,
            320,
            Frame {
                camera: Camera::default(),
                line: 5.,
                wire: false,
                opacity: -1.,
                motion: Motion::new(),
            },
        )?;
        let surface: IDXGISurface1 = target.cast()?;
        let dc = surface.GetDC(false)?;
        assert!(TextOutW(dc, 8, 8, &[65]).as_bool());
        surface.ReleaseDC(None)?;
        swap.Present(0, DXGI_PRESENT(0)).ok()?;
        DestroyWindow(h)?;
    }
    Ok(())
}

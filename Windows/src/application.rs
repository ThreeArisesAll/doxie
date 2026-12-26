use crate::{
    audio::Audio,
    character::*,
    chase::*,
    controls::*,
    cursor::{self, Pointer},
    overlay::*,
    renderer::Renderer,
    settings::Settings,
    Result,
};
use std::{
    cell::RefCell,
    sync::atomic::{AtomicU32, Ordering::Relaxed},
    time::{Duration, Instant},
};
use windows::{
    core::w,
    Win32::{
        Foundation::*,
        Media::*,
        System::{LibraryLoader::*, RemoteDesktop::*, Threading::*},
        UI::{Shell::*, WindowsAndMessaging::*},
    },
};
const MENU: u32 = WM_APP + 2;
static FLAGS: AtomicU32 = AtomicU32::new(0);
static TASKBAR: AtomicU32 = AtomicU32::new(0);
const LOCK: u32 = 1;
const SLEEP: u32 = 2;
const REFRESH: u32 = 4;
const POP: u32 = 8;
const ICON: u32 = 16;
thread_local! {static CLICKS:RefCell<Vec<bool>>=const{RefCell::new(vec![])};}
unsafe extern "system" fn proc(h: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    match msg {
        WM_MOUSEACTIVATE => return LRESULT(MA_NOACTIVATE as isize),
        WM_ACTIVATE => return LRESULT(0),
        WM_NCACTIVATE => return LRESULT(1),
        WM_INPUT => {
            let down = cursor::raw(l);
            if down != 0 {
                CLICKS.with_borrow_mut(|q| {
                    for b in 0..2 {
                        if down & (1 << b) != 0 && q.len() < 64 {
                            q.push(b == 0)
                        }
                    }
                })
            }
        }
        WM_ENDSESSION if w.0 != 0 => PostQuitMessage(0),
        WM_CLOSE => {
            PostQuitMessage(0);
            return LRESULT(0);
        }
        WM_DISPLAYCHANGE => {
            FLAGS.fetch_or(REFRESH, Relaxed);
        }
        WM_POWERBROADCAST => {
            match w.0 as u32 {
                4 => {
                    FLAGS.fetch_or(SLEEP, Relaxed);
                }
                7 | 18 => {
                    FLAGS.fetch_and(!SLEEP, Relaxed);
                    FLAGS.fetch_or(REFRESH, Relaxed);
                }
                _ => {}
            }
            return LRESULT(1);
        }
        WM_WTSSESSION_CHANGE => match w.0 as u32 {
            7 => {
                FLAGS.fetch_or(LOCK, Relaxed);
            }
            8 => {
                FLAGS.fetch_and(!LOCK, Relaxed);
                FLAGS.fetch_or(REFRESH, Relaxed);
            }
            _ => {}
        },
        TRAY if matches!(l.0 as u32, WM_LBUTTONUP | WM_RBUTTONUP | WM_CONTEXTMENU) => {
            FLAGS.fetch_or(POP, Relaxed);
        }
        MENU => {
            FLAGS.fetch_or(POP, Relaxed);
        }
        _ if msg != 0 && msg == TASKBAR.load(Relaxed) => {
            FLAGS.fetch_or(ICON, Relaxed);
        }
        _ => {}
    }
    DefWindowProcW(h, msg, w, l)
}
pub unsafe fn class(name: windows::core::PCWSTR, callback: WNDPROC) -> Result<()> {
    let instance = GetModuleHandleW(None)?.into();
    let id = windows::core::PCWSTR(101 as *const u16);
    let wc = WNDCLASSEXW {
        cbSize: size_of::<WNDCLASSEXW>() as u32,
        hInstance: instance,
        hIcon: LoadIconW(Some(instance), id)?,
        // The registered class and its icons live for the process lifetime.
        hIconSm: HICON(
            LoadImageW(
                Some(instance),
                id,
                IMAGE_ICON,
                GetSystemMetrics(SM_CXSMICON),
                GetSystemMetrics(SM_CYSMICON),
                LR_DEFAULTCOLOR,
            )?
            .0,
        ),
        lpszClassName: name,
        lpfnWndProc: callback,
        hCursor: LoadCursorW(None, IDC_ARROW)?,
        ..Default::default()
    };
    if RegisterClassExW(&wc) == 0 {
        return Err(windows::core::Error::from_thread().into());
    }
    Ok(())
}
struct Precision(bool);
impl Precision {
    fn set(&mut self, on: bool) {
        if self.0 != on {
            unsafe {
                if on {
                    timeBeginPeriod(1);
                } else {
                    timeEndPeriod(1);
                }
            }
            self.0 = on
        }
    }
}
impl Drop for Precision {
    fn drop(&mut self) {
        self.set(false)
    }
}
pub fn run(system_only: bool, id: Option<&str>) -> Result<()> {
    unsafe {
        let mutex = CreateMutexW(None, false, w!("Local\\studio.biscuit.Doxie.lock"))?;
        if GetLastError() == ERROR_ALREADY_EXISTS {
            if let Ok(h) = FindWindowW(w!("DoxieHost"), None) {
                PostMessageW(Some(h), MENU, WPARAM(0), LPARAM(0))?
            }
            CloseHandle(mutex)?;
            return Ok(());
        }
        class(w!("DoxieProp"), Some(glass_proc))?;
        class(w!("DoxieHost"), Some(proc))?;
        class(w!("DoxieGlass"), Some(glass_proc))?;
        let h = CreateWindowExW(
            passive_style(),
            w!("DoxieHost"),
            w!("Doxie"),
            WS_POPUP,
            0,
            0,
            0,
            0,
            None,
            None,
            None,
            None,
        )?;
        // A layered window cannot be a child of HWND_MESSAGE. The hidden
        // tray owner is already a nonactivating mouse input sink.
        let raw = cursor::register(h);
        if std::env::var_os("DOXIE_TRACE").is_some() {
            eprintln!("mouse input sink={raw}");
        }
        TASKBAR.store(RegisterWindowMessageW(w!("TaskbarCreated")), Relaxed);
        let _ = WTSRegisterSessionNotification(h, 0);
        let mut s = Settings::load();
        if let Some(id) = id {
            s.character_id = id.into()
        }
        // A private Win32 test desktop has no Explorer, physical input or tray.
        let replay = std::env::var_os("DOXIE_REPLAY").is_some() && GetShellWindow().is_invalid();
        let tray = (!replay).then(|| Tray::new(h));
        if let Some(t) = &tray {
            t.refresh(&s)?;
        }
        let list = discover();
        let resolved = resolve_id(&list, &s.character_id).to_owned();
        if resolved != s.character_id {
            s.character_id = resolved;
            let _ = s.save();
        }
        let mut renderer = None::<Renderer>;
        let mut audio = None::<Audio>;
        let mut chase = Chase::new();
        let mut panels: Vec<Overlay> = vec![];
        let mut pointer = Pointer::default();
        let mut precision = Precision(false);
        let (mut active, mut fullscreen) = (false, false);
        let mut next = Instant::now();
        let mut previous = next;
        let mut query = next;
        let mut pressed = cursor::buttons();
        let mut replay_start: Option<Instant> = None;
        let mut prop_error = false;
        let mut rate = 60u32;
        let tracing = std::env::var_os("DOXIE_TRACE").is_some();
        let mut counters = [0u64; 4];
        let mut sample = Instant::now();
        let mut last_pos = cursor::position();
        'desktop: loop {
            let mut msg = MSG::default();
            let mut wake = false;
            counters[0] += 1;
            if tracing && sample.elapsed() >= Duration::from_secs(1) {
                eprintln!(
                    "loop, messages, input, frames {:?}, fps cap {rate}, rest {:.2}",
                    counters, chase.rest_time
                );
                eprintln!("Action {:?}", chase.pose.action());
                counters = [0; 4];
                sample = Instant::now()
            }
            while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                if msg.message == WM_QUIT {
                    break 'desktop;
                }
                counters[1] += 1;
                if msg.message == WM_INPUT {
                    counters[2] += 1;
                    wake = true;
                }
                let _ = TranslateMessage(&msg);
                DispatchMessageW(&msg);
            }
            let flags = FLAGS.fetch_and(LOCK | SLEEP, Relaxed);
            if flags & ICON != 0 {
                if let Some(t) = &tray {
                    t.refresh(&s)?;
                }
            }
            if flags & POP != 0 {
                if let Some(a) = &audio {
                    a.send(None)
                }
                match menu(h, &mut s, &list, system_only) {
                    Ok(true) => break,
                    Err(e) => eprintln!("{e}"),
                    _ => {}
                }
                if let Some(t) = &tray {
                    t.refresh(&s)?;
                }
                CLICKS.with_borrow_mut(Vec::clear);
                active = false;
                next = Instant::now();
                continue;
            }
            let now = Instant::now();
            if now >= query {
                fullscreen = matches!(
                    SHQueryUserNotificationState(),
                    Ok(QUNS_RUNNING_D3D_FULL_SCREEN)
                );
                query = now + Duration::from_millis(350)
            }
            if s.paused || fullscreen || flags & (LOCK | SLEEP) != 0 {
                pointer.release();
                for p in &mut panels {
                    p.hide()
                }
                if active {
                    if let Some(a) = &audio {
                        a.send(None)
                    }
                }
                active = false;
                precision.set(false);
                CLICKS.with_borrow_mut(Vec::clear);
                MsgWaitForMultipleObjectsEx(
                    None,
                    300,
                    QS_ALLINPUT,
                    MSG_WAIT_FOR_MULTIPLE_OBJECTS_EX_FLAGS(0),
                );
                continue;
            }
            if replay_start.is_some_and(|t| t.elapsed() >= Duration::from_secs(3))
                && list.len() > 1
                && s.character_id != list[1].id
            {
                s.character_id = list[1].id.clone();
                active = false;
            }
            if !active || flags & REFRESH != 0 {
                if s.cursor_mode == "prop" {
                    pointer.invalidate();
                } else {
                    pointer.release();
                }
                let ch = list.iter().find(|c| c.id == s.character_id).unwrap();
                if renderer.as_ref().is_none_or(|r| r.character.id != ch.id) || flags & REFRESH != 0
                {
                    renderer = Some(match &renderer {
                        Some(previous) if flags & REFRESH == 0 => previous.with_character(ch)?,
                        _ => {
                            panels.clear();
                            Renderer::new(ch)?
                        }
                    });
                    audio = Some(Audio::new(ch.clone()));
                }
                let r = renderer.as_ref().unwrap();
                if panels.is_empty() {
                    for d in monitors() {
                        panels.push(Overlay::new(r, d)?)
                    }
                }
                prop_error = false;
                chase.stages = panels.iter().map(|p| p.screen).collect();
                chase.crash_easter_egg = ch.supports_crash();
                chase.pace = [0.69, 1., 1.48][s.speed_index];
                chase.response_scale = ch.performance.response_scale;
                chase.sprint_scale = ch.performance.sprint_scale;
                chase.sit_delay = ch.performance.sit_delay;
                chase.size = 0.;
                active = true;
                previous = Instant::now();
                next = previous;
                query = previous;
                pressed = cursor::buttons();
                continue;
            }
            wake &= rate < 60
                && (CLICKS.with_borrow(|q| !q.is_empty()) || cursor::position() != last_pos);
            if now < next && !wake {
                MsgWaitForMultipleObjectsEx(
                    None,
                    (next - now).as_millis() as u32 + 1,
                    QS_ALLINPUT,
                    MSG_WAIT_FOR_MULTIPLE_OBJECTS_EX_FLAGS(0),
                );
                continue;
            }
            let dt = (now - previous).as_secs_f32();
            previous = now;
            let (pos, mask) = if replay {
                let elapsed = now
                    .duration_since(*replay_start.get_or_insert(now))
                    .as_secs_f32();
                // Replay a text hover, drag across tile bounds, release and right tap.
                let x = 100. + 750. * (elapsed - 1.).clamp(0., 1.);
                (
                    crate::math::vec2(x, -180.),
                    match elapsed {
                        1.0..2.0 => 1,
                        2.5..2.8 => 2,
                        _ => 0,
                    },
                )
            } else {
                (cursor::position(), cursor::buttons())
            };
            counters[3] += 1;
            last_pos = pos;
            let r = renderer.as_mut().unwrap();
            let dpi = panels
                .iter()
                .find(|p| p.screen.contains(pos))
                .map_or(1., |p| p.dpi);
            let size = [15., 21., 28., 37.][s.size_index] * dpi * r.character.scale;
            if chase.size == 0. {
                chase.size = size;
                chase.reset(pos)
            } else {
                chase.size = size
            }
            let mut raw_tap = false;
            CLICKS.with_borrow_mut(|q| {
                if !raw || replay {
                    for i in 0..2 {
                        if mask & !pressed & (1 << i) != 0 {
                            q.push(i == 0)
                        }
                    }
                }
                for left in q.drain(..) {
                    chase.tap(left);
                    if tracing && raw && !replay {
                        raw_tap = true;
                        eprintln!("RAWINPUT tap left={left}");
                    }
                }
            });
            pressed = mask;
            if !system_only && !prop_error && s.cursor_mode == "prop" && !panels.is_empty() {
                if let Err(e) = pointer.sync(
                    &r.character,
                    &s.prop_override,
                    [10., 13., 17.][s.ball_size_index],
                    dpi,
                    pos,
                ) {
                    eprintln!("Prop unavailable: {e}");
                    pointer.release();
                    prop_error = true;
                }
            }
            chase.advance(
                pos,
                if wake && rate < 60 {
                    dt.min(1. / 60.)
                } else {
                    dt
                },
            );
            let m = chase.pose;
            for cue in chase.cues.drain(..) {
                if !match cue {
                    ChaseCue::Tap(_) => s.mute_paw,
                    _ => s.mute_bark,
                } {
                    audio.as_ref().unwrap().send(Some(cue))
                }
            }
            r.solve(m, true);
            for p in &mut panels {
                p.show(r, chase.center(), size, m)?
            }
            if tracing {
                eprintln!(
                    "frame alpha={} mask={mask} x={} character={}",
                    r.canvas_alpha(),
                    pos.x,
                    r.character.id
                );
            }
            if raw_tap {
                eprintln!("Presented {:?}", m.action());
            }
            let t = m.clock % 13.8;
            rate = if !chase.resting() {
                60
            } else if !chase.sleeping()
                || (2.24..=2.59).contains(&t)
                || (5.72..=6.36).contains(&t)
                || (10.68..=11.07).contains(&t)
            {
                24
            } else if chase.rest_time > 10. {
                6
            } else {
                8
            };
            precision.set(rate == 60);
            next = now + Duration::from_secs_f64(1. / rate as f64);
        }
        pointer.release();
        drop(tray);
        let _ = WTSUnRegisterSessionNotification(h);
        DestroyWindow(h)?;
        CloseHandle(mutex)?;
        Ok(())
    }
}

use crate::{
    character::{Character, Image},
    math::*,
    overlay::{paint_layer, passive_style},
    Result,
};
use windows::{
    core::w,
    Win32::{
        Foundation::*,
        System::Threading::*,
        UI::{
            Input::{KeyboardAndMouse::*, *},
            WindowsAndMessaging::*,
        },
    },
};
// Explicit recovery for users of older releases only.
pub fn reset() -> Result<()> {
    unsafe {
        SystemParametersInfoW(
            SPI_SETCURSORS,
            0,
            None,
            SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS(0),
        )?
    }
    Ok(())
}
struct Handle(HANDLE);
impl Drop for Handle {
    fn drop(&mut self) {
        unsafe {
            let _ = CloseHandle(self.0);
        }
    }
}
pub fn guard(pid: u32, mode: Option<&str>) -> Result<()> {
    use std::io::{Read, Write};
    unsafe {
        let parent = Handle(OpenProcess(PROCESS_SYNCHRONIZE, false, pid)?);
        if mode == Some("--handshake") {
            // Signal readiness only after holding the parent's kernel object. EOF is
            // never a disarm request: a killed parent closes its pipes too.
            let stop = Handle(CreateEventW(None, true, false, None)?);
            let signal = stop.0 .0 as usize;
            std::thread::spawn(move || {
                let mut command = [0; 6];
                if std::io::stdin().read_exact(&mut command).is_ok() && &command == b"disarm" {
                    let _ = SetEvent(HANDLE(signal as _));
                }
            });
            std::io::stdout().write_all(b"ready\n")?;
            std::io::stdout().flush()?;
            if WaitForMultipleObjects(&[parent.0, stop.0], false, INFINITE) == WAIT_EVENT(1) {
                return Ok(());
            }
        } else {
            WaitForSingleObject(parent.0, INFINITE);
        }
        for _ in 0..5 {
            if reset().is_ok() {
                return Ok(());
            }
            Sleep(100)
        }
        reset()
    }
}
// The prop belongs to our process. USER32 keeps ownership of every native
// pointer, including custom text cursors. A crash simply destroys this HWND.
#[derive(Default)]
pub struct Pointer {
    window: Option<HWND>,
    dpi: f32,
    last: Option<V2>,
}
impl Drop for Pointer {
    fn drop(&mut self) {
        self.release()
    }
}
impl Pointer {
    pub fn invalidate(&mut self) {
        // Reload artwork without creating another topmost window.
        self.dpi = 0.;
    }
    pub fn release(&mut self) {
        if let Some(h) = self.window.take() {
            unsafe {
                let _ = DestroyWindow(h);
            }
        }
        self.last = None;
    }
    pub fn sync(&mut self, c: &Character, style: &str, size: f32, dpi: f32, pos: V2) -> Result<()> {
        unsafe {
            if self.window.is_none() || dpi != self.dpi {
                let icon = if style == "auto" {
                    c.cursor_prop
                        .icon
                        .as_ref()
                        .and_then(|p| Image::load(&c.root.join(p)).ok())
                } else {
                    None
                };
                let style = if style == "auto" {
                    &c.cursor_prop.kind
                } else {
                    style
                };
                let (side, pixels) = art(style, icon.as_ref(), size, dpi)?;
                if self.window.is_none() {
                    self.window = Some(CreateWindowExW(
                        passive_style(),
                        w!("DoxieProp"),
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
                    )?);
                }
                paint_layer(self.window.unwrap(), side, side, &pixels)?;
                self.dpi = dpi;
            }
            if self.last != Some(pos) {
                let mut flags = SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOZORDER;
                if self.last.is_none() {
                    flags |= SWP_SHOWWINDOW;
                }
                // Keep the hot spot and the text insertion point unobstructed.
                SetWindowPos(
                    self.window.unwrap(),
                    None,
                    (pos.x - 32. * dpi).floor() as i32,
                    (-pos.y).floor() as i32,
                    0,
                    0,
                    flags,
                )?;
                self.last = Some(pos);
            }
        }
        Ok(())
    }
}
fn art(style: &str, image: Option<&Image>, diameter: f32, dpi: f32) -> Result<(u32, Vec<u8>)> {
    let n = (32. * dpi).round().clamp(16., 128.) as usize;
    let mut bytes = vec![0; n * n * 4];
    // Supersample the silhouette and retain premultiplied coverage at fractional DPI.
    for y in 0..n {
        for x in 0..n {
            let mut sum = [0u32; 4];
            for iy in 0..4 {
                for ix in 0..4 {
                    let p = (vec2(x as f32, y as f32)
                        + vec2(ix as f32 + 0.5, iy as f32 + 0.5) / 4.)
                        * 32.
                        / n as f32
                        - 16.;
                    let mut color = 0u32;
                    let ink = 0xff211e2b;
                    let white = 0xffffffff;
                    let q = p / (diameter * 0.5);
                    let (a, b) = (q.x, q.y);
                    let r = q.length();
                    if let Some(img) = image {
                        if a.abs() < 1. && b.abs() < 1. {
                            let i = (((b * 0.5 + 0.5) * img.h as f32) as u32 * img.w
                                + ((a * 0.5 + 0.5) * img.w as f32) as u32)
                                as usize
                                * 4;
                            if let Some(v) = img.data.get(i..i + 4) {
                                if v[3] > 0 {
                                    color = u32::from_be_bytes([v[3], v[0], v[1], v[2]])
                                }
                            }
                        }
                    } else {
                        let d = match style {
                            "badge" => (a.abs() * 1.17).max(b.abs()),
                            "onigiri" => (-b * 0.75 + a.abs() * 0.88).max(b).max(r * 0.76),
                            "star" => r * (1.26 + 0.34 * (4. * a.atan2(-b)).cos()),
                            _ => r,
                        };
                        if d < 1. {
                            color = if d > 0.87 {
                                white
                            } else if d > 0.74 {
                                ink
                            } else {
                                match style {
                                    "badge" => {
                                        if b < -0.35 {
                                            0xff4a9aca
                                        } else if r < 0.24 || b > 0.35 && a.abs() < 0.35 {
                                            ink
                                        } else {
                                            white
                                        }
                                    }
                                    "onigiri" => {
                                        if b > 0.1 && a.abs() < 0.3 {
                                            ink
                                        } else {
                                            white
                                        }
                                    }
                                    "star" => 0xffffc130,
                                    _ => {
                                        let z = rotate(q, 0.47);
                                        if (z.x.abs() - 0.25 - 0.84 * z.y * z.y).abs() < 0.09 {
                                            white
                                        } else if a + b > 0.45 {
                                            0xff94c711
                                        } else {
                                            0xffcaf210
                                        }
                                    }
                                }
                            }
                        }
                    }
                    for (i, v) in color.to_le_bytes().iter().enumerate() {
                        sum[i] += *v as u32
                    }
                }
            }
            for i in 0..4 {
                bytes[(y * n + x) * 4 + i] = (sum[i] / 16) as u8
            }
        }
    }
    if bytes.chunks_exact(4).filter(|p| p[3] > 100).count() < 8 {
        return Err("invisible cursor".into());
    }
    Ok((n as u32, bytes))
}
pub fn position() -> V2 {
    unsafe {
        let mut p = POINT::default();
        let _ = GetCursorPos(&mut p);
        // Pixel centers preserve half-open monitor bounds when inverting Y.
        vec2(p.x as f32 + 0.5, -(p.y as f32) - 0.5)
    }
}
pub fn buttons() -> u16 {
    unsafe {
        (GetAsyncKeyState(VK_LBUTTON.0 as i32) < 0) as u16
            | (((GetAsyncKeyState(VK_RBUTTON.0 as i32) < 0) as u16) << 1)
    }
}
pub unsafe fn register(h: HWND) -> bool {
    RegisterRawInputDevices(
        &[RAWINPUTDEVICE {
            usUsagePage: 1,
            usUsage: 2,
            dwFlags: RIDEV_INPUTSINK,
            hwndTarget: h,
        }],
        size_of::<RAWINPUTDEVICE>() as u32,
    )
    .is_ok()
}
pub unsafe fn raw(l: LPARAM) -> u16 {
    let mut v = RAWINPUT::default();
    let mut n = size_of::<RAWINPUT>() as u32;
    if GetRawInputData(
        HRAWINPUT(l.0 as _),
        RID_INPUT,
        Some((&mut v as *mut RAWINPUT).cast()),
        &mut n,
        size_of::<RAWINPUTHEADER>() as u32,
    ) == u32::MAX
    {
        return 0;
    }
    if v.header.dwType != RIM_TYPEMOUSE.0 {
        return 0;
    }
    let bits = v.data.mouse.Anonymous.Anonymous.usButtonFlags;
    (bits & 1) | ((bits & 4) >> 1)
}

#[test]
fn cursor_variants_without_installation() {
    for dpi in [1., 1.5, 2.] {
        for prop in ["tennis_ball", "badge", "onigiri", "star"] {
            let (side, bytes) = art(prop, None, 13., dpi).unwrap();
            assert_eq!(bytes.len(), (side * side * 4) as usize);
        }
    }
}

#[test]
fn mouse_only_no_system_writes() {
    let runtime = include_str!("cursor.rs").split("#[test]").next().unwrap();
    assert_eq!(runtime.matches("SPI_SETCURSORS").count(), 1);
    assert!(!runtime.contains("SetSystemCursor"));
    assert!(!runtime
        .split("pub struct Pointer")
        .nth(1)
        .unwrap()
        .contains("reset("));
    assert_eq!(runtime.matches("RegisterRawInputDevices(").count(), 1);
    assert!(runtime.contains("usUsagePage: 1,") && runtime.contains("usUsage: 2,"));
    for source in [
        runtime,
        include_str!("application.rs"),
        include_str!("controls.rs"),
        include_str!("overlay.rs"),
    ] {
        for api in [
            "SetWindowsHookEx",
            "AttachThreadInput",
            "SetForegroundWindow",
            "SetActiveWindow",
            "SetFocus(",
            "BringWindowToTop",
            "VK_RMENU",
            "cursor::reset",
        ] {
            assert!(!source.contains(api), "{api}");
        }
    }
}

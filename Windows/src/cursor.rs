use crate::{
    character::{Character, Image},
    math::*,
    overlay::dib,
    Result,
};
use std::{
    process::{self, Child, Command},
    sync::atomic::{AtomicBool, Ordering::SeqCst},
};
use windows::{
    core::BOOL,
    Win32::{
        Foundation::*,
        Graphics::Gdi::*,
        System::{Console::*, Threading::*},
        UI::{
            Input::{KeyboardAndMouse::*, *},
            WindowsAndMessaging::*,
        },
    },
};
static CHANGED: AtomicBool = AtomicBool::new(false);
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
pub fn restore() {
    if CHANGED.load(SeqCst) && reset().is_ok() {
        CHANGED.store(false, SeqCst)
    }
}
pub fn install_hooks() {
    let old = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |p| {
        restore();
        old(p)
    }));
    unsafe extern "system" fn ctrl(_: u32) -> BOOL {
        restore();
        FALSE
    }
    unsafe {
        let _ = SetConsoleCtrlHandler(Some(ctrl), true);
    }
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
struct Watch {
    child: Child,
}
impl Watch {
    fn start() -> Result<Self> {
        use std::{io::Read, process::Stdio};
        let mut child = Command::new(std::env::current_exe()?)
            .args(["--cursor-guard", &process::id().to_string(), "--handshake"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()?;
        let mut output = child.stdout.take().ok_or("missing guard pipe")?;
        let (tx, rx) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let mut marker = [0; 6];
            let _ = tx.send(output.read_exact(&mut marker).is_ok() && &marker == b"ready\n");
        });
        let mut w = Self { child };
        if rx.recv_timeout(std::time::Duration::from_secs(4)) != Ok(true)
            || w.child.try_wait()?.is_some()
        {
            return Err("cursor guard unavailable".into());
        }
        Ok(w)
    }
}
impl Drop for Watch {
    fn drop(&mut self) {
        use std::io::Write;
        restore();
        if !CHANGED.load(SeqCst) {
            if let Some(mut input) = self.child.stdin.take() {
                let _ = input.write_all(b"disarm");
            }
        }
    }
}
#[derive(Default)]
pub struct Pointer {
    watch: Option<Watch>,
    active: bool,
    failed: bool,
    dpi: f32,
}
impl Drop for Pointer {
    fn drop(&mut self) {
        self.release()
    }
}
impl Pointer {
    pub fn release(&mut self) {
        restore();
        self.active = false;
        if !CHANGED.load(SeqCst) {
            self.watch = None
        }
    }
    pub fn sync(&mut self, c: &Character, style: &str, size: f32, dpi: f32) {
        if self
            .watch
            .as_mut()
            .is_some_and(|w| !matches!(w.child.try_wait(), Ok(None)))
        {
            self.release();
            self.failed = true
        }
        if self.failed || self.active && dpi == self.dpi {
            return;
        }
        self.release();
        if let Err(e) = self.apply(c, style, size, dpi) {
            self.release();
            self.failed = true;
            eprintln!("Using native pointer: {e}")
        }
    }
    fn apply(&mut self, c: &Character, style: &str, size: f32, dpi: f32) -> Result<()> {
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
        self.watch = Some(Watch::start()?);
        for (variant, id) in [OCR_NORMAL, OCR_HAND, OCR_IBEAM].into_iter().enumerate() {
            let h = art(style, icon.as_ref(), size, dpi, variant)?;
            CHANGED.store(true, SeqCst);
            unsafe { SetSystemCursor(HCURSOR(h.0), id)? }
        }
        self.dpi = dpi;
        self.active = true;
        Ok(())
    }
}
pub fn art(
    style: &str,
    image: Option<&Image>,
    diameter: f32,
    dpi: f32,
    variant: usize,
) -> Result<HICON> {
    let tray = variant >= 3;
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
                    if tray {
                        let x = p.x * 0.87 + 13.5;
                        let y = p.y * 0.87 + 9.;
                        let oval =
                            |a, b, w, h| vec2((x - a) / w, (y - b) / h).length_squared() < 1.;
                        let dog = oval(x.clamp(6.6, 17.), 10.75, 3.3, 3.4)
                            || oval(20., 5.8, 3.55, 4.2)
                            || oval(x.clamp(20., 24.4), 6.7, 2., 2.)
                            || [5.25, 8.55, 15.55, 18.65]
                                .iter()
                                .any(|a| oval(*a, y.clamp(12., 15.55), 1.15, 1.15))
                            || ((0.5..5.).contains(&x)
                                && (y - 4. - (x - 1.).max(0.).sqrt() * 3.).abs() < 1.25);
                        if dog && !oval(21.2, 4.42, 0.73, 0.73) && !oval(16.55, 5.98, 2.81, 4.44)
                            || oval(16.54, 5.34, 1.94, 3.67)
                        {
                            color = if variant == 4 { 0x88888888 } else { white }
                        }
                    } else {
                        let q = p / (diameter * if variant == 2 { 0.304 } else { 0.5 });
                        let (a, b) = (q.x, q.y);
                        let r = q.length();
                        if variant == 2 {
                            let d =
                                p.x.abs()
                                    .max(p.y.abs() - 9.)
                                    .min((p.y.abs() - 9.).abs().max(p.x.abs() - 2.48));
                            if d < 1.5 {
                                color = if d < 0.72 { ink } else { white }
                            }
                        }
                        if variant == 1 {
                            let z = p - vec2(0.36, -0.36) * diameter;
                            let d = (z.x - 2.5)
                                .abs()
                                .max(z.y.abs() - 2.8)
                                .min((z.y + 2.5).abs().max(z.x.abs() - 2.8))
                                .min(
                                    (z.x + z.y).abs() * 0.71
                                        + 2. * (z.abs().max_element() - 2.).max(0.),
                                );
                            if d < 1.8 {
                                color = if d < 0.84 { ink } else { white }
                            }
                        }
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
                                "star" => r * (1.22 + 0.31 * (5. * a.atan2(-b)).cos()),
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
    unsafe {
        let bm = dib(n as i32, n as i32, &bytes)?;
        let mask_bytes = vec![0u8; n * n];
        let mask = CreateBitmap(n as i32, n as i32, 1, 1, Some(mask_bytes.as_ptr().cast()));
        let h = CreateIconIndirect(&ICONINFO {
            fIcon: tray.into(),
            xHotspot: n as u32 / 2,
            yHotspot: n as u32 / 2,
            hbmMask: mask,
            hbmColor: bm,
        });
        let _ = DeleteObject(mask.into());
        let _ = DeleteObject(bm.into());
        Ok(h?)
    }
}
pub fn position() -> V2 {
    unsafe {
        let mut p = POINT::default();
        let _ = GetCursorPos(&mut p);
        // Pixel centers preserve half-open monitor bounds when inverting Y.
        vec2(p.x as f32 + 0.5, -(p.y as f32) - 0.5)
    }
}
pub fn shape() -> usize {
    unsafe {
        let mut info = CURSORINFO {
            cbSize: size_of::<CURSORINFO>() as u32,
            ..Default::default()
        };
        if GetCursorInfo(&mut info).is_err() || info.flags != CURSOR_SHOWING {
            return 3;
        }
        [IDC_ARROW, IDC_HAND, IDC_IBEAM]
            .iter()
            .position(|&id| LoadCursorW(None, id).ok() == Some(info.hCursor))
            .unwrap_or(3)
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
    let bits = v.data.mouse.Anonymous.Anonymous.usButtonFlags;
    (bits & 1) | ((bits & 4) >> 1)
}

#[test]
fn cursor_variants_without_installation() {
    for dpi in [1., 1.5, 2.] {
        for prop in ["tennis_ball", "badge", "onigiri", "star"] {
            for v in 0..3 {
                let h = art(prop, None, 13., dpi, v).unwrap();
                unsafe { DestroyCursor(HCURSOR(h.0)).unwrap() }
            }
        }
    }
}

use crate::{chase::*, math::*};
pub struct Tile {
    pub frame: Stage,
    pub camera: Camera,
}
impl Tile {
    pub fn layout(screen: Stage, center: V2, size: f32, yaw: f32) -> Option<Self> {
        let side = (size * 7.44 / 2.).ceil() * 2.;
        let mid = center + vec2(0., PITCH.cos() * 1.03 * size);
        let p = mid - side / 2.;
        if p.cmpge(screen.high).any() || (p + side).cmple(screen.low).any() {
            return None;
        }
        let low = p.round().min(screen.high - side).max(screen.low);
        Some(Self {
            frame: Stage {
                low,
                high: low + side,
            },
            camera: Camera {
                angle: yaw,
                radius: side / (2. * size),
                offset: (mid - (low + side / 2.)) * 2. / side,
                ..Default::default()
            },
        })
    }
}
use crate::{renderer::*, Result};
use windows::{
    core::{w, Interface},
    Win32::{
        Foundation::*,
        Graphics::{
            DirectComposition::*,
            Dxgi::{Common::*, *},
            Gdi::*,
        },
        UI::{HiDpi::*, WindowsAndMessaging::*},
    },
};
pub fn monitors() -> Vec<(Stage, f32)> {
    unsafe extern "system" fn visit(
        m: HMONITOR,
        _: HDC,
        _: *mut RECT,
        p: LPARAM,
    ) -> windows::core::BOOL {
        let mut info = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        if GetMonitorInfoW(m, &mut info).as_bool() {
            let r = info.rcMonitor;
            let (mut x, mut y) = (96, 96);
            let _ = GetDpiForMonitor(m, MDT_EFFECTIVE_DPI, &mut x, &mut y);
            let list = &mut *(p.0 as *mut Vec<(Stage, f32)>);
            list.push((
                Stage::rect(
                    r.left as f32,
                    -r.bottom as f32,
                    (r.right - r.left) as f32,
                    (r.bottom - r.top) as f32,
                ),
                x as f32 / 96.,
            ))
        }
        TRUE
    }
    let mut list = vec![];
    unsafe {
        let _ = EnumDisplayMonitors(
            None,
            None,
            Some(visit),
            LPARAM(&mut list as *mut _ as isize),
        );
    }
    list
}
pub fn passive_style() -> WINDOW_EX_STYLE {
    WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE
}

pub unsafe extern "system" fn glass_proc(h: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    match msg {
        WM_NCHITTEST => LRESULT(HTTRANSPARENT as isize),
        WM_MOUSEACTIVATE => LRESULT(MA_NOACTIVATE as isize),
        WM_ACTIVATE => LRESULT(0),
        WM_NCACTIVATE => LRESULT(1),
        WM_ERASEBKGND => LRESULT(1),
        _ => DefWindowProcW(h, msg, w, l),
    }
}
struct Composition {
    swap: IDXGISwapChain1,
    _device: IDCompositionDevice,
    _target: IDCompositionTarget,
    _visual: IDCompositionVisual,
}
impl Composition {
    unsafe fn new(r: &Renderer, h: HWND, width: u32, height: u32) -> Result<Self> {
        let dx: IDXGIDevice = r.device.cast()?;
        let factory: IDXGIFactory2 = dx.GetAdapter()?.GetParent()?;
        let swap = factory.CreateSwapChainForComposition(
            &r.device,
            &DXGI_SWAP_CHAIN_DESC1 {
                Width: width,
                Height: height,
                Format: BGRA,
                SampleDesc: DXGI_SAMPLE_DESC {
                    Count: 1,
                    Quality: 0,
                },
                BufferUsage: DXGI_USAGE_RENDER_TARGET_OUTPUT,
                BufferCount: 2,
                Scaling: DXGI_SCALING_STRETCH,
                SwapEffect: DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL,
                AlphaMode: DXGI_ALPHA_MODE_PREMULTIPLIED,
                ..Default::default()
            },
            None,
        )?;
        let device: IDCompositionDevice = DCompositionCreateDevice(&dx)?;
        let target = device.CreateTargetForHwnd(h, true)?;
        let visual = device.CreateVisual()?;
        visual.SetContent(&swap)?;
        target.SetRoot(&visual)?;
        device.Commit()?;
        Ok(Self {
            swap,
            _device: device,
            _target: target,
            _visual: visual,
        })
    }
}
pub struct Overlay {
    pub screen: Stage,
    pub dpi: f32,
    h: HWND,
    low: V2,
    dims: V2,
    visible: bool,
    dc: Option<Composition>,
}
impl Drop for Overlay {
    fn drop(&mut self) {
        unsafe {
            let _ = DestroyWindow(self.h);
        }
    }
}
pub unsafe fn dib(w: i32, h: i32, data: &[u8]) -> Result<HBITMAP> {
    assert_eq!(data.len(), w as usize * h as usize * 4);
    let info = BITMAPINFO {
        bmiHeader: BITMAPINFOHEADER {
            biSize: size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: w,
            biHeight: -h,
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB.0,
            ..Default::default()
        },
        ..Default::default()
    };
    let mut ptr = std::ptr::null_mut();
    let bitmap = CreateDIBSection(None, &info, DIB_RGB_COLORS, &mut ptr, None, 0)?;
    std::ptr::copy_nonoverlapping(data.as_ptr(), ptr.cast(), data.len());
    Ok(bitmap)
}
pub unsafe fn paint_layer(hwnd: HWND, w: u32, h: u32, bytes: &[u8]) -> Result<()> {
    let bm = dib(w as i32, h as i32, bytes)?;
    let dc = CreateCompatibleDC(None);
    let old = SelectObject(dc, bm.into());
    let result = UpdateLayeredWindow(
        hwnd,
        None,
        None,
        Some(&SIZE {
            cx: w as i32,
            cy: h as i32,
        }),
        Some(dc),
        Some(&POINT::default()),
        COLORREF(0),
        Some(&BLENDFUNCTION {
            BlendOp: AC_SRC_OVER as u8,
            SourceConstantAlpha: 255,
            AlphaFormat: AC_SRC_ALPHA as u8,
            BlendFlags: 0,
        }),
        ULW_ALPHA,
    );
    SelectObject(dc, old);
    let _ = DeleteDC(dc);
    let _ = DeleteObject(bm.into());
    result?;
    Ok(())
}
impl Overlay {
    pub fn new(r: &Renderer, (screen, dpi): (Stage, f32)) -> Result<Self> {
        unsafe {
            let dims = (vec2(512., 448.) * dpi)
                .round()
                .min(screen.high - screen.low);
            // HTTRANSPARENT only continues the search within the same thread.
            // Layered + transparent lets USER32 skip the entire HWND across processes,
            // including opaque pixels. Keep per-pixel alpha in the composition surface.
            let window = |style| {
                CreateWindowExW(
                    style | passive_style(),
                    w!("DoxieGlass"),
                    w!("Doxie"),
                    WS_POPUP,
                    screen.low.x as i32,
                    -screen.high.y as i32,
                    dims.x as i32,
                    dims.y as i32,
                    None,
                    None,
                    None,
                    None,
                )
            };
            let mut h = window(WS_EX_NOREDIRECTIONBITMAP)?;
            let dc = match SetLayeredWindowAttributes(h, COLORREF(0), 255, LWA_ALPHA)
                .map_err(Into::into)
                .and_then(|_| Composition::new(r, h, dims.x as u32, dims.y as u32))
            {
                Ok(dc) => Some(dc),
                Err(e) => {
                    eprintln!("Layered fallback: {e}");
                    DestroyWindow(h)?;
                    // UpdateLayeredWindow needs a fresh HWND after setting global alpha.
                    h = window(WINDOW_EX_STYLE::default())?;
                    None
                }
            };
            Ok(Self {
                screen,
                dpi,
                h,
                dims,
                low: vec2(screen.low.x, screen.high.y - dims.y),
                visible: false,
                dc,
            })
        }
    }
    pub fn hide(&mut self) {
        if self.visible {
            unsafe {
                let _ = SetWindowPos(
                    self.h,
                    None,
                    0,
                    0,
                    0,
                    0,
                    SWP_HIDEWINDOW | SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOSIZE | SWP_NOMOVE,
                );
            }
            self.visible = false
        }
    }
    pub fn show(&mut self, r: &mut Renderer, center: V2, size: f32, m: Motion) -> Result<()> {
        unsafe {
            let Some(tile) = Tile::layout(self.screen, center, size, m.yaw) else {
                self.hide();
                return Ok(());
            };
            let mid = (tile.frame.low + tile.frame.high) * 0.5;
            if tile.frame.low.cmplt(self.low).any()
                || tile.frame.high.cmpgt(self.low + self.dims).any()
            {
                let low = (mid - self.dims * 0.5)
                    .round()
                    .max(self.screen.low)
                    .min(self.screen.high - self.dims);
                if low != self.low {
                    SetWindowPos(
                        self.h,
                        None,
                        low.x as i32,
                        -(low.y + self.dims.y) as i32,
                        0,
                        0,
                        SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE,
                    )?;
                    self.low = low
                }
            }
            let mut c = r.camera(tile.camera);
            c.radius *= self.dims.y / (tile.frame.high.y - tile.frame.low.y);
            c.aspect = self.dims.x / self.dims.y;
            let offset = center - self.low - self.dims * 0.5;
            c.offset =
                offset * 2. / self.dims + vec2(0., c.center.z * c.elevation.cos() / c.radius);
            let f = Frame {
                camera: c,
                line: (size * 0.118).max(1.46 * self.dpi),
                wire: false,
                opacity: 1.,
                motion: m,
            };
            let (w, h) = (self.dims.x as u32, self.dims.y as u32);
            if let Some(comp) = &self.dc {
                // The composition window moves infrequently. Shade only the pet tile inside it.
                let lo = (tile.frame.low - self.low).max(V2::ZERO);
                let hi = (tile.frame.high - self.low).min(self.dims);
                let clip = RECT {
                    left: lo.x as i32,
                    top: h as i32 - hi.y as i32,
                    right: hi.x as i32,
                    bottom: h as i32 - lo.y as i32,
                };
                r.draw_region(&comp.swap.GetBuffer(0)?, w, h, f, Some(clip))?;
                comp.swap.Present(0, DXGI_PRESENT(0)).ok()?;
            } else {
                let bytes = r.bgra(w, h, f)?;
                paint_layer(self.h, w, h, &bytes)?;
            }
            if !self.visible {
                SetWindowPos(
                    self.h,
                    None,
                    0,
                    0,
                    0,
                    0,
                    SWP_SHOWWINDOW | SWP_NOSIZE | SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE,
                )?;
                self.visible = true
            }
            Ok(())
        }
    }
}

// Ask USER32 from another input queue. Calling glass_proc directly or testing
// from the owner thread would let HTTRANSPARENT mask the original regression.
#[test]
fn cross_thread_hit_through_rendered_glass() -> Result<()> {
    use crate::{application::class, character::Character};
    unsafe {
        class(w!("DoxieGlass"), Some(glass_proc))?;
        let mut renderer = Renderer::new(&Character::biscuit())?;
        let motion = Motion::default();
        renderer.solve(motion, true);
        let screen = monitors()[0];
        let center = (screen.0.low + screen.0.high) * 0.5;
        let point = POINT {
            x: center.x as i32,
            y: -center.y as i32,
        };
        let button = CreateWindowExW(
            WS_EX_NOACTIVATE | WS_EX_TOPMOST | WS_EX_TOOLWINDOW,
            w!("BUTTON"),
            None,
            WS_POPUP,
            point.x - 16,
            point.y - 16,
            32,
            32,
            None,
            None,
            None,
            None,
        )?;
        let _ = ShowWindow(button, SW_SHOWNOACTIVATE);
        // Create glass above the test target, as in production.
        let mut panel = Overlay::new(&renderer, screen)?;
        let shown = panel.show(&mut renderer, center, 15., motion);
        let hit = std::thread::spawn(move || WindowFromPoint(point).0 as usize).join();
        let mut rect = RECT::default();
        let bounds = GetWindowRect(panel.h, &mut rect);
        DestroyWindow(button)?;
        shown?;
        bounds?;
        assert!(IsWindowVisible(panel.h).as_bool() && PtInRect(&rect, point).as_bool());
        assert_eq!(hit.unwrap(), button.0 as usize);
    }
    Ok(())
}

#[test]
fn passive_solid_glass() {
    assert_eq!(passive_style().0 & 0x080800a8, 0x080800a8);
    let source = include_str!("overlay.rs")
        .split("// Ask USER32")
        .next()
        .unwrap();
    assert!(!source.contains("HWND_TOPMOST"));
    assert!(source.contains("opacity: 1.,"));
    assert!(source.contains("SourceConstantAlpha: 255"));
}

use crate::{character::*, chase::*, math::*, skeleton::*, Result};
use bytemuck::{bytes_of, cast_slice};
use std::slice;
use windows::{
    core::{s, PCSTR},
    Win32::{
        Foundation::*,
        Graphics::{
            Direct3D::{Fxc::*, *},
            Direct3D11::*,
            Dxgi::Common::*,
        },
    },
};
pub const BGRA: DXGI_FORMAT = DXGI_FORMAT_B8G8R8A8_UNORM;

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct Scene {
    projection: M4,
    spin: M4,
    eye: V4,
    settings: V4,
    accent: V4,
    accent_style: V4,
    tile: V4,
    sprite: V4,
    motion: V4,
    canvas: V4,
    bones: [M4; 64],
}
#[derive(Clone, Copy)]
pub struct Frame {
    pub camera: Camera,
    pub line: f32,
    pub wire: bool,
    pub opacity: f32,
    pub motion: Motion,
}
struct Surface {
    size: (u32, u32),
    color: ID3D11Texture2D,
    smooth: ID3D11Texture2D,
    view: ID3D11RenderTargetView,
    depth: ID3D11DepthStencilView,
    srv: ID3D11ShaderResourceView,
}
pub struct Renderer {
    pub device: ID3D11Device,
    ctx: ID3D11DeviceContext,
    pub character: Character,
    pub model: Option<Model>,
    mesh: Option<(ID3D11Buffer, ID3D11Buffer)>,
    atlas: Option<ID3D11ShaderResourceView>,
    shape: ID3D11VertexShader,
    cover: ID3D11VertexShader,
    coat: ID3D11PixelShader,
    anime: ID3D11PixelShader,
    contour: ID3D11PixelShader,
    layout: ID3D11InputLayout,
    sampler: ID3D11SamplerState,
    states: [ID3D11RasterizerState; 3],
    uniforms: ID3D11Buffer,
    palette: ID3D11Buffer,
    samples: u32,
    surface: Option<Surface>,
    dog: QuadrupedDoxie,
    biped: BipedChibi,
    player: Playback,
    scene: Scene,
}
macro_rules! create{($obj:ident.$method:ident($($a:expr),*))=>{{let mut out=None;$obj.$method($($a,)*Some(&mut out))?;out.unwrap()}}}
unsafe fn shader(entry: PCSTR, profile: PCSTR) -> Result<Vec<u8>> {
    let src = include_bytes!("../shaders/coat.hlsl");
    let (mut bin, mut err) = (None, None);
    let status = D3DCompile(
        src.as_ptr().cast(),
        src.len(),
        None,
        None,
        None,
        entry,
        profile,
        0,
        0,
        &mut bin,
        Some(&mut err),
    );
    if let Some(e) = err {
        let msg = String::from_utf8_lossy(slice::from_raw_parts(
            e.GetBufferPointer().cast(),
            e.GetBufferSize(),
        ));
        if status.is_err() {
            return Err(msg.into_owned().into());
        }
    }
    status?;
    let b = bin.unwrap();
    Ok(slice::from_raw_parts(b.GetBufferPointer().cast(), b.GetBufferSize()).to_vec())
}
unsafe fn texture(
    d: &ID3D11Device,
    w: u32,
    h: u32,
    fmt: DXGI_FORMAT,
    n: u32,
    bind: u32,
    data: Option<&[u8]>,
) -> Result<ID3D11Texture2D> {
    let desc = D3D11_TEXTURE2D_DESC {
        Width: w,
        Height: h,
        MipLevels: 1,
        ArraySize: 1,
        Format: fmt,
        SampleDesc: DXGI_SAMPLE_DESC {
            Count: n,
            Quality: 0,
        },
        BindFlags: bind,
        Usage: if bind == 0 {
            D3D11_USAGE_STAGING
        } else {
            D3D11_USAGE_DEFAULT
        },
        CPUAccessFlags: if bind == 0 {
            D3D11_CPU_ACCESS_READ.0 as u32
        } else {
            0
        },
        ..Default::default()
    };
    let sub = data.map(|p| D3D11_SUBRESOURCE_DATA {
        pSysMem: p.as_ptr().cast(),
        SysMemPitch: w * 4,
        ..Default::default()
    });
    Ok(create!(d.CreateTexture2D(
        &desc,
        sub.as_ref().map(|s| s as *const _)
    )))
}
impl Renderer {
    pub fn new(ch: &Character) -> Result<Self> {
        unsafe {
            use windows::{core::Interface, Win32::Graphics::Dxgi::*};
            let factory: IDXGIFactory1 = CreateDXGIFactory1()?;
            let create_device =
                |adapter: Option<&IDXGIAdapter>,
                 driver|
                 -> windows::core::Result<(ID3D11Device, ID3D11DeviceContext)> {
                    let (mut device, mut ctx) = (None, None);
                    D3D11CreateDevice(
                        adapter,
                        driver,
                        HMODULE::default(),
                        D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                        Some(&[D3D_FEATURE_LEVEL_11_0]),
                        D3D11_SDK_VERSION,
                        Some(&mut device),
                        None,
                        Some(&mut ctx),
                    )?;
                    Ok((device.unwrap(), ctx.unwrap()))
                };
            // The default "hardware" device can itself be a software adapter on
            // virtual desktops. Probe non-software adapters before using WARP.
            let mut selected = None;
            for n in 0.. {
                let Ok(a) = factory.EnumAdapters1(n) else {
                    break;
                };
                let desc = a.GetDesc1()?;
                if desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32 != 0 {
                    continue;
                }
                let adapter: IDXGIAdapter = a.cast()?;
                match create_device(Some(&adapter), D3D_DRIVER_TYPE_UNKNOWN) {
                    Ok(pair) => {
                        selected = Some(pair);
                        break;
                    }
                    Err(e) => eprintln!("DXGI adapter {n}: {e}"),
                }
            }
            let (d, ctx) = match selected {
                Some(pair) => pair,
                None => {
                    eprintln!("No usable hardware adapter. Using D3D11 WARP.");
                    create_device(None, D3D_DRIVER_TYPE_WARP)?
                }
            };
            Self::on_device(ch, d, ctx)
        }
    }
    // Keep the composition swap chains (and the last visible frame) valid
    // while loading a different character. Never reorder glass on a switch.
    pub fn with_character(&self, ch: &Character) -> Result<Self> {
        Self::on_device(ch, self.device.clone(), self.ctx.clone())
    }
    fn on_device(ch: &Character, d: ID3D11Device, ctx: ID3D11DeviceContext) -> Result<Self> {
        unsafe {
            let samples = [4, 2]
                .into_iter()
                .find(|&n| {
                    [BGRA, DXGI_FORMAT_D32_FLOAT]
                        .iter()
                        .all(|&f| d.CheckMultisampleQualityLevels(f, n).unwrap_or(0) > 0)
                })
                .unwrap_or(1);
            if std::env::var_os("DOXIE_TRACE").is_some() {
                use windows::core::Interface;
                let dx: windows::Win32::Graphics::Dxgi::IDXGIDevice = d.cast()?;
                let desc = dx.GetAdapter()?.GetDesc()?;
                eprintln!(
                    "Adapter {} samples {}",
                    String::from_utf16_lossy(&desc.Description).trim_end_matches(char::from(0)),
                    samples
                );
            }
            let vs = shader(s!("shapeVertex"), s!("vs_5_0"))?;
            let shape = create!(d.CreateVertexShader(&vs, None));
            let cover =
                create!(d.CreateVertexShader(&shader(s!("coverVertex"), s!("vs_5_0"))?, None));
            let ps = |entry| -> Result<_> {
                Ok(create!(
                    d.CreatePixelShader(&shader(entry, s!("ps_5_0"))?, None)
                ))
            };
            let (coat, anime, contour) = (ps(s!("coat"))?, ps(s!("anime"))?, ps(s!("contour"))?);
            let elements = [
                s!("POSITION"),
                s!("NORMAL"),
                s!("BLENDWEIGHT"),
                s!("BLENDINDICES"),
            ]
            .into_iter()
            .enumerate()
            .map(|(i, name)| D3D11_INPUT_ELEMENT_DESC {
                SemanticName: name,
                AlignedByteOffset: i as u32 * 16,
                Format: if i == 3 {
                    DXGI_FORMAT_R32G32B32A32_UINT
                } else {
                    DXGI_FORMAT_R32G32B32A32_FLOAT
                },
                ..Default::default()
            })
            .collect::<Vec<_>>();
            let layout = create!(d.CreateInputLayout(&elements, &vs));
            let sampler = create!(d.CreateSamplerState(&D3D11_SAMPLER_DESC {
                Filter: D3D11_FILTER_MIN_MAG_MIP_LINEAR,
                AddressU: D3D11_TEXTURE_ADDRESS_BORDER,
                AddressV: D3D11_TEXTURE_ADDRESS_BORDER,
                AddressW: D3D11_TEXTURE_ADDRESS_BORDER,
                ComparisonFunc: D3D11_COMPARISON_NEVER,
                MaxAnisotropy: 1,
                ..Default::default()
            }));
            let state = |i| -> Result<_> {
                Ok(create!(d.CreateRasterizerState(&D3D11_RASTERIZER_DESC {
                    FillMode: if i == 1 {
                        D3D11_FILL_WIREFRAME
                    } else {
                        D3D11_FILL_SOLID
                    },
                    CullMode: if i == 2 {
                        D3D11_CULL_NONE
                    } else {
                        D3D11_CULL_BACK
                    },
                    FrontCounterClockwise: TRUE,
                    ScissorEnable: TRUE,
                    DepthClipEnable: TRUE,
                    MultisampleEnable: TRUE,
                    DepthBias: if i == 1 { -3 } else { 0 },
                    DepthBiasClamp: -0.001,
                    SlopeScaledDepthBias: if i == 1 { -1.3 } else { 0. },
                    ..Default::default()
                })))
            };
            let states = [state(0)?, state(1)?, state(2)?];
            let buffer = |data: &[u8], flag: D3D11_BIND_FLAG| -> Result<_> {
                Ok(create!(d.CreateBuffer(
                    &D3D11_BUFFER_DESC {
                        ByteWidth: data.len() as u32,
                        BindFlags: flag.0 as u32,
                        ..Default::default()
                    },
                    Some(&D3D11_SUBRESOURCE_DATA {
                        pSysMem: data.as_ptr().cast(),
                        ..Default::default()
                    })
                )))
            };
            let scene: Scene = bytemuck::Zeroable::zeroed();
            let uniforms = buffer(bytes_of(&scene), D3D11_BIND_CONSTANT_BUFFER)?;
            let mut colors = vec![V4::ZERO; 512 * 4];
            let (mut mesh, mut model, mut atlas) = (None, None, None);
            if let Some(a) = &ch.anime2d {
                let img = Image::load(&ch.root.join(&a.atlas))?;
                let t = texture(
                    &d,
                    img.w,
                    img.h,
                    DXGI_FORMAT_R8G8B8A8_UNORM,
                    1,
                    D3D11_BIND_SHADER_RESOURCE.0 as u32,
                    Some(&img.data),
                )?;
                atlas = Some(create!(d.CreateShaderResourceView(&t, None)));
            } else {
                let m = ch.model()?;
                for (dst, c) in colors
                    .iter_mut()
                    .zip(m.meta.materials.iter().flat_map(|r| r.tones))
                {
                    *dst = V3::from(c).extend(1.)
                }
                mesh = Some((
                    buffer(cast_slice(&m.vertices), D3D11_BIND_VERTEX_BUFFER)?,
                    buffer(cast_slice(&m.indices), D3D11_BIND_INDEX_BUFFER)?,
                ));
                model = Some(m);
            }
            let palette = buffer(cast_slice(&colors), D3D11_BIND_CONSTANT_BUFFER)?;
            Ok(Self {
                device: d,
                ctx,
                character: ch.clone(),
                model,
                mesh,
                atlas,
                shape,
                cover,
                coat,
                anime,
                contour,
                layout,
                sampler,
                states,
                uniforms,
                palette,
                samples,
                surface: None,
                dog: Default::default(),
                biped: Default::default(),
                player: Default::default(),
                scene,
            })
        }
    }
    pub fn bones(&self) -> &[M4] {
        &self.scene.bones
    }
    pub fn solve(&mut self, m: Motion, lock: bool) {
        if let Some(a) = &self.model {
            let j = &a.meta.bones;
            if j.len() == 40 {
                self.scene.bones[..40].copy_from_slice(self.dog.solve(j, m, lock))
            } else {
                self.scene.bones[..28].copy_from_slice(&self.biped.solve(j, m, lock))
            }
        }
    }
    pub fn camera(&self, mut c: Camera) -> Camera {
        if let Some(m) = &self.character.mesh3d {
            c.center.z = m.center_z;
            c.radius *= m.radius_scale
        }
        c
    }
    pub fn canvas_alpha(&self) -> f32 {
        self.scene.canvas.w
    }
    fn prepare(&mut self, f: Frame, w: u32, h: u32) {
        let c = f.camera;
        let m = f.motion;
        let s = &mut self.scene;
        s.projection = c.matrix();
        s.spin = rz(c.angle);
        s.eye = vec4(0., -c.elevation.cos(), c.elevation.sin(), 0.);
        s.settings = vec4(f.line, 1. / w as f32, 1. / h as f32, f.wire as u8 as f32);
        s.canvas = vec4(self.character.ground_anchor_y, 0., 0., f.opacity);
        let px = h as f32 / (2. * c.radius);
        let anchor = c.pixel(V3::ZERO, w, h);
        let perf = &self.character.performance;
        s.accent_style = vec4(
            perf.accent_color[0],
            perf.accent_color[1],
            perf.accent_color[2],
            perf.style_id(),
        );
        let contact = if let Some(a) = &self.character.anime2d {
            let (n, flip) = self.player.frame(m, a);
            let x = 1. / a.cols as f32;
            let y = 1. / a.rows as f32;
            s.tile = vec4((n % a.cols) as f32 * x, (n / a.cols) as f32 * y, x, y);
            let dir = if self.player.left { -1. } else { 1. };
            let size = px * 3.22;
            let sprite_w = if flip { -1. } else { 1. } * a.tile_height as f32 / a.tile_width as f32;
            let (sup_x, sup_y) = a
                .frame_meta
                .get(&n)
                .and_then(|fm| fm.support_uv)
                .map(|[u, v]| (u, v))
                .unwrap_or((0.5, self.character.ground_anchor_y));
            s.canvas.x = sup_y;
            let anchor_adj = anchor + vec2((0.5 - sup_x) / sprite_w * size, 0.);
            s.sprite = vec4(anchor_adj.x, anchor_adj.y, size, sprite_w);
            s.canvas.y = 0.5 / a.tile_width as f32;
            s.canvas.z = 0.5 / a.tile_height as f32;
            s.motion = vec4(
                1. + 0.012 * (m.clock * 2.67).sin() + 0.058 * m.lift()
                    - perf.tap_squash * m.impact()
                    + 0.03 * m.recoil(),
                -perf.bounce_amp * m.travel * (m.phase * TAU).sin().abs(),
                dir * (perf.brake_tilt * m.brake - perf.run_lean * m.travel - 0.05 * m.reach())
                    + 0.19 * m.crash * (m.clock * 16.).sin(),
                0.023 * m.crash * (m.clock * 35.).sin(),
            );
            s.settings.x *= a.outline_width_scale;
            if let Some([u, v]) = a.frame_meta.get(&n).and_then(|fm| fm.contact_uv) {
                let dx0 = u - 0.5;
                let dy0 = v - s.canvas.x;
                let py = dy0 * s.motion.x + s.motion.y;
                let px_off = dx0 / sprite_w + s.motion.z * dy0 + s.motion.w;
                anchor_adj + vec2(px_off, py) * size
            } else {
                anchor_adj + vec2(dir * 0.29, -0.12) * size
            }
        } else {
            let a = self.character.mesh3d.as_ref().unwrap();
            s.settings.x *= a.outline_width_scale;
            let id = if m.paw > 0. {
                &a.tap_contact_bone_left
            } else {
                &a.tap_contact_bone_right
            };
            let j = &self.model.as_ref().unwrap().meta.bones;
            let i = j.iter().position(|b| b.name == *id).unwrap();
            let p = if self.character.id == "biscuit" {
                vec3(1.187, 0.296 * m.paw, 0.032)
            } else {
                j[i].a + a.tap_contact_offset
            };
            c.pixel(s.bones[i].transform_point3(p), w, h)
        };
        let t = (m.tap_time - CONTACT) / 0.136;
        s.accent = if (0.0..1.).contains(&t) {
            vec4(contact.x, contact.y, px * 0.78, t)
        } else {
            V4::ZERO
        }
    }
    pub fn draw(&mut self, target: &ID3D11Texture2D, w: u32, h: u32, f: Frame) -> Result<()> {
        self.draw_region(target, w, h, f, None)
    }
    pub fn draw_region(
        &mut self,
        target: &ID3D11Texture2D,
        w: u32,
        h: u32,
        f: Frame,
        clip: Option<RECT>,
    ) -> Result<()> {
        self.prepare(f, w, h);
        unsafe {
            let d = &self.device;
            let ctx = &self.ctx;
            let rt = D3D11_BIND_RENDER_TARGET.0 as u32;
            if self.surface.as_ref().is_none_or(|s| s.size != (w, h)) {
                let color = texture(
                    d,
                    w,
                    h,
                    BGRA,
                    1,
                    rt | D3D11_BIND_SHADER_RESOURCE.0 as u32,
                    None,
                )?;
                let smooth = if self.samples == 1 {
                    color.clone()
                } else {
                    texture(d, w, h, BGRA, self.samples, rt, None)?
                };
                let z = texture(
                    d,
                    w,
                    h,
                    DXGI_FORMAT_D32_FLOAT,
                    self.samples,
                    D3D11_BIND_DEPTH_STENCIL.0 as u32,
                    None,
                )?;
                let depth = create!(d.CreateDepthStencilView(&z, None));
                let view = create!(d.CreateRenderTargetView(&smooth, None));
                let srv = create!(d.CreateShaderResourceView(&color, None));
                self.surface = Some(Surface {
                    size: (w, h),
                    color,
                    smooth,
                    view,
                    depth,
                    srv,
                })
            }
            let b = self.surface.as_ref().unwrap();
            ctx.RSSetViewports(Some(&[D3D11_VIEWPORT {
                Width: w as f32,
                Height: h as f32,
                MaxDepth: 1.,
                ..Default::default()
            }]));
            ctx.RSSetScissorRects(Some(&[clip.unwrap_or(RECT {
                left: 0,
                top: 0,
                right: w as i32,
                bottom: h as i32,
            })]));
            ctx.ClearRenderTargetView(&b.view, &[0.; 4]);
            ctx.ClearDepthStencilView(&b.depth, D3D11_CLEAR_DEPTH.0, 1., 0);
            ctx.OMSetRenderTargets(Some(&[Some(b.view.clone())]), &b.depth);
            ctx.IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
            let update = |s: &Scene| {
                ctx.UpdateSubresource(&self.uniforms, 0, None, bytes_of(s).as_ptr().cast(), 0, 0)
            };
            update(&self.scene);
            ctx.VSSetConstantBuffers(0, Some(&[Some(self.uniforms.clone())]));
            ctx.PSSetConstantBuffers(
                0,
                Some(&[Some(self.uniforms.clone()), Some(self.palette.clone())]),
            );
            ctx.PSSetSamplers(0, Some(&[Some(self.sampler.clone())]));
            if let Some((vb, ib)) = &self.mesh {
                ctx.IASetInputLayout(&self.layout);
                ctx.IASetVertexBuffers(0, 1, Some(&Some(vb.clone())), Some(&64), Some(&0));
                ctx.IASetIndexBuffer(ib, DXGI_FORMAT_R32_UINT, 0);
                ctx.VSSetShader(&self.shape, None);
                ctx.PSSetShader(&self.coat, None);
                let n = self.model.as_ref().unwrap().indices.len() as u32;
                ctx.RSSetState(&self.states[0]);
                ctx.DrawIndexed(n, 0, 0);
                if f.wire {
                    self.scene.settings.w = 2.;
                    update(&self.scene);
                    ctx.RSSetState(&self.states[1]);
                    ctx.DrawIndexed(n, 0, 0)
                }
            } else {
                ctx.RSSetState(&self.states[2]);
                ctx.VSSetShader(&self.cover, None);
                ctx.PSSetShader(&self.anime, None);
                ctx.PSSetShaderResources(0, Some(&[self.atlas.clone()]));
                ctx.Draw(3, 0)
            }
            ctx.OMSetRenderTargets(None, None);
            if self.samples > 1 {
                ctx.ResolveSubresource(&b.color, 0, &b.smooth, 0, BGRA)
            }
            let output = create!(d.CreateRenderTargetView(target, None));
            if clip.is_some() {
                ctx.ClearRenderTargetView(&output, &[0.; 4]);
            }
            ctx.OMSetRenderTargets(Some(&[Some(output)]), None);
            ctx.RSSetState(&self.states[2]);
            ctx.VSSetShader(&self.cover, None);
            ctx.PSSetShader(&self.contour, None);
            ctx.PSSetShaderResources(0, Some(&[Some(b.srv.clone())]));
            ctx.Draw(3, 0);
            ctx.PSSetShaderResources(0, Some(&[None]));
            ctx.OMSetRenderTargets(None, None);
            Ok(())
        }
    }
    pub fn bgra(&mut self, w: u32, h: u32, f: Frame) -> Result<Vec<u8>> {
        unsafe {
            let t = texture(
                &self.device,
                w,
                h,
                BGRA,
                1,
                D3D11_BIND_RENDER_TARGET.0 as u32,
                None,
            )?;
            self.draw(&t, w, h, f)?;
            let read = texture(&self.device, w, h, BGRA, 1, 0, None)?;
            self.ctx.CopyResource(&read, &t);
            let mut map = D3D11_MAPPED_SUBRESOURCE::default();
            self.ctx.Map(&read, 0, D3D11_MAP_READ, 0, Some(&mut map))?;
            let mut out = Vec::with_capacity((w * h * 4) as usize);
            for y in 0..h {
                out.extend_from_slice(slice::from_raw_parts(
                    map.pData.cast::<u8>().add((map.RowPitch * y) as usize),
                    w as usize * 4,
                ))
            }
            self.ctx.Unmap(&read, 0);
            Ok(out)
        }
    }
    pub fn render_to_rgba(&mut self, w: u32, h: u32, f: Frame) -> Result<Vec<u8>> {
        self.solve(f.motion, false);
        let mut data = self.bgra(w, h, f)?;
        for p in data.chunks_exact_mut(4) {
            p.swap(0, 2);
            if p[3] > 0 {
                for i in 0..3 {
                    p[i] = ((p[i] as u32 * 255 + p[3] as u32 / 2) / p[3] as u32).min(255) as u8
                }
            }
        }
        Ok(data)
    }
}

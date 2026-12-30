//! GPU-only backdrop blur for the mobile dock and scrolling app bar.
use epaint::{ClippedPrimitive, Mesh, PaintCallback, Primitive, emath::Rect};
use std::sync::Arc;

/// A marker in paint order, not a draw callback inside a render pass.
/// The opaque mesh is used when the surface does not support the blur path.
pub struct BackdropFrost {
    pub radius: f32,
    pub tint: [f32; 4],
    pub fallback: Mesh,
    /// Composite opacity. The blur axes and tint remain independent.
    pub opacity: f32,
    /// None keeps the floating dock's material. Some is a tint-free vertical
    /// header blur whose strength fades smoothly to zero at its lower edge.
    pub vertical_fade: Option<f32>,
    /// A floating menu/suggestion panel has its own ordered backdrop.
    pub popup: bool,
}

impl BackdropFrost {
    pub fn callback(self, rect: Rect) -> PaintCallback {
        PaintCallback {
            rect,
            callback: Arc::new(self),
        }
    }
}

pub(crate) fn marker(job: &ClippedPrimitive) -> Option<(&BackdropFrost, Rect)> {
    let Primitive::Callback(cb) = &job.primitive else {
        return None;
    };
    Some((cb.callback.downcast_ref::<BackdropFrost>()?, cb.rect))
}

#[derive(Clone, Copy)]
pub(crate) struct Plan {
    pub screen: [u32; 2],
    pub low: [u32; 2],
    pub scissor: [u32; 4],
    pub slot: usize,
    opacity: f32,
    params: [[f32; 4]; 5],
}

impl Plan {
    pub fn new(job: &ClippedPrimitive, screen: [u32; 2], ppp: f32) -> Option<Self> {
        let (f, rect) = marker(job)?;
        if !rect.is_positive() || !ppp.is_finite() || ppp <= 0.0 || screen[0] == 0 || screen[1] == 0
        {
            return None;
        }
        let dock = [
            rect.min.x * ppp,
            rect.min.y * ppp,
            rect.width() * ppp,
            rect.height() * ppp,
        ];
        let visible = rect.intersect(job.clip_rect);
        if !visible.is_positive() {
            return None;
        }
        let bounds = |r: Rect| {
            let x = (r.min.x * ppp).floor().clamp(0.0, screen[0] as f32) as u32;
            let y = (r.min.y * ppp).floor().clamp(0.0, screen[1] as f32) as u32;
            let right = (r.max.x * ppp).ceil().clamp(x as f32, screen[0] as f32) as u32;
            let bottom = (r.max.y * ppp).ceil().clamp(y as f32, screen[1] as f32) as u32;
            [x, y, right - x, bottom - y]
        };
        let scissor = bounds(visible);
        if scissor[2] == 0 || scissor[3] == 0 {
            return None;
        }
        // A generous source border keeps blur samples near the lens edge on the
        // real backdrop, not a clamped copy of the dock's outermost pixels.
        let roi = bounds(rect.expand(42.0));
        // Roughly four logical points per low-res texel, regardless of density.
        // A contiguous Gaussian then blurs the text without widely spaced taps.
        let divisor = (ppp * 4.0).round().clamp(4.0, 12.0) as u32;
        let low = [roi[2].div_ceil(divisor).max(1), roi[3].div_ceil(divisor).max(1)];
        let step = 1.0;
        let params = [
            roi.map(|v| v as f32),
            dock,
            [
                screen[0] as f32,
                screen[1] as f32,
                low[0] as f32,
                low[1] as f32,
            ],
            [step, 0.0, f.radius * ppp, f.vertical_fade.unwrap_or(0.0).clamp(0.0, 1.0)],
            f.tint,
        ];
        Some(Self {
            screen,
            low,
            scissor,
            slot: if f.popup { 2 } else { usize::from(f.vertical_fade.is_some()) },
            opacity: f.opacity.clamp(0.0, 1.0),
            params,
        })
    }
}

struct Targets {
    scene: wgpu::TextureView,
    a: wgpu::TextureView,
    b: wgpu::TextureView,
    groups: [wgpu::BindGroup; 4],
    screen: [u32; 2],
    low: [u32; 2],
}

pub(crate) struct BackdropGpu {
    pub format: wgpu::TextureFormat,
    layout: wgpu::BindGroupLayout,
    sampler: wgpu::Sampler,
    uniforms: [wgpu::Buffer; 4],
    targets: Option<Targets>,
    copy: wgpu::RenderPipeline,
    downsample: wgpu::RenderPipeline,
    blur: wgpu::RenderPipeline,
    composite: wgpu::RenderPipeline,
}

impl BackdropGpu {
    pub fn new(device: &wgpu::Device, format: wgpu::TextureFormat) -> Self {
        let shader = device.create_shader_module(wgpu::include_wgsl!("backdrop.wgsl"));
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("mobile_backdrop"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                // Header only: exact, unfiltered wallpaper color just above the
                // safe-area boundary. This reuses the existing captured scene.
                wgpu::BindGroupLayoutEntry {
                    binding: 3,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
            ],
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("mobile_backdrop"),
            bind_group_layouts: &[Some(&layout)],
            immediate_size: 0,
        });
        let pipeline = |entry, blend| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(entry),
                layout: Some(&pipeline_layout),
                vertex: wgpu::VertexState {
                    module: &shader,
                    entry_point: Some("vs_main"),
                    compilation_options: Default::default(),
                    buffers: &[],
                },
                fragment: Some(wgpu::FragmentState {
                    module: &shader,
                    entry_point: Some(entry),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState {
                        format,
                        blend,
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                }),
                primitive: Default::default(),
                depth_stencil: None,
                multisample: Default::default(),
                multiview_mask: None,
                cache: None,
            })
        };
        let copy = pipeline("fs_copy", None);
        let downsample = pipeline("fs_downsample", None);
        let blur = pipeline("fs_blur", None);
        let composite = pipeline(
            "fs_composite",
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
        );
        Self {
            format,
            layout,
            sampler: device.create_sampler(&wgpu::SamplerDescriptor {
                label: Some("mobile_backdrop"),
                min_filter: wgpu::FilterMode::Linear,
                mag_filter: wgpu::FilterMode::Linear,
                ..Default::default()
            }),
            uniforms: std::array::from_fn(|_| {
                device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some("mobile_backdrop"),
                    size: 80,
                    usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                    mapped_at_creation: false,
                })
            }),
            targets: None,
            copy,
            downsample,
            blur,
            composite,
        }
    }

    pub fn prepare(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, plan: Plan) {
        if self
            .targets
            .as_ref()
            .is_none_or(|t| t.screen != plan.screen || t.low != plan.low)
        {
            let texture = |size: [u32; 2]| {
                device
                    .create_texture(&wgpu::TextureDescriptor {
                        label: Some("mobile_backdrop"),
                        size: wgpu::Extent3d {
                            width: size[0],
                            height: size[1],
                            depth_or_array_layers: 1,
                        },
                        mip_level_count: 1,
                        sample_count: 1,
                        dimension: wgpu::TextureDimension::D2,
                        format: self.format,
                        usage: wgpu::TextureUsages::RENDER_ATTACHMENT
                            | wgpu::TextureUsages::TEXTURE_BINDING,
                        view_formats: &[],
                    })
                    .create_view(&Default::default())
            };
            let scene = texture(plan.screen);
            let a = texture(plan.low);
            let b = texture(plan.low);
            let groups = std::array::from_fn(|i| {
                device.create_bind_group(&wgpu::BindGroupDescriptor {
                    label: Some("mobile_backdrop"),
                    layout: &self.layout,
                    entries: &[
                        wgpu::BindGroupEntry {
                            binding: 0,
                            resource: wgpu::BindingResource::TextureView(match i {
                                0 => &scene,
                                1 | 3 => &a,
                                _ => &b,
                            }),
                        },
                        wgpu::BindGroupEntry {
                            binding: 1,
                            resource: wgpu::BindingResource::Sampler(&self.sampler),
                        },
                        wgpu::BindGroupEntry {
                            binding: 2,
                            resource: self.uniforms[i].as_entire_binding(),
                        },
                        wgpu::BindGroupEntry {
                            binding: 3,
                            resource: wgpu::BindingResource::TextureView(&scene),
                        },
                    ],
                })
            });
            self.targets = Some(Targets {
                scene,
                a,
                b,
                groups,
                screen: plan.screen,
                low: plan.low,
            });
        }
        let mut vertical = plan.params;
        vertical[3][1] = vertical[3][0];
        vertical[3][0] = 0.0;
        let mut composite = plan.params;
        // The composite does not blur along an axis; keep its spare y slot
        // for panel opacity without changing either filtering pass.
        composite[3][1] = plan.opacity;
        for (i, params) in [plan.params, plan.params, vertical, composite]
            .iter()
            .enumerate()
        {
            queue.write_buffer(&self.uniforms[i], 0, bytemuck::cast_slice(params));
        }
    }

    /// Keep pipelines cached but release the popup's viewport/ROI textures
    /// when it closes, rather than retaining another full-sized scene.
    pub fn release_targets(&mut self) {
        self.targets = None;
    }

    pub fn scene(&self) -> &wgpu::TextureView {
        &self.targets.as_ref().expect("prepare backdrop first").scene
    }

    pub fn filter(&self, encoder: &mut wgpu::CommandEncoder) {
        let t = self.targets.as_ref().expect("prepare backdrop first");
        for (pipeline, target, group) in [
            (&self.downsample, &t.a, &t.groups[0]),
            (&self.blur, &t.b, &t.groups[1]),
            (&self.blur, &t.a, &t.groups[2]),
        ] {
            let mut pass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("mobile_backdrop_filter"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: target,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                        store: wgpu::StoreOp::Store,
                    },
                    depth_slice: None,
                })],
                ..Default::default()
            });
            pass.set_pipeline(pipeline);
            pass.set_bind_group(0, group, &[]);
            pass.draw(0..3, 0..1);
        }
    }

    pub fn composite(&self, pass: &mut wgpu::RenderPass<'static>, plan: Plan) {
        let t = self.targets.as_ref().expect("prepare backdrop first");
        pass.set_pipeline(&self.copy);
        pass.set_bind_group(0, &t.groups[0], &[]);
        pass.draw(0..3, 0..1);
        pass.set_scissor_rect(
            plan.scissor[0],
            plan.scissor[1],
            plan.scissor[2],
            plan.scissor[3],
        );
        pass.set_pipeline(&self.composite);
        pass.set_bind_group(0, &t.groups[3], &[]);
        pass.draw(0..3, 0..1);
    }
}

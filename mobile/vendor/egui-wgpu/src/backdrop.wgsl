// Vyn mobile: all rectangles are top-left origin in full-resolution physical pixels.
// Premultiplied blending only for fs_composite; replace/no blend for all other passes.
// Shader operates in sampled texture's color domain. Supply tint in that same domain.
struct P {
    roi: vec4f,  // padded, clipped full-res source x y w h
    dock: vec4f, // visible glass x y w h
    sizes: vec4f, // full screen w h, actual low-res texture w h
    blur: vec4f, // separable x/y stride (y is opacity only in composite), radius px, header fade strength
    tint: vec4f, // straight RGBA; alpha is the *tint mix*, not the panel opacity
};
@group(0) @binding(0) var src: texture_2d<f32>;
@group(0) @binding(1) var linear_sampler: sampler;
@group(0) @binding(2) var<uniform> p: P;
@group(0) @binding(3) var full_scene: texture_2d<f32>;

struct VertexOutput {
    @builtin(position) position: vec4f,
};
@vertex
fn vs_main(@builtin(vertex_index) i: u32) -> VertexOutput {
    // Full guard_rgb, as in egui-wgpu's texture_copy.wgsl; no vertex buffer.
    let x = f32((i >> 1u) & 1u) * 4.0 - 1.0;
    let y = f32(min(i, 1u)) * 4.0 - 3.0;
    return VertexOutput(vec4f(x, y, 0.0, 1.0));
}

fn sample_at(uv: vec2f) -> vec4f {
    return textureSampleLevel(src, linear_sampler, uv, 0.0);
}
@fragment
fn fs_copy(vertex: VertexOutput) -> @location(0) vec4f {
    return textureLoad(src, vec2i(vertex.position.xy), 0);
}
@fragment
fn fs_downsample(vertex: VertexOutput) -> @location(0) vec4f {
    let dst_px_in_src = p.roi.zw / p.sizes.zw;
    let uv = (p.roi.xy + vertex.position.xy * dst_px_in_src) / p.sizes.xy;
    // Integrate the whole cell (up to 12x12 physical pixels) rather than
    // dropping samples between large-stride blur taps. Each linear fetch
    // covers roughly 2x2 source pixels; at high density the target is smaller.
    let taps = clamp(vec2i(ceil(dst_px_in_src * 0.5)), vec2i(2), vec2i(6));
    var color = vec4f(0.0);
    for (var y = 0; y < taps.y; y += 1) {
        for (var x = 0; x < taps.x; x += 1) {
            let offset = ((vec2f(f32(x), f32(y)) + 0.5) / vec2f(taps) - 0.5)
                * dst_px_in_src / p.sizes.xy;
            color += sample_at(uv + offset);
        }
    }
    return color / f32(taps.x * taps.y);
}
@fragment
fn fs_blur(vertex: VertexOutput) -> @location(0) vec4f {
    let uv = vertex.position.xy / p.sizes.zw;
    let step_uv = p.blur.xy / p.sizes.zw;
    // Separable 13-tap Gaussian, folded into 7 bilinear fetches per low-res pixel.
    var color = 0.19648255 * sample_at(uv);
    let o1 = 1.41176471 * step_uv;
    let o2 = 3.29411765 * step_uv;
    let o3 = 5.17647059 * step_uv;
    color += 0.29690696 * (sample_at(uv - o1) + sample_at(uv + o1));
    color += 0.09447040 * (sample_at(uv - o2) + sample_at(uv + o2));
    color += 0.01038136 * (sample_at(uv - o3) + sample_at(uv + o3));
    return color;
}
@fragment
fn fs_composite(vertex: VertexOutput) -> @location(0) vec4f {
    let pos = vertex.position.xy;
    if p.blur.w > 0.0 {
        // The safe area above the scrolled page still contains the actual
        // animated theme. At the first pixel match that row exactly, even if
        // bright album art is touching the header, then reveal a tinted blur.
        let y = clamp((pos.y - p.dock.y - 0.5) / max(p.dock.w - 0.5, 1.0), 0.0, 1.0);
        let x = i32(clamp(floor(pos.x), 0.0, p.sizes.x - 1.0));
        let safe_top = i32(floor(p.dock.y));
        var theme_rgb = p.tint.rgb;
        if safe_top > 0 {
            theme_rgb = textureLoad(full_scene, vec2i(x, safe_top - 1), 0).rgb;
        }
        let uv = (pos - p.roi.xy) / p.roi.zw;
        let blurred = sample_at(uv).rgb;
        let theme_mix = mix(1.0, 0.66, smoothstep(0.0, 0.55, y));
        let glass = mix(blurred, theme_rgb, theme_mix);
        let opacity = p.blur.w * (1.0 - smoothstep(0.18, 1.0, y));
        return vec4f(glass * opacity, opacity);
    }
    let half_extent = p.dock.zw * 0.5;
    let center = p.dock.xy + half_extent;
    let radius = clamp(p.blur.z, 0.0, min(half_extent.x, half_extent.y));
    let q = abs(pos - center) - (half_extent - vec2f(radius));
    let sd = length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - radius;
    let mask = (1.0 - smoothstep(-0.5, 0.5, sd)) * clamp(p.blur.y, 0.0, 1.0);
    let uv = (pos - p.roi.xy) / p.roi.zw;
    let scene = sample_at(uv).rgb;
    let t = clamp(p.tint.a, 0.0, 1.0);
    let blend = mix(scene, p.tint.rgb, t);
    let weights = vec3f(0.2126, 0.7152, 0.0722);
    let y = dot(blend, weights);
    let tint_y = dot(p.tint.rgb, weights);
    var base = blend;
    // Only correct extreme brightness; normally the actual blurred hue is untouched.
    if tint_y < 0.5 && y > 0.34 {
        let guard_rgb = p.tint.rgb * min(1.0, 0.30 / max(tint_y, 0.001));
        let amount = clamp((y - 0.34) / max(y - dot(guard_rgb, weights), 0.001), 0.0, 1.0);
        base = mix(blend, guard_rgb, amount);
    } else if tint_y >= 0.5 && y < 0.74 {
        let lift = clamp((0.78 - tint_y) / max(1.0 - tint_y, 0.001), 0.0, 1.0);
        let guard_rgb = mix(p.tint.rgb, vec3f(1.0), lift);
        let amount = clamp((0.74 - y) / max(dot(guard_rgb, weights) - y, 0.001), 0.0, 1.0);
        base = mix(blend, guard_rgb, amount);
    }
    // A hairline highlight follows the inside rim; do not overlay a second flat body.
    let height_fraction = clamp((pos.y - p.dock.y) / max(p.dock.w, 1.0), 0.0, 1.0);
    let rim = smoothstep(-2.2, -0.55, sd) * mix(0.075, 0.026, height_fraction);
    let glass = mix(base, vec3f(1.0), rim);
    return vec4f(glass * mask, mask);
}

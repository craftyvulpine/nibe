import nibe_gpu::filtering::bspline::{prefilter_cubic_bspline_2d, prefilter_cubic_bspline_3d};

@group(0) @binding(0) var src: texture_2d<f32>;
@group(0) @binding(1) var dst: texture_storage_2d<rgba16float, write>;
// Unit axis in xyz, one in w for repeat.
@group(0) @binding(2) var<uniform> settings: vec4f;
@group(0) @binding(3) var volume: texture_3d<f32>;
@group(0) @binding(4) var<storage, read> probes: array<vec4i>;
@group(0) @binding(5) var<storage, read_write> results: array<vec4f>;
@group(0) @binding(6) var dst_volume: texture_storage_3d<rgba16float, write>;

// Read coefficients before storage rounding, one per probe.
@compute @workgroup_size(64)
fn coefficient_2d(@builtin(global_invocation_id) id: vec3u) {
    if id.x >= arrayLength(&probes) { return; }
    let p = probes[id.x];
    results[id.x] = prefilter_cubic_bspline_2d(src, p.xy, u32(p.w), vec2i(settings.xy), settings.w != 0.0);
}

@compute @workgroup_size(64)
fn coefficient_3d(@builtin(global_invocation_id) id: vec3u) {
    if id.x >= arrayLength(&probes) { return; }
    let p = probes[id.x];
    results[id.x] = prefilter_cubic_bspline_3d(volume, p.xyz, u32(p.w), vec3i(settings.xyz), settings.w != 0.0);
}

// The example in filtering::bspline, with the axis and edge rule set by the host.
@compute @workgroup_size(8, 8)
fn pass_2d(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy >= textureDimensions(src)) { return; }
    let c = prefilter_cubic_bspline_2d(src, vec2i(id.xy), 0u, vec2i(settings.xy), settings.w != 0.0);
    textureStore(dst, id.xy, c);
}

// The test volume fits in one workgroup.
@compute @workgroup_size(4, 4, 4)
fn pass_3d(@builtin(global_invocation_id) id: vec3u) {
    if any(id >= textureDimensions(volume)) { return; }
    let c = prefilter_cubic_bspline_3d(volume, vec3i(id), 0u, vec3i(settings.xyz), settings.w != 0.0);
    textureStore(dst_volume, id, c);
}

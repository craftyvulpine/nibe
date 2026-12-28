// Generated from src/shaders/filtering/bspline.wesl.j2. Do not edit.
//! Prepare an image or volume for [cubic B-spline sampling](nibe_gpu::sampling::cubic::sample_cubic_bspline)
//! that passes through the original texels. Skip this step if you want a blur.
//!
//! Run [`prefilter_cubic_bspline`] once per axis at each mip level you use.
//! Start each level from the original image at that resolution.
//! Read the previous pass's output and write to a separate texture of the
//! same size. For colour, work in linear light with premultiplied alpha.
//!
//! ### Matching the sampler
//!
//! Choose `wrap` for each axis separately.
//!
//! - For `repeat`, pass `true` to join the ends.
//! - For `mirror-repeat` and `clamp-to-edge`, pass `false`. Both use the
//!   edge coefficient as the first one outside, the only one that contributes
//!   at a texel centre. They can give different values closer to the edge.
//!
//! This pass prepares rows for a sampler that clamps or mirrors along X.
//! Dispatch one invocation per texel. For columns, bind the result as `src`
//! and pass `vec2i(0, 1)` and the choice of `wrap` for Y. For a volume,
//! use [`prefilter_cubic_bspline_3d`] and add a third pass with
//! `vec3i(0, 0, 1)`.
//!
//! ```wesl
//! import nibe_gpu::filtering::bspline::prefilter_cubic_bspline_2d;
//!
//! @group(0) @binding(0) var src: texture_2d<f32>;
//! @group(0) @binding(1) var dst: texture_storage_2d<rgba16float, write>;
//!
//! @compute @workgroup_size(8, 8)
//! fn horizontal(@builtin(global_invocation_id) id: vec3u) {
//!     if any(id.xy >= textureDimensions(src)) { return; }
//!     let c = prefilter_cubic_bspline_2d(src, vec2i(id.xy), 0u, vec2i(1, 0), false);
//!     textureStore(dst, id.xy, c);
//! }
//! ```
//!
//! ### Range and accuracy
//!
//! Store intermediate and final coefficients in a signed floating-point format
//! such as `rgba16float`. Allow up to three times the largest absolute input
//! per axis. For inputs in [0, 1], the exact coefficients can range from
//! -1 to 2 after one pass, -4 to 5 after two and -13 to 14 after three.
//! The sampled curve can overshoot too. Clamp only after sampling. Keep
//! all inputs and coefficients finite, including after conversion to the
//! storage format. The largest finite half float is 65504.
//!
//! Each pass uses 27 loads. Omitting more distant texels changes a coefficient
//! by less than 4.7e-8 times the largest absolute input to that pass, before
//! rounding. Storage and the sampler's linear blends can introduce larger
//! errors, especially where neighbouring coefficients differ sharply. For
//! higher precision, store `rgba32float` and use
//! [B-spline weights](nibe_gpu::sampling::filter_weights::cubic_bspline_weights)
//! with `textureLoad`, or enable `float32-filterable` to use a sampler.

import nibe_gpu::math::consts::sqrt_3;
import nibe_gpu::sampling::load::{
    load_mirrored_2d_f32,
    load_mirrored_3d_f32,
    load_wrapped_2d_f32,
    load_wrapped_3d_f32
};

// The inverse of [1, 4, 1] / 6 has weights sqrt(3) * pole^abs(i).
// Beyond radius 13 their absolute sum is 2 * sqrt(3) * |pole|^14 / (1 - |pole|).
const pole = sqrt_3 - 2.0;

/// Returns one cubic B-spline coefficient at `coord` after prefiltering
/// along `axis`, independently per channel. Run once along each axis before
/// [sampling](nibe_gpu::sampling::cubic::sample_cubic_bspline).
///
/// Set one component of `axis` to 1 and the others to 0. Pass `true` for
/// `wrap` if the sampler repeats on this axis, `false` if it clamps or mirrors.
/// An axis of length one leaves the input unchanged apart from rounding.
///
/// Supply an in-bounds `coord` at a valid mip `level` of a sampled
/// `texture_2d<f32>`. Reads with `textureLoad` after format conversion.
/// Store results in a separate signed floating-point texture.
/// Expect absolute error within 2^-18 times the largest input magnitude
/// in each channel, including truncation but before storing the result.
///
/// @family prefilter_cubic_bspline
/// @variant dim=2d
@must_use
public fn prefilter_cubic_bspline_2d(
    src: texture_2d<f32>,
    coord: vec2i,
    level: u32,
    axis: vec2i,
    wrap: bool,
) -> vec4f {
    // Evaluate from the outside in. Mirroring the data repeats the endpoint
    // of the coefficient sequence too, as required by both nonperiodic modes.
    var sum = vec4f(0.0);
    for(var i = 13i; i > 0i; i--) {
        let d = i * axis;
        var pair: vec4f;
        if wrap {
            pair = load_wrapped_2d_f32(src, coord - d, level)
                + load_wrapped_2d_f32(src, coord + d, level);
        } else {
            pair = load_mirrored_2d_f32(src, coord - d, level)
                + load_mirrored_2d_f32(src, coord + d, level);
        }
        sum = pair + pole * sum;
    }
    return sqrt_3 * (textureLoad(src, coord, level) + pole * sum);
}

/// Returns one cubic B-spline coefficient at `coord` after prefiltering
/// along `axis`, independently per channel. Run once along each axis before
/// [sampling](nibe_gpu::sampling::cubic::sample_cubic_bspline).
///
/// Set one component of `axis` to 1 and the others to 0. Pass `true` for
/// `wrap` if the sampler repeats on this axis, `false` if it clamps or mirrors.
/// An axis of length one leaves the input unchanged apart from rounding.
///
/// Supply an in-bounds `coord` at a valid mip `level` of a sampled
/// `texture_3d<f32>`. Reads with `textureLoad` after format conversion.
/// Store results in a separate signed floating-point texture.
/// Expect absolute error within 2^-18 times the largest input magnitude
/// in each channel, including truncation but before storing the result.
///
/// @family prefilter_cubic_bspline
/// @variant dim=3d
@must_use
public fn prefilter_cubic_bspline_3d(
    src: texture_3d<f32>,
    coord: vec3i,
    level: u32,
    axis: vec3i,
    wrap: bool,
) -> vec4f {
    // Evaluate from the outside in. Mirroring the data repeats the endpoint
    // of the coefficient sequence too, as required by both nonperiodic modes.
    var sum = vec4f(0.0);
    for(var i = 13i; i > 0i; i--) {
        let d = i * axis;
        var pair: vec4f;
        if wrap {
            pair = load_wrapped_3d_f32(src, coord - d, level)
                + load_wrapped_3d_f32(src, coord + d, level);
        } else {
            pair = load_mirrored_3d_f32(src, coord - d, level)
                + load_mirrored_3d_f32(src, coord + d, level);
        }
        sum = pair + pole * sum;
    }
    return sqrt_3 * (textureLoad(src, coord, level) + pole * sum);
}

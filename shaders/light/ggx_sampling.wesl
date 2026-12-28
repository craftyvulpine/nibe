// Generated from src/shaders/light/ggx_sampling.wesl.j2. Do not edit.
//! Sample reflected rays on glossy surfaces. Directions that contribute more to
//! the highlight are more likely to be chosen.
//!
//! Use these functions in a path tracer to estimate the GGX highlight described
//! by [`specular_ggx`](nibe_gpu::light::brdf::specular_ggx). Each random
//! direction gives one sample of the incoming light.
//!
//! - Pick a ray with [`ggx_sample_reflection`]. Multiply the light it finds by
//!   [`ggx_reflection_weight`] and the Fresnel term, which describes how
//!   reflectance varies with angle.
//! - Trace only rays with `z > 0`. Some sampled rays still point into the
//!   surface or along it (`z <= 0`). Count each of these as a black sample
//!   when averaging the light.
//! - Use the probability density from [`ggx_reflection_pdf`] to combine these
//!   samples with others, such as rays aimed directly at lights.
//! - GGX models a rough surface as tiny mirrors called microfacets. To sample
//!   their orientations directly, use [`ggx_sample_visible_normal`] and
//!   [`ggx_visible_normal_pdf`].
//!
//! Sampling only microfacets visible to the viewer wastes fewer rays at shallow
//! angles. This uses Dupuy and Benyoub's [spherical cap
//! sampling](https://arxiv.org/abs/2306.05044) (2023). To waste fewer rays,
//! [`ggx_sample_reflection`] also skips a range of microfacet orientations
//! that can only reflect rays into the surface. Eto and Tokuyoshi describe
//! the same bound in [Bounded VNDF Sampling for Smith-GGX
//! Reflections](https://doi.org/10.1145/3610543.3626163) (2023).
//!
//! ### Directions
//!
//! Use unit direction vectors pointing away from the surface. In local
//! coordinates the surface normal points along `+z`. Build this frame with
//! [`orthonormal_basis`](nibe_gpu::transforms::frame::orthonormal_basis).
//! Multiply by its transpose to convert to local coordinates and by the frame
//! to convert back.
//!
//! Point `view` towards the viewer, back along the incoming ray. Its `z`
//! component (`n_dot_v`) must be in [0, 1]. If interpolation or normal mapping
//! tilts the surface normal away from the viewer, correct it or skip the
//! surface.
//!
//! ### Roughness
//!
//! Set `alpha` to the highlight width used by
//! [`specular_ggx`](nibe_gpu::light::brdf::specular_ggx). All functions require
//! [2^-20, 4]. Most materials use 1 or less.
//!
//! For `alpha` below about 0.001, consider reflecting the ray directly. The
//! surface looks almost mirror-like and rounding reduces the accuracy of
//! [`ggx_reflection_pdf`].
//!
//! ### Estimating reflected light
//!
//! Average `fresnel * weight * radiance` over many rays. Here `radiance` is the
//! light arriving along each sampled direction. The weight accounts for the
//! surface response (BRDF), the light's cosine and the sampling density.
//! Dividing by the density again would give the wrong brightness.
//!
//! Count rays below the surface as black samples with weight 0. Replacing them
//! with new samples makes the average too bright.
//!
//! ```wesl
//! import nibe_gpu::light::fresnel::fresnel_schlick_vec3f;
//! import nibe_gpu::light::ggx_sampling::{ggx_reflection_weight, ggx_sample_reflection};
//! import nibe_gpu::transforms::frame::orthonormal_basis;
//!
//! struct Bounce {
//!     direction: vec3f,
//!     // Multiply the light found along `direction` by this.
//!     throughput: vec3f,
//! }
//!
//! // `ray` travels towards the surface. `u` holds two uniform random numbers.
//! fn glossy_bounce(ray: vec3f, normal: vec3f, f0: vec3f, alpha: f32, u: vec2f) -> Bounce {
//!     let frame = orthonormal_basis(normal);
//!     let view = -ray * frame;
//!     let to_light = ggx_sample_reflection(view, alpha, u);
//!
//!     // No light arrives from below the surface.
//!     if to_light.z <= 0.0 {
//!         return Bounce(frame * to_light, vec3f(0.0));
//!     }
//!
//!     let weight = ggx_reflection_weight(to_light.z, view.z, alpha);
//!     let half_vector = normalize(view + to_light);
//!     let fresnel = fresnel_schlick_vec3f(saturate(dot(view, half_vector)), f0);
//!     return Bounce(frame * to_light, fresnel * weight);
//! }
//! ```

import nibe_gpu::light::brdf::visibility_smith_ggx;
import nibe_gpu::math::consts::{below_pi_f32, frac_1_pi};

// Use the largest `f32` below one to keep samples inside the cap.
const below_one: f32 = 0.99999994;

// Evaluates the GGX normal density along `m`. Its length can differ from 1,
// provided squaring the length neither underflows nor overflows.
//
// Use `m.xy` for the squared sine to resolve narrow highlights even when the
// cosine rounds to 1. The density matches `light::brdf::distribution_ggx`.
fn distribution_along(m: vec3f, alpha: f32) -> f32 {
    let width = alpha * alpha * m.z * m.z + dot(m.xy, m.xy);
    let ratio = alpha * dot(m, m) / width;
    return ratio * ratio * frac_1_pi;
}

// With the light directly overhead, Smith visibility gives $`G_1(v)/(4 n \cdot v)`$
// without dividing by zero when the viewer is on the horizon.
fn view_factor(n_dot_v: f32, alpha: f32) -> f32 {
    return visibility_smith_ggx(1.0, n_dot_v, alpha);
}

// For a head-on view, the cosine is 1 and the sine is 0. If the cosine
// rounds just above 1, clamp the squared sine to 0 so callers can safely
// take its square root.
fn squared_sine(cosine: f32) -> f32 {
    return max((1.0 - cosine) * (1.0 + cosine), 0.0);
}

// Returns how far the lower edge of the spherical cap can rise without losing
// any direction above the surface. Some directions below the surface remain.
// The result is in [0, 2) and measures the rise in units of the stretched
// view's z component.
//
// For a reflected direction $`l`$, let $`h = v + l`$ and let $`L`$ be the length
// of the stretched view before normalization. The reflection's height above
// the original edge on the stretched sphere is
//
// ```math
// \frac{\alpha^2 \lVert h \rVert^2 h_z}{L(h_x^2 + h_y^2 + \alpha^2 h_z^2)}.
// ```
//
// The minimum occurs on the horizon, in the same horizontal direction as
// the viewer for widths up to 1 and in the opposite direction for larger widths.
fn reflection_lift(n_dot_v: f32, alpha: f32) -> f32 {
    let sine = sqrt(squared_sine(n_dot_v));
    let ahead = select(-sine, sine, alpha <= 1.0);
    let a2 = alpha * alpha;
    return 2.0 * a2 / (1.0 + ahead + a2 * (1.0 - ahead));
}

// Return the remaining cap height scaled by the stretched view length $`L`$.
// The full height in these units is $`L + n \cdot v`$. Raising the edge removes
// $`\mathrm{lift} \,(n \cdot v)`$. For remaining height $`H`$, the reflection
// density is $`D(h)/(2H)`$.
fn reflection_cap_height(n_dot_v: f32, alpha: f32, lift: f32) -> f32 {
    let length = sqrt(n_dot_v * n_dot_v + alpha * alpha * squared_sine(n_dot_v));
    return length + n_dot_v - lift * n_dot_v;
}

// Sample a visible unit normal by choosing a reflection on a spherical cap.
// `lift` raises the lower edge by `lift * stretched.z`. Use zero to sample
// all visible normals.
fn normal_from_cap(view: vec3f, alpha: f32, lift: f32, u: vec2f) -> vec3f {
    // Stretch the view so that reflections from all visible microfacets
    // are uniform on the part of the unit sphere above `-stretched.z`.
    let stretched = normalize(vec3f(alpha * view.xy, view.z));

    // Measure `height` from the original edge. It also gives the z component
    // of the sum of the view and reflection directions. Keep it positive so
    // the sum cannot vanish at the edge.
    let ux = min(u.x, below_one);
    let rim = lift * stretched.z;
    let cap_height = 1.0 + stretched.z - rim;
    let height = rim + (1.0 - ux) * cap_height;

    // Compute $`1-z`$ and $`1+z`$ directly to avoid losing precision in the
    // radius $`\sqrt{(1-z)(1+z)}`$ near either pole.
    let ring = sqrt(ux * cap_height * (max(1.0 - stretched.z, 0.0) + height));
    let angle = below_pi_f32 * (2.0 * u.y - 1.0);
    let ring_point = ring * vec2f(cos(angle), sin(angle));

    // The normal bisects the stretched view and reflection directions.
    // Undo the stretch and normalize it.
    return normalize(vec3f(alpha * (stretched.xy + ring_point), height));
}

/// Returns a random unit normal for a tiny mirror on the surface visible from
/// `view`.
///
/// - Pass a unit `view` pointing towards the viewer in the local frame, with
///   `view.z` in [0, 1].
/// - Set the GGX width `alpha` to a value in [2^-20, 4].
/// - Supply two independent, uniformly distributed random numbers in [0, 1] as
///   `u`.
///
/// The normal has positive `z`. [`ggx_visible_normal_pdf`] gives its
/// probability density per steradian (unit of solid angle). Near the visibility
/// boundary, rounding can turn the normal away from `view`. Its density is then
/// 0, so skip the sample before dividing by its density.
///
/// - At `u.x = 0` and width 1, the normal lies halfway between `+z` and `view`.
///   Smaller widths bring it closer to `+z`.
/// - At `u.x = 1`, sampling uses the largest `f32` below 1. This usually gives
///   a normal near the horizon, but very small widths can keep it near `+z`.
///   With `alpha` equal to 2^-20 and `view` equal to `+z`, the angle from `+z`
///   is about 0.22°.
/// - `u.y` selects the angle around `z` before adjustment for the view. It runs
///   from about -π to π, measured from `+x` towards `+y`.
///
/// At a grazing angle, watch for `u.x` near 1 and `u.y` pointing opposite
/// `view` around the z axis. Except for narrow highlights, rounding or tiny
/// changes in `u` can then turn the normal through a large angle. It still has
/// unit length and positive `z`.
///
/// To sample all microfacets regardless of visibility, use `+z` for `view`.
/// Multiply [`distribution_ggx`](nibe_gpu::light::brdf::distribution_ggx) by
/// the normal's `z` to get the density in this case.
@must_use public fn ggx_sample_visible_normal(view: vec3f, alpha: f32, u: vec2f) -> vec3f {
    return normal_from_cap(view, alpha, 0.0, u);
}

/// Returns the probability density per steradian for
/// [`ggx_sample_visible_normal`] to sample `normal`.
///
/// - Pass a unit `view` pointing towards the viewer in the local frame, with
///   `view.z` in [0, 1].
/// - Give `normal` as a unit microfacet normal in the same frame.
/// - Set the GGX width `alpha` to a value in [2^-20, 4].
///
/// The density of a microfacet normal $`m`$ seen from $`v`$ uses $`D`$ from
/// [`distribution_ggx`](nibe_gpu::light::brdf::distribution_ggx) and $`G_1`$
/// from [`masking_smith_ggx`](nibe_gpu::light::brdf::masking_smith_ggx). It
/// equals
///
/// ```math
/// \frac{G_1(v) \, \max(v \cdot m,\ 0) \, D(m)}{n \cdot v}
/// ```
///
/// The density remains finite even at `view.z = 0` (a grazing view). It
/// vanishes if the normal faces away from `view` or has `z` at or below 0.
@must_use public fn ggx_visible_normal_pdf(view: vec3f, normal: vec3f, alpha: f32) -> f32 {
    if normal.z <= 0.0 {
        return 0.0;
    }
    let v_dot_m = max(dot(view, normal), 0.0);
    return 4.0 * v_dot_m * distribution_along(normal, alpha) * view_factor(view.z, alpha);
}

/// Returns a random unit direction to trace for light reflected towards `view`.
///
/// The ray can still point into the surface. Trace it only if its `z`
/// component is positive.
///
/// The ray reflects off a visible microfacet. The sampler skips a range of
/// normals that can only direct rays into the surface. Every direction above
/// the surface remains possible. With the same `u`, [`ggx_sample_visible_normal`]
/// can pick a different normal.
///
/// - Pass a unit `view` pointing towards the viewer in the local frame, with
///   `view.z` in [0, 1].
/// - Set the GGX width `alpha` to a value in [2^-20, 4].
/// - Supply two independent, uniformly distributed random numbers in [0, 1] as
///   `u`.
///
/// The vector points away from the surface. Use [`ggx_reflection_pdf`] for its
/// density per steradian.
///
/// If the result has `z <= 0`, [`ggx_reflection_weight`] returns 0. You can skip
/// tracing that ray, but count it when averaging samples.
///
/// - For `alpha` up to 1, at most about 6% of rays land at or below the horizon.
///   Almost none do when you look straight down or when `alpha` is 1.
/// - For `alpha` above 1, the fraction can be much larger at an angle. It can
///   reach 58% at `alpha = 2` and 91% at `alpha = 4`.
@must_use public fn ggx_sample_reflection(view: vec3f, alpha: f32, u: vec2f) -> vec3f {
    let lift = reflection_lift(view.z, alpha);
    return reflect(-view, normal_from_cap(view, alpha, lift, u));
}

/// Returns the probability density per steradian for [`ggx_sample_reflection`]
/// to choose `to_light`.
///
/// - Pass a unit `view` pointing towards the viewer in the local frame, with
///   `view.z` in [0, 1].
/// - Give `to_light` as a unit direction towards the light in the same frame.
///   Any sampler can supply it.
/// - Set the GGX width `alpha` to a value in [2^-20, 4].
///
/// For `to_light.z > 0`, let $`h`$ be the unit vector halfway between `view`
/// and `to_light`. The density is
///
/// ```math
/// \frac{G_1(v) \, D(h)}{4 (n \cdot v) \, K(v)}
/// ```
///
/// $`K(v)`$ is the fraction of visible normal samples the reflection sampler
/// keeps. It lies in (0, 1] and depends only on `view.z` and `alpha`. Dividing
/// by this fraction accounts for the normals the sampler skips.
///
/// The density is positive above the surface and stays finite even when
/// `view.z = 0`. Below the surface, only directions the sampler can choose
/// have positive density. The density integrates to 1 over the whole sphere
/// and can integrate to less than 1 over the upper half alone.
///
/// Check for `to_light.z <= 0` before dividing by the density. Rounding can
/// give a sampled ray below the surface a density of 0.
///
/// Typical relative error is about 10 ULP (steps between adjacent
/// floating-point values) or less. Below about `alpha = 0.1`, rounding in the
/// directions raises it to about `2^-20 / alpha`. Nearly opposite directions
/// increase it further, as in mirror reflection at grazing angles.
/// [`ggx_reflection_weight`] avoids this error.
@must_use public fn ggx_reflection_pdf(view: vec3f, to_light: vec3f, alpha: f32) -> f32 {
    let sum = view + to_light;
    if sum.z <= 0.0 {
        return 0.0;
    }

    // Nearly opposite directions can sum to a tiny vector. Only its direction
    // matters, so rescale its largest component magnitude to 1 before squaring
    // to prevent underflow.
    let size = abs(sum);
    let half_vector = sum / max(size.x, max(size.y, size.z));

    // Only rays at or below the horizon can fall outside the cap. Testing
    // rays above the horizon could reject a valid ray near the edge due to
    // rounding.
    let lift = reflection_lift(view.z, alpha);
    if to_light.z <= 0.0 {
        let a2 = alpha * alpha;
        let width = a2 * half_vector.z * half_vector.z + dot(half_vector.xy, half_vector.xy);
        if a2 * sum.z * dot(half_vector, half_vector) < lift * view.z * width {
            return 0.0;
        }
    }

    // Reflection expands a solid angle of normals by 4 (v·h). This cancels the
    // projected area factor in the visible normal density.
    return distribution_along(half_vector, alpha) * 0.5
        / reflection_cap_height(view.z, alpha, lift);
}

/// Returns the weight to apply to light from [`ggx_sample_reflection`] before
/// multiplying by Fresnel reflectance.
///
/// - Pass the sampled direction's `z` component in [-1, 1] as `n_dot_l`.
/// - Use `view.z` in [0, 1] for `n_dot_v`.
/// - Use the same `alpha` in [2^-20, 4] that generated the sample.
///
/// The weight equals the specular BRDF times `n_dot_l` divided by
/// [`ggx_reflection_pdf`]. Cancelling the normal distribution gives
///
/// ```math
/// \frac{G_2(l, v)}{G_1(v)} \, K(v)
/// ```
///
/// Here $`G_2`$ accounts for facets hidden from the light or the viewer
/// ([`masking_shadowing_smith_ggx`](nibe_gpu::light::brdf::masking_shadowing_smith_ggx)).
/// $`G_1`$ accounts for facets hidden from the viewer alone
/// ([`masking_smith_ggx`](nibe_gpu::light::brdf::masking_smith_ggx)).
/// $`K(v)`$ is the fraction of visible normal samples kept, as in
/// [`ggx_reflection_pdf`]. Up to rounding, the weight lies in [0, 1],
/// so it cannot amplify incoming light.
///
/// - For `n_dot_l` at or below 0, the sample contributes no light and the
///   weight is 0.
/// - For `n_dot_v` equal to 0 and positive `n_dot_l`, the weight takes its
///   limiting value of 1.
///
/// Multiply by Fresnel reflectance at the angle between `view` and the half
/// vector. For example, use `saturate(dot(view, half_vector))` with
/// [`fresnel_schlick`](nibe_gpu::light::fresnel::fresnel_schlick).
///
/// This weight applies only to rays from [`ggx_sample_reflection`]. For other
/// samplers, multiply [`specular_ggx`](nibe_gpu::light::brdf::specular_ggx) by
/// `n_dot_l` and divide by the density of the sampler you used.
@must_use public fn ggx_reflection_weight(n_dot_l: f32, n_dot_v: f32, alpha: f32) -> f32 {
    // Use Smith visibility times $`2H (n \cdot l)`$, where $`H`$ is the scaled
    // cap height. This avoids $`0/0`$ in $`G_2/G_1`$ when the view grazes the surface.
    let cos_l = max(n_dot_l, 0.0);
    let cap_height = reflection_cap_height(n_dot_v, alpha, reflection_lift(n_dot_v, alpha));
    return 2.0 * cos_l * visibility_smith_ggx(cos_l, n_dot_v, alpha) * cap_height;
}

// Generated from src/shaders/light/medium.wesl.j2. Do not edit.
//! Compute transmission and scattering in a medium. The optical depth
//! along a ray is the integral of its extinction coefficient over distance.
//! Optical depths add across adjacent segments.
//!
//! For constant extinction, multiply the coefficient in inverse metres by
//! the distance in metres. In this example, `background` is the radiance
//! arriving from the far end. `on_hit` is the expected radiance given an
//! interaction in the segment.
//!
//! ```wesl
//! import nibe_gpu::light::medium::beer_lambert;
//!
//! fn segment_radiance(extinction: f32, distance: f32, background: vec3f, on_hit: vec3f) -> vec3f {
//!     let weights = beer_lambert(extinction * distance);
//!     return weights.transmittance * background + weights.opacity * on_hit;
//! }
//! ```
//!
//! For constant emission per metre and constant extinction, the radiance
//! from the segment is the emission per metre times
//! `distance * (weights.opacity / optical_depth)`. At zero optical depth
//! the emission travels unattenuated, so multiply by `distance` directly.
//!
//! For total transmittance, add the optical depths before calling
//! [`beer_lambert`]. Multiplying the transmittances of many thin segments
//! can give 1 if each one rounds to 1.
//!
//! To sample the first interaction, pass one uniform draw in [0, 1) to
//! [`optical_depth_from_opacity`]. Walk the segments in order, skipping
//! vacuum. If the remaining depth is less than a segment's optical depth,
//! divide the remainder by that segment's constant extinction coefficient
//! to get the distance from its start. Otherwise subtract the segment's
//! optical depth and continue. Reaching the end means the ray escaped.

import nibe_gpu::math::consts::frac_1_pi;
import nibe_gpu::math::float::stable::{expm1_f32, log1p_f32};

/// Probabilities for a ray entering a segment of a medium. Use each field
/// directly. Rounding can erase the smaller probability when subtracting
/// the larger one from 1.
public struct MediumWeights {
    /// Probability of reaching the far end without an interaction.
    transmittance: f32,
    /// Probability of absorption or scattering within the segment.
    opacity: f32,
}

/// Returns transmittance $`e^{-\tau}`$ and opacity $`1 - e^{-\tau}`$
/// for a nonnegative, dimensionless optical depth `optical_depth` ($`\tau`$).
/// At zero depth the result is exactly (1, 0).
///
/// Both probabilities are in [0, 1]. When evaluated in source order,
/// opacity has relative error at most 2^-19, even for thin segments.
/// Transmittance has relative error at most 2^-20 through depth 0.5
/// and the accuracy of WGSL's `exp` above it. It can underflow beyond
/// about 87.34 and is zero at depths of 88 and above.
///
/// A [known issue with fast math on Metal](../known_issues.md#fast-math-on-metal)
/// can combine [`nibe_gpu::math::float::stable::expm1`] with later arithmetic
/// and lose precision in small opacities.
@must_use public fn beer_lambert(optical_depth: f32) -> MediumWeights {
    // Use the accurate near-zero range of expm1 for thin segments. For
    // thicker ones compute transmittance directly, even if opacity rounds to 1.
    if optical_depth <= 0.5 {
        let opacity = -expm1_f32(-optical_depth);
        return MediumWeights(1.0 - opacity, opacity);
    }
    if optical_depth >= 88.0 {
        return MediumWeights(0.0, 1.0);
    }
    let transmitted = exp(-optical_depth);
    return MediumWeights(transmitted, 1.0 - transmitted);
}

/// Returns the dimensionless optical depth $`-\ln(1 - a)`$ for opacity
/// `opacity` ($`a`$) in [0, 1). Zero gives zero. Full opacity would require
/// infinite depth and is outside the domain. Keep the original depth if
/// you need it later. [`beer_lambert`] can round a finite depth's opacity to 1.
///
/// A uniform variate in [0, 1) gives an exponential sample with unit rate.
/// The largest `f32` below 1 gives about 16.64. With 32 random bits,
/// [`exponential`](nibe_gpu::rand::distribution::exponential) at rate 1
/// samples depths up to about 22.87.
///
/// The relative error is at most 2^-20 when evaluated in source order.
///
/// A [known issue with fast math on Metal](../known_issues.md#fast-math-on-metal)
/// can combine [`nibe_gpu::math::float::stable::log1p`] with later arithmetic
/// and lose precision near zero.
@must_use public fn optical_depth_from_opacity(opacity: f32) -> f32 {
    return -log1p_f32(-opacity);
}

/// Returns the fraction of scattered light per steradian given by the
/// Henyey–Greenstein phase function. It integrates to 1 over the sphere.
/// The density per steradian can exceed 1. Apply scattering albedo separately.
///
/// `cos_theta` is the cosine between incoming and outgoing directions of
/// light travel. A value of 1 means light continues straight ahead. The
/// function clamps the cosine to [-1, 1] to absorb dot product roundoff.
///
/// `anisotropy` in [-1, 1] sets the mean cosine. Positive values favour
/// forward scattering, negative values favour backward scattering and zero
/// gives $`1/(4\pi)`$ in every direction. At ±1 the distribution has no
/// finite density, so each endpoint uses the nearest interior `f32` of
/// the same sign, with magnitude 1 - 2^-24.
///
/// For mist that glows toward the sun, use
/// `henyey_greenstein(dot(camera_to_sample, sample_to_sun), 0.75)`
/// with unit directions. Both directions reverse the light's travel,
/// so their dot product keeps the same sign.
///
/// Relative error is at most 2^-19 in source order for the supplied
/// cosine. [Fast math on Metal](../known_issues.md#fast-math-on-metal)
/// may reassociate terms and lose precision near a peak. Rounding the
/// cosine itself by one `f32` step near a sharp peak can change the
/// density by orders of magnitude.
@must_use public fn henyey_greenstein(cos_theta: f32, anisotropy: f32) -> f32 {
    let g = min(abs(anisotropy), 0.999999940395355224609375);
    let cosine = clamp(cos_theta, -1.0, 1.0);
    let aligned = select(cosine, -cosine, anisotropy < 0.0);

    // Factor 1 - g² and form 1 + g² - 2g * aligned without cancellation.
    // Divide by d (at least 2^-48) before applying the remaining half power.
    let gap = 1.0 - g;
    let d = gap * gap + 2.0 * g * (1.0 - aligned);
    let scale = (0.25 * frac_1_pi) * gap * (1.0 + g);
    return (scale / d) * inverseSqrt(d);
}

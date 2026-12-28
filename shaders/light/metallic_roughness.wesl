// Generated from src/shaders/light/metallic_roughness.wesl.j2. Do not edit.
//! Shade metals and nonmetals with one material: a base colour, a metallic
//! setting and a roughness.
//!
//! Describe the surface with [`MetallicRoughness`]. Then:
//!
//! - For a light you already know the direction of, such as a lamp or the sun,
//!   call [`metallic_roughness_brdf`].
//! - In a path tracer, call [`metallic_roughness_sample`] to choose the next
//!   ray and the weight for the light it finds.
//! - To combine those rays with rays aimed at lights, use the probability
//!   density from [`metallic_roughness_pdf`].
//!
//! A metal reflects light only from its surface, tinted by the base colour. A
//! nonmetal, such as plastic or wood, has a mostly colourless highlight over a
//! matte (diffuse) base. The highlight is
//! [`specular_ggx`](nibe_gpu::light::brdf::specular_ggx) with
//! [`fresnel_schlick`](nibe_gpu::light::fresnel::fresnel_schlick) reflectance.
//! [`ggx_multiscatter_brdf`](nibe_gpu::light::ggx_energy::ggx_multiscatter_brdf)
//! adds the light that bounces more than once between the tiny facets of a
//! rough surface, so rough materials keep their brightness.
//!
//! ### Material directions
//!
//! Every direction is a unit vector pointing away from the surface, in a local
//! frame whose `+z` axis is the surface normal. Build the frame with
//! [`orthonormal_basis`](nibe_gpu::transforms::frame::orthonormal_basis).
//! `direction * frame` converts to local coordinates and `frame * direction`
//! converts back.
//!
//! `view` points towards the viewer. Its `z` must be in [0, 1]. If
//! interpolation or normal mapping tilts the normal away from the viewer,
//! correct the normal or skip the surface.
//!
//! ### Shade one light
//!
//! Multiply the BRDF by the light's radiance and by `to_light.z`, the cosine of
//! the light's angle. A point light on a very smooth surface makes a highlight
//! too small and bright to show, so this example raises the roughness to at
//! least 0.045.
//!
//! ```wesl
//! import nibe_gpu::light::metallic_roughness::{MetallicRoughness, metallic_roughness_brdf};
//! import nibe_gpu::transforms::frame::orthonormal_basis;
//!
//! fn shade(material: MetallicRoughness, normal: vec3f, view: vec3f, to_light: vec3f, radiance: vec3f) -> vec3f {
//!     let frame = orthonormal_basis(normal);
//!     let local_light = to_light * frame;
//!     var visible = material;
//!     visible.roughness = max(material.roughness, 0.045);
//!     let brdf = metallic_roughness_brdf(visible, view * frame, local_light);
//!     return brdf * radiance * max(local_light.z, 0.0);
//! }
//! ```
//!
//! ### Trace a reflected ray
//!
//! Average `weight * radiance` over many rays, where `radiance` is the light
//! found along each one. The weight already includes the BRDF, the cosine and
//! the density.
//!
//! ```wesl
//! import nibe_gpu::light::metallic_roughness::{
//!     MetallicRoughness, MetallicRoughnessSample, metallic_roughness_sample,
//! };
//! import nibe_gpu::transforms::frame::orthonormal_basis;
//!
//! // `ray` travels towards the surface. `u` holds three uniform random numbers.
//! fn bounce(material: MetallicRoughness, ray: vec3f, normal: vec3f, u: vec3f) -> MetallicRoughnessSample {
//!     let frame = orthonormal_basis(normal);
//!     var next = metallic_roughness_sample(material, -ray * frame, u);
//!     next.to_light = frame * next.to_light;
//!     return next;
//! }
//! ```
//!
//! ### Brightness of rough surfaces
//!
//! Under even light from all directions, a pure white material reflects all the
//! light it receives, to within 0.8%, at every roughness and from every view.
//! Changing the roughness of a white material changes the shape of its
//! highlight, not its overall brightness.
//!
//! Each extra bounce on a coloured metal tints the light again. A rough
//! coloured metal therefore looks darker and more saturated than a smooth one.
//!
//! The model leaves out clear coats, sheen, anisotropic highlights and light
//! passing through the surface.
//!
//! ### Matching other renderers
//!
//! - Many renderers leave out the extra bounces, so their rough metals look
//!   darker. At roughness 1, a white metal seen head-on then reflects only 31%
//!   of the light. A `base_colour` brightened to make up for that will look too
//!   bright here.
//! - The matte base receives only the light that the highlight leaves over, so
//!   it darkens as the view or the light nears the horizon, most of all on
//!   smooth surfaces. A material made for a renderer with a brighter base,
//!   including many glTF viewers, can look darker here near the edges of curved
//!   objects.
//!
//! For a perfect mirror, reflect the view about the normal yourself and
//! multiply by
//! [`fresnel_schlick`](nibe_gpu::light::fresnel::fresnel_schlick). At roughness
//! 0 this material still blurs the reflection slightly.

import nibe_gpu::light::brdf::{diffuse_lambert_vec3f, visibility_smith_ggx};
import nibe_gpu::light::fresnel::fresnel_schlick_vec3f;
import nibe_gpu::light::ggx_energy::{
    ggx_albedo_schlick_f32,
    ggx_albedo_schlick_vec3f,
    ggx_base_weight_f32,
    ggx_multiscatter_brdf_f32,
    ggx_multiscatter_brdf_vec3f,
    ggx_multiscatter_scale_f32,
    ggx_multiscatter_scale_vec3f
};
import nibe_gpu::light::ggx_sampling::{ggx_reflection_pdf, ggx_sample_reflection};
import nibe_gpu::math::consts::{frac_1_pi, tau};
import nibe_gpu::math::float::stable::expm1_f32;
import nibe_gpu::rand::sample::{cosine_hemisphere_direction, cosine_hemisphere_direction_pdf};

// Smoother surfaces use this roughness, 2^-5. Its GGX width, 2^-10, is the
// narrowest for which rounding in the directions leaves the density accurate to
// about 0.1%.
const min_roughness: f32 = 0.03125;

// Keep `base_colour` last in the struct. With the `vec3f` first, a module-scope
// constant of this type can fail to compile on Metal. See "Padded struct
// constants in Naga's Metal output" in docs/known_issues.md.

/// An opaque surface that can be a metal, a nonmetal or a blend of the two.
public struct MetallicRoughness {
    /// How metallic the surface is, from 0 for a nonmetal to 1 for a metal.
    ///
    /// Values between them blend the light reflected by the two materials.
    metallic: f32,

    /// The perceptual roughness, from 0 for a near mirror to 1 for fully rough.
    ///
    /// The width of the GGX highlight, often called `alpha`, is the square of
    /// this value. Values below 2^-5 act as 2^-5, which blurs a mirror
    /// reflection by about 0.1°.
    roughness: f32,

    /// The reflectance of the nonmetal seen head-on, in [0, 1].
    ///
    /// Use `0.04` for most materials, or
    /// [`f0_from_ior`](nibe_gpu::light::fresnel::f0_from_ior) for a known index
    /// of refraction. Some tools store a reflectance slider $`r`$ from 0 to 1
    /// instead. Convert it with $`0.16 r^2`$, so that a slider at `0.5` gives
    /// `0.04`.
    ///
    /// It has no effect when `metallic` is 1.
    dielectric_f0: f32,

    /// The colour of the material in linear RGB, with each channel in [0, 1].
    ///
    /// For a metal, this is the reflectance seen head-on. For a nonmetal, it is
    /// the colour of the matte base.
    base_colour: vec3f,
}

/// A reflected direction chosen by [`metallic_roughness_sample`].
public struct MetallicRoughnessSample {
    /// The unit direction to trace, pointing away from the surface in the local
    /// frame.
    ///
    /// A `z` at or below 0 means the direction points into the surface.
    to_light: vec3f,

    /// The factor for the light arriving along `to_light`.
    ///
    /// It equals the BRDF times `to_light.z` divided by `pdf`, so don't divide
    /// by the density again. It is 0 when `to_light` points into the surface.
    weight: vec3f,

    /// The probability density per steradian of choosing `to_light`.
    pdf: f32,
}

// Returns the GGX highlight width.
fn ggx_width(material: MetallicRoughness) -> f32 {
    let roughness = max(material.roughness, min_roughness);
    return roughness * roughness;
}

// Returns the head-on reflectance of the blended surface. Schlick's
// approximation is linear in this value, so blending it blends the highlights.
fn specular_f0(material: MetallicRoughness) -> vec3f {
    return mix(vec3f(material.dielectric_f0), material.base_colour, material.metallic);
}

// Returns the albedo of the matte base for light that has entered the surface.
fn diffuse_colour(material: MetallicRoughness) -> vec3f {
    return material.base_colour * (1.0 - material.metallic);
}

// The chances of sampling each part of the material. They add up to 1.
struct SampleChances {
    // The light that bounces once.
    highlight: f32,

    // The matte base. Exactly 0 when the material has none.
    matte: f32,

    // The light that bounces more than once between facets.
    bounced: f32,
}

// Returns the chances of sampling each part, in proportion to the light it
// reflects towards the view, averaged over the colour channels. They depend on
// the view alone, so the density can recompute them for any light.
fn sample_chances(material: MetallicRoughness, n_dot_v: f32) -> SampleChances {
    let alpha = ggx_width(material);

    // The light reflected by the highlight and by the extra bounces.
    let f0 = specular_f0(material);
    let first = ggx_albedo_schlick_vec3f(n_dot_v, alpha, f0);
    let extra = first * (ggx_multiscatter_scale_vec3f(n_dot_v, alpha, f0) - 1.0);

    // The matte base receives what the nonmetal's surface doesn't reflect.
    let reflected = ggx_albedo_schlick_f32(n_dot_v, alpha, material.dielectric_f0)
        * ggx_multiscatter_scale_f32(n_dot_v, alpha, material.dielectric_f0);
    let matte = dot(diffuse_colour(material), vec3f(1.0)) * max(1.0 - reflected, 0.0);
    let bounced = dot(extra, vec3f(1.0));
    let highlight = dot(first, vec3f(1.0));

    // A black surface can reflect nothing at all. Leave it to the highlight.
    let total = highlight + matte + bounced;
    if total <= 0.0 {
        return SampleChances(1.0, 0.0, 0.0);
    }
    return SampleChances(highlight / total, matte / total, bounced / total);
}

// Returns a direction for the light that bounces more than once, drawn with
// density `bounced_pdf`. `u` holds two uniform random numbers in [0, 1].
//
// On smooth surfaces this light forms a bright ring at the horizon, about
// `alpha` high, that the highlight and the matte base almost never sample. The
// density $`z / (z^2 + \alpha^2)`$ follows it at every width, and its integral
// over the height $`z`$ can be inverted.
fn bounced_direction(alpha: f32, u: vec2f) -> vec3f {
    let a2 = alpha * alpha;
    let z2 = min(a2 * expm1_f32(u.x * log(1.0 + 1.0 / a2)), 1.0);
    let angle = tau * u.y;
    return vec3f(sqrt(1.0 - z2) * vec2f(cos(angle), sin(angle)), sqrt(z2));
}

// Returns the probability density per steradian of `bounced_direction`.
fn bounced_pdf(alpha: f32, n_dot_l: f32) -> f32 {
    let a2 = alpha * alpha;
    return frac_1_pi * max(n_dot_l, 0.0) / ((n_dot_l * n_dot_l + a2) * log(1.0 + 1.0 / a2));
}

/// Returns the BRDF: how strongly light from `to_light` reflects towards
/// `view`, per steradian, in each colour channel.
///
/// - `view` is the unit direction to the viewer in the local frame, with
///   `view.z` in [0, 1].
/// - `to_light` is the unit direction to the light in the same frame. The
///   result is 0 when its `z` is 0 or less.
///
/// Multiply by the light's radiance and by `to_light.z` to get the reflected
/// light.
///
/// With the half vector $`h`$, metallic blend $`m`$, base colour $`c`$ and
/// Schlick reflectance $`F`$, the result is
///
/// ```math
/// F(v \cdot h) \, \frac{D \, G_2}{4 (n \cdot l)(n \cdot v)}
/// + M(n \cdot l, n \cdot v)
/// + (1 - m) \, \frac{c}{\pi} \, W(n \cdot l, n \cdot v)
/// ```
///
/// - The first term is the highlight, from light that bounces once.
/// - $`M`$ is the light that bounces more than once, from
///   [`ggx_multiscatter_brdf`](nibe_gpu::light::ggx_energy::ggx_multiscatter_brdf).
///   The nonmetal and the metal each have their own, blended by $`m`$.
/// - The last term is the matte base. $`W`$ comes from
///   [`ggx_base_weight`](nibe_gpu::light::ggx_energy::ggx_base_weight) and leaves
///   the base only the light that the nonmetal's surface doesn't reflect.
///
/// Useful properties:
///
/// - Swapping `view` and `to_light` gives the same result up to rounding, when
///   both have positive `z`.
/// - The total light reflected towards one view can exceed the light received
///   by at most 0.8%.
/// - The matte base is darker at shallow angles than
///   [`diffuse_lambert`](nibe_gpu::light::brdf::diffuse_lambert). Renderers that
///   scale that function by $`1 - F(v \cdot h)`$ look brighter there, but can
///   reflect more light than arrives.
///
/// The peak of a highlight reaches about `8.3e4` at roughness 0. The relative
/// error grows as the highlight narrows, to about 2^-10 there.
@must_use
public fn metallic_roughness_brdf(
    material: MetallicRoughness,
    view: vec3f,
    to_light: vec3f,
) -> vec3f {
    if to_light.z <= 0.0 {
        return vec3f(0.0);
    }
    let alpha = ggx_width(material);

    // The reflection density is D G1 / (4 n·v). Exchanging its view factor for
    // the full visibility gives the highlight before Fresnel weighting. The
    // density resolves narrow highlights that the cosine n·h alone cannot.
    let density = ggx_reflection_pdf(view, to_light, alpha);
    let visibility = visibility_smith_ggx(to_light.z, view.z, alpha);
    let highlight = density * visibility / visibility_smith_ggx(1.0, view.z, alpha);

    // Unit directions separated by twice the half angle have a sum of length
    // 2 v·h. This needs no division when they are nearly opposite.
    let v_dot_h = saturate(0.5 * length(view + to_light));
    let specular = fresnel_schlick_vec3f(v_dot_h, specular_f0(material)) * highlight;

    // Add the light that bounces more than once. It isn't linear in the head-on
    // reflectance, so blend the light of the two materials instead.
    let nonmetal_bounced = ggx_multiscatter_brdf_f32(
            to_light.z,
            view.z,
            alpha,
            material.dielectric_f0,
        );
    let metal_bounced = ggx_multiscatter_brdf_vec3f(
            to_light.z,
            view.z,
            alpha,
            material.base_colour,
        );
    let bounced = mix(vec3f(nonmetal_bounced), metal_bounced, material.metallic);

    // Light the matte base with what the nonmetal's surface lets through.
    let base_weight = ggx_base_weight_f32(to_light.z, view.z, alpha, material.dielectric_f0);
    return specular + bounced + base_weight * diffuse_lambert_vec3f(diffuse_colour(material));
}

/// Returns the probability density per steradian for
/// [`metallic_roughness_sample`] to choose `to_light`.
///
/// - `view` is the unit direction to the viewer in the local frame, with
///   `view.z` in [0, 1].
/// - `to_light` is a unit direction in the same frame. Any sampler can supply
///   it.
///
/// Use it to weight samples against those of another sampler, such as one that
/// aims at lights.
///
/// The density integrates to 1 over the full sphere. It can be positive below
/// the surface, because some samples of a rough highlight point there.
///
/// The relative error grows as the highlight narrows, to about 2^-10 at
/// roughness 0.
@must_use
public fn metallic_roughness_pdf(material: MetallicRoughness, view: vec3f, to_light: vec3f) -> f32 {
    let alpha = ggx_width(material);
    let chances = sample_chances(material, view.z);

    // Any of the three parts could have drawn this direction.
    return chances.highlight * ggx_reflection_pdf(view, to_light, alpha)
        + chances.bounced * bounced_pdf(alpha, to_light.z)
        + chances.matte * cosine_hemisphere_direction_pdf(to_light.z);
}

/// Returns a random direction to trace for light reflected towards `view`, with
/// its weight and density.
///
/// - `view` is the unit direction to the viewer in the local frame, with
///   `view.z` in [0, 1].
/// - `u` holds three independent, uniformly distributed random numbers in
///   [0, 1]. `u.xy` sets the direction. `u.z` chooses between the matte base,
///   the highlight and the light that bounces more than once.
///
/// Averaging `weight * radiance` over many samples gives the reflected light
/// described by [`metallic_roughness_brdf`].
///
/// - Some samples on rough surfaces point into the surface and have weight 0.
///   Count them as black. Replacing them makes the average too bright.
/// - A weight can exceed 1. For a metal it stays below about 2, or 4.5 in a
///   single channel of a strongly coloured one. For a nonmetal seen edge-on it
///   can reach about 10.
@must_use
public fn metallic_roughness_sample(
    material: MetallicRoughness,
    view: vec3f,
    u: vec3f,
) -> MetallicRoughnessSample {
    // Draw from one part of the material, chosen in proportion to its brightness.
    // A part with a chance of 0 is never chosen, even when `u.z` is 0 or 1.
    let alpha = ggx_width(material);
    let chances = sample_chances(material, view.z);
    var to_light: vec3f;
    if u.z < chances.matte {
        to_light = cosine_hemisphere_direction(u.xy);
    } else if u.z < chances.matte + chances.bounced {
        to_light = bounced_direction(alpha, u.xy);
    } else {
        to_light = ggx_sample_reflection(view, alpha, u.xy);
    }

    // Weigh the sample against every part, since any could have drawn it.
    let pdf = metallic_roughness_pdf(material, view, to_light);
    if to_light.z <= 0.0 {
        return MetallicRoughnessSample(to_light, vec3f(0.0), pdf);
    }
    let weight = metallic_roughness_brdf(material, view, to_light) * (to_light.z / pdf);
    return MetallicRoughnessSample(to_light, weight, pdf);
}

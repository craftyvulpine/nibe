// Generated from src/shaders/light/metallic_roughness_brdf.test.wesl.j2. Do not edit.
import nibe_gpu::light::metallic_roughness::{MetallicRoughness, metallic_roughness_brdf};
import nibe_gpu::math::consts::tau;
import nibe_gpu::math::float::comparison::{approx_eq_abs_vec3f, approx_eq_each_vec3f};
import nibe_gpu::rand::sequence::halton_2d;
import nibe_gpu::transforms::frame::orthonormal_basis;

// Expected values come from `misc/tools/references/light/metallic_roughness.py`
// (NumPy 2.4.4). It integrates the highlight in double precision and uses none
// of the shader's fitted formulas. The fits are off by up to 0.5% here, which
// sets most tolerances. Tests with a tolerance of 1e-4 or less use materials
// where the highlight outweighs the fitted parts.

const plastic = MetallicRoughness(0.0, 0.5, 0.04, vec3f(0.8, 0.4, 0.1));
const metal = MetallicRoughness(1.0, 0.5, 0.04, vec3f(0.9, 0.6, 0.3));
const blend = MetallicRoughness(0.5, 0.7, 0.08, vec3f(0.8, 0.4, 0.1));

const ez = vec3f(0.0, 0.0, 1.0);
const oblique = vec3f(0.48, -0.64, 0.6);

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_of_nonmetal_in_highlight() -> vec3<bool> {
    let brdf = metallic_roughness_brdf(plastic, oblique, vec3f(-0.48, 0.64, 0.6));
    return approx_eq_each_vec3f(brdf, vec3f(0.412360909, 0.289929651, 0.198106209), 0.0, 0.003);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_of_nonmetal_beside_highlight() -> vec3<bool> {
    let brdf = metallic_roughness_brdf(plastic, oblique, vec3f(0.64, 0.48, 0.6));
    return approx_eq_each_vec3f(brdf, vec3f(0.247240701, 0.124809444, 0.032986001), 0.0, 0.003);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_of_metal() -> vec3<bool> {
    let brdf = metallic_roughness_brdf(metal, oblique, ez);
    return approx_eq_each_vec3f(brdf, vec3f(0.139943648, 0.088325629, 0.041813613), 0.0, 0.003);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_of_rough_metal() -> vec3<bool> {
    // Most of this light bounced more than once. The highlight alone gives
    // about a third of the red channel.
    var rough = metal;
    rough.roughness = 1.0;
    let brdf = metallic_roughness_brdf(rough, oblique, vec3f(0.64, 0.48, 0.6));
    return approx_eq_each_vec3f(brdf, vec3f(0.263194947, 0.136896214, 0.054267857), 0.0, 0.006);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_of_smooth_metal_near_peak() -> vec3<bool> {
    // Close to the mirror direction of a smooth metal, the extra bounces add
    // less than 1e-6 of the light, so this checks the highlight closely.
    var smooth_metal = metal;
    smooth_metal.roughness = 0.1;
    let brdf = metallic_roughness_brdf(smooth_metal, oblique, vec3f(-0.47, 0.64, 0.60786512));
    return approx_eq_each_vec3f(brdf, vec3f(692.061005, 463.868841, 235.676680), 0.0, 1e-4);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_of_blend() -> vec3<bool> {
    let brdf = metallic_roughness_brdf(blend, oblique, vec3f(0.64, 0.48, 0.6));
    return approx_eq_each_vec3f(brdf, vec3f(0.206686455, 0.098453391, 0.027651279), 0.0, 0.004);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_peak_at_zero_roughness() -> vec3<bool> {
    // The narrowest width is 2^-10. Seen head-on, the peak is
    // $`F_0 / (4 \pi \alpha^2)`$.
    var mirror = metal;
    mirror.roughness = 0.0;
    let brdf = metallic_roughness_brdf(mirror, ez, ez);
    return approx_eq_each_vec3f(brdf, vec3f(75098.7241, 50065.8161, 25032.9080), 0.0, 1e-5);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_at_grazing_view() -> vec3<bool> {
    // No light bounces more than once, but the matte base stays visible because
    // facets of a rough surface tilt towards the viewer.
    let brdf = metallic_roughness_brdf(plastic, vec3f(1.0, 0.0, 0.0), ez);
    return approx_eq_each_vec3f(brdf, vec3f(0.206729877, 0.106330434, 0.031030852), 0.0, 0.003);
}

@expects(vec3f(0.0))
fn test_metallic_roughness_brdf_zero_below_surface() -> vec3f {
    // The half vector still points out of the surface, so the highlight's
    // density alone would not give zero.
    return metallic_roughness_brdf(plastic, oblique, vec3f(-0.59925117, 0.79900156, -0.04993760));
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_brdf_fully_reflective_nonmetal() -> vec3<bool> {
    // With a head-on reflectance of 1, no light reaches the matte base, so the
    // colour has no effect. At roughness 1, the head-on highlight is
    // $`1/(4\pi)`$. The other three quarters bounced more than once.
    let material = MetallicRoughness(0.0, 1.0, 1.0, vec3f(0.8, 0.4, 0.1));
    let brdf = metallic_roughness_brdf(material, ez, ez);
    return approx_eq_each_vec3f(brdf, vec3f(0.338407299), 0.0, 0.006);
}

// Returns a direction in the upper hemisphere, at least 0.02 above the horizon.
fn upper_direction(u: vec2f) -> vec3f {
    let z = mix(0.02, 1.0, u.x);
    let angle = tau * u.y;
    return vec3f(sqrt(1.0 - z * z) * vec2f(cos(angle), sin(angle)), z);
}

@expects(true)
fn test_metallic_roughness_brdf_is_reciprocal() -> bool {
    var close = 0u;
    for(var i = 1u; i <= 1024u; i++) {
        // Pair each direction with one from a distant part of the sequence.
        let view = upper_direction(halton_2d(i));
        let to_light = upper_direction(halton_2d(5000u - 3u * i));

        // Cover nonmetals, metals and blends from roughness 0.3 to 1.
        let shape = halton_2d(i + 9000u);
        let material = MetallicRoughness(
                shape.x,
                mix(0.3, 1.0, shape.y),
                0.04,
                vec3f(0.8, 0.4, 0.1),
            );

        // Rounding in the half vector adds about 2^-20 / 0.09 at the narrowest.
        let forward = metallic_roughness_brdf(material, view, to_light);
        let backward = metallic_roughness_brdf(material, to_light, view);
        close += u32(all(abs(forward - backward) <= 4e-5 * forward) && all(forward > vec3f(0.0)));
    }
    return close == 1024u;
}

// Integrates the BRDF times (n·l) over the hemisphere. Squared midpoints in
// height place more nodes near the horizon, where the BRDF changes fastest.
fn reflected_by_quadrature(material: MetallicRoughness, view: vec3f) -> vec3f {
    var sum = vec3f(0.0);
    for(var i = 0u; i < 8192u; i++) {
        let t = (f32(i / 128u) + 0.5) / 64.0;
        let angle = tau * (f32(i % 128u) + 0.5) / 128.0;
        let z = t * t;
        let to_light = vec3f(sqrt(1.0 - z * z) * vec2f(cos(angle), sin(angle)), z);
        sum += metallic_roughness_brdf(material, view, to_light) * (z * t);
    }
    return sum * (2.0 * tau / 8192.0);
}

// A white material absorbs nothing, so it must reflect all the light it
// receives. The tolerance covers the documented 0.8%.

@expects(true)
fn test_metallic_roughness_white_furnace_rough_metal_head_on() -> bool {
    // The first bounce reflects only 30.7% of the light.
    let white = MetallicRoughness(1.0, 1.0, 0.04, vec3f(1.0));
    return approx_eq_abs_vec3f(reflected_by_quadrature(white, ez), vec3f(1.0), 0.008);
}

@expects(true)
fn test_metallic_roughness_white_furnace_metal_oblique() -> bool {
    let white = MetallicRoughness(1.0, 0.5, 0.04, vec3f(1.0));
    return approx_eq_abs_vec3f(reflected_by_quadrature(white, oblique), vec3f(1.0), 0.008);
}

@expects(true)
fn test_metallic_roughness_white_furnace_blend_oblique() -> bool {
    let white = MetallicRoughness(0.5, 0.8, 0.04, vec3f(1.0));
    return approx_eq_abs_vec3f(reflected_by_quadrature(white, oblique), vec3f(1.0), 0.008);
}

@expects(true)
fn test_metallic_roughness_white_furnace_nonmetal_oblique() -> bool {
    let white = MetallicRoughness(0.0, 0.5, 0.04, vec3f(1.0));
    return approx_eq_abs_vec3f(reflected_by_quadrature(white, oblique), vec3f(1.0), 0.008);
}

@expects(true)
fn test_metallic_roughness_white_furnace_nonmetal_shallow() -> bool {
    let white = MetallicRoughness(0.0, 1.0, 0.04, vec3f(1.0));
    let shallow = vec3f(0.59699246, -0.79598995, 0.1);
    return approx_eq_abs_vec3f(reflected_by_quadrature(white, shallow), vec3f(1.0), 0.008);
}

@expects(true)
fn test_metallic_roughness_coloured_blend_reflects_reference_albedo() -> bool {
    let albedo = reflected_by_quadrature(blend, oblique);
    return approx_eq_abs_vec3f(albedo, vec3f(0.780545515, 0.384717171, 0.119058805), 0.003);
}

// Copied from the module's introduction.
fn shade(
    material: MetallicRoughness,
    normal: vec3f,
    view: vec3f,
    to_light: vec3f,
    radiance: vec3f,
) -> vec3f {
    let frame = orthonormal_basis(normal);
    let local_light = to_light * frame;
    var visible = material;
    visible.roughness = max(material.roughness, 0.045);
    let brdf = metallic_roughness_brdf(visible, view * frame, local_light);
    return brdf * radiance * max(local_light.z, 0.0);
}

@expects(true)
fn test_metallic_roughness_shade_example() -> bool {
    // Place the surface normal along +x. The view keeps its cosine of 0.6 and
    // the light lies along the normal. Doubling the light doubles the result.
    let view = vec3f(0.6, 0.48, -0.64);
    let normal = vec3f(1.0, 0.0, 0.0);
    let shaded = shade(metal, normal, view, normal, vec3f(2.0));
    let expected = vec3f(0.279887296, 0.176651258, 0.083627226);
    return approx_eq_abs_vec3f(shaded, expected, 0.0005);
}

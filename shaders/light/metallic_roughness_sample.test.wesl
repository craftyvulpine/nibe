// Generated from src/shaders/light/metallic_roughness_sample.test.wesl.j2. Do not edit.
import nibe_gpu::hash::float::hash_to_unit_vec3f;
import nibe_gpu::hash::integer::pcg3d;
import nibe_gpu::light::metallic_roughness::{
    MetallicRoughness,
    MetallicRoughnessSample,
    metallic_roughness_pdf,
    metallic_roughness_sample
};
import nibe_gpu::math::consts::tau;
import nibe_gpu::math::float::comparison::{
    approx_eq_abs_f32,
    approx_eq_abs_vec3f,
    approx_eq_each_vec3f,
    approx_eq_each_vec4f,
    approx_eq_f32
};
import nibe_gpu::transforms::frame::orthonormal_basis;

// Expected values come from `misc/tools/references/light/metallic_roughness.py`
// (NumPy 2.4.4), which uses none of the shader's fitted formulas. The fits set
// the chance of drawing each part of the material, so most densities and weights
// here are off by up to 0.3%. A nonmetal's highlight is a small part that can be
// off by 3%.

const plastic = MetallicRoughness(0.0, 0.5, 0.04, vec3f(0.8, 0.4, 0.1));
const metal = MetallicRoughness(1.0, 0.5, 0.04, vec3f(0.9, 0.6, 0.3));
const blend = MetallicRoughness(0.5, 0.7, 0.08, vec3f(0.8, 0.4, 0.1));

const ez = vec3f(0.0, 0.0, 1.0);
const oblique = vec3f(0.48, -0.64, 0.6);
const shallow = vec3f(0.59699246, -0.79598995, 0.1);

// This ray points just below the horizon, away from the viewer at `oblique`.
const just_below = vec3f(-0.59925117, 0.79900156, -0.04993760);

@expects(vec4<bool>(true))
fn test_metallic_roughness_pdf_of_nonmetal() -> vec4<bool> {
    // Only the highlight can choose the last direction, below the surface.
    let opposite = metallic_roughness_pdf(plastic, oblique, vec3f(-0.48, 0.64, 0.6));
    let up = metallic_roughness_pdf(plastic, oblique, ez);
    let beside = metallic_roughness_pdf(plastic, oblique, vec3f(0.64, 0.48, 0.6));
    let below = metallic_roughness_pdf(plastic, oblique, just_below);
    return vec4(
            approx_eq_f32(opposite, 0.38331173, 0.0, 0.02),
            approx_eq_f32(up, 0.299816966, 0.0, 0.004),
            approx_eq_f32(beside, 0.1753326, 0.0, 0.004),
            approx_eq_f32(below, 0.0282965976, 0.0, 0.04),
        );
}

@expects(vec4<bool>(true))
fn test_metallic_roughness_pdf_of_metal_and_blend() -> vec4<bool> {
    let pdf = vec4f(
            metallic_roughness_pdf(metal, oblique, ez),
            metallic_roughness_pdf(metal, oblique, just_below),
            metallic_roughness_pdf(blend, oblique, vec3f(-0.48, 0.64, 0.6)),
            metallic_roughness_pdf(blend, oblique, vec3f(0.64, 0.48, 0.6)),
        );
    return approx_eq_each_vec4f(
            pdf,
            vec4f(0.131021705, 0.259683753, 0.359933741, 0.147274513),
            0.0,
            0.003,
        );
}

@expects(0.0)
fn test_metallic_roughness_pdf_zero_for_skipped_directions() -> f32 {
    // The highlight sampler skips this downward ray. The other two parts of
    // the material only sample the upper hemisphere, so the total density is 0.
    return metallic_roughness_pdf(metal, oblique, vec3f(0.96, 0.0, -0.28));
}

@expects(vec2<bool>(true))
fn test_metallic_roughness_pdf_at_limits() -> vec2<bool> {
    // At roughness 0 the minimum width sets the peak density for a head-on
    // view to $`(1 + 2^{-20}) / (4 \pi 2^{-20})`$.
    var mirror = metal;
    mirror.roughness = 0.0;
    return vec2(
            approx_eq_f32(metallic_roughness_pdf(mirror, ez, ez), 83443.0495, 0.0, 1e-5),
            // At a grazing view no light bounces more than once.
            approx_eq_f32(
                metallic_roughness_pdf(plastic, vec3f(1.0, 0.0, 0.0), ez),
                0.247114268,
                0.0,
                0.003,
            ),
        );
}

@expects(true)
fn test_metallic_roughness_pdf_integrates_to_one() -> bool {
    // Cover the full sphere, since highlight samples can point below the
    // surface. Midpoints in height and azimuth give equal areas.
    var sum = 0.0;
    for(var i = 0u; i < 16384u; i++) {
        let z = 1.0 - (f32(i / 128u) + 0.5) / 64.0;
        let angle = tau * (f32(i % 128u) + 0.5) / 128.0;
        let direction = vec3f(sqrt(1.0 - z * z) * vec2f(cos(angle), sin(angle)), z);
        sum += metallic_roughness_pdf(blend, oblique, direction);
    }
    return approx_eq_abs_f32(sum * (2.0 * tau / 16384.0), 1.0, 0.002);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_sample_of_highlight() -> vec3<bool> {
    // At roughness 1 and `u.x = 0`, the facet lies halfway between the view and
    // the normal, so it reflects the view along the normal.
    var rough = metal;
    rough.roughness = 1.0;
    let drawn = metallic_roughness_sample(rough, oblique, vec3f(0.0, 0.3, 0.9));
    return vec3(
            approx_eq_abs_vec3f(drawn.to_light, ez, 1e-6),
            approx_eq_abs_vec3f(drawn.weight, vec3f(1.344842935, 0.660584902, 0.243480742), 0.004),
            approx_eq_f32(drawn.pdf, 0.192533481, 0.0, 0.004),
        );
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_sample_of_bounced_light() -> vec3<bool> {
    // Light that bounces more than once takes 47% of the draws of this metal,
    // so 0.2 selects it. At roughness 1 its density in height is
    // $`2 z / ((z^2 + 1) \ln 2)`$. A share $`\log_2 1.64`$ of it lies below a
    // height of 0.8. `u.y = 0.5` is half a turn from +x.
    var rough = metal;
    rough.roughness = 1.0;
    let drawn = metallic_roughness_sample(rough, oblique, vec3f(0.713695815, 0.5, 0.2));
    return vec3(
            approx_eq_abs_vec3f(drawn.to_light, vec3f(-0.6, 0.0, 0.8), 1e-5),
            approx_eq_abs_vec3f(drawn.weight, vec3f(1.099098168, 0.553671679, 0.211072129), 0.006),
            approx_eq_f32(drawn.pdf, 0.189880383, 0.0, 0.004),
        );
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_sample_of_matte_base() -> vec3<bool> {
    // The matte base takes the first 90% of the draws, so 0.2 selects it.
    // `u.x = 0.36` gives a height of 0.8 and `u.y = 0.5` points towards +x.
    let drawn = metallic_roughness_sample(plastic, oblique, vec3f(0.36, 0.5, 0.2));
    return vec3(
            approx_eq_abs_vec3f(drawn.to_light, vec3f(0.6, 0.0, 0.8), 1e-5),
            approx_eq_abs_vec3f(drawn.weight, vec3f(0.855060169, 0.430925789, 0.112825004), 0.003),
            approx_eq_f32(drawn.pdf, 0.232918236, 0.0, 0.004),
        );
}

@expects(vec2<bool>(true))
fn test_metallic_roughness_sample_below_surface_has_no_weight() -> vec2<bool> {
    // At roughness 0.7 this sample has `z` near -0.2. The sampler can draw
    // the ray, so its density is positive, but it contributes no light.
    var rough = metal;
    rough.roughness = 0.7;
    let drawn = metallic_roughness_sample(rough, oblique, vec3f(0.95, 0.8, 0.9));
    return vec2(drawn.to_light.z < 0.0 && drawn.pdf > 0.0, all(drawn.weight == vec3f(0.0)));
}

@expects(vec2<bool>(true))
fn test_metallic_roughness_sample_of_black_surface() -> vec2<bool> {
    // A facet of this surface reflects nothing head-on and very little at other
    // angles. The highlight is drawn: at roughness 1, `u = (0, 0.5)` looks
    // straight back along the normal, where only light that bounced more than
    // once is left.
    let black = MetallicRoughness(0.0, 1.0, 0.0, vec3f(0.0));
    let drawn = metallic_roughness_sample(black, ez, vec3f(0.0, 0.5, 0.5));
    return vec2(
            approx_eq_f32(drawn.pdf, 0.163544551, 0.0, 0.003),
            approx_eq_abs_vec3f(drawn.weight, vec3f(0.002216672), 4e-5),
        );
}

@expects(vec2<bool>(true))
fn test_metallic_roughness_sample_of_smooth_black_surface() -> vec2<bool> {
    // Seen head-on, a smooth black surface reflects almost nothing, so the
    // chances of its parts are a ratio of tiny numbers. The sample must still be
    // finite and dark.
    let black = MetallicRoughness(0.0, 0.0, 0.0, vec3f(0.0));
    let drawn = metallic_roughness_sample(black, ez, vec3f(0.3, 0.5, 0.5));
    return vec2(
            drawn.pdf > 0.0 && drawn.pdf < 1e5,
            all(drawn.weight >= vec3f(0.0)) && all(drawn.weight < vec3f(1e-3)),
        );
}

// Returns three numbers for sample `i` of a grid with `rows * 64` cells. The
// third steps by the golden ratio, which spreads it evenly over any run.
fn grid_sample(i: u32, rows: u32) -> vec3f {
    let cell = (vec2f(f32(i / 64u), f32(i % 64u)) + 0.5) / vec2f(f32(rows), 64.0);
    // 2654435769 is 2^32 divided by the golden ratio.
    let spread = f32((i * 2654435769u + 0x80000000u) >> 8u) / 16777216.0;
    return vec3f(cell, spread);
}

// Averages the weights of 4096 samples. The result holds all three channels of
// the reflected light, then its red channel weighted by the light's height.
fn reflected_by_sampling(material: MetallicRoughness, view: vec3f) -> vec4f {
    var sum = vec4f(0.0);
    for(var i = 0u; i < 4096u; i++) {
        let drawn = metallic_roughness_sample(material, view, grid_sample(i, 64u));
        sum += vec4f(drawn.weight, drawn.weight.r * drawn.to_light.z);
    }
    return sum / 4096.0;
}

// Direct integration of the BRDF gives the expected values below. In double
// precision the grid averages agree within 0.0017 unless noted otherwise.

@expects(vec4<bool>(true))
fn test_metallic_roughness_samples_match_integral_nonmetal_oblique() -> vec4<bool> {
    let expected = vec4f(0.809251705, 0.427755116, 0.141632674, 0.539633379);
    return approx_eq_each_vec4f(reflected_by_sampling(plastic, oblique), expected, 0.002, 0.0);
}

@expects(vec4<bool>(true))
fn test_metallic_roughness_samples_match_integral_nonmetal_shallow() -> vec4<bool> {
    let expected = vec4f(0.834101678, 0.502305035, 0.253457553, 0.506842912);
    return approx_eq_each_vec4f(reflected_by_sampling(plastic, shallow), expected, 0.002, 0.0);
}

@expects(vec4<bool>(true))
fn test_metallic_roughness_samples_match_integral_metal_oblique() -> vec4<bool> {
    let expected = vec4f(0.889808117, 0.575028770, 0.282671364, 0.556178189);
    return approx_eq_each_vec4f(reflected_by_sampling(metal, oblique), expected, 0.002, 0.0);
}

@expects(vec4<bool>(true))
fn test_metallic_roughness_samples_match_integral_metal_shallow() -> vec4<bool> {
    let expected = vec4f(0.904433172, 0.631078269, 0.376666669, 0.478457438);
    return approx_eq_each_vec4f(reflected_by_sampling(metal, shallow), expected, 0.002, 0.0);
}

@expects(vec4<bool>(true))
fn test_metallic_roughness_samples_match_integral_rough_metal_oblique() -> vec4<bool> {
    // The fitted formulas alone are off by up to 0.003 here.
    var rough = metal;
    rough.roughness = 1.0;
    let expected = vec4f(0.824182054, 0.428347003, 0.170257914, 0.547756384);
    return approx_eq_each_vec4f(reflected_by_sampling(rough, oblique), expected, 0.004, 0.0);
}

@expects(vec4<bool>(true))
fn test_metallic_roughness_samples_match_integral_blend_oblique() -> vec4<bool> {
    let expected = vec4f(0.780545515, 0.384717171, 0.119058805, 0.516164976);
    return approx_eq_each_vec4f(reflected_by_sampling(blend, oblique), expected, 0.002, 0.0);
}

@expects(vec4<bool>(true))
fn test_metallic_roughness_samples_match_integral_blend_shallow() -> vec4<bool> {
    let expected = vec4f(0.807192054, 0.441052100, 0.180557893, 0.502918419);
    return approx_eq_each_vec4f(reflected_by_sampling(blend, shallow), expected, 0.002, 0.0);
}

// Each lane tests one white material and view. Lanes step through 16 view
// cosines, then 8 roughnesses, then nonmetals and metals.
@expects(vec3<bool>(true))
fn test_metallic_roughness_white_furnace_keeps_all_light(lane: u32) -> vec3<bool> {
    let z = (f32(lane % 16u) + 0.5) / 16.0;
    let roughness = f32((lane / 16u) % 8u) / 7.0;
    let kind = (lane / 128u) % 4u;
    let white = MetallicRoughness(
            f32(kind / 2u),
            roughness,
            select(0.0, 0.04, kind % 2u == 1u),
            vec3f(1.0),
        );
    let view = vec3f(sqrt(1.0 - z * z), 0.0, z);

    var sum = 0.0;
    var largest = 0.0;
    for(var i = 0u; i < 1024u; i++) {
        let weight = metallic_roughness_sample(white, view, grid_sample(i, 16u)).weight.r;
        sum += weight;
        largest = max(largest, weight);
    }

    // In double precision the mean weight on this grid ranges from 0.9962 to
    // 1.0077. A rough nonmetal viewed at a shallow angle gives the largest
    // individual weight, 5.64.
    let reflected = sum / 1024.0;
    return vec3(reflected <= 1.012, reflected >= 0.989, largest <= 6.0);
}

// Lanes step through 4 roughnesses, then 4 view cosines.
@expects(vec2<bool>(true))
fn test_metallic_roughness_smooth_metal_weights_near_horizon(lane: u32) -> vec2<bool> {
    // Light that bounces more than once on a smooth metal leaves in a bright
    // ring at the horizon. Rays drawn only for the highlight rarely find it, and
    // then weigh over 1000. Rays drawn for the ring keep every weight small.
    let roughness = vec4f(0.03125, 0.06, 0.12, 0.25)[lane % 4u];
    let z = vec4f(0.001, 0.004, 0.02, 0.1)[(lane / 4u) % 4u];
    let white = MetallicRoughness(1.0, roughness, 0.04, vec3f(1.0));
    let view = vec3f(sqrt(1.0 - z * z), 0.0, z);

    var sum = 0.0;
    var largest = 0.0;
    for(var i = 0u; i < 4096u; i++) {
        let weight = metallic_roughness_sample(white, view, grid_sample(i, 64u)).weight.r;
        sum += weight;
        largest = max(largest, weight);
    }
    return vec2(approx_eq_abs_f32(sum / 4096.0, 1.0, 0.012), largest <= 2.1);
}

// Returns the weight of random sample `i` of `stream` for a random view. Views
// are drawn in proportion to the cosine of their angle, so the average weight
// is the fraction of light reflected under even light from all directions.
fn weight_for_random_view(material: MetallicRoughness, i: u32, stream: u32) -> f32 {
    let u_view = hash_to_unit_vec3f(pcg3d(vec3u(i, stream, 1u)));
    let u_light = hash_to_unit_vec3f(pcg3d(vec3u(i, stream, 2u)));
    let view = vec3f(sqrt(u_view.x), 0.0, sqrt(1.0 - u_view.x));
    return metallic_roughness_sample(material, view, u_light).weight.r;
}

@expects(true)
fn test_metallic_roughness_average_view_matches_integral() -> bool {
    let white = MetallicRoughness(0.0, 0.5, 0.04, vec3f(1.0));
    var sum = 0.0;
    for(var i = 0u; i < 16384u; i++) {
        sum += weight_for_random_view(white, i, 0u);
    }

    // The mean weight should be 1 for white. Individual weights have a
    // standard deviation of 0.084 in double precision. For 16384 samples,
    // allow 5 standard errors ($`5 \cdot 0.084 / 128`$) plus 0.002 for the fits.
    return approx_eq_abs_f32(sum / 16384.0, 1.0, 0.0053);
}

// Lanes step through 8 roughnesses, then nonmetals with a head-on reflectance
// of 0 or 0.04, then metals.
@expects(true)
fn test_metallic_roughness_average_view_keeps_all_light(lane: u32) -> bool {
    let kind = (lane / 8u) % 3u;
    let white = MetallicRoughness(
            f32(kind / 2u),
            f32(lane % 8u) / 7.0,
            select(0.0, 0.04, kind == 1u),
            vec3f(1.0),
        );
    var sum = 0.0;
    for(var i = 0u; i < 16384u; i++) {
        sum += weight_for_random_view(white, i, lane % 24u);
    }

    // Across these materials, the largest standard deviation of individual
    // weights in double precision is at most 0.40. Allow 5 standard errors
    // ($`5 \cdot 0.40 / 128`$) plus 0.002 for the fitted formulas.
    return approx_eq_abs_f32(sum / 16384.0, 1.0, 0.0176);
}

// Each lane compares one of 64 equal parts of the sphere with the density: 8
// steps in height by 8 in azimuth.
@expects(true)
fn test_metallic_roughness_sample_directions_follow_pdf(lane: u32) -> bool {
    let row = lane % 8u;
    let column = (lane / 8u) % 8u;
    var hits = 0.0;
    var density = 0.0;
    for(var i = 0u; i < 32768u; i++) {
        // Count a sample that lands in this part.
        let u = hash_to_unit_vec3f(pcg3d(vec3u(i, 3u, 4u)));
        let drawn = metallic_roughness_sample(blend, oblique, u).to_light;
        let turn = fract(atan2(drawn.y, drawn.x) / tau + 1.0);
        let at = min(vec2u(vec2f((drawn.z + 1.0) * 4.0, turn * 8.0)), vec2u(7u));
        hits += f32(all(at == vec2u(row, column)));

        // Add the density at one midpoint of a 128 by 256 grid over this part.
        let inside = (vec2f(f32(i / 256u), f32(i % 256u)) + 0.5) / vec2f(128.0, 256.0);
        let z = (f32(row) + inside.x) / 4.0 - 1.0;
        let angle = tau * (f32(column) + inside.y) / 8.0;
        let direction = vec3f(sqrt(1.0 - z * z) * vec2f(cos(angle), sin(angle)), z);
        density += metallic_roughness_pdf(blend, oblique, direction);
    }

    // Each part spans $`4\pi/64`$ steradians, so the summed densities times
    // that angle give the expected count. Allow 5 standard deviations of a
    // binomial count, plus $`5^2/3`$ for the long tail of small counts.
    let expected = density * (2.0 * tau / 64.0);
    let spread = sqrt(expected * (1.0 - expected / 32768.0));
    return abs(hits - expected) <= 5.0 * spread + 25.0 / 3.0;
}

// Lanes step through 8 metallic values up to 1, then 4 roughnesses, then 4
// view cosines, then 2 head-on reflectances.
@expects(vec2<bool>(true))
fn test_metallic_roughness_saturated_colour_weights_are_bounded(lane: u32) -> vec2<bool> {
    let metallic = 1.0 - exp2(-f32(lane % 8u + 3u)) * f32(lane % 8u != 7u);
    let roughness = 0.05 * f32(1u << ((lane / 8u) % 4u));
    let z = vec4f(0.01, 0.05, 0.2, 0.7)[(lane / 32u) % 4u];
    let f0 = select(0.04, 0.9, (lane / 128u) % 2u == 1u);
    let red = MetallicRoughness(metallic, roughness, f0, vec3f(1.0, 0.0, 0.0));
    let view = vec3f(sqrt(1.0 - z * z), 0.0, z);

    var largest = 0.0;
    var smallest = 1.0;
    for(var i = 0u; i < 1024u; i++) {
        let weight = metallic_roughness_sample(red, view, grid_sample(i, 16u)).weight;
        largest = max(largest, max(weight.r, max(weight.g, weight.b)));
        smallest = min(smallest, min(weight.r, min(weight.g, weight.b)));
    }

    // In double precision the largest weight is 3.52 for these materials and
    // views. A wider search for metals gives 4.3.
    return vec2(largest <= 3.7 && largest > 0.0, smallest >= 0.0);
}

@expects(vec3<bool>(true))
fn test_metallic_roughness_metal_never_draws_matte_base() -> vec3<bool> {
    // At `u.z = 1`, a metal must still draw its highlight. At roughness 0 that
    // is almost the mirror direction, with the head-on reflectance as weight.
    // The matte base would give (0.6, 0, 0.8).
    var mirror = metal;
    mirror.roughness = 0.0;
    let drawn = metallic_roughness_sample(mirror, ez, vec3f(0.36, 0.5, 1.0));
    return vec3(
            drawn.to_light.z > 0.99999,
            approx_eq_abs_vec3f(drawn.weight, vec3f(0.9, 0.6, 0.3), 1e-5),
            // Far from the highlight, the density is tiny but still accurate.
            approx_eq_f32(
                metallic_roughness_pdf(mirror, ez, vec3f(0.6, 0.0, 0.8)),
                7.60854796e-6,
                0.0,
                0.002,
            ),
        );
}

// Copied from the module's introduction.
fn bounce(
    material: MetallicRoughness,
    ray: vec3f,
    normal: vec3f,
    u: vec3f,
) -> MetallicRoughnessSample {
    let frame = orthonormal_basis(normal);
    var next = metallic_roughness_sample(material, -ray * frame, u);
    next.to_light = frame * next.to_light;
    return next;
}

@expects(vec2<bool>(true))
fn test_metallic_roughness_bounce_example() -> vec2<bool> {
    // Place the normal along +x. With `u.x = 0` at roughness 1, the ray leaves
    // along the normal, with the weight found for the same view above.
    var rough = metal;
    rough.roughness = 1.0;
    let next = bounce(rough, vec3f(-0.6, -0.48, 0.64), vec3f(1.0, 0.0, 0.0), vec3f(0.0, 0.3, 0.9));
    return vec2(
            approx_eq_abs_vec3f(next.to_light, vec3f(1.0, 0.0, 0.0), 1e-6),
            approx_eq_abs_vec3f(next.weight, vec3f(1.344842935, 0.660584902, 0.243480742), 0.004),
        );
}

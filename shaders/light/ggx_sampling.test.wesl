// Generated from src/shaders/light/ggx_sampling.test.wesl.j2. Do not edit.
import nibe_gpu::light::brdf::specular_ggx;
import nibe_gpu::light::ggx_sampling::{
    ggx_reflection_pdf,
    ggx_reflection_weight,
    ggx_sample_reflection,
    ggx_sample_visible_normal,
    ggx_visible_normal_pdf
};
import nibe_gpu::math::consts::tau;
import nibe_gpu::math::float::comparison::{
    approx_eq_abs_vec3f,
    approx_eq_each_vec3f,
    approx_eq_each_vec4f,
    approx_eq_f32
};

// Compute reference densities directly from these equations.
//
// - $`D(m) = \alpha^2 / (\pi (\alpha^2 m_z^2 + m_x^2 + m_y^2)^2)`$.
// - $`\Lambda = (\sqrt{1+\alpha^2\tan^2\theta}-1)/2`$, $`G_1 = 1/(1+\Lambda_v)`$
//   and $`G_2 = 1/(1+\Lambda_l+\Lambda_v)`$.
//
// NumPy 2.4.4 evaluated densities and averages in double precision
// independently of the sampler. The averages integrate over directions using
// 1500 Gauss-Legendre nodes in polar angle and 1600 equally spaced azimuths.
//
// For reflections, `misc/tools/references/light/ggx_sampling.py` finds the
// sampling boundary independently. It searches directions on and above the
// horizon for the lowest point they reach on the stretched sphere.
// It uses a separate 400 by 1000 grid for the mean reflected direction
// and a 600 by 600 grid for the light reflected from above the surface.
//
// Allow 1e-5 relative error for rounding, including reduced division precision
// under fast math.

const ex = vec3f(1.0, 0.0, 0.0);
const ez = vec3f(0.0, 0.0, 1.0);

// Use a view cosine of 0.6 with distinct x and y magnitudes and opposite signs.
// At width 0.4, $`\alpha\tan\theta = 8/15`$ gives $`G_1 = 15/16`$.
const oblique = vec3f(0.48, -0.64, 0.6);

// View the surface at a shallow angle with cosine 0.1 and xy direction (0.6,
// -0.8).
const shallow = vec3f(0.59699246, -0.79598995, 0.1);

// Place sample `i` at one of 2048 cell centres in a 32 by 64 grid.
fn grid_sample(i: u32) -> vec2f {
    return (vec2f(f32(i / 64u), f32(i % 64u)) + 0.5) / vec2f(32.0, 64.0);
}

@expects(vec4<bool>(true))
fn test_ggx_visible_normal_pdf_values() -> vec4<bool> {
    let pdf = vec4f(
            // Looking along the surface normal gives density
            // $`G_1/(\pi\alpha^2) = (15/16)/(0.16\pi)`$.
            ggx_visible_normal_pdf(oblique, ez, 0.4),
            ggx_visible_normal_pdf(oblique, vec3f(0.6, 0.0, 0.8), 0.4),
            ggx_visible_normal_pdf(oblique, vec3f(0.0, -0.6, 0.8), 0.4),
            // Width 2.5 and cosine 0.8 give $`G_1 = 16/25`$.
            ggx_visible_normal_pdf(vec3f(0.6, 0.0, 0.8), ez, 2.5),
        );
    return approx_eq_each_vec4f(pdf, vec4f(1.865097, 0.2858352, 0.3215646, 0.032594932), 0.0, 1e-5);
}

@expects(vec3<bool>(true))
fn test_ggx_visible_normal_pdf_zero_outside_support() -> vec3<bool> {
    return vec3(
            // This upward normal points away from the viewer.
            ggx_visible_normal_pdf(vec3f(0.96, 0.0, 0.28), vec3f(-0.8, 0.0, 0.6), 0.4) == 0.0,
            // These normals face the viewer but have no positive outward component.
            ggx_visible_normal_pdf(oblique, ex, 0.4) == 0.0,
            ggx_visible_normal_pdf(oblique, vec3f(0.8, 0.0, -0.6), 0.4) == 0.0,
        );
}

@expects(vec4<bool>(true))
fn test_ggx_reflection_pdf_values() -> vec4<bool> {
    let pdf = vec4f(
            // For mirror reflection the half vector coincides with the surface
            // normal. The sampler keeps about 0.918 of the visible normal samples,
            // so divide $`(15/16)/(0.16\pi \cdot 4 \cdot 0.6)`$ by that fraction.
            ggx_reflection_pdf(oblique, vec3f(-0.48, 0.64, 0.6), 0.4),
            ggx_reflection_pdf(oblique, ez, 0.4),
            ggx_reflection_pdf(oblique, vec3f(0.64, 0.48, 0.6), 0.4),
            // The sampler can still reach this direction just below the horizon,
            // opposite the viewer.
            ggx_reflection_pdf(oblique, vec3f(-0.59925117, 0.79900156, -0.04993760), 0.4),
        );
    return approx_eq_each_vec4f(
            pdf,
            vec4f(0.84642729, 0.20141042, 0.070272188, 0.32805871),
            0.0,
            1e-5,
        );
}

@expects(vec4<bool>(true))
fn test_ggx_reflection_pdf_of_wide_lobes() -> vec4<bool> {
    let pdf = vec4f(
            ggx_reflection_pdf(oblique, vec3f(-0.48, 0.64, 0.6), 2.5),
            // Even at width 2.5, this ray below the horizon has positive density.
            ggx_reflection_pdf(oblique, vec3f(0.0, 0.99875234, -0.04993762), 2.5),
            // Looking straight down at width 4, only 1 in 17 visible normal samples
            // reflects upwards. The density straight up is $`17/(64\pi)`$.
            ggx_reflection_pdf(ez, ez, 4.0),
            // At width 1, a head-on view gives equal density in every upward direction.
            ggx_reflection_pdf(ez, vec3f(0.6, 0.0, 0.8), 1.0),
        );
    return approx_eq_each_vec4f(
            pdf,
            vec4f(0.012525478, 0.04230717, 0.084551064, 0.15915494),
            0.0,
            1e-5,
        );
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_pdf_zero_for_skipped_directions() -> vec3<bool> {
    // The viewer can see the facets that would produce these rays, but the
    // reflection sampler skips them. Each density should be zero.
    return vec3(
            ggx_reflection_pdf(oblique, vec3f(0.96, 0.0, -0.28), 0.4) == 0.0,
            ggx_reflection_pdf(oblique, vec3f(0.96, 0.0, -0.28), 1.0) == 0.0,
            ggx_reflection_pdf(ez, vec3f(0.96, 0.0, -0.28), 4.0) == 0.0,
        );
}

@expects(vec2<bool>(true))
fn test_ggx_pdfs_at_grazing_view() -> vec2<bool> {
    // At the grazing limit as the view cosine approaches 0, $`G_1/(n \cdot v)`$
    // tends to $`2/\alpha = 5`$. The half vector of +x and +z has
    // $`h_z^2 = 1/2`$.
    return vec2(
            approx_eq_f32(
                ggx_visible_normal_pdf(ex, vec3f(0.6, 0.0, 0.8), 0.4),
                0.71458799,
                0.0,
                1e-5,
            ),
            approx_eq_f32(ggx_reflection_pdf(ex, ez, 0.4), 0.18924488, 0.0, 1e-5),
        );
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_pdf_opposite_directions() -> vec3<bool> {
    // Adding these almost opposite directions gives (0, 0, 2e-21). Squaring
    // that length underflows. Its half vector is +z, giving
    // $`5/(4 \cdot 0.16\pi)`$.
    let near = ggx_reflection_pdf(vec3f(1.0, 0.0, 1e-21), vec3f(-1.0, 0.0, 1e-21), 0.4);
    return vec3(
            ggx_reflection_pdf(oblique, -oblique, 0.4) == 0.0,
            ggx_reflection_pdf(oblique, vec3f(0.6, 0.0, -0.8), 0.4) == 0.0,
            approx_eq_f32(near, 2.4867960, 0.0, 1e-5),
        );
}

@expects(vec3<bool>(true))
fn test_ggx_pdfs_of_narrow_lobes() -> vec3<bool> {
    // The tilt tangent is 1.1 times the width 2^-11. The cosine falls 2.42
    // `f32` steps below 1 but rounds to just 2 steps below. Using that cosine
    // alone overestimates density by 22%.
    let normal = vec3f(0.0005371092975, 0.0, 0.9999998558);
    let to_light = vec3f(0.00107421844, 0.0, 0.999999423);
    return vec3(
            approx_eq_f32(ggx_visible_normal_pdf(ez, normal, 0.00048828125), 273354.15, 0.0, 1e-5),
            approx_eq_f32(ggx_reflection_pdf(ez, to_light, 0.00048828125), 68338.564, 0.0, 1e-5),
            // At minimum width the peak density reaches $`2^{40}/(4\pi)`$.
            approx_eq_f32(ggx_reflection_pdf(ez, ez, 9.5367431640625e-7), 8.7496355e10, 0.0, 1e-5),
        );
}

// For the oblique view, estimate the total probability of visible normals,
// all reflected rays and upward rays, in that order. Evaluate the densities
// at the centre of each cell on a grid covering the sphere with 128 height
// intervals and 64 angles around the z axis.
fn pdf_totals(alpha: f32) -> vec3f {
    var normals = 0.0;
    var reflections = 0.0;
    var above = 0.0;
    for(var i = 0u; i < 8192u; i++) {
        let z = (f32(i / 64u) + 0.5) / 64.0 - 1.0;
        let angle = (f32(i % 64u) + 0.5) * (tau / 64.0);
        let w = vec3f(sqrt(1.0 - z * z) * vec2f(cos(angle), sin(angle)), z);
        normals += ggx_visible_normal_pdf(oblique, w, alpha);
        let density = ggx_reflection_pdf(oblique, w, alpha);
        reflections += density;
        above += select(0.0, density, z > 0.0);
    }
    return vec3f(normals, reflections, above) * (tau / 4096.0);
}

@expects(vec3<bool>(true))
fn test_ggx_pdfs_integrate_to_one() -> vec3<bool> {
    // About 5% of reflected rays point into the surface, so only the first
    // two totals should reach 1. In double precision the grid gives 0.9974
    // for normals, 1.0002 for all rays and 0.9455 for upward rays.
    // Allow 0.004 because some cells cross the boundary between directions
    // the sampler can and cannot produce.
    return approx_eq_each_vec3f(pdf_totals(0.4), vec3f(1.0, 1.0, 0.94544834), 0.004, 0.0);
}

@expects(vec3<bool>(true))
fn test_ggx_pdfs_integrate_to_one_wide() -> vec3<bool> {
    // At width 2.5, most rays point into the surface. In double precision
    // the same grid gives 1.0000 for normals, 1.0019 for all rays and
    // 0.3169 for upward rays.
    return approx_eq_each_vec3f(pdf_totals(2.5), vec3f(1.0, 1.0, 0.31691338), 0.004, 0.0);
}

@expects(vec4<bool>(true))
fn test_ggx_sample_visible_normal_points() -> vec4<bool> {
    // Allow 0.001 because sine and cosine can each err by 2^-11.
    return vec4(
            // Stretch the view (0, -0.8, 0.6) by 0.5625 to get (0, -0.6, 0.8).
            // Adding +z gives (0, -0.6, 1.8). Undoing the stretch gives (0,
            // -0.3375, 1.8) before normalization.
            approx_eq_abs_vec3f(
                ggx_sample_visible_normal(vec3f(0.0, -0.8, 0.6), 0.5625, vec2f(0.0, 0.3)),
                vec3f(0.0, -0.18428854, 0.98287219),
                1e-6,
            ),
            // Looking straight down gives a cosine-weighted hemisphere. At
            // $`u_x = 3/4`$ it gives a radius of $`\sqrt{3}/2`$ and height 1/2, and
            // the radius then scales by the width.
            approx_eq_abs_vec3f(
                ggx_sample_visible_normal(ez, 0.5, vec2f(0.75, 0.5)),
                vec3f(0.65465367, 0.0, 0.75592895),
                0.001,
            ),
            approx_eq_abs_vec3f(
                ggx_sample_visible_normal(ez, 2.0, vec2f(0.75, 0.75)),
                vec3f(0.0, 0.96076892, 0.2773501),
                0.001,
            ),
            approx_eq_abs_vec3f(
                ggx_sample_visible_normal(shallow, 1.0, vec2f(0.0, 0.3)),
                vec3f(0.40249224, -0.53665631, 0.74161985),
                1e-6,
            ),
        );
}

@expects(vec3<bool>(true))
fn test_ggx_sample_reflection_points() -> vec3<bool> {
    // For a head-on view, tilting a facet by $`\theta`$ tilts the ray by
    // $`2\theta`$. The ray reaches the horizon at $`\tan\theta = 1`$, which puts
    // the lower edge of the cap at $`(\alpha^2 - 1) / (\alpha^2 + 1)`$.
    // Allow 0.002 because sine and cosine can each err by 2^-11.
    return vec3(
            // At width 1/2 the edge is at -0.6. Three quarters of the way down
            // from the top, the height is -0.2 and $`\tan^2\theta = 3/8`$.
            approx_eq_abs_vec3f(
                ggx_sample_reflection(ez, 0.5, vec2f(0.75, 0.5)),
                vec3f(0.89072354, 0.0, 0.45454545),
                0.002,
            ),
            // At width 2 the edge is at 0.6. The same fraction gives a height
            // of 0.7 and $`\tan^2\theta = 12/17`$.
            approx_eq_abs_vec3f(
                ggx_sample_reflection(ez, 2.0, vec2f(0.75, 0.75)),
                vec3f(0.0, 0.98502461, 0.17241379),
                0.002,
            ),
            // At width 1 and `u.x = 0`, the facet normal bisects `view` and `+z`,
            // so the ray points straight up.
            approx_eq_abs_vec3f(ggx_sample_reflection(oblique, 1.0, vec2f(0.0, 0.3)), ez, 1e-6),
        );
}

@expects(vec2<bool>(true))
fn test_ggx_sample_visible_normal_extreme_inputs() -> vec2<bool> {
    // At $`u_x = 1`$ and a view along the normal, the half vector nearly
    // vanishes. The normal should lie within 0.001 of the horizon.
    let rim = ggx_sample_visible_normal(ez, 1.0, vec2f(1.0, 0.5));

    // At minimum width, equal radius and height give a tilt whose tangent
    // equals the width.
    let narrow = ggx_sample_visible_normal(ez, 9.5367431640625e-7, vec2f(0.5, 0.5));
    return vec2(
            approx_eq_abs_vec3f(rim, ex, 0.001),
            approx_eq_f32(narrow.x, 9.5367431640625e-7, 0.0, 0.001),
        );
}

@expects(vec2<bool>(true))
fn test_ggx_sample_visible_normal_rim_at_smallest_width() -> vec2<bool> {
    // The largest `f32` below 1 is $`1 - 2^{-24}`$. For a head-on view this
    // leaves a height of 2^-23 and a radius of 2^-11. Scaling the radius by the
    // width of 2^-20 gives a tangent of 2^-8. The cosine at angle 0 may be off
    // by 2^-11, so allow a relative error of 0.001 in x.
    let normal = ggx_sample_visible_normal(ez, 9.5367431640625e-7, vec2f(1.0, 0.5));
    return vec2(
            approx_eq_f32(normal.x, 0.0039062202, 0.0, 0.001),
            approx_eq_f32(normal.z, 0.99999237, 2e-7, 0.0),
        );
}

@expects(vec4<bool>(true))
fn test_ggx_largest_width() -> vec4<bool> {
    // Choose opposite grazing directions, -x for the view and +x for the sample
    // azimuth. For height h, the unnormalized half vector is
    // $`(-(1 - \sqrt{1-h^2}), 0, h)`$, whose x component loses digits as h
    // shrinks. The width of 4 then multiplies the error in x.
    let half_way = ggx_sample_visible_normal(-ex, 4.0, vec2f(0.5, 0.5));
    let near_rim = ggx_sample_visible_normal(-ex, 4.0, vec2f(0.9921875, 0.5));

    // As the viewing angle approaches grazing, $`G_1/(n \cdot v)`$ tends to
    // $`2/\alpha = 1/2`$ and every direction above the surface has a weight of
    // 1.
    let to_light = ggx_sample_reflection(-ex, 4.0, vec2f(0.5, 0.5));
    let densities =
        approx_eq_f32(ggx_visible_normal_pdf(ex, vec3f(0.6, 0.0, 0.8), 4.0), 0.013598144, 0.0, 1e-5)
        && approx_eq_f32(ggx_reflection_pdf(ex, ez, 4.0), 0.0088113463, 0.0, 1e-5);
    return vec4(
            // Width 4 amplifies the possible cosine error of 2^-11 fourfold.
            approx_eq_abs_vec3f(half_way, vec3f(-0.7311722, 0.0, 0.68219295), 0.003),
            // At h = 2^-7 the tested devices give the exact cosine at angle 0.
            // Allow 1e-4 for roughly 3e-5 of rounding error.
            approx_eq_abs_vec3f(near_rim, vec3f(-0.01562333, 0.0, 0.99987795), 1e-4),
            approx_eq_f32(ggx_reflection_weight(to_light.z, 0.0, 4.0), 1.0, 0.0, 1e-5),
            densities,
        );
}

@expects(vec2<bool>(true))
fn test_ggx_samples_are_valid_at_edges() -> vec2<bool> {
    // Test the endpoints of `u` for grazing, shallow, oblique and head-on
    // views, and widths across the supported range. At $`u_x = 1`$ with the
    // azimuth opposite the view, the half vector nearly cancels.
    var views = array(ex, shallow, oblique, ez);
    var widths = array(9.5367431640625e-7, 0.001953125, 0.4, 4.0);
    var upward = true;
    var unit_length = true;
    for(var i = 0u; i < 256u; i++) {
        let view = views[i / 64u];
        let alpha = widths[(i / 16u) % 4u];
        let u = vec2f(f32((i / 4u) % 4u), f32(i % 4u)) / 3.0;
        let normal = ggx_sample_visible_normal(view, alpha, u);
        let to_light = ggx_sample_reflection(view, alpha, u);
        upward = upward && normal.z > 0.0;
        unit_length = unit_length && approx_eq_f32(dot(normal, normal), 1.0, 2e-6, 0.0)
            && approx_eq_f32(dot(to_light, to_light), 1.0, 4e-6, 0.0);
    }
    return vec2(upward, unit_length);
}

// Return the index of the cell containing `direction`. The two z values in
// `edges` divide the sphere into three bands. Number the 12 cells from the
// top band down, in xy order (+x, +y), (-x, +y), (+x, -y), (-x, -y).
fn cell_index(direction: vec3f, edges: vec2f) -> u32 {
    let band = select(0u, 1u, direction.z <= edges.x) + select(0u, 1u, direction.z <= edges.y);
    let quadrant = select(0u, 1u, direction.x < 0.0) + select(0u, 2u, direction.y < 0.0);
    return 4u * band + quadrant;
}

// Check each cell's share of the 2048 samples against its expected probability.
// In double precision, the sample fractions differ from the integrated
// probabilities by at most 0.003. Allow 0.005 because rounding can move
// samples into neighbouring cells.
fn counts_match_cells(counts: array<u32, 12>, expected: array<f32, 12>) -> bool {
    var observed = counts;
    var cells = expected;
    var matches = true;
    for(var i = 0u; i < 12u; i++) {
        matches = matches && approx_eq_f32(f32(observed[i]) / 2048.0, cells[i], 0.005, 0.0);
    }
    return matches;
}

fn normals_match_cells(view: vec3f, alpha: f32, edges: vec2f, expected: array<f32, 12>) -> bool {
    var counts = array<u32, 12>();
    for(var i = 0u; i < 2048u; i++) {
        counts[cell_index(ggx_sample_visible_normal(view, alpha, grid_sample(i)), edges)]++;
    }
    return counts_match_cells(counts, expected);
}

// Include rays at or below the horizon in the bottom band so the test
// also checks how often a ray contributes no light.
fn reflections_match_cells(view: vec3f, alpha: f32, expected: array<f32, 12>) -> bool {
    var counts = array<u32, 12>();
    for(var i = 0u; i < 2048u; i++) {
        counts[cell_index(ggx_sample_reflection(view, alpha, grid_sample(i)), vec2f(0.5, 0.0))]++;
    }
    return counts_match_cells(counts, expected);
}

// Integrate the visible normal density in each cell using 400 Gauss-Legendre
// nodes per band and 1600 azimuths to get the expected fractions.

@expects(true)
fn test_ggx_visible_normal_cells_narrow_shallow() -> bool {
    return normals_match_cells(
            shallow,
            0.125,
            vec2f(0.99, 0.95),
            array(
                0.098046905,
                0.036612177,
                0.18463494,
                0.11967464,
                0.049994875,
                0.00003234198,
                0.17048931,
                0.076565164,
                0.032732304,
                0.0,
                0.17286919,
                0.058348155,
            ),
        );
}

@expects(true)
fn test_ggx_visible_normal_cells_wide_oblique() -> bool {
    return normals_match_cells(
            oblique,
            2.0,
            vec2f(0.7, 0.35),
            array(
                0.023880321,
                0.0071943649,
                0.047495522,
                0.029781548,
                0.048498494,
                0.000031200196,
                0.17471269,
                0.075564481,
                0.071066156,
                0.0,
                0.39283002,
                0.12894521,
            ),
        );
}

// The expected fractions come from integrating the reflection density over
// each cell using the midpoints of 8000 height intervals and 4000 angular
// intervals. Sampling all visible normals without the bound would change
// some cell probabilities by at least 0.03.

@expects(true)
fn test_ggx_reflection_cells() -> bool {
    return reflections_match_cells(
            oblique,
            0.4,
            array(
                0.11051663,
                0.36278117,
                0.05504225,
                0.08611937,
                0.04246244,
                0.22996746,
                0.02494508,
                0.03361394,
                0.00327953,
                0.04940906,
                0.00010295,
                0.00175958,
            ),
        );
}

@expects(true)
fn test_ggx_reflection_cells_wide() -> bool {
    return reflections_match_cells(
            oblique,
            2.5,
            array(
                0.02020091,
                0.01149462,
                0.03274418,
                0.02325973,
                0.05206226,
                0.01535783,
                0.09775126,
                0.06404259,
                0.18221625,
                0.03305816,
                0.25879215,
                0.20903513,
            ),
        );
}

@expects(vec3<bool>(true))
fn test_ggx_visible_normal_mean_oblique() -> vec3<bool> {
    // Compare the mean normal with the integral of m times its density. The
    // double-precision grid error is below 0.0006. Allow 0.002 for rounding and
    // trigonometric errors as well.
    var sum = vec3f(0.0);
    for(var i = 0u; i < 2048u; i++) {
        sum += ggx_sample_visible_normal(oblique, 0.4, grid_sample(i));
    }
    return approx_eq_each_vec3f(
            sum / 2048.0,
            vec3f(0.12402723, -0.16536964, 0.83001038),
            0.002,
            0.0,
        );
}

@expects(vec3<bool>(true))
fn test_ggx_visible_normal_mean_shallow() -> vec3<bool> {
    // A shallow view of a rough surface gives the most asymmetric visible
    // normals. The grid error stays below 0.0003.
    var sum = vec3f(0.0);
    for(var i = 0u; i < 2048u; i++) {
        sum += ggx_sample_visible_normal(shallow, 0.8, grid_sample(i));
    }
    return approx_eq_each_vec3f(
            sum / 2048.0,
            vec3f(0.3614286, -0.48190479, 0.51150486),
            0.002,
            0.0,
        );
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_view_rounded_above_one_narrow() -> vec3<bool> {
    // For a viewer directly above the surface, `view.z` should be 1.
    // Rounding can give the next larger `f32`, $`1 + 2^{-23}`$. Check that
    // the sampled ray, probability density and weight still agree with
    // the expected values for `view.z = 1`.
    let view = vec3f(0.0, 0.0, 1.00000011920929);
    return vec3(
            approx_eq_abs_vec3f(
                ggx_sample_reflection(view, 0.5, vec2f(0.75, 0.5)),
                vec3f(0.89072354, 0.0, 0.45454545),
                0.002,
            ),
            approx_eq_f32(ggx_reflection_pdf(view, ez, 0.5), 0.39788736, 0.0, 1e-5),
            approx_eq_f32(ggx_reflection_weight(1.0, view.z, 0.5), 0.8, 0.0, 1e-5),
        );
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_view_rounded_above_one_wide() -> vec3<bool> {
    // For a viewer directly above the surface, `view.z` should be 1.
    // Rounding can give the next larger `f32`, $`1 + 2^{-23}`$. Check that
    // the sampled ray, probability density and weight still agree with
    // the expected values for `view.z = 1`.
    let view = vec3f(0.0, 0.0, 1.00000011920929);
    return vec3(
            approx_eq_abs_vec3f(
                ggx_sample_reflection(view, 2.0, vec2f(0.75, 0.75)),
                vec3f(0.0, 0.98502461, 0.17241379),
                0.002,
            ),
            approx_eq_f32(ggx_reflection_pdf(view, ez, 2.0), 0.099471839, 0.0, 1e-5),
            approx_eq_f32(ggx_reflection_weight(1.0, view.z, 2.0), 0.2, 0.0, 1e-5),
        );
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_mean() -> vec3<bool> {
    // The mean includes rays below the surface. Each component of the grid
    // average differs from the reference integral by less than 0.0002.
    var sum = vec3f(0.0);
    for(var i = 0u; i < 2048u; i++) {
        sum += ggx_sample_reflection(oblique, 0.4, grid_sample(i));
    }
    return approx_eq_each_vec3f(
            sum / 2048.0,
            vec3f(-0.27097779, 0.36130372, 0.55578195),
            0.002,
            0.0,
        );
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_mean_wide() -> vec3<bool> {
    var sum = vec3f(0.0);
    for(var i = 0u; i < 2048u; i++) {
        sum += ggx_sample_reflection(oblique, 2.5, grid_sample(i));
    }
    return approx_eq_each_vec3f(
            sum / 2048.0,
            vec3f(0.2034036, -0.2712048, -0.087472387),
            0.002,
            0.0,
        );
}

// Return the fraction of grid samples that hit or fall below the horizon.
fn wasted_share(view: vec3f, alpha: f32) -> f32 {
    var wasted = 0u;
    for(var i = 0u; i < 2048u; i++) {
        wasted += u32(ggx_sample_reflection(view, alpha, grid_sample(i)).z <= 0.0);
    }
    return f32(wasted) / 2048.0;
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_wasted_share() -> vec3<bool> {
    // Sampling all visible normals would waste fractions of 0.132, 0.073 and
    // 0.760. With the cap trimmed, the double-precision grid estimates are
    // within 0.0033 of the expected fractions below.
    let wasted = vec3f(
            wasted_share(oblique, 0.4),
            wasted_share(shallow, 0.8),
            wasted_share(oblique, 2.5),
        );
    return approx_eq_each_vec3f(wasted, vec3f(0.05455166, 0.00188702, 0.68308662), 0.005, 0.0);
}

@expects(vec4f(0.0))
fn test_ggx_reflection_wastes_nothing_head_on_or_at_width_one() -> vec4f {
    // All rays on this grid point upwards. Sampling all visible normals would
    // waste 0.059, 0.5, 0.941 and 0.375 of the samples, respectively.
    return vec4f(
            wasted_share(ez, 0.25),
            wasted_share(ez, 1.0),
            wasted_share(ez, 4.0),
            wasted_share(oblique, 1.0),
        );
}

// Each group of 6 lanes checks all 6 widths for one of 4 view angles.
@expects(vec2<bool>(true))
fn test_ggx_reflection_range_ends_at_horizon(lane: u32) -> vec2<bool> {
    // At `u.x = 1` the highest ray along the edge of the cap should just
    // reach the horizon. A higher ray means the sampler misses some upward
    // directions. A lower one means it keeps unnecessary downward rays.
    // Changing the cap height by 2% either way shifts the highest ray's z
    // component by at least 0.0088 in double precision.
    let alpha = array(0.05, 0.4, 0.99, 1.0, 1.5, 4.0)[lane % 6u];
    let z = vec4f(0.5, 0.7, 0.9, 1.0)[(lane / 6u) % 4u];
    let view = vec3f(sqrt(1.0 - z * z), 0.0, z);

    // Include both horizontal directions aligned with the view projection.
    var highest = -1.0;
    for(var i = 0u; i <= 64u; i++) {
        highest = max(highest, ggx_sample_reflection(view, alpha, vec2f(1.0, f32(i) / 64.0)).z);
    }
    return vec2(highest <= 0.002, highest >= -0.002);
}

@expects(vec4<bool>(true))
fn test_ggx_reflection_weight_values() -> vec4<bool> {
    // Compute the expected weight as
    // $`G_2/G_1(v) = (1+\Lambda_v)/(1+\Lambda_l+\Lambda_v)`$ multiplied by
    // the fraction of visible normal samples the sampler keeps.
    let weight = vec4f(
            // At width 0.4 the cosines 0.6 and $`8/17`$ give $`\Lambda`$ of
            // $`1/15`$ and $`1/8`$. Swapping light and view changes the weight.
            ggx_reflection_weight(0.6, 0.47058823529411764, 0.4),
            ggx_reflection_weight(0.47058823529411764, 0.6, 0.4),
            // At width 1, a cosine $`c`$ gives $`\Lambda = (1/c - 1)/2`$. The sampler
            // keeps a fraction $`1/(1+c_v)`$ where $`c_v`$ is the view cosine.
            // The resulting weight is 2/3.
            ggx_reflection_weight(0.5, 0.25, 1.0),
            // Check the limiting weight as the view becomes tangent to the surface.
            ggx_reflection_weight(0.3, 0.0, 0.4),
        );
    return approx_eq_each_vec4f(weight, vec4f(0.8734335, 0.82181574, 0.66666667, 1.0), 0.0, 1e-5);
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_weight_at_extreme_widths() -> vec3<bool> {
    let weight = vec3f(
            ggx_reflection_weight(0.5, 0.6, 2.5),
            // At width 4 with both directions vertical, the weight equals the
            // fraction of visible normal samples kept, 1/17.
            ggx_reflection_weight(1.0, 1.0, 4.0),
            // At the minimum width the surface acts almost like a perfect mirror,
            // so the weight rounds to 1.
            ggx_reflection_weight(0.6, 0.6, 9.5367431640625e-7),
        );
    return approx_eq_each_vec3f(weight, vec3f(0.42760145, 0.058823529, 1.0), 0.0, 1e-5);
}

@expects(vec4f(0.0))
fn test_ggx_reflection_weight_zero_at_and_below_horizon() -> vec4f {
    return vec4f(
            ggx_reflection_weight(0.0, 0.5, 0.4),
            ggx_reflection_weight(-0.3, 0.5, 0.4),
            ggx_reflection_weight(0.0, 0.0, 0.4),
            ggx_reflection_weight(-0.3, 0.0, 0.4),
        );
}

@expects(vec3<bool>(true))
fn test_ggx_reflection_density_times_weight_is_brdf() -> vec3<bool> {
    // Every upward ray must have positive probability density. Multiplying
    // that density by the sample weight should recover the surface response
    // (BRDF) times the cosine of the angle between the ray and the normal.
    // Include 0 and 1 for each component of `u`. These values can put rays
    // just above the horizon.
    var views = array(ex, shallow, oblique, ez);
    var widths = array(0.25, 1.0, 2.5, 4.0);
    var upward = 0u;
    var positive = true;
    var matches = true;
    for(var i = 0u; i < 400u; i++) {
        let view = views[i / 100u];
        let alpha = widths[(i / 25u) % 4u];
        let u = vec2f(f32((i / 5u) % 5u), f32(i % 5u)) / 4.0;
        let to_light = ggx_sample_reflection(view, alpha, u);
        if to_light.z <= 0.0 {
            continue;
        }
        upward++;

        let density = ggx_reflection_pdf(view, to_light, alpha);
        let weight = ggx_reflection_weight(to_light.z, view.z, alpha);
        positive = positive && density > 0.0;

        // At width 0.25, rounding the half vector's cosine near 1 can
        // change the BRDF by about 1e-5 in relative terms. Allow 3e-5.
        let n_dot_h = saturate(normalize(view + to_light).z);
        let reflected = specular_ggx(n_dot_h, to_light.z, view.z, alpha) * to_light.z;
        matches = matches && approx_eq_f32(density * weight, reflected, 0.0, 3e-5);
    }

    // At least 283 of the 400 rays lie well above the horizon. Require
    // that many upward rays so the checks cannot pass by skipping them all.
    return vec3(positive, matches, upward >= 283u);
}

// Average (weight * direction, weight) across the grid to estimate the integral
// of (direction, 1) * BRDF * n·l over light directions.
fn estimate_reflected(view: vec3f, alpha: f32) -> vec4f {
    var sum = vec4f(0.0);
    for(var i = 0u; i < 2048u; i++) {
        let to_light = ggx_sample_reflection(view, alpha, grid_sample(i));
        sum += ggx_reflection_weight(to_light.z, view.z, alpha) * vec4f(to_light, 1.0);
    }
    return sum / 2048.0;
}

@expects(vec4<bool>(true))
fn test_ggx_weighted_samples_estimate_specular_integral_oblique() -> vec4<bool> {
    // Double-precision grid error stays below 0.0003. Allow 0.002 to include
    // rounding and trigonometric errors.
    let expected = vec4f(-0.1847644, 0.24635254, 0.48690454, 0.75735318);
    return approx_eq_each_vec4f(estimate_reflected(oblique, 0.4), expected, 0.002, 0.0);
}

@expects(vec4<bool>(true))
fn test_ggx_weighted_samples_estimate_specular_integral_shallow() -> vec4<bool> {
    // The grid average agrees with the integral to within 0.0001.
    let expected = vec4f(-0.04393484, 0.05857979, 0.46671405, 0.80049526);
    return approx_eq_each_vec4f(estimate_reflected(shallow, 0.8), expected, 0.002, 0.0);
}

@expects(vec4<bool>(true))
fn test_ggx_weighted_samples_estimate_specular_integral_wide_oblique() -> vec4<bool> {
    // At this angle and width, each grid average is within 0.0001 of its integral.
    let expected = vec4f(0.015978748, -0.021304997, 0.049713566, 0.096101626);
    return approx_eq_each_vec4f(estimate_reflected(oblique, 2.5), expected, 0.0005, 0.0);
}

@expects(vec4<bool>(true))
fn test_ggx_weighted_samples_estimate_specular_integral_widest_head_on() -> vec4<bool> {
    // Even at width 4, the head-on grid estimate is within 0.0001 per component.
    let expected = vec4f(0.0, 0.0, 0.0084546508, 0.013298715);
    return approx_eq_each_vec4f(estimate_reflected(ez, 4.0), expected, 0.0003, 0.0);
}

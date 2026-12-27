// Generated from src/shaders/light/henyey_greenstein.test.wesl.j2. Do not edit.
import nibe_gpu::light::medium::henyey_greenstein;
import nibe_gpu::math::float::comparison::{approx_eq_abs_vec2f, approx_eq_rel_f32};

// Evaluate (1-g²)/(4π(1+g²-2gc)^(3/2)) in double precision for dyadic
// inputs. Allow for f32 products, division and inverse square root.
const below_one: f32 = 0.999999940395355224609375;

fn matches_density(c: f32, g: f32, expected: f32) -> bool {
    return approx_eq_rel_f32(henyey_greenstein(c, g), expected, 1.9e-6);
}

@expects(vec3<bool>(true))
fn test_isotropic() -> vec3<bool> {
    return vec3<bool>(
            matches_density(-1.0, 0.0, 0.07957747155),
            matches_density(0.375, 0.0, 0.07957747155),
            matches_density(1.0, 0.0, 0.07957747155),
        );
}

@expects(vec4<bool>(true))
fn test_direction_and_oblique_angles() -> vec4<bool> {
    return vec4<bool>(
            matches_density(1.0, 0.5, 0.47746482928),
            matches_density(1.0, -0.5, 0.01768388257),
            matches_density(0.375, 0.75, 0.03481514380),
            matches_density(0.625, -0.25, 0.04627083802),
        );
}

// Load 1 - 2^-24 and 1 - 2^-12 at runtime to exercise peak arithmetic
// even when the compiler folds calls with literal arguments.
@group(1) @binding(0)
var<storage, read> peak_inputs: array<u32>;

@buffer(peak_inputs, array(0x3f7fffffu, 0x3f7ff000u))
@expects(vec4<bool>(true))
fn test_forward_near_peak() -> vec4<bool> {
    // At |g| = 1 - 2^-12 both terms of the squared distance matter.
    let c = bitcast<f32>(peak_inputs[0]);
    let g = bitcast<f32>(peak_inputs[1]);
    return vec4<bool>(
            matches_density(c, g, 513938.51505),
            matches_density(1.0, 0.99999988079071044921875, 1.11995328075e13),
            matches_density(below_one, below_one, 230.48098037),
            matches_density(1.0, below_one, 4.47981325651e13),
        );
}

@expects(vec4<bool>(true))
fn test_forward_endpoint() -> vec4<bool> {
    return vec4<bool>(
            matches_density(1.0, 1.0, 4.47981325651e13),
            matches_density(1.00000011920928955078125, 1.0, 4.47981325651e13),
            matches_density(below_one, 1.0, 230.48098037),
            matches_density(-1.0, 1.0, 1.18579680158e-9),
        );
}

@buffer(peak_inputs, array(0x3f7fffffu, 0x3f7ff000u))
@expects(vec4<bool>(true))
fn test_backward_near_peak() -> vec4<bool> {
    // At |g| = 1 - 2^-12 both terms of the squared distance matter.
    let c = -bitcast<f32>(peak_inputs[0]);
    let g = -bitcast<f32>(peak_inputs[1]);
    return vec4<bool>(
            matches_density(c, g, 513938.51505),
            matches_density(-1.0, -0.99999988079071044921875, 1.11995328075e13),
            matches_density(-below_one, -below_one, 230.48098037),
            matches_density(-1.0, -below_one, 4.47981325651e13),
        );
}

@expects(vec4<bool>(true))
fn test_backward_endpoint() -> vec4<bool> {
    return vec4<bool>(
            matches_density(-1.0, -1.0, 4.47981325651e13),
            matches_density(-1.00000011920928955078125, -1.0, 4.47981325651e13),
            matches_density(-below_one, -1.0, 230.48098037),
            matches_density(1.0, -1.0, 1.18579680158e-9),
        );
}

@expects(true)
fn test_normalization_and_mean_cosine() -> bool {
    // Six-point Gauss–Legendre quadrature in cosine, with azimuth integrated
    // analytically. At g = 1/8 the quadrature error is below 1e-8, leaving
    // the tolerance for density evaluation and accumulation.
    let nodes = vec3f(0.2386191861, 0.6612093865, 0.9324695142);
    let weights = vec3f(0.4679139346, 0.3607615730, 0.1713244924);
    var moments = vec2f(0.0);
    for(var i = 0u; i < 3u; i++) {
        let c = nodes[i];
        let p = henyey_greenstein(c, 0.125);
        let q = henyey_greenstein(-c, 0.125);
        moments += weights[i] * vec2f(p + q, c * (p - q));
    }
    return approx_eq_abs_vec2f(6.28318530718 * moments, vec2f(1.0, 0.125), 2.5e-6);
}

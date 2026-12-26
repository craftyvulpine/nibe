// Generated from src/shaders/numerics/poisson_faces.test.wesl.j2. Do not edit.
import nibe_gpu::diff::stencil::{face_divergence_3d, face_gradient_3d};
import nibe_gpu::numerics::poisson::relax_poisson_3d;
import nibe_gpu::math::float::comparison::approx_eq_abs_vec2f;

// A single cell with one closed face. At pressure 2 the weighted gradients
// on its low and high faces are (-1, 2, -0.5) and (2, 0, -2), respectively.
// Their divergence is 3 - 1 - 3 = -1.
@expects(true)
fn test_weighted_face_flux_3d() -> bool {
    let h = vec3f(1, 2, 0.5);
    let low = vec3f(4, -2, 3);
    let high = vec3f(10, 100, 0);
    let wl = vec3f(0.5, 1, 0.25);
    let wh = vec3f(0.25, 0, 0.5);
    let pressure = relax_poisson_3d(7.0, low, high, wl, wh, -1.0, h, 1.0);
    let low_flux = wl * face_gradient_3d(pressure, low, h);
    // On the high faces the neighbour is in the positive direction.
    let high_flux = -wh * face_gradient_3d(pressure, high, h);
    let source = face_divergence_3d(low_flux, high_flux, h);

    // Allow for rounding through the solve and both differences.
    return approx_eq_abs_vec2f(vec2f(pressure, source), vec2f(2, -1), 0.00001);
}

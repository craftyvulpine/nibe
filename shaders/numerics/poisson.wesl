// Generated from src/shaders/numerics/poisson.wesl.j2. Do not edit.
//! Relaxation for the weighted Poisson equation on a rectangular grid.
//!
//! Use the same weight on both sides of each shared face and the same
//! axis spacings throughout the grid. In each connected region enclosed
//! by closed faces with no fixed values, sources must sum to zero. The
//! solution there is unique only up to an additive constant. Rounding
//! can shift that constant over repeated sweeps.
//!
//! For in-place red-black sweeps, update cells with an even coordinate
//! sum in one dispatch, then cells with an odd sum in a separate dispatch.
//! Each open face must join opposite colours. Use `relaxation` strictly
//! between 0 and 2. Values above 1 intentionally overshoot and may speed
//! convergence.
//!
//! For parallel updates that read one buffer and write another, use a
//! positive `relaxation` of at most 1 and swap buffers after each sweep.
//! In closed regions without fixed values, use less than 1. At 1,
//! alternating errors can swap signs indefinitely.

/// Returns the cell's new value after one Poisson relaxation step from
/// its current value `centre`.
///
/// Each component of `low` and `high` gives the neighbour on the negative
/// and positive side of that axis, respectively. Each component of
/// `spacing` must be positive. Face weights in `low_weight` and `high_weight`
/// range from 0 to 1 inclusive. Zero closes the face and ignores its
/// neighbour. If all faces are closed, returns `centre` for any `source`.
///
/// For each face let $`a = w / h^2`$ for weight $`w`$ and axis spacing
/// $`h`$. With any face open, `relaxation` of 1 solves
/// $`\sum a (u_{\rm neighbour} - u) = \mathrm{source}`$ for fixed neighbours.
/// Other values move that fraction of the way from `centre` to the solution.
///
/// Positive weights have no cutoff. For example, a weight of 2^-60
/// works with unit spacing and values near 1. Face coefficients, their
/// products with neighbour values, partial sums, the difference from
/// `source`, the quotient by the coefficient sum and the relaxed blend
/// must stay in the normal `f32` range or be zero. Outside that range, a
/// positive coefficient can underflow and close a face. Cancellation can reduce
/// relative accuracy when the weighted sum nearly equals `source` or
/// terms of opposite signs nearly balance.
/// @family relax_poisson
/// @variant dim=2d
@must_use
public fn relax_poisson_2d(
    centre: f32,
    low: vec2f,
    high: vec2f,
    low_weight: vec2f,
    high_weight: vec2f,
    source: f32,
    spacing: vec2f,
    relaxation: f32,
) -> f32 {
    let inverse_square = vec2f(1.0) / (spacing * spacing);
    let a = low_weight * inverse_square;
    let b = high_weight * inverse_square;
    let total = dot(a + b, vec2f(1.0));
    if total == 0.0 {
        return centre;
    }

    // Solve directly so a large old centre cannot cancel a small solution.
    let solution = (dot(a, low) + dot(b, high) - source) / total;
    return (1.0 - relaxation) * centre + relaxation * solution;
}

/// Returns the cell's new value after one Poisson relaxation step from
/// its current value `centre`.
///
/// Each component of `low` and `high` gives the neighbour on the negative
/// and positive side of that axis, respectively. Each component of
/// `spacing` must be positive. Face weights in `low_weight` and `high_weight`
/// range from 0 to 1 inclusive. Zero closes the face and ignores its
/// neighbour. If all faces are closed, returns `centre` for any `source`.
///
/// For each face let $`a = w / h^2`$ for weight $`w`$ and axis spacing
/// $`h`$. With any face open, `relaxation` of 1 solves
/// $`\sum a (u_{\rm neighbour} - u) = \mathrm{source}`$ for fixed neighbours.
/// Other values move that fraction of the way from `centre` to the solution.
///
/// Positive weights have no cutoff. For example, a weight of 2^-60
/// works with unit spacing and values near 1. Face coefficients, their
/// products with neighbour values, partial sums, the difference from
/// `source`, the quotient by the coefficient sum and the relaxed blend
/// must stay in the normal `f32` range or be zero. Outside that range, a
/// positive coefficient can underflow and close a face. Cancellation can reduce
/// relative accuracy when the weighted sum nearly equals `source` or
/// terms of opposite signs nearly balance.
/// @family relax_poisson
/// @variant dim=3d
@must_use
public fn relax_poisson_3d(
    centre: f32,
    low: vec3f,
    high: vec3f,
    low_weight: vec3f,
    high_weight: vec3f,
    source: f32,
    spacing: vec3f,
    relaxation: f32,
) -> f32 {
    let inverse_square = vec3f(1.0) / (spacing * spacing);
    let a = low_weight * inverse_square;
    let b = high_weight * inverse_square;
    let total = dot(a + b, vec3f(1.0));
    if total == 0.0 {
        return centre;
    }

    // Solve directly so a large old centre cannot cancel a small solution.
    let solution = (dot(a, low) + dot(b, high) - source) / total;
    return (1.0 - relaxation) * centre + relaxation * solution;
}

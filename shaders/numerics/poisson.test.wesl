// Generated from src/shaders/numerics/poisson.test.wesl.j2. Do not edit.
import nibe_gpu::numerics::poisson::{relax_poisson_2d, relax_poisson_3d};
import nibe_gpu::math::float::comparison::{approx_eq_abs_f32, approx_eq_abs_vec2f};

// Allow a few ulps for sums, division and blending at unit scale.
const tol = 0.000002;

@expects(true)
fn test_relaxation_3d() -> bool {
    let one = vec3f(1.0);
    let two = vec3f(2.0);
    return approx_eq_abs_vec2f(
            vec2f(
                relax_poisson_3d(1.0, two, two, one, one, 3.0, one, 1.0),
                relax_poisson_3d(1.0, two, two, one, one, 3.0, one, 1.5),
            ),
            vec2f(1.5, 1.75),
            tol,
        );
}

@expects(-7.0)
fn test_all_closed_2d() -> f32 {
    return relax_poisson_2d(
            -7.0,
            vec2f(1.0),
            vec2f(0.0),
            vec2f(0.0),
            vec2f(0.0),
            5.0,
            vec2f(1.0),
            1.5,
        );
}

@expects(true)
fn test_each_closed_face_2d() -> bool {
    // Every open neighbour is 2. The source adds 1 to their mean.
    let one = vec2f(1.0);
    let two = vec2f(2.0);
    let source = -3.0;
    for(var i = 0u; i < 2u; i++) {
        var weights = one;
        weights[i] = 0.0;
        var values = two;
        values[i] = -1000.0;
        let low = relax_poisson_2d(1.0, values, two, weights, one, source, one, 1.0);
        let high = relax_poisson_2d(1.0, two, values, one, weights, source, one, 1.0);
        if !approx_eq_abs_vec2f(vec2f(low, high), vec2f(3.0), tol) {
            return false;
        }
    }
    return true;
}

@expects(true)
fn test_tiny_open_face_2d() -> bool {
    // One face of weight 2^-60. The old centre dwarfs the answer.
    let tiny = 8.673617379884035e-19f;
    var weights = vec2f(0.0);
    weights.x = tiny;
    let result = relax_poisson_2d(
            1152921504606846976.0,
            vec2f(4.0),
            vec2f(0.0),
            weights,
            vec2f(0.0),
            tiny,
            vec2f(1.0),
            1.0,
        );
    return approx_eq_abs_f32(result, 3.0, tol);
}

@expects(true)
fn test_mixed_weights_2d() -> bool {
    // The tiny face contributes 2^-60 times 2^60. The other face
    // contributes zero but brings the coefficient sum to 1 in f32.
    var low_weight = vec2f(0.0);
    var high_weight = vec2f(0.0);
    low_weight.x = 8.673617379884035e-19f;
    high_weight.y = 1.0;
    let result = relax_poisson_2d(
            0.0,
            vec2f(1152921504606846976.0),
            vec2f(0.0),
            low_weight,
            high_weight,
            0.0,
            vec2f(1.0),
            1.0,
        );
    return approx_eq_abs_f32(result, 1.0, tol);
}

@expects(true)
fn test_asymmetric_faces_2d() -> bool {
    // In units of 1/32 the x and y faces contribute 346 with weight 200.

    // The source subtracts 16.
    let result = relax_poisson_2d(
            -1.0,
            vec2f(1.0, 3.0),
            vec2f(2.0, 4.0),
            vec2f(0.5, 0.75),
            vec2f(1.0, 0.25),
            0.5,
            vec2f(0.5, 2.0),
            0.5,
        );
    let solution = 330.0 / 200.0;
    return approx_eq_abs_f32(result, 0.5 * (solution - 1.0), tol);
}

@expects(true)
fn test_red_black_sweeps_2d() -> bool {
    // The interior values 1 through 4 in row-major order have the
    // discrete Laplacian below with fixed zero edges.

    var grid: array<f32, 16>;
    let cells = array(5u, 6u, 9u, 10u);
    let sources = array(1.0f, -3.0f, -7.0f, -11.0f);

    let one = vec2f(1.0);
    let zero = vec2f(0.0);

    // One simultaneous half step from zero gives -source / 8.
    // The last cell has the largest error. Allow about eight ulps near
    // 6 for division, subtraction and the first red-black update.
    let step_tol = 0.000004;
    var initial_error = 0.0;
    for(var i = 0u; i < 4u; i++) {
        let value = relax_poisson_2d(0.0, zero, zero, one, one, sources[i], one, 0.5);
        grid[cells[i]] = value;
        initial_error = max(initial_error, abs(value - f32(i + 1u)));
    }
    if !approx_eq_abs_f32(initial_error, 21.0 / 8.0, step_tol) {
        return false;
    }

    for(var sweep = 0u; sweep < 16u; sweep++) {
        for(var colour = 0u; colour < 2u; colour++) {
            for(var i = 0u; i < 4u; i++) {
                if (countOneBits(i) + 2u) % 2u != colour {
                    continue;
                }
                let p = cells[i];

                let low = vec2f(grid[p - 1u], grid[p - 4u]);
                let high = vec2f(grid[p + 1u], grid[p + 4u]);

                grid[p] = relax_poisson_2d(grid[p], low, high, one, one, sources[i], one, 1.0);
            }
        }
        // The last cell is even. Its neighbours still sum to 10/8.
        if sweep == 0u && !approx_eq_abs_f32(grid[10u], 49.0 / 16.0, step_tol) {
            return false;
        }
    }

    // Allow accumulated rounding at the largest solution value.
    for(var i = 0u; i < 4u; i++) {
        if !approx_eq_abs_f32(grid[cells[i]], f32(i + 1u), 0.00001) {
            return false;
        }
    }
    return true;
}

@expects(-7.0)
fn test_all_closed_3d() -> f32 {
    return relax_poisson_3d(
            -7.0,
            vec3f(1.0),
            vec3f(0.0),
            vec3f(0.0),
            vec3f(0.0),
            5.0,
            vec3f(1.0),
            1.5,
        );
}

@expects(true)
fn test_each_closed_face_3d() -> bool {
    // Every open neighbour is 2. The source adds 1 to their mean.
    let one = vec3f(1.0);
    let two = vec3f(2.0);
    let source = -5.0;
    for(var i = 0u; i < 3u; i++) {
        var weights = one;
        weights[i] = 0.0;
        var values = two;
        values[i] = -1000.0;
        let low = relax_poisson_3d(1.0, values, two, weights, one, source, one, 1.0);
        let high = relax_poisson_3d(1.0, two, values, one, weights, source, one, 1.0);
        if !approx_eq_abs_vec2f(vec2f(low, high), vec2f(3.0), tol) {
            return false;
        }
    }
    return true;
}

@expects(true)
fn test_tiny_open_face_3d() -> bool {
    // One face of weight 2^-60. The old centre dwarfs the answer.
    let tiny = 8.673617379884035e-19f;
    var weights = vec3f(0.0);
    weights.x = tiny;
    let result = relax_poisson_3d(
            1152921504606846976.0,
            vec3f(4.0),
            vec3f(0.0),
            weights,
            vec3f(0.0),
            tiny,
            vec3f(1.0),
            1.0,
        );
    return approx_eq_abs_f32(result, 3.0, tol);
}

@expects(true)
fn test_mixed_weights_3d() -> bool {
    // The tiny face contributes 2^-60 times 2^60. The other face
    // contributes zero but brings the coefficient sum to 1 in f32.
    var low_weight = vec3f(0.0);
    var high_weight = vec3f(0.0);
    low_weight.x = 8.673617379884035e-19f;
    high_weight.y = 1.0;
    let result = relax_poisson_3d(
            0.0,
            vec3f(1152921504606846976.0),
            vec3f(0.0),
            low_weight,
            high_weight,
            0.0,
            vec3f(1.0),
            1.0,
        );
    return approx_eq_abs_f32(result, 1.0, tol);
}

@expects(true)
fn test_asymmetric_faces_3d() -> bool {
    // In units of 1/32 the x and y faces contribute 346 with weight 200.

    // The z faces add 14 with weight 2.5.

    // The source subtracts 16.
    let result = relax_poisson_3d(
            -1.0,
            vec3f(1.0, 3.0, 5.0),
            vec3f(2.0, 4.0, 6.0),
            vec3f(0.5, 0.75, 0.5),
            vec3f(1.0, 0.25, 0.75),
            0.5,
            vec3f(0.5, 2.0, 4.0),
            0.5,
        );
    let solution = 344.0 / 202.5;
    return approx_eq_abs_f32(result, 0.5 * (solution - 1.0), tol);
}

@expects(true)
fn test_red_black_sweeps_3d() -> bool {
    // The interior values 1 through 8 in row-major order have the
    // discrete Laplacian below with fixed zero edges.

    var grid: array<f32, 64>;
    let cells = array(21u, 22u, 25u, 26u, 37u, 38u, 41u, 42u);
    let sources = array(4.0f, -1.0f, -6.0f, -11.0f, -16.0f, -21.0f, -26.0f, -31.0f);

    let one = vec3f(1.0);
    let zero = vec3f(0.0);

    // One simultaneous half step from zero gives -source / 12.
    // The last cell has the largest error. Allow about eight ulps near
    // 6 for division, subtraction and the first red-black update.
    let step_tol = 0.000004;
    var initial_error = 0.0;
    for(var i = 0u; i < 8u; i++) {
        let value = relax_poisson_3d(0.0, zero, zero, one, one, sources[i], one, 0.5);
        grid[cells[i]] = value;
        initial_error = max(initial_error, abs(value - f32(i + 1u)));
    }
    if !approx_eq_abs_f32(initial_error, 65.0 / 12.0, step_tol) {
        return false;
    }

    for(var sweep = 0u; sweep < 16u; sweep++) {
        for(var colour = 0u; colour < 2u; colour++) {
            for(var i = 0u; i < 8u; i++) {
                if (countOneBits(i) + 3u) % 2u != colour {
                    continue;
                }
                let p = cells[i];

                let low = vec3f(grid[p - 1u], grid[p - 4u], grid[p - 16u]);
                let high = vec3f(grid[p + 1u], grid[p + 4u], grid[p + 16u]);

                grid[p] = relax_poisson_3d(grid[p], low, high, one, one, sources[i], one, 1.0);
            }
        }
        // The last cell is even. Its neighbours still sum to 58/12.
        if sweep == 0u && !approx_eq_abs_f32(grid[42u], 215.0 / 36.0, step_tol) {
            return false;
        }
    }

    // Allow accumulated rounding at the largest solution value.
    for(var i = 0u; i < 8u; i++) {
        if !approx_eq_abs_f32(grid[cells[i]], f32(i + 1u), 0.00001) {
            return false;
        }
    }
    return true;
}

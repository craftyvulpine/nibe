// Generated from src/shaders/collectives/tile_composition.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile::{tile_create, tile_destroy, tile_ok, tile_read, tile_write};
import nibe_gpu::collectives::tile_multiply::tile_multiply;
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::collectives::tile_solve::{tile_solve_lower, tile_solve_lower_transpose};
import nibe_gpu::collectives::tile_fft::tile_fft;
import nibe_gpu::math::float::comparison::approx_eq_abs_vec2f;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::SCRATCH_SIZE;

var<workgroup> order: u32;

// Three tiles fill the arena. Carry results between collectives without
// repacking, adding caller barriers or allocating temporary storage.
@expects(true)
@pipeline_override(SCRATCH_SIZE, 12u)
fn test_tile_composition(ctx: WorkgroupContext) -> bool {
    // Exercise runtime dimensions through every call, including the FFT stage loop.
    if ctx.index == 0u {
        order = 2u;
    }
    let n = workgroupUniformLoad(&order);

    let x = tile_create(n, n, ctx);
    let y = tile_create(n, n, ctx);
    let a = tile_create(n, n, ctx);
    if !tile_ok(x) || !tile_ok(y) || !tile_ok(a) {
        if tile_ok(x) {
            tile_destroy(x, ctx);
        }
        if tile_ok(y) {
            tile_destroy(y, ctx);
        }
        if tile_ok(a) {
            tile_destroy(a, ctx);
        }
        return false;
    }

    // X = [[0, 2], [3, 1]], Y = X^T. Their product is [[4, 2], [2, 10]].
    if ctx.index == 0u {
        let left = array(0.0f, 2.0f, 3.0f, 1.0f);
        let right = array(0.0f, 3.0f, 2.0f, 1.0f);
        for(var i = 0u; i < 4u; i++) {
            tile_write(x, i / n, i % n, left[i]);
            tile_write(y, i / n, i % n, right[i]);
        }
    }
    tile_multiply(x.region, y.region, a.region, n, n, n, ctx);

    // Solve A X = B for X = [[1, 2], [-1, 3]]. Keep Y for the imaginary plane.
    var ok = false;
    if tile_cholesky(a.region, n, ctx) {
        if ctx.index == 0u {
            let rhs = array(2.0f, 14.0f, -8.0f, 34.0f);
            for(var i = 0u; i < 4u; i++) {
                tile_write(x, i / n, i % n, rhs[i]);
            }
        }
        tile_solve_lower(a.region, x.region, n, n, ctx);
        tile_solve_lower_transpose(a.region, x.region, n, n, ctx);
        tile_fft(x.region, y.region, n, n, ctx);

        // The four bins are the sums and differences along each axis.
        // Allow accumulated rounding through the factor and both solves.
        let bins = array(vec2f(5, 6), vec2f(-5, -2), vec2f(1, 0), vec2f(3, -4));
        ok = true;
        for(var i = 0u; i < 4u; i++) {
            let value = vec2f(tile_read(x, i / n, i % n), tile_read(y, i / n, i % n));
            ok = ok && approx_eq_abs_vec2f(value, bins[i], 0.00002);
        }
    }

    var destroyed = true;
    destroyed = tile_destroy(x, ctx) && destroyed;
    destroyed = tile_destroy(y, ctx) && destroyed;
    destroyed = tile_destroy(a, ctx) && destroyed;

    return ok && destroyed;
}

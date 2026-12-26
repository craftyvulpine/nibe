// Generated from src/shaders/collectives/tile_composition.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile_multiply::tile_multiply;
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::collectives::tile_solve::{tile_solve_lower, tile_solve_lower_transpose};
import nibe_gpu::collectives::tile_fft::tile_fft;
import nibe_gpu::math::float::comparison::approx_eq_abs_vec2f;
import workgroup::arena::allocation_ok;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::{SCRATCH_SIZE, scratch, scratch_acquire, scratch_release};

// Three tiles fill the arena. Carry results between collectives without
// repacking, adding caller barriers or allocating temporary storage.
@expects(true)
@pipeline_override(SCRATCH_SIZE, 12u)
fn test_tile_composition(ctx: WorkgroupContext) -> bool {
    let x = scratch_acquire(4u, ctx);
    let y = scratch_acquire(4u, ctx);
    let a = scratch_acquire(4u, ctx);
    if !allocation_ok(x) || !allocation_ok(y) || !allocation_ok(a) {
        if allocation_ok(a) {
            scratch_release(a, ctx);
        }
        if allocation_ok(y) {
            scratch_release(y, ctx);
        }
        if allocation_ok(x) {
            scratch_release(x, ctx);
        }
        return false;
    }

    // scratch_acquire returns a workgroup-uniform length. Exercise runtime
    // dimensions with two rows per tile, including in the FFT stage loop.
    let n = a.length / 2u;

    // X = [[0, 2], [3, 1]], Y = X^T. Their product is [[4, 2], [2, 10]].
    if ctx.index == 0u {
        let left = array(0.0f, 2.0f, 3.0f, 1.0f);
        let right = array(0.0f, 3.0f, 2.0f, 1.0f);
        for(var i = 0u; i < 4u; i++) {
            scratch[x.first + i] = bitcast<u32>(left[i]);
            scratch[y.first + i] = bitcast<u32>(right[i]);
        }
    }
    tile_multiply(x, y, a, n, n, n, ctx);

    // Solve A X = B for X = [[1, 2], [-1, 3]]. Keep Y for the imaginary plane.
    var ok = false;
    if tile_cholesky(a, n, ctx) {
        if ctx.index == 0u {
            let rhs = array(2.0f, 14.0f, -8.0f, 34.0f);
            for(var i = 0u; i < 4u; i++) {
                scratch[x.first + i] = bitcast<u32>(rhs[i]);
            }
        }
        tile_solve_lower(a, x, n, n, ctx);
        tile_solve_lower_transpose(a, x, n, n, ctx);
        tile_fft(x, y, n, n, ctx);

        // The four bins are the sums and differences along each axis.
        // Allow accumulated rounding through the factor and both solves.
        let bins = array(vec2f(5, 6), vec2f(-5, -2), vec2f(1, 0), vec2f(3, -4));
        ok = true;
        for(var i = 0u; i < 4u; i++) {
            let value = bitcast<vec2f>(vec2u(scratch[x.first + i], scratch[y.first + i]));
            ok = ok && approx_eq_abs_vec2f(value, bins[i], 0.00002);
        }
    }

    var released = true;
    released = scratch_release(a, ctx) && released;
    released = scratch_release(y, ctx) && released;
    released = scratch_release(x, ctx) && released;

    return ok && released;
}

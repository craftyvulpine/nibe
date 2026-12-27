// Generated from src/shaders/collectives/tile_composition.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile::{
    tile_create,
    tile_destroy,
    tile_load_partial_rw,
    tile_load_rw,
    tile_ok,
    tile_read,
    tile_store_partial,
    tile_write
};
import nibe_gpu::collectives::tile_multiply::tile_multiply;
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::collectives::tile_solve::{tile_solve_lower, tile_solve_lower_transpose};
import nibe_gpu::collectives::tile_fft::tile_fft;
import nibe_gpu::collectives::raw::tile::{
    RawWorkgroupTile,
    tile_load_rw as raw_load_rw,
    tile_store as raw_store
};
import nibe_gpu::collectives::raw::tile_fft::tile_fft as raw_fft;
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
    tile_multiply(x, y, a, ctx);

    // Solve A X = B for X = [[1, 2], [-1, 3]]. Keep Y for the imaginary plane.
    var ok = false;
    if tile_cholesky(a, ctx) {
        if ctx.index == 0u {
            let rhs = array(2.0f, 14.0f, -8.0f, 34.0f);
            for(var i = 0u; i < 4u; i++) {
                tile_write(x, i / n, i % n, rhs[i]);
            }
        }
        tile_solve_lower(a, x, ctx);
        tile_solve_lower_transpose(a, x, ctx);
        tile_fft(x, y, ctx);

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

@group(1) @binding(0)
var<storage, read_write> matrices: array<f32>;

// Replace the top left 2 × 2 of the second matrix with the product.
// All three tiles fill the pool. Each row of B in storage has two
// values and a guard. Its four-column tile needs two padding values.

@buffer(matrices, 15u, 0u)
@expects(true)
@pipeline_override(SCRATCH_SIZE, 26u)
fn test_tile_store_over_input(ctx: WorkgroupContext) -> bool {
    let a = tile_create(2u, 3u, ctx);
    let b = tile_create(3u, 4u, ctx);
    let c = tile_create(2u, 4u, ctx);
    if !tile_ok(a) || !tile_ok(b) || !tile_ok(c) {
        if tile_ok(a) {
            tile_destroy(a, ctx);
        }
        if tile_ok(b) {
            tile_destroy(b, ctx);
        }
        if tile_ok(c) {
            tile_destroy(c, ctx);
        }
        return false;
    }

    if ctx.index == 0u {
        for(var i = 0u; i < 15u; i++) {
            matrices[i] = f32(i + 1u);
        }
    }
    storageBarrier();

    // A = [[1, 2, 3], [4, 5, 6]], B = [[7, 8], [10, 11], [13, 14]].
    tile_load_rw(a, &matrices, 0u, 3u, ctx);
    tile_load_partial_rw(b, &matrices, 6u, 3u, 3u, 2u, -2.0, ctx);
    tile_multiply(a, b, c, ctx);
    // Both padded columns contribute to the product but stay out of storage.
    var ok = tile_read(c, 0u, 2u) == -12.0 && tile_read(c, 1u, 3u) == -30.0;

    // Finish reading B before any lane overwrites it in storage.
    storageBarrier();
    tile_store_partial(c, &matrices, 6u, 3u, 2u, 2u, ctx);
    storageBarrier();
    let expected = array(
            1.0f,
            2.0f,
            3.0f,
            4.0f,
            5.0f,
            6.0f,
            66.0f,
            72.0f,
            9.0f,
            156.0f,
            171.0f,
            12.0f,
            13.0f,
            14.0f,
            15.0f,
        );
    for(var i = 0u; i < 15u; i++) {
        ok = ok && matrices[i] == expected[i];
    }

    var destroyed = true;
    destroyed = tile_destroy(a, ctx) && destroyed;
    destroyed = tile_destroy(b, ctx) && destroyed;
    destroyed = tile_destroy(c, ctx) && destroyed;

    return ok && destroyed;
}

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

// Transform two consecutive planes in place, as in the workgroup guide.
@buffer(matrices, 64u, 0u)
@expects(true)
@pipeline_override(SCRATCH_SIZE, 64u)
fn test_raw_tile_fft_over_input(ctx: WorkgroupContext) -> bool {
    if ctx.index == 0u {
        matrices[18] = 2.0; // Real impulse at (2, 2).
        matrices[32] = 1.0; // Imaginary impulse at (0, 0).
    }
    storageBarrier();
    let re = RawWorkgroupTile(0u, 4u, 8u);
    let im = RawWorkgroupTile(32u, 4u, 8u);
    raw_load_rw(&pool, re, &matrices, 0u, 8u, ctx);
    raw_load_rw(&pool, im, &matrices, 32u, 8u, ctx);
    raw_fft(&pool, re, im, ctx);
    storageBarrier();
    raw_store(&pool, re, &matrices, 0u, 8u, ctx);
    raw_store(&pool, im, &matrices, 32u, 8u, ctx);
    storageBarrier();

    // Bin (r, c) is i + 2 (-1)^r (-i)^c. Allow FFT rounding.
    let phases = array(vec2f(2, 0), vec2f(0, -2), vec2f(-2, 0), vec2f(0, 2));
    for(var i = 0u; i < 32u; i++) {
        let expected = vec2f(0, 1) + phases[(2u * (i / 8u) + i % 8u) % 4u];
        let value = vec2f(matrices[i], matrices[32u + i]);
        if !approx_eq_abs_vec2f(value, expected, 0.00001) {
            return false;
        }
    }
    return true;
}

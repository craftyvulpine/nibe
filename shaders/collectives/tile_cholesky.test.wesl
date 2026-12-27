// Generated from src/shaders/collectives/tile_cholesky.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::raw::tile::RawWorkgroupTile;
import nibe_gpu::collectives::raw::tile_cholesky::tile_cholesky as raw_tile_cholesky;
import nibe_gpu::collectives::tile::{tile_create, tile_destroy, tile_ok, tile_read, tile_write};
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::math::float::comparison::approx_eq_abs_f32;
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::SCRATCH_SIZE;

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

// Formed by hand from the row dot products of the expected lower factor.
// Distinct unrelated upper entries must survive bit for bit.
@expects(true)
@pipeline_override(SCRATCH_SIZE, 18u)
fn test_dense_factor(ctx: WorkgroupContext) -> bool {
    let a = array<f32, 16>(4, 71, 72, 73, -2, 10, 74, 75, 2, 5, 9, 76, 6, -6, 2, 12.5);
    let expected = array<f32, 16>(2, 71, 72, 73, -1, 3, 74, 75, 1, 2, 2, 76, 3, -1, 0.5, 1.5);
    if ctx.index == 0u {
        pool[0] = 123u;
        pool[17] = 456u;
    }
    for(var i = ctx.index; i < 16u; i += WORKGROUP_SIZE) {
        pool[1u + i] = bitcast<u32>(a[i]);
    }
    if raw_tile_cholesky(&pool, RawWorkgroupTile(1u, 4u, 4u), ctx) {
        for(var i = 0u; i < 16u; i++) {
            let word = pool[1u + i];
            if i % 4u > i / 4u {
                if word != bitcast<u32>(expected[i]) {
                    return false;
                }
            } else {
                // Allow rounding in three rank-one updates and the final square root.
                if !approx_eq_abs_f32(bitcast<f32>(word), expected[i], 0.00002) {
                    return false;
                }
            }
        }
        return pool[0] == 123u && pool[17] == 456u;
    }
    return false;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 11u)
fn test_indefinite_then_reuse(ctx: WorkgroupContext) -> bool {
    let after = tile_create(1u, 1u, ctx);
    let a = tile_create(3u, 3u, ctx);
    let before = tile_create(1u, 1u, ctx);
    if !tile_ok(after) || !tile_ok(a) || !tile_ok(before) {
        if tile_ok(after) {
            tile_destroy(after, ctx);
        }
        if tile_ok(a) {
            tile_destroy(a, ctx);
        }
        if tile_ok(before) {
            tile_destroy(before, ctx);
        }
        return false;
    }

    if ctx.index == WORKGROUP_SIZE - 1u {
        tile_write(before, 0u, 0u, 123.0);
        tile_write(after, 0u, 0u, 456.0);
        tile_write(a, 0u, 0u, 4.0);
        tile_write(a, 1u, 0u, 6.0);
        tile_write(a, 1u, 1u, 8.0);
        tile_write(a, 2u, 0u, -2.0);
        tile_write(a, 2u, 1u, 5.0);
        tile_write(a, 2u, 2u, 10.0);
    }
    var ok = false;
    if !tile_cholesky(a, ctx) {
        // Subtracting the outer product of (2, 3, -1) leaves (-1, 8, 9).
        let offsets = array(0u, 3u, 4u, 6u, 7u, 8u);
        let expected = array(2.0f, 3.0f, -1.0f, -1.0f, 8.0f, 9.0f);
        ok = true;
        for(var i = 0u; i < 6u; i++) {
            let value = tile_read(a, offsets[i] / 3u, offsets[i] % 3u);
            // For 8 - (6 / sqrt(4))², inverseSqrt and two divisions can
            // contribute (2 + 2.5 + 2.5) * 2^-23 relative error before
            // squaring. Allow 2 * 9 times that plus rounding in the update.
            let tolerance = select(0.00001, 0.00002, offsets[i] == 4u);
            ok = ok && approx_eq_abs_f32(value, expected[i], tolerance);
        }
        workgroupBarrier();
        if ctx.index == 0u {
            // Reuse the whole tile for a positive diagonal matrix.
            tile_write(a, 0u, 0u, 2.0);
            tile_write(a, 1u, 0u, 0.0);
            tile_write(a, 1u, 1u, 4.0);
            tile_write(a, 2u, 0u, 0.0);
            tile_write(a, 2u, 1u, 0.0);
            tile_write(a, 2u, 2u, 9.0);
        }
        let success = tile_cholesky(a, ctx);
        ok =
            ok && success && approx_eq_abs_f32(tile_read(a, 0u, 0u), 1.41421356, 0.000001)
            && approx_eq_abs_f32(tile_read(a, 1u, 1u), 2.0, 0.000002)
            && approx_eq_abs_f32(tile_read(a, 2u, 2u), 3.0, 0.000003);
    }
    ok = ok && tile_read(before, 0u, 0u) == 123.0 && tile_read(after, 0u, 0u) == 456.0;

    var destroyed = true;
    destroyed = tile_destroy(after, ctx) && destroyed;
    destroyed = tile_destroy(a, ctx) && destroyed;
    destroyed = tile_destroy(before, ctx) && destroyed;

    return ok && destroyed;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 5u)
fn test_singular_zero_final_pivot(ctx: WorkgroupContext) -> bool {
    if ctx.index == 0u {
        pool[1] = bitcast<u32>(9.0);
        pool[3] = bitcast<u32>(0.0);
        pool[4] = bitcast<u32>(0.0);
    }
    if raw_tile_cholesky(&pool, RawWorkgroupTile(1u, 2u, 2u), ctx) {
        return false;
    }
    let success = raw_tile_cholesky(&pool, RawWorkgroupTile(1u, 1u, 1u), ctx);
    // Reusing the completed first column gives sqrt(sqrt(9)).
    return success && approx_eq_abs_f32(bitcast<f32>(pool[1]), 1.73205081, 0.000002);
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 5u)
fn test_negative_first_and_small_positive_pivot(ctx: WorkgroupContext) -> bool {
    // Reuse the last diagonal as a scalar tile with pivot 2^-40.
    let a = array(-4.0f, 71.0f, 3.0f, 1.0f / 1099511627776.0f);
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            pool[1u + i] = bitcast<u32>(a[i]);
        }
    }
    if raw_tile_cholesky(&pool, RawWorkgroupTile(1u, 2u, 2u), ctx) {
        return false;
    }
    var unchanged = true;
    for(var i = 0u; i < 4u; i++) {
        unchanged = unchanged && pool[1u + i] == bitcast<u32>(a[i]);
    }
    let success = raw_tile_cholesky(&pool, RawWorkgroupTile(4u, 1u, 1u), ctx);
    // Allow about one part per million for sqrt, scaled by the expected root.
    let root = 1.0f / 1048576.0f;
    return unchanged && success && approx_eq_abs_f32(bitcast<f32>(pool[4]), root, root * 1e-6);
}

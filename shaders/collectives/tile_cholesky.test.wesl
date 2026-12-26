// Generated from src/shaders/collectives/tile_cholesky.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::raw::tile_cholesky::tile_cholesky as raw_tile_cholesky;
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::math::float::comparison::approx_eq_abs_f32;
import workgroup::arena::{Allocation, allocation_ok};
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::{SCRATCH_SIZE, scratch, scratch_acquire, scratch_release};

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
    if raw_tile_cholesky(&pool, Allocation(1u, 16u), 4u, ctx) {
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
    let parent = scratch_acquire(1u, ctx);
    if !allocation_ok(parent) {
        return false;
    }
    let region = scratch_acquire(10u, ctx);
    if !allocation_ok(region) {
        scratch_release(parent, ctx);
        return false;
    }
    let base = region.first;
    if ctx.index == WORKGROUP_SIZE - 1u {
        scratch[parent.first] = 123u;
        scratch[base + 9u] = 456u;
        scratch[base] = bitcast<u32>(4.0);
        scratch[base + 3u] = bitcast<u32>(6.0);
        scratch[base + 4u] = bitcast<u32>(8.0);
        scratch[base + 6u] = bitcast<u32>(-2.0);
        scratch[base + 7u] = bitcast<u32>(5.0);
        scratch[base + 8u] = bitcast<u32>(10.0);
    }
    var ok = false;
    if !tile_cholesky(region, 3u, ctx) {
        // Subtracting the outer product of (2, 3, -1) leaves (-1, 8, 9).
        let offsets = array(0u, 3u, 4u, 6u, 7u, 8u);
        let expected = array(2.0f, 3.0f, -1.0f, -1.0f, 8.0f, 9.0f);
        ok = true;
        for(var i = 0u; i < 6u; i++) {
            let value = bitcast<f32>(scratch[base + offsets[i]]);
            // For 8 - (6 / sqrt(4))², inverseSqrt and two divisions can
            // contribute (2 + 2.5 + 2.5) * 2^-23 relative error before
            // squaring. Allow 2 * 9 times that plus rounding in the update.
            let tolerance = select(0.00001, 0.00002, offsets[i] == 4u);
            ok = ok && approx_eq_abs_f32(value, expected[i], tolerance);
        }
        workgroupBarrier();
        if ctx.index == 0u {
            scratch[base] = bitcast<u32>(2.0);
        }
        let success = tile_cholesky(region, 1u, ctx);
        let root = bitcast<f32>(scratch[base]);
        ok = ok && success && approx_eq_abs_f32(root, 1.41421356, 0.000001);
    }
    ok = ok && scratch[parent.first] == 123u && scratch[base + 9u] == 456u;
    let released = scratch_release(region, ctx);
    let restored = scratch_release(parent, ctx);
    return ok && released && restored;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 5u)
fn test_singular_zero_final_pivot(ctx: WorkgroupContext) -> bool {
    if ctx.index == 0u {
        pool[1] = bitcast<u32>(9.0);
        pool[3] = bitcast<u32>(0.0);
        pool[4] = bitcast<u32>(0.0);
    }
    let region = Allocation(1u, 4u);
    if raw_tile_cholesky(&pool, region, 2u, ctx) {
        return false;
    }
    let success = raw_tile_cholesky(&pool, region, 1u, ctx);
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
    if raw_tile_cholesky(&pool, Allocation(1u, 4u), 2u, ctx) {
        return false;
    }
    var unchanged = true;
    for(var i = 0u; i < 4u; i++) {
        unchanged = unchanged && pool[1u + i] == bitcast<u32>(a[i]);
    }
    let success = raw_tile_cholesky(&pool, Allocation(4u, 1u), 1u, ctx);
    // Allow about one part per million for sqrt, scaled by the expected root.
    let root = 1.0f / 1048576.0f;
    return unchanged && success && approx_eq_abs_f32(bitcast<f32>(pool[4]), root, root * 1e-6);
}

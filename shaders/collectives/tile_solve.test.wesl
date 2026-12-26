// Generated from src/shaders/collectives/tile_solve.test.wesl.j2. Do not edit.
import workgroup::arena::{Allocation, allocation_ok};
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::{SCRATCH_SIZE, scratch, scratch_acquire, scratch_release};
import nibe_gpu::math::float::comparison::approx_eq_abs_f32;
import nibe_gpu::collectives::tile_solve::{
    tile_solve_lower,
    tile_solve_lower_transpose,
    tile_solve_upper
};
import nibe_gpu::collectives::raw::tile_solve::{
    tile_solve_lower as raw_lower,
    tile_solve_lower_transpose as raw_lower_transpose,
    tile_solve_upper as raw_upper
};

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

fn initialize(
    words: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    factor: array<f32, 9>,
    rhs: array<f32, 6>,
    ctx: WorkgroupContext,
) {
    if ctx.index == 0u {
        (*words)[0] = 101u;
        (*words)[10] = 102u;
        (*words)[17] = 103u;
    }
    for(var i = ctx.index; i < 9u; i += WORKGROUP_SIZE) {
        (*words)[1u + i] = bitcast<u32>(factor[i]);
        if i < 6u {
            (*words)[11u + i] = bitcast<u32>(rhs[i]);
        }
    }
}

fn check_tiles(
    words: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    factor: array<f32, 9>,
    expected: array<f32, 6>,
) -> bool {
    var ok = (*words)[0] == 101u && (*words)[10] == 102u && (*words)[17] == 103u;
    for(var i = 0u; i < 9u; i++) {
        ok = ok && (*words)[1u + i] == bitcast<u32>(factor[i]);
        if i < 6u {
            // Allow rounding through two three-row solves including division by -3.
            ok = ok && approx_eq_abs_f32(bitcast<f32>((*words)[11u + i]), expected[i], 0.00002);
        }
    }
    return ok;
}

@expects(vec3<bool>(true))
@pipeline_override(SCRATCH_SIZE, 18u)
fn test_tile_solve_raw(ctx: WorkgroupContext) -> vec3<bool> {
    let a = Allocation(1u, 9u);
    let b = Allocation(11u, 6u);

    let lower = array(2.0f, 71.0f, 72.0f, -1.0f, -3.0f, 73.0f, 3.0f, 2.0f, 4.0f);
    let upper = array(2.0f, -1.0f, 3.0f, 81.0f, -3.0f, 2.0f, 82.0f, 83.0f, 4.0f);
    let solution = array(1.0f, -2.0f, 3.0f, 1.0f, -1.0f, 4.0f);
    let intermediate = array(-4.0f, 7.0f, -11.0f, 5.0f, -4.0f, 16.0f);

    // B = L L^T X. Read every entry on every lane between the two solves.
    initialize(&pool, lower, array(-8.0f, 14.0f, 37.0f, -22.0f, -50.0f, 95.0f), ctx);
    raw_lower(&pool, a, b, 3u, 2u, ctx);
    let first = check_tiles(&pool, lower, intermediate);
    raw_lower_transpose(&pool, a, b, 3u, 2u, ctx);
    let second = check_tiles(&pool, lower, solution);
    workgroupBarrier();

    // Reuse both regions with U = L^T and B = U X.
    initialize(&pool, upper, intermediate, ctx);
    raw_upper(&pool, a, b, 3u, 2u, ctx);
    let third = check_tiles(&pool, upper, solution);

    return vec3(first, second, third);
}

@expects(vec3<bool>(true))
@pipeline_override(SCRATCH_SIZE, 18u)
fn test_tile_solve_scratch(ctx: WorkgroupContext) -> vec3<bool> {
    let before = scratch_acquire(1u, ctx);
    let a = scratch_acquire(9u, ctx);
    let between = scratch_acquire(1u, ctx);
    let b = scratch_acquire(6u, ctx);
    let after = scratch_acquire(1u, ctx);
    if !allocation_ok(before) || !allocation_ok(a) || !allocation_ok(between) || !allocation_ok(b)
        || !allocation_ok(after) {
        if allocation_ok(after) {
            scratch_release(after, ctx);
        }
        if allocation_ok(b) {
            scratch_release(b, ctx);
        }
        if allocation_ok(between) {
            scratch_release(between, ctx);
        }
        if allocation_ok(a) {
            scratch_release(a, ctx);
        }
        if allocation_ok(before) {
            scratch_release(before, ctx);
        }
        return vec3(false);
    }

    let lower = array(2.0f, 71.0f, 72.0f, -1.0f, -3.0f, 73.0f, 3.0f, 2.0f, 4.0f);
    let upper = array(2.0f, -1.0f, 3.0f, 81.0f, -3.0f, 2.0f, 82.0f, 83.0f, 4.0f);
    let solution = array(1.0f, -2.0f, 3.0f, 1.0f, -1.0f, 4.0f);
    let intermediate = array(-4.0f, 7.0f, -11.0f, 5.0f, -4.0f, 16.0f);

    // B = L L^T X. Read every entry on every lane between the two solves.
    initialize(&scratch, lower, array(-8.0f, 14.0f, 37.0f, -22.0f, -50.0f, 95.0f), ctx);
    tile_solve_lower(a, b, 3u, 2u, ctx);
    let first = check_tiles(&scratch, lower, intermediate);
    tile_solve_lower_transpose(a, b, 3u, 2u, ctx);
    let second = check_tiles(&scratch, lower, solution);
    workgroupBarrier();

    // Reuse both regions with U = L^T and B = U X.
    initialize(&scratch, upper, intermediate, ctx);
    tile_solve_upper(a, b, 3u, 2u, ctx);
    let third = check_tiles(&scratch, upper, solution);

    var released = true;
    released = scratch_release(after, ctx) && released;
    released = scratch_release(b, ctx) && released;
    released = scratch_release(between, ctx) && released;
    released = scratch_release(a, ctx) && released;
    released = scratch_release(before, ctx) && released;

    return vec3(first, second, third && released);
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 2u)
fn test_tile_solve_scalar(ctx: WorkgroupContext) -> bool {
    if ctx.index == 0u {
        pool[0] = bitcast<u32>(-3.0f);
        pool[1] = bitcast<u32>(1.0f);
    }
    raw_upper(&pool, Allocation(0u, 1u), Allocation(1u, 1u), 1u, 1u, ctx);
    // Allow a few ulps for one division.
    return approx_eq_abs_f32(bitcast<f32>(pool[1]), -0.33333334, 0.00000012);
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 14u)
fn test_tile_solve_wide_rhs(ctx: WorkgroupContext) -> bool {
    // L has rows (2, 0) and (-3, 4). The RHS row stride is five words.
    let input = array(
            2.0f,
            71.0f,
            -3.0f,
            4.0f,
            2.0f,
            -4.0f,
            6.0f,
            -8.0f,
            10.0f,
            21.0f,
            34.0f,
            -41.0f,
            -24.0f,
            25.0f,
        );
    for(var i = ctx.index; i < 14u; i += WORKGROUP_SIZE) {
        pool[i] = bitcast<u32>(input[i]);
    }
    raw_lower(&pool, Allocation(0u, 4u), Allocation(4u, 10u), 2u, 5u, ctx);
    let expected = array(1.0f, -2.0f, 3.0f, -4.0f, 5.0f, 6.0f, 7.0f, -8.0f, -9.0f, 10.0f);
    var ok = true;
    for(var i = 0u; i < 10u; i++) {
        // Allow rounding in both divisions and the intervening row update.
        ok = ok && approx_eq_abs_f32(bitcast<f32>(pool[4u + i]), expected[i], 0.00001);
    }
    return ok;
}

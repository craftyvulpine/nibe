// Generated from src/shaders/collectives/tile_solve.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile::{
    WorkgroupTile,
    tile_create,
    tile_destroy,
    tile_ok,
    tile_read,
    tile_write
};
import nibe_gpu::collectives::raw::tile::{
    RawWorkgroupTile,
    tile_read as raw_read,
    tile_write as raw_write
};
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::{SCRATCH_SIZE, scratch};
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

fn initialize_raw(
    a: RawWorkgroupTile,
    b: RawWorkgroupTile,
    guards: vec3u,
    factor: array<f32, 9>,
    rhs: array<f32, 6>,
    ctx: WorkgroupContext,
) {
    if ctx.index == 0u {
        pool[guards.x] = 101u;
        pool[guards.y] = 102u;
        pool[guards.z] = 103u;
    }
    for(var i = ctx.index; i < 9u; i += WORKGROUP_SIZE) {
        raw_write(&pool, a, i / 3u, i % 3u, factor[i]);
        if i < 6u {
            raw_write(&pool, b, i / 2u, i % 2u, rhs[i]);
        }
    }
}

fn check_tiles_raw(
    a: RawWorkgroupTile,
    b: RawWorkgroupTile,
    guards: vec3u,
    factor: array<f32, 9>,
    expected: array<f32, 6>,
) -> bool {
    var ok = pool[guards.x] == 101u && pool[guards.y] == 102u && pool[guards.z] == 103u;
    for(var i = 0u; i < 9u; i++) {
        ok = ok && raw_read(&pool, a, i / 3u, i % 3u) == factor[i];
        if i < 6u {
            // Allow rounding through two three-row solves including division by -3.
            ok = ok && approx_eq_abs_f32(raw_read(&pool, b, i / 2u, i % 2u), expected[i], 0.00002);
        }
    }
    return ok;
}

@expects(vec3<bool>(true))
@pipeline_override(SCRATCH_SIZE, 18u)
fn test_tile_solve_raw(ctx: WorkgroupContext) -> vec3<bool> {
    let a = RawWorkgroupTile(1u, 3u, 3u);
    let b = RawWorkgroupTile(11u, 3u, 2u);
    let guards = vec3u(0u, 10u, 17u);

    let lower = array(2.0f, 71.0f, 72.0f, -1.0f, -3.0f, 73.0f, 3.0f, 2.0f, 4.0f);
    let upper = array(2.0f, -1.0f, 3.0f, 81.0f, -3.0f, 2.0f, 82.0f, 83.0f, 4.0f);
    let solution = array(1.0f, -2.0f, 3.0f, 1.0f, -1.0f, 4.0f);
    let intermediate = array(-4.0f, 7.0f, -11.0f, 5.0f, -4.0f, 16.0f);

    // B = L L^T X. Read every entry on every lane between the two solves.
    initialize_raw(a, b, guards, lower, array(-8.0f, 14.0f, 37.0f, -22.0f, -50.0f, 95.0f), ctx);
    raw_lower(&pool, a, b, ctx);
    let first = check_tiles_raw(a, b, guards, lower, intermediate);
    raw_lower_transpose(&pool, a, b, ctx);
    let second = check_tiles_raw(a, b, guards, lower, solution);
    workgroupBarrier();

    // Reuse both regions with U = L^T and B = U X.
    initialize_raw(a, b, guards, upper, intermediate, ctx);
    raw_upper(&pool, a, b, ctx);
    let third = check_tiles_raw(a, b, guards, upper, solution);

    return vec3(first, second, third);
}

fn initialize_scratch(
    a: WorkgroupTile,
    b: WorkgroupTile,
    guards: vec3u,
    factor: array<f32, 9>,
    rhs: array<f32, 6>,
    ctx: WorkgroupContext,
) {
    if ctx.index == 0u {
        scratch[guards.x] = 101u;
        scratch[guards.y] = 102u;
        scratch[guards.z] = 103u;
    }
    for(var i = ctx.index; i < 9u; i += WORKGROUP_SIZE) {
        tile_write(a, i / 3u, i % 3u, factor[i]);
        if i < 6u {
            tile_write(b, i / 2u, i % 2u, rhs[i]);
        }
    }
}

fn check_tiles_scratch(
    a: WorkgroupTile,
    b: WorkgroupTile,
    guards: vec3u,
    factor: array<f32, 9>,
    expected: array<f32, 6>,
) -> bool {
    var ok = scratch[guards.x] == 101u && scratch[guards.y] == 102u && scratch[guards.z] == 103u;
    for(var i = 0u; i < 9u; i++) {
        ok = ok && tile_read(a, i / 3u, i % 3u) == factor[i];
        if i < 6u {
            // Allow rounding through two three-row solves including division by -3.
            ok = ok && approx_eq_abs_f32(tile_read(b, i / 2u, i % 2u), expected[i], 0.00002);
        }
    }
    return ok;
}

@expects(vec3<bool>(true))
@pipeline_override(SCRATCH_SIZE, 18u)
fn test_tile_solve_scratch(ctx: WorkgroupContext) -> vec3<bool> {
    // The pool grows downwards. Bracket both tiles with live guard words.

    let after = tile_create(1u, 1u, ctx);
    let b = tile_create(3u, 2u, ctx);
    let between = tile_create(1u, 1u, ctx);
    let a = tile_create(3u, 3u, ctx);
    let before = tile_create(1u, 1u, ctx);
    if !tile_ok(after) || !tile_ok(b) || !tile_ok(between) || !tile_ok(a) || !tile_ok(before) {
        if tile_ok(after) {
            tile_destroy(after, ctx);
        }
        if tile_ok(b) {
            tile_destroy(b, ctx);
        }
        if tile_ok(between) {
            tile_destroy(between, ctx);
        }
        if tile_ok(a) {
            tile_destroy(a, ctx);
        }
        if tile_ok(before) {
            tile_destroy(before, ctx);
        }
        return vec3(false);
    }

    let guards = vec3u(before.region.first, between.region.first, after.region.first);

    let lower = array(2.0f, 71.0f, 72.0f, -1.0f, -3.0f, 73.0f, 3.0f, 2.0f, 4.0f);
    let upper = array(2.0f, -1.0f, 3.0f, 81.0f, -3.0f, 2.0f, 82.0f, 83.0f, 4.0f);
    let solution = array(1.0f, -2.0f, 3.0f, 1.0f, -1.0f, 4.0f);
    let intermediate = array(-4.0f, 7.0f, -11.0f, 5.0f, -4.0f, 16.0f);

    // B = L L^T X. Read every entry on every lane between the two solves.
    initialize_scratch(a, b, guards, lower, array(-8.0f, 14.0f, 37.0f, -22.0f, -50.0f, 95.0f), ctx);
    tile_solve_lower(a, b, ctx);
    let first = check_tiles_scratch(a, b, guards, lower, intermediate);
    tile_solve_lower_transpose(a, b, ctx);
    let second = check_tiles_scratch(a, b, guards, lower, solution);
    workgroupBarrier();

    // Reuse both regions with U = L^T and B = U X.
    initialize_scratch(a, b, guards, upper, intermediate, ctx);
    tile_solve_upper(a, b, ctx);
    let third = check_tiles_scratch(a, b, guards, upper, solution);

    var destroyed = true;
    destroyed = tile_destroy(after, ctx) && destroyed;
    destroyed = tile_destroy(b, ctx) && destroyed;
    destroyed = tile_destroy(between, ctx) && destroyed;
    destroyed = tile_destroy(a, ctx) && destroyed;
    destroyed = tile_destroy(before, ctx) && destroyed;

    return vec3(first, second, third && destroyed);
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 3u)
fn test_tile_solve_scalar(ctx: WorkgroupContext) -> bool {
    if ctx.index == 0u {
        pool[1] = bitcast<u32>(-3.0f);
        pool[2] = bitcast<u32>(1.0f);
    }
    raw_upper(&pool, RawWorkgroupTile(1u, 1u, 1u), RawWorkgroupTile(2u, 1u, 1u), ctx);
    // Allow a few ulps for one division.
    return approx_eq_abs_f32(bitcast<f32>(pool[2]), -0.33333334, 0.00000012);
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 15u)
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
        pool[1u + i] = bitcast<u32>(input[i]);
    }
    raw_lower(&pool, RawWorkgroupTile(1u, 2u, 2u), RawWorkgroupTile(5u, 2u, 5u), ctx);
    let expected = array(1.0f, -2.0f, 3.0f, -4.0f, 5.0f, 6.0f, 7.0f, -8.0f, -9.0f, 10.0f);
    var ok = true;
    for(var i = 0u; i < 10u; i++) {
        // Allow rounding in both divisions and the intervening row update.
        ok = ok && approx_eq_abs_f32(bitcast<f32>(pool[5u + i]), expected[i], 0.00001);
    }
    return ok;
}

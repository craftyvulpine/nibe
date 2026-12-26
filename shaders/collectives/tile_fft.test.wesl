// Generated from src/shaders/collectives/tile_fft.test.wesl.j2. Do not edit.
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::arena::{Allocation, allocation_ok};
import workgroup::scratch::{SCRATCH_SIZE, scratch, scratch_acquire, scratch_release};
import nibe_gpu::collectives::tile_fft::{inverse_tile_fft, tile_fft};
import nibe_gpu::collectives::raw::tile_fft::{
    inverse_tile_fft as raw_inverse_tile_fft,
    tile_fft as raw_tile_fft
};
import nibe_gpu::math::float::comparison::approx_eq_abs_vec2f;

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

// Keep constant struct field accesses out of Naga override specialization.
fn plane(first: u32) -> Allocation {
    return Allocation(first, 32u);
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 67u)
fn test_tile_fft_rectangle(ctx: WorkgroupContext) -> bool {
    // (1 + 2i) rotated clockwise by successive eighth turns.
    let h = 0.7071067811865476f;
    let rotations = array(
            vec2f(1, 2),
            vec2f(3 * h, h),
            vec2f(2, -1),
            vec2f(h, -3 * h),
            vec2f(-1, -2),
            vec2f(-3 * h, -h),
            vec2f(-2, 1),
            vec2f(-h, 3 * h),
        );

    let before = scratch_acquire(1u, ctx);
    let re = scratch_acquire(32u, ctx);
    let gap = scratch_acquire(1u, ctx);
    let im = scratch_acquire(32u, ctx);
    let after = scratch_acquire(1u, ctx);
    if !allocation_ok(before) || !allocation_ok(re) || !allocation_ok(gap) || !allocation_ok(im)
        || !allocation_ok(after) {
        if allocation_ok(after) {
            scratch_release(after, ctx);
        }
        if allocation_ok(im) {
            scratch_release(im, ctx);
        }
        if allocation_ok(gap) {
            scratch_release(gap, ctx);
        }
        if allocation_ok(re) {
            scratch_release(re, ctx);
        }
        if allocation_ok(before) {
            scratch_release(before, ctx);
        }
        return false;
    }

    if ctx.index == 0u {
        scratch[0] = 101u;
        scratch[33] = 102u;
        scratch[66] = 103u;
    }
    // Two impulses, at (0, 0) and (1, 1). The first adds a constant
    // and the second advances by two eighth turns per row and one per column.
    for(var i = ctx.index; i < 32u; i += WORKGROUP_SIZE) {
        scratch[re.first + i] = bitcast<u32>(select(0.0f, 1.0f, i == 9u));
        scratch[im.first + i] =
            bitcast<u32>(select(0.0f, 2.0f, i == 9u) - select(0.0f, 3.0f, i == 0u));
    }
    tile_fft(re, im, 4u, 8u, ctx);
    var ok = true;
    // Shift readers by one lane. Allow rounding from five stages in
    // each direction, including cancellation at reconstructed zeros.
    let reader = (ctx.index + 1u) % WORKGROUP_SIZE;
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = bitcast<vec2f>(vec2u(scratch[re.first + i], scratch[im.first + i]));
        let expected = rotations[(2u * (i / 8u) + i) % 8u] - vec2f(0, 3);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }
    inverse_tile_fft(re, im, 4u, 8u, ctx);
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = bitcast<vec2f>(vec2u(scratch[re.first + i], scratch[im.first + i]));
        let expected = select(vec2f(), vec2f(1, 2), i == 9u)
            + select(vec2f(), vec2f(0, -3), i == 0u);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }
    ok = ok && scratch[0] == 101u && scratch[33] == 102u && scratch[66] == 103u;

    var released = true;
    released = scratch_release(after, ctx) && released;
    released = scratch_release(im, ctx) && released;
    released = scratch_release(gap, ctx) && released;
    released = scratch_release(re, ctx) && released;
    released = scratch_release(before, ctx) && released;

    ok = ok && released;

    return ok;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 67u)
fn test_raw_tile_fft_rectangle(ctx: WorkgroupContext) -> bool {
    // (1 + 2i) rotated clockwise by successive eighth turns.
    let h = 0.7071067811865476f;
    let rotations = array(
            vec2f(1, 2),
            vec2f(3 * h, h),
            vec2f(2, -1),
            vec2f(h, -3 * h),
            vec2f(-1, -2),
            vec2f(-3 * h, -h),
            vec2f(-2, 1),
            vec2f(-h, 3 * h),
        );

    let re = plane(1u);
    let im = plane(34u);

    if ctx.index == 0u {
        pool[0] = 101u;
        pool[33] = 102u;
        pool[66] = 103u;
    }
    // Two impulses, at (0, 0) and (1, 1). The first adds a constant
    // and the second advances by two eighth turns per row and one per column.
    for(var i = ctx.index; i < 32u; i += WORKGROUP_SIZE) {
        pool[re.first + i] = bitcast<u32>(select(0.0f, 1.0f, i == 9u));
        pool[im.first + i] =
            bitcast<u32>(select(0.0f, 2.0f, i == 9u) - select(0.0f, 3.0f, i == 0u));
    }
    raw_tile_fft(&pool, re, im, 4u, 8u, ctx);
    var ok = true;
    // Shift readers by one lane. Allow rounding from five stages in
    // each direction, including cancellation at reconstructed zeros.
    let reader = (ctx.index + 1u) % WORKGROUP_SIZE;
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = bitcast<vec2f>(vec2u(pool[re.first + i], pool[im.first + i]));
        let expected = rotations[(2u * (i / 8u) + i) % 8u] - vec2f(0, 3);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }
    raw_inverse_tile_fft(&pool, re, im, 4u, 8u, ctx);
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = bitcast<vec2f>(vec2u(pool[re.first + i], pool[im.first + i]));
        let expected = select(vec2f(), vec2f(1, 2), i == 9u)
            + select(vec2f(), vec2f(0, -3), i == 0u);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }
    ok = ok && pool[0] == 101u && pool[33] == 102u && pool[66] == 103u;

    return ok;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 256u)
fn test_tile_fft_sixteenth_turns(ctx: WorkgroupContext) -> bool {
    // Start with a unit impulse at (3, 5) in a zeroed workgroup array.
    if ctx.index == 0u {
        pool[3u * 8u + 5u] = bitcast<u32>(1.0f);
    }
    raw_tile_fft(&pool, Allocation(0u, 128u), Allocation(128u, 128u), 16u, 8u, ctx);

    // Cosines at multiples of pi/8. Advancing by four gives negative sine.
    let a = 0.9238795325112867f;
    let b = 0.7071067811865476f;
    let c = 0.3826834323650898f;
    let wave = array(1.0, a, b, c, 0.0, -c, -b, -a, -1.0, -a, -b, -c, 0.0, c, b, a);
    var ok = true;
    for(var i = ctx.index; i < 128u; i += WORKGROUP_SIZE) {
        let phase = (3u * (i / 8u) + 10u * (i % 8u)) % 16u;
        let expected = vec2f(wave[phase], wave[(phase + 4u) % 16u]);
        let z = bitcast<vec2f>(vec2u(pool[i], pool[128u + i]));
        // Allow for rounded rotations over seven stages at unit magnitude.
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000003);
    }
    return ok;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 8u)
fn test_tile_fft_single_axes(ctx: WorkgroupContext) -> bool {
    let re = Allocation(4u, 4u);
    let im = Allocation(0u, 4u);
    if ctx.index == 0u {
        pool[5] = bitcast<u32>(4.0f);
    }
    // A unit-frequency bin of weight four reconstructs a positive turn.
    raw_inverse_tile_fft(&pool, re, im, 4u, 1u, ctx);
    let turn = array(vec2f(1, 0), vec2f(0, 1), vec2f(-1, 0), vec2f(0, -1));
    var ok = true;
    for(var i = 0u; i < 4u; i++) {
        ok = ok && all(bitcast<vec2f>(vec2u(pool[4u + i], pool[i])) == turn[i]);
    }
    raw_tile_fft(&pool, re, im, 1u, 4u, ctx);
    raw_inverse_tile_fft(&pool, Allocation(5u, 1u), Allocation(1u, 1u), 1u, 1u, ctx);
    for(var j = 0u; j < 4u; j++) {
        ok = ok && bitcast<f32>(pool[4u + j]) == select(0.0f, 4.0f, j == 1u)
            && bitcast<f32>(pool[j]) == 0.0;
    }
    return ok;
}

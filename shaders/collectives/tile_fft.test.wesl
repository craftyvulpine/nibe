// Generated from src/shaders/collectives/tile_fft.test.wesl.j2. Do not edit.
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::SCRATCH_SIZE;
import nibe_gpu::collectives::tile::{tile_create, tile_destroy, tile_ok, tile_read, tile_write};
import nibe_gpu::collectives::raw::tile::{
    RawWorkgroupTile,
    tile_read as raw_tile_read,
    tile_write as raw_tile_write
};
import nibe_gpu::collectives::tile_fft::{inverse_tile_fft, tile_fft};
import nibe_gpu::collectives::raw::tile_fft::{
    inverse_tile_fft as raw_inverse_tile_fft,
    tile_fft as raw_tile_fft
};
import nibe_gpu::math::float::comparison::approx_eq_abs_vec2f;

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

// At two words per pool block the three guard tiles need six words.
@expects(true)
@pipeline_override(SCRATCH_SIZE, 70u)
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

    let before = tile_create(1u, 2u, ctx);
    let re = tile_create(4u, 8u, ctx);
    let gap = tile_create(1u, 2u, ctx);
    let im = tile_create(4u, 8u, ctx);
    let after = tile_create(1u, 2u, ctx);
    if !tile_ok(before) || !tile_ok(re) || !tile_ok(gap) || !tile_ok(im) || !tile_ok(after) {
        if tile_ok(before) {
            tile_destroy(before, ctx);
        }
        if tile_ok(re) {
            tile_destroy(re, ctx);
        }
        if tile_ok(gap) {
            tile_destroy(gap, ctx);
        }
        if tile_ok(im) {
            tile_destroy(im, ctx);
        }
        if tile_ok(after) {
            tile_destroy(after, ctx);
        }
        return false;
    }

    if ctx.index == 0u {
        for(var c = 0u; c < 2u; c++) {
            tile_write(before, 0u, c, 101.0);
            tile_write(gap, 0u, c, 102.0);
            tile_write(after, 0u, c, 103.0);
        }
    }

    // Two impulses, at (0, 0) and (1, 1). The first adds a constant
    // and the second advances by two eighth turns per row and one per column.
    for(var i = ctx.index; i < 32u; i += WORKGROUP_SIZE) {
        let x = select(0.0f, 1.0f, i == 9u);
        let y = select(0.0f, 2.0f, i == 9u) - select(0.0f, 3.0f, i == 0u);
        tile_write(re, i / 8u, i % 8u, x);
        tile_write(im, i / 8u, i % 8u, y);
    }
    tile_fft(re, im, ctx);
    var ok = true;
    // Shift readers by one lane. Allow rounding from five stages in
    // each direction, including cancellation at reconstructed zeros.
    let reader = (ctx.index + 1u) % WORKGROUP_SIZE;
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = vec2f(tile_read(re, i / 8u, i % 8u), tile_read(im, i / 8u, i % 8u));
        let expected = rotations[(2u * (i / 8u) + i) % 8u] - vec2f(0, 3);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }
    inverse_tile_fft(re, im, ctx);
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = vec2f(tile_read(re, i / 8u, i % 8u), tile_read(im, i / 8u, i % 8u));
        let expected = select(vec2f(), vec2f(1, 2), i == 9u)
            + select(vec2f(), vec2f(0, -3), i == 0u);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }

    for(var c = 0u; c < 2u; c++) {
        ok = ok && tile_read(before, 0u, c) == 101.0 && tile_read(gap, 0u, c) == 102.0
            && tile_read(after, 0u, c) == 103.0;
    }

    var destroyed = true;
    destroyed = tile_destroy(before, ctx) && destroyed;
    destroyed = tile_destroy(re, ctx) && destroyed;
    destroyed = tile_destroy(gap, ctx) && destroyed;
    destroyed = tile_destroy(im, ctx) && destroyed;
    destroyed = tile_destroy(after, ctx) && destroyed;

    return ok && destroyed;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 10u)
fn test_inverse_tile_fft_4x1(ctx: WorkgroupContext) -> bool {
    let re = tile_create(4u, 1u, ctx);
    let im = tile_create(4u, 1u, ctx);
    if !tile_ok(re) || !tile_ok(im) {
        if tile_ok(re) {
            tile_destroy(re, ctx);
        }
        if tile_ok(im) {
            tile_destroy(im, ctx);
        }
        return false;
    }

    // An impulse at index one gives exact quarter turns.
    // The inverse divides its input by four and rotates counterclockwise.
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            let x = select(0.0f, 4.0f, i == 1u);
            tile_write(re, i / 1u, i % 1u, x);
            tile_write(im, i / 1u, i % 1u, 0.0);
        }
    }
    inverse_tile_fft(re, im, ctx);

    let turn = array(vec2f(1, 0), vec2f(0, 1), vec2f(-1, 0), vec2f(0, -1));

    var ok = true;
    for(var i = 0u; i < 4u; i++) {
        let z = vec2f(tile_read(re, i / 1u, i % 1u), tile_read(im, i / 1u, i % 1u));
        ok = ok && all(z == turn[i]);
    }

    var destroyed = true;
    destroyed = tile_destroy(re, ctx) && destroyed;
    destroyed = tile_destroy(im, ctx) && destroyed;

    return ok && destroyed;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 10u)
fn test_tile_fft_1x4(ctx: WorkgroupContext) -> bool {
    let re = tile_create(1u, 4u, ctx);
    let im = tile_create(1u, 4u, ctx);
    if !tile_ok(re) || !tile_ok(im) {
        if tile_ok(re) {
            tile_destroy(re, ctx);
        }
        if tile_ok(im) {
            tile_destroy(im, ctx);
        }
        return false;
    }

    // An impulse at index one gives exact quarter turns.
    // The forward transform rotates clockwise without scaling.
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            let x = select(0.0f, 1.0f, i == 1u);
            tile_write(re, i / 4u, i % 4u, x);
            tile_write(im, i / 4u, i % 4u, 0.0);
        }
    }
    tile_fft(re, im, ctx);

    let turn = array(vec2f(1, 0), vec2f(0, -1), vec2f(-1, 0), vec2f(0, 1));

    var ok = true;
    for(var i = 0u; i < 4u; i++) {
        let z = vec2f(tile_read(re, i / 4u, i % 4u), tile_read(im, i / 4u, i % 4u));
        ok = ok && all(z == turn[i]);
    }

    var destroyed = true;
    destroyed = tile_destroy(re, ctx) && destroyed;
    destroyed = tile_destroy(im, ctx) && destroyed;

    return ok && destroyed;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 10u)
fn test_tile_fft_1x1(ctx: WorkgroupContext) -> bool {
    let re = tile_create(1u, 1u, ctx);
    let im = tile_create(1u, 1u, ctx);
    if !tile_ok(re) || !tile_ok(im) {
        if tile_ok(re) {
            tile_destroy(re, ctx);
        }
        if tile_ok(im) {
            tile_destroy(im, ctx);
        }
        return false;
    }

    if ctx.index == 0u {
        tile_write(re, 0u, 0u, -3.0);
        tile_write(im, 0u, 0u, 7.0);
    }
    tile_fft(re, im, ctx);
    let ok = tile_read(re, 0u, 0u) == -3.0 && tile_read(im, 0u, 0u) == 7.0;

    var destroyed = true;
    destroyed = tile_destroy(re, ctx) && destroyed;
    destroyed = tile_destroy(im, ctx) && destroyed;

    return ok && destroyed;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 10u)
fn test_inverse_tile_fft_1x1(ctx: WorkgroupContext) -> bool {
    let re = tile_create(1u, 1u, ctx);
    let im = tile_create(1u, 1u, ctx);
    if !tile_ok(re) || !tile_ok(im) {
        if tile_ok(re) {
            tile_destroy(re, ctx);
        }
        if tile_ok(im) {
            tile_destroy(im, ctx);
        }
        return false;
    }

    if ctx.index == 0u {
        tile_write(re, 0u, 0u, -3.0);
        tile_write(im, 0u, 0u, 7.0);
    }
    inverse_tile_fft(re, im, ctx);
    let ok = tile_read(re, 0u, 0u) == -3.0 && tile_read(im, 0u, 0u) == 7.0;

    var destroyed = true;
    destroyed = tile_destroy(re, ctx) && destroyed;
    destroyed = tile_destroy(im, ctx) && destroyed;

    return ok && destroyed;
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

    let re = RawWorkgroupTile(1u, 4u, 8u);
    let im = RawWorkgroupTile(34u, 4u, 8u);
    if ctx.index == 0u {
        pool[0] = 101u;
        pool[33] = 102u;
        pool[66] = 103u;
    }

    // Two impulses, at (0, 0) and (1, 1). The first adds a constant
    // and the second advances by two eighth turns per row and one per column.
    for(var i = ctx.index; i < 32u; i += WORKGROUP_SIZE) {
        let x = select(0.0f, 1.0f, i == 9u);
        let y = select(0.0f, 2.0f, i == 9u) - select(0.0f, 3.0f, i == 0u);
        raw_tile_write(&pool, re, i / 8u, i % 8u, x);
        raw_tile_write(&pool, im, i / 8u, i % 8u, y);
    }
    raw_tile_fft(&pool, re, im, ctx);
    var ok = true;
    // Shift readers by one lane. Allow rounding from five stages in
    // each direction, including cancellation at reconstructed zeros.
    let reader = (ctx.index + 1u) % WORKGROUP_SIZE;
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = vec2f(
                raw_tile_read(&pool, re, i / 8u, i % 8u),
                raw_tile_read(&pool, im, i / 8u, i % 8u),
            );
        let expected = rotations[(2u * (i / 8u) + i) % 8u] - vec2f(0, 3);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }
    raw_inverse_tile_fft(&pool, re, im, ctx);
    for(var i = reader; i < 32u; i += WORKGROUP_SIZE) {
        let z = vec2f(
                raw_tile_read(&pool, re, i / 8u, i % 8u),
                raw_tile_read(&pool, im, i / 8u, i % 8u),
            );
        let expected = select(vec2f(), vec2f(1, 2), i == 9u)
            + select(vec2f(), vec2f(0, -3), i == 0u);
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000005);
    }

    return ok && pool[0] == 101u && pool[33] == 102u && pool[66] == 103u;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 11u)
fn test_raw_inverse_tile_fft_4x1(ctx: WorkgroupContext) -> bool {
    let re = RawWorkgroupTile(6u, 4u, 1u);
    let im = RawWorkgroupTile(1u, 4u, 1u);

    if ctx.index == 0u {
        pool[0] = 101u;
        pool[5] = 106u;
        pool[10] = 111u;
    }

    // An impulse at index one gives exact quarter turns.
    // The inverse divides its input by four and rotates counterclockwise.
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            let x = select(0.0f, 4.0f, i == 1u);
            raw_tile_write(&pool, re, i / 1u, i % 1u, x);
            raw_tile_write(&pool, im, i / 1u, i % 1u, 0.0);
        }
    }
    raw_inverse_tile_fft(&pool, re, im, ctx);

    let turn = array(vec2f(1, 0), vec2f(0, 1), vec2f(-1, 0), vec2f(0, -1));

    var ok = true;
    for(var i = 0u; i < 4u; i++) {
        let z = vec2f(
                raw_tile_read(&pool, re, i / 1u, i % 1u),
                raw_tile_read(&pool, im, i / 1u, i % 1u),
            );
        ok = ok && all(z == turn[i]);
    }

    return ok && pool[0] == 101u && pool[5] == 106u && pool[10] == 111u;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 11u)
fn test_raw_tile_fft_1x4(ctx: WorkgroupContext) -> bool {
    let re = RawWorkgroupTile(6u, 1u, 4u);
    let im = RawWorkgroupTile(1u, 1u, 4u);

    if ctx.index == 0u {
        pool[0] = 101u;
        pool[5] = 106u;
        pool[10] = 111u;
    }

    // An impulse at index one gives exact quarter turns.
    // The forward transform rotates clockwise without scaling.
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            let x = select(0.0f, 1.0f, i == 1u);
            raw_tile_write(&pool, re, i / 4u, i % 4u, x);
            raw_tile_write(&pool, im, i / 4u, i % 4u, 0.0);
        }
    }
    raw_tile_fft(&pool, re, im, ctx);

    let turn = array(vec2f(1, 0), vec2f(0, -1), vec2f(-1, 0), vec2f(0, 1));

    var ok = true;
    for(var i = 0u; i < 4u; i++) {
        let z = vec2f(
                raw_tile_read(&pool, re, i / 4u, i % 4u),
                raw_tile_read(&pool, im, i / 4u, i % 4u),
            );
        ok = ok && all(z == turn[i]);
    }

    return ok && pool[0] == 101u && pool[5] == 106u && pool[10] == 111u;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 11u)
fn test_raw_tile_fft_1x1(ctx: WorkgroupContext) -> bool {
    let re = RawWorkgroupTile(6u, 1u, 1u);
    let im = RawWorkgroupTile(1u, 1u, 1u);

    if ctx.index == 0u {
        pool[0] = 101u;
        pool[2] = 103u;
        pool[5] = 106u;
        pool[7] = 108u;
    }

    if ctx.index == 0u {
        raw_tile_write(&pool, re, 0u, 0u, -3.0);
        raw_tile_write(&pool, im, 0u, 0u, 7.0);
    }
    raw_tile_fft(&pool, re, im, ctx);
    let ok = raw_tile_read(&pool, re, 0u, 0u) == -3.0 && raw_tile_read(&pool, im, 0u, 0u) == 7.0;

    return ok && pool[0] == 101u && pool[2] == 103u && pool[5] == 106u && pool[7] == 108u;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 11u)
fn test_raw_inverse_tile_fft_1x1(ctx: WorkgroupContext) -> bool {
    let re = RawWorkgroupTile(6u, 1u, 1u);
    let im = RawWorkgroupTile(1u, 1u, 1u);

    if ctx.index == 0u {
        pool[0] = 101u;
        pool[2] = 103u;
        pool[5] = 106u;
        pool[7] = 108u;
    }

    if ctx.index == 0u {
        raw_tile_write(&pool, re, 0u, 0u, -3.0);
        raw_tile_write(&pool, im, 0u, 0u, 7.0);
    }
    raw_inverse_tile_fft(&pool, re, im, ctx);
    let ok = raw_tile_read(&pool, re, 0u, 0u) == -3.0 && raw_tile_read(&pool, im, 0u, 0u) == 7.0;

    return ok && pool[0] == 101u && pool[2] == 103u && pool[5] == 106u && pool[7] == 108u;
}

@expects(true)
@pipeline_override(SCRATCH_SIZE, 259u)
fn test_tile_fft_sixteenth_turns(ctx: WorkgroupContext) -> bool {
    // A unit impulse at (3, 5) in zeroed planes surrounded by guard words.
    if ctx.index == 0u {
        pool[0] = 101u;
        pool[129] = 102u;
        pool[258] = 103u;
        pool[1u + 3u * 8u + 5u] = bitcast<u32>(1.0f);
    }
    raw_tile_fft(&pool, RawWorkgroupTile(1u, 16u, 8u), RawWorkgroupTile(130u, 16u, 8u), ctx);

    // Cosines at multiples of pi/8. Advancing by four gives negative sine.
    let a = 0.9238795325112867f;
    let b = 0.7071067811865476f;
    let c = 0.3826834323650898f;
    let wave = array(1.0, a, b, c, 0.0, -c, -b, -a, -1.0, -a, -b, -c, 0.0, c, b, a);
    var ok = true;
    for(var i = ctx.index; i < 128u; i += WORKGROUP_SIZE) {
        let phase = (3u * (i / 8u) + 10u * (i % 8u)) % 16u;
        let expected = vec2f(wave[phase], wave[(phase + 4u) % 16u]);
        let z = bitcast<vec2f>(vec2u(pool[1u + i], pool[130u + i]));
        // Allow for rounded rotations over seven stages at unit magnitude.
        ok = ok && approx_eq_abs_vec2f(z, expected, 0.000003);
    }
    return ok && pool[0] == 101u && pool[129] == 102u && pool[258] == 103u;
}

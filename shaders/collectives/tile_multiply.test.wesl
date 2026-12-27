// Generated from src/shaders/collectives/tile_multiply.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile::{tile_create, tile_destroy, tile_ok, tile_read, tile_write};
import nibe_gpu::collectives::raw::tile::{
    RawWorkgroupTile,
    tile_read as raw_read,
    tile_write as raw_write
};
import nibe_gpu::collectives::tile_multiply::tile_multiply;
import nibe_gpu::collectives::raw::tile_multiply::tile_multiply as raw_tile_multiply;
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::{SCRATCH_POOL_BLOCK_WORDS, SCRATCH_SIZE, scratch};

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

// Every product and partial sum is exactly representable.

@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 48u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 4u)
fn test_tile_multiply_scratch(ctx: WorkgroupContext) -> vec4<bool> {
    let a = tile_create(3u, 5u, ctx);
    let b = tile_create(5u, 2u, ctx);
    let c = tile_create(3u, 2u, ctx);
    let d = tile_create(2u, 5u, ctx);
    if !tile_ok(a) || !tile_ok(b) || !tile_ok(c) || !tile_ok(d) {
        if tile_ok(a) {
            tile_destroy(a, ctx);
        }
        if tile_ok(b) {
            tile_destroy(b, ctx);
        }
        if tile_ok(c) {
            tile_destroy(c, ctx);
        }
        if tile_ok(d) {
            tile_destroy(d, ctx);
        }
        return vec4<bool>(false);
    }

    // Guard the first padding word after each tile.
    let guards = array<u32, 4>(
            a.region.first + 15u,
            b.region.first + 10u,
            c.region.first + 6u,
            d.region.first + 10u,
        );
    let factor = array(2.0f, 0.0f, 1.0f, 0.0f, 0.0f, 0.0f, 1.0f, 0.0f, 1.0f, -1.0f);
    for(var i = ctx.index; i < 10u; i += WORKGROUP_SIZE) {
        tile_write(d, i / 5u, i % 5u, factor[i]);
    }

    let left = array<f32, 15>(
            1.0,
            -2.0,
            3.0,
            0.0,
            0.5,
            -1.0,
            4.0,
            0.0,
            2.0,
            -3.0,
            2.0,
            1.0,
            -1.0,
            3.0,
            2.0,
        );
    let right = array<f32, 10>(2.0, 1.0, -1.0, 3.0, 4.0, -2.0, 3.0, 2.0, -2.0, 4.0);
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            scratch[guards[i]] = 0xdeadbeefu;
        }
    }
    for(var i = ctx.index; i < 15u; i += WORKGROUP_SIZE) {
        tile_write(a, i / 5u, i % 5u, left[i]);
        if i < 10u {
            tile_write(b, i / 2u, i % 2u, right[i]);
        }
    }
    tile_multiply(a, b, c, ctx);

    let expected = array<f32, 6>(15.0, -9.0, 6.0, 3.0, 4.0, 21.0);
    var product_ok = true;
    var inputs_ok = true;
    for(var i = 0u; i < 15u; i++) {
        inputs_ok &= tile_read(a, i / 5u, i % 5u) == left[i];
        if i < 10u {
            inputs_ok &= tile_read(b, i / 2u, i % 2u) == right[i];
        }
        if i < 6u {
            product_ok &= tile_read(c, i / 2u, i % 2u) == expected[i];
        }
    }

    // Reuse the product as input. Each row (x, y) becomes (2x, y, x, y, -y).
    tile_multiply(c, d, a, ctx);
    let second = array<f32, 15>(
            30.0,
            -9.0,
            15.0,
            -9.0,
            9.0,
            12.0,
            3.0,
            6.0,
            3.0,
            -3.0,
            8.0,
            21.0,
            4.0,
            21.0,
            -21.0,
        );
    var reused = true;
    for(var i = 0u; i < 15u; i++) {
        reused &= tile_read(a, i / 5u, i % 5u) == second[i];
    }

    var intact = true;
    for(var i = 0u; i < 4u; i++) {
        intact &= scratch[guards[i]] == 0xdeadbeefu;
    }

    var destroyed = true;
    destroyed = tile_destroy(a, ctx) && destroyed;
    destroyed = tile_destroy(b, ctx) && destroyed;
    destroyed = tile_destroy(c, ctx) && destroyed;
    destroyed = tile_destroy(d, ctx) && destroyed;

    intact &= destroyed;

    return vec4(product_ok, inputs_ok, reused, intact);
}

// Every product and partial sum is exactly representable.

@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 35u)
fn test_tile_multiply_pool(ctx: WorkgroupContext) -> vec4<bool> {
    let a = RawWorkgroupTile(1u, 3u, 5u);
    let b = RawWorkgroupTile(17u, 5u, 2u);
    let c = RawWorkgroupTile(28u, 3u, 2u);
    let guards = array<u32, 4>(0u, 16u, 27u, 34u);

    let left = array<f32, 15>(
            1.0,
            -2.0,
            3.0,
            0.0,
            0.5,
            -1.0,
            4.0,
            0.0,
            2.0,
            -3.0,
            2.0,
            1.0,
            -1.0,
            3.0,
            2.0,
        );
    let right = array<f32, 10>(2.0, 1.0, -1.0, 3.0, 4.0, -2.0, 3.0, 2.0, -2.0, 4.0);
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            pool[guards[i]] = 0xdeadbeefu;
        }
    }
    for(var i = ctx.index; i < 15u; i += WORKGROUP_SIZE) {
        raw_write(&pool, a, i / 5u, i % 5u, left[i]);
        if i < 10u {
            raw_write(&pool, b, i / 2u, i % 2u, right[i]);
        }
    }
    raw_tile_multiply(&pool, a, b, c, ctx);

    let expected = array<f32, 6>(15.0, -9.0, 6.0, 3.0, 4.0, 21.0);
    var product_ok = true;
    var inputs_ok = true;
    for(var i = 0u; i < 15u; i++) {
        inputs_ok &= raw_read(&pool, a, i / 5u, i % 5u) == left[i];
        if i < 10u {
            inputs_ok &= raw_read(&pool, b, i / 2u, i % 2u) == right[i];
        }
        if i < 6u {
            product_ok &= raw_read(&pool, c, i / 2u, i % 2u) == expected[i];
        }
    }

    // Reinterpret the first words as scalars. Only a[0, 0] should change.
    raw_tile_multiply(
        &pool,
        RawWorkgroupTile(28u, 1u, 1u),
        RawWorkgroupTile(17u, 1u, 1u),
        RawWorkgroupTile(1u, 1u, 1u),
        ctx,
    );
    let reused = raw_read(&pool, a, 0u, 0u) == 30.0 && raw_read(&pool, a, 0u, 1u) == -2.0;

    var intact = true;
    for(var i = 0u; i < 4u; i++) {
        intact &= pool[guards[i]] == 0xdeadbeefu;
    }

    return vec4(product_ok, inputs_ok, reused, intact);
}

// A[r,t] = r + t and B[t,c] = t - c. For t = 0..7, the sum of t is 28
// and the sum of its squares is 140. All arithmetic is exact in f32.
@expects(true)
@pipeline_override(SCRATCH_SIZE, 194u)
fn test_tile_multiply_cross_lane_8x8(ctx: WorkgroupContext) -> bool {
    if ctx.index == 0u {
        pool[0] = 101u;
        pool[193] = 102u;
    }
    for(var i = ctx.index; i < 64u; i += WORKGROUP_SIZE) {
        let row = f32(i / 8u);
        let col = f32(i % 8u);
        pool[1u + i] = bitcast<u32>(row + col);
        pool[65u + i] = bitcast<u32>(row - col);
    }
    raw_tile_multiply(
        &pool,
        RawWorkgroupTile(1u, 8u, 8u),
        RawWorkgroupTile(65u, 8u, 8u),
        RawWorkgroupTile(129u, 8u, 8u),
        ctx,
    );

    // Swap the two halves so 32-lane subgroups read each other's outputs.
    var ok = true;
    for(var i = ctx.index % 64u; i < 64u; i += WORKGROUP_SIZE) {
        let index = i ^ 32u;
        let r = f32(index / 8u);
        let c = f32(index % 8u);
        let expected = 140.0 + 28.0 * (r - c) - 8.0 * r * c;
        ok &= bitcast<f32>(pool[129u + index]) == expected;
    }
    return ok && pool[0] == 101u && pool[193] == 102u;
}

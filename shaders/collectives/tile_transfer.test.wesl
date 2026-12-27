// Generated from src/shaders/collectives/tile_transfer.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile::{
    tile_create,
    tile_destroy,
    tile_load,
    tile_load_partial,
    tile_load_partial_rw,
    tile_load_rw,
    tile_ok,
    tile_store,
    tile_store_partial
};
import nibe_gpu::collectives::raw::tile::{
    RawWorkgroupTile,
    tile_load as raw_load,
    tile_load_partial as raw_load_partial,
    tile_load_partial_rw as raw_load_partial_rw,
    tile_load_rw as raw_load_rw,
    tile_store as raw_store,
    tile_store_partial as raw_store_partial
};
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::{SCRATCH_POOL_BLOCK_WORDS, SCRATCH_SIZE, scratch};

var<workgroup> pool: array<u32, SCRATCH_SIZE>;
@group(1) @binding(0)
var<storage, read_write> data: array<f32>;
@group(1) @binding(1)
var<storage, read> input: array<f32>;

fn seed(ctx: WorkgroupContext) {
    for(var i = ctx.index; i < 21u; i += WORKGROUP_SIZE) {
        data[i] = f32(i) + 0.5;
    }
}

fn matches_scratch(expected: array<f32, 15>) -> bool {
    for(var i = 0u; i < 15u; i++) {
        if bitcast<f32>(scratch[4u + i]) != expected[i] {
            return false;
        }
    }
    return true;
}

@buffer(data, 21u, 0u)
@buffer_view(input, data)
@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 20u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 4u)
@setup(seed)
fn test_load_scratch(ctx: WorkgroupContext) -> vec4<bool> {
    // The tile occupies words 4..18, followed by one word of pool padding.

    let tile = tile_create(3u, 5u, ctx);
    let guard = tile_create(1u, 4u, ctx);
    if !tile_ok(tile) || !tile_ok(guard) {
        if tile_ok(tile) {
            tile_destroy(tile, ctx);
        }
        if tile_ok(guard) {
            tile_destroy(guard, ctx);
        }
        return vec4<bool>(false);
    }

    if ctx.index == 0u {
        scratch[3] = 123u;
        scratch[19] = 456u;
    }

    tile_load(tile, &input, 2u, 7u, ctx);
    let full = matches_scratch(
            array<f32, 15>(
                2.5,
                3.5,
                4.5,
                5.5,
                6.5,
                9.5,
                10.5,
                11.5,
                12.5,
                13.5,
                16.5,
                17.5,
                18.5,
                19.5,
                20.5,
            ),
        );

    // Each nonempty load ends at the last input element.
    tile_load_partial(tile, &input, 14u, 4u, 2u, 3u, -1.5, ctx);
    var partial = matches_scratch(
            array<f32, 15>(
                14.5,
                15.5,
                16.5,
                -1.5,
                -1.5,
                18.5,
                19.5,
                20.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
            ),
        );

    // A single row needs no stride.
    tile_load_partial(tile, &input, 17u, 0u, 1u, 4u, -4.0, ctx);
    partial &= matches_scratch(
            array<f32, 15>(
                17.5,
                18.5,
                19.5,
                20.5,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
            ),
        );

    tile_load_partial(tile, &input, 0xffffffffu, 0u, 0u, 5u, -2.0, ctx);
    var empty = true;
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(scratch[i]) == -2.0;
    }
    tile_load_partial(tile, &input, 0u, 0xffffffffu, 3u, 0u, -3.0, ctx);
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(scratch[i]) == -3.0;
    }

    let guards = scratch[3] == 123u && scratch[19] == 456u;

    var destroyed = true;
    destroyed = tile_destroy(tile, ctx) && destroyed;
    destroyed = tile_destroy(guard, ctx) && destroyed;

    return vec4<bool>(full, partial, empty, guards && destroyed);
}

@buffer(data, 21u, 0u)
@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 20u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 4u)
@setup(seed)
fn test_load_rw_scratch(ctx: WorkgroupContext) -> vec4<bool> {
    // The tile occupies words 4..18, followed by one word of pool padding.

    let tile = tile_create(3u, 5u, ctx);
    let guard = tile_create(1u, 4u, ctx);
    if !tile_ok(tile) || !tile_ok(guard) {
        if tile_ok(tile) {
            tile_destroy(tile, ctx);
        }
        if tile_ok(guard) {
            tile_destroy(guard, ctx);
        }
        return vec4<bool>(false);
    }

    if ctx.index == 0u {
        scratch[3] = 123u;
        scratch[19] = 456u;
    }

    tile_load_rw(tile, &data, 2u, 7u, ctx);
    let full = matches_scratch(
            array<f32, 15>(
                2.5,
                3.5,
                4.5,
                5.5,
                6.5,
                9.5,
                10.5,
                11.5,
                12.5,
                13.5,
                16.5,
                17.5,
                18.5,
                19.5,
                20.5,
            ),
        );

    // Each nonempty load ends at the last input element.
    tile_load_partial_rw(tile, &data, 14u, 4u, 2u, 3u, -1.5, ctx);
    var partial = matches_scratch(
            array<f32, 15>(
                14.5,
                15.5,
                16.5,
                -1.5,
                -1.5,
                18.5,
                19.5,
                20.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
            ),
        );

    // A single row needs no stride.
    tile_load_partial_rw(tile, &data, 17u, 0u, 1u, 4u, -4.0, ctx);
    partial &= matches_scratch(
            array<f32, 15>(
                17.5,
                18.5,
                19.5,
                20.5,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
            ),
        );

    tile_load_partial_rw(tile, &data, 0xffffffffu, 0u, 0u, 5u, -2.0, ctx);
    var empty = true;
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(scratch[i]) == -2.0;
    }
    tile_load_partial_rw(tile, &data, 0u, 0xffffffffu, 3u, 0u, -3.0, ctx);
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(scratch[i]) == -3.0;
    }

    storageBarrier();
    for(var i = 0u; i < 21u; i++) {
        partial &= data[i] == f32(i) + 0.5;
    }

    let guards = scratch[3] == 123u && scratch[19] == 456u;

    var destroyed = true;
    destroyed = tile_destroy(tile, ctx) && destroyed;
    destroyed = tile_destroy(guard, ctx) && destroyed;

    return vec4<bool>(full, partial, empty, guards && destroyed);
}

@buffer(data, 44u, 0xbf800000u)
@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 20u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 4u)
fn test_store_scratch(ctx: WorkgroupContext) -> vec4<bool> {
    // The tile occupies words 4..18, followed by one word of pool padding.

    let tile = tile_create(3u, 5u, ctx);
    let guard = tile_create(1u, 4u, ctx);
    if !tile_ok(tile) || !tile_ok(guard) {
        if tile_ok(tile) {
            tile_destroy(tile, ctx);
        }
        if tile_ok(guard) {
            tile_destroy(guard, ctx);
        }
        return vec4<bool>(false);
    }

    if ctx.index == 0u {
        scratch[3] = 123u;
        scratch[19] = 456u;
    }

    // Reverse lane ownership so stores depend on other lanes' writes.
    for(var i = ctx.index; i < 15u; i += WORKGROUP_SIZE) {
        scratch[18u - i] = bitcast<u32>(f32(15u - i));
    }
    tile_store(tile, &data, 2u, 7u, ctx);
    tile_store_partial(tile, &data, 23u, 4u, 2u, 3u, ctx);
    tile_store_partial(tile, &data, 40u, 0u, 1u, 4u, ctx);
    storageBarrier();
    let expected = array<f32, 32>(
            -1.0,
            -1.0,
            1,
            2,
            3,
            4,
            5,
            -1.0,
            -1.0,
            6,
            7,
            8,
            9,
            10,
            -1.0,
            -1.0,
            11,
            12,
            13,
            14,
            15,
            -1.0,
            -1.0,
            1,
            2,
            3,
            -1.0,
            6,
            7,
            8,
            -1.0,
            -1.0,
        );
    var full = true;
    var partial = data[40] == 1.0 && data[41] == 2.0 && data[42] == 3.0 && data[43] == 4.0;
    for(var i = 0u; i < 22u; i++) {
        full &= data[i] == expected[i];
    }
    for(var i = 22u; i < 32u; i++) {
        partial &= data[i] == expected[i];
    }
    tile_store_partial(tile, &data, 32u, 5u, 0u, 5u, ctx);
    storageBarrier();
    tile_store_partial(tile, &data, 34u, 2u, 3u, 0u, ctx);
    storageBarrier();
    var empty = true;
    for(var i = 32u; i < 40u; i++) {
        empty &= data[i] == -1.0;
    }

    let guards = scratch[3] == 123u && scratch[19] == 456u;

    var destroyed = true;
    destroyed = tile_destroy(tile, ctx) && destroyed;
    destroyed = tile_destroy(guard, ctx) && destroyed;

    return vec4<bool>(full, partial, empty, guards && destroyed);
}

fn matches_pool(expected: array<f32, 15>) -> bool {
    for(var i = 0u; i < 15u; i++) {
        if bitcast<f32>(pool[4u + i]) != expected[i] {
            return false;
        }
    }
    return true;
}

@buffer(data, 21u, 0u)
@buffer_view(input, data)
@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 20u)
@setup(seed)
fn test_load_pool(ctx: WorkgroupContext) -> vec4<bool> {
    let tile = RawWorkgroupTile(4u, 3u, 5u);

    if ctx.index == 0u {
        pool[3] = 123u;
        pool[19] = 456u;
    }

    raw_load(&pool, tile, &input, 2u, 7u, ctx);
    let full = matches_pool(
            array<f32, 15>(
                2.5,
                3.5,
                4.5,
                5.5,
                6.5,
                9.5,
                10.5,
                11.5,
                12.5,
                13.5,
                16.5,
                17.5,
                18.5,
                19.5,
                20.5,
            ),
        );

    // Each nonempty load ends at the last input element.
    raw_load_partial(&pool, tile, &input, 14u, 4u, 2u, 3u, -1.5, ctx);
    var partial = matches_pool(
            array<f32, 15>(
                14.5,
                15.5,
                16.5,
                -1.5,
                -1.5,
                18.5,
                19.5,
                20.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
            ),
        );

    // A single row needs no stride.
    raw_load_partial(&pool, tile, &input, 17u, 0u, 1u, 4u, -4.0, ctx);
    partial &= matches_pool(
            array<f32, 15>(
                17.5,
                18.5,
                19.5,
                20.5,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
            ),
        );

    raw_load_partial(&pool, tile, &input, 0xffffffffu, 0u, 0u, 5u, -2.0, ctx);
    var empty = true;
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(pool[i]) == -2.0;
    }
    raw_load_partial(&pool, tile, &input, 0u, 0xffffffffu, 3u, 0u, -3.0, ctx);
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(pool[i]) == -3.0;
    }

    let guards = pool[3] == 123u && pool[19] == 456u;

    return vec4<bool>(full, partial, empty, guards);
}

@buffer(data, 21u, 0u)
@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 20u)
@setup(seed)
fn test_load_rw_pool(ctx: WorkgroupContext) -> vec4<bool> {
    let tile = RawWorkgroupTile(4u, 3u, 5u);

    if ctx.index == 0u {
        pool[3] = 123u;
        pool[19] = 456u;
    }

    raw_load_rw(&pool, tile, &data, 2u, 7u, ctx);
    let full = matches_pool(
            array<f32, 15>(
                2.5,
                3.5,
                4.5,
                5.5,
                6.5,
                9.5,
                10.5,
                11.5,
                12.5,
                13.5,
                16.5,
                17.5,
                18.5,
                19.5,
                20.5,
            ),
        );

    // Each nonempty load ends at the last input element.
    raw_load_partial_rw(&pool, tile, &data, 14u, 4u, 2u, 3u, -1.5, ctx);
    var partial = matches_pool(
            array<f32, 15>(
                14.5,
                15.5,
                16.5,
                -1.5,
                -1.5,
                18.5,
                19.5,
                20.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
                -1.5,
            ),
        );

    // A single row needs no stride.
    raw_load_partial_rw(&pool, tile, &data, 17u, 0u, 1u, 4u, -4.0, ctx);
    partial &= matches_pool(
            array<f32, 15>(
                17.5,
                18.5,
                19.5,
                20.5,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
                -4.0,
            ),
        );

    raw_load_partial_rw(&pool, tile, &data, 0xffffffffu, 0u, 0u, 5u, -2.0, ctx);
    var empty = true;
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(pool[i]) == -2.0;
    }
    raw_load_partial_rw(&pool, tile, &data, 0u, 0xffffffffu, 3u, 0u, -3.0, ctx);
    for(var i = 4u; i < 19u; i++) {
        empty &= bitcast<f32>(pool[i]) == -3.0;
    }

    storageBarrier();
    for(var i = 0u; i < 21u; i++) {
        partial &= data[i] == f32(i) + 0.5;
    }

    let guards = pool[3] == 123u && pool[19] == 456u;

    return vec4<bool>(full, partial, empty, guards);
}

@buffer(data, 44u, 0xbf800000u)
@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 20u)
fn test_store_pool(ctx: WorkgroupContext) -> vec4<bool> {
    let tile = RawWorkgroupTile(4u, 3u, 5u);

    if ctx.index == 0u {
        pool[3] = 123u;
        pool[19] = 456u;
    }

    // Reverse lane ownership so stores depend on other lanes' writes.
    for(var i = ctx.index; i < 15u; i += WORKGROUP_SIZE) {
        pool[18u - i] = bitcast<u32>(f32(15u - i));
    }
    raw_store(&pool, tile, &data, 2u, 7u, ctx);
    raw_store_partial(&pool, tile, &data, 23u, 4u, 2u, 3u, ctx);
    raw_store_partial(&pool, tile, &data, 40u, 0u, 1u, 4u, ctx);
    storageBarrier();
    let expected = array<f32, 32>(
            -1.0,
            -1.0,
            1,
            2,
            3,
            4,
            5,
            -1.0,
            -1.0,
            6,
            7,
            8,
            9,
            10,
            -1.0,
            -1.0,
            11,
            12,
            13,
            14,
            15,
            -1.0,
            -1.0,
            1,
            2,
            3,
            -1.0,
            6,
            7,
            8,
            -1.0,
            -1.0,
        );
    var full = true;
    var partial = data[40] == 1.0 && data[41] == 2.0 && data[42] == 3.0 && data[43] == 4.0;
    for(var i = 0u; i < 22u; i++) {
        full &= data[i] == expected[i];
    }
    for(var i = 22u; i < 32u; i++) {
        partial &= data[i] == expected[i];
    }
    raw_store_partial(&pool, tile, &data, 32u, 5u, 0u, 5u, ctx);
    storageBarrier();
    raw_store_partial(&pool, tile, &data, 34u, 2u, 3u, 0u, ctx);
    storageBarrier();
    var empty = true;
    for(var i = 32u; i < 40u; i++) {
        empty &= data[i] == -1.0;
    }

    let guards = pool[3] == 123u && pool[19] == 456u;

    return vec4<bool>(full, partial, empty, guards);
}

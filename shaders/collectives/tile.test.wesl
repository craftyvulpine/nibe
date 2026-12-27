// Generated from src/shaders/collectives/tile.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile::{tile_create, tile_destroy, tile_ok, tile_read, tile_write};
import nibe_gpu::collectives::raw::tile::{
    RawWorkgroupTile,
    tile_read as raw_read,
    tile_view,
    tile_write as raw_write
};
import workgroup::context::WorkgroupContext;
import workgroup::scratch::{SCRATCH_POOL_BLOCK_WORDS, SCRATCH_SIZE, scratch, scratch_max_missing};

var<workgroup> words: array<u32, SCRATCH_SIZE>;

@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 10u)
fn test_raw_tile_offset_and_guards(ctx: WorkgroupContext) -> vec4<bool> {
    let tile = RawWorkgroupTile(2u, 2u, 3u);
    if ctx.index == 0u {
        words[1] = 101u;
        words[8] = 108u;
        words[4] = 0x40600000u;
        words[6] = 0xc0800000u;
        raw_write(&words, tile, 0u, 0u, -2.0);
        raw_write(&words, tile, 1u, 0u, 0.5);
        raw_write(&words, tile, 1u, 2u, 8.0);
    }
    workgroupBarrier();
    return vec4<bool>(
            words[1] == 101u && words[8] == 108u,
            words[2] == 0xc0000000u && words[5] == 0x3f000000u && words[7] == 0x41000000u,
            raw_read(&words, tile, 0u, 2u) == 3.5,
            raw_read(&words, tile, 1u, 1u) == -4.0,
        );
}

@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 16u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 4u)
fn test_tile_pool_lifetime(ctx: WorkgroupContext) -> vec4<bool> {
    let a = tile_create(2u, 3u, ctx);
    if !tile_ok(a) {
        return vec4<bool>(false);
    }
    let view = tile_view(a);
    let shape_ok = view.first == 8u && view.rows == 2u && view.columns == 3u
        && a.region.length == 8u;
    if ctx.index == 0u {
        scratch[10] = 0x40800000u;
        scratch[14] = 77u;
        tile_write(a, 1u, 1u, -1.5);
    }
    workgroupBarrier();
    let access = scratch[12] == 0xbfc00000u && scratch[14] == 77u && tile_read(a, 0u, 2u) == 4.0;

    let b = tile_create(1u, 1u, ctx);
    if !tile_ok(b) {
        tile_destroy(a, ctx);
        return vec4<bool>(false);
    }
    if ctx.index == 0u {
        tile_write(b, 0u, 0u, 25.0);
    }

    // Four words remain. Nine words round up to twelve, leaving eight missing.
    let failed = tile_create(3u, 3u, ctx);
    let missing = scratch_max_missing(ctx);
    let before = tile_read(b, 0u, 0u);
    let freed_a = tile_destroy(a, ctx);
    let c = tile_create(4u, 2u, ctx);
    if !tile_ok(c) {
        tile_destroy(b, ctx);
        return vec4<bool>(false);
    }
    if ctx.index == 0u {
        tile_write(c, 3u, 1u, 6.0);
    }
    workgroupBarrier();
    let reused = c.region.first == 8u && scratch[15] == 0x40c00000u && before == 25.0
        && tile_read(b, 0u, 0u) == 25.0;
    let freed_b = tile_destroy(b, ctx);
    let freed_c = tile_destroy(c, ctx);
    return vec4<bool>(
            shape_ok && access,
            !tile_ok(failed) && missing == 8u,
            reused,
            freed_a && freed_b && freed_c,
        );
}

@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 8u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 1u)
fn test_tile_invalid_shapes(ctx: WorkgroupContext) -> vec4<bool> {
    let no_rows = tile_create(0u, 9u, ctx);
    let no_columns = tile_create(7u, 0u, ctx);
    // The low words of these products are zero and two, respectively.
    let overflow = tile_create(65536u, 65536u, ctx);
    let small = tile_create(3u, 0x55555556u, ctx);
    let missing = scratch_max_missing(ctx);
    let full = tile_create(2u, 4u, ctx);
    if !tile_ok(full) {
        return vec4<bool>(false);
    }
    let freed = tile_destroy(full, ctx);
    return vec4<bool>(
            !tile_ok(no_rows) && !tile_ok(no_columns),
            !tile_ok(overflow) && !tile_ok(small),
            missing == 0u,
            freed,
        );
}

@expects(vec2<bool>(true))
@pipeline_override(SCRATCH_SIZE, 8u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 1u)
fn test_tile_largest_valid_product(ctx: WorkgroupContext) -> vec2<bool> {
    let tile = tile_create(65535u, 65537u, ctx);
    let missing = scratch_max_missing(ctx);
    return vec2<bool>(!tile_ok(tile), missing == 0xfffffff7u);
}

// Four-word blocks round the request up to 2^32 words, with eight available.
@expects(vec2<bool>(true))
@pipeline_override(SCRATCH_SIZE, 8u)
@pipeline_override(SCRATCH_POOL_BLOCK_WORDS, 4u)
fn test_tile_largest_valid_product_rounded(ctx: WorkgroupContext) -> vec2<bool> {
    let tile = tile_create(65535u, 65537u, ctx);
    let missing = scratch_max_missing(ctx);
    return vec2<bool>(!tile_ok(tile), missing == 0xfffffff8u);
}

// Generated from src/shaders/collectives/raw/tile.wesl.j2. Do not edit.
//! Access a row-major `f32` tile in a caller-owned workgroup array.
//! Element access requires `unrestricted_pointer_parameters` and performs
//! no allocation or synchronization. Keep the region live throughout use.
//!
//! For example, with eight words available from the start of `pool`,
//! leave two words free before a two-row tile.
//!
//! ```wesl
//! let tile = RawWorkgroupTile(2u, 2u, 3u);
//! if ctx.index == 0u {
//!     tile_write(&pool, tile, 1u, 2u, 4.0);
//! }
//! workgroupBarrier();
//! let value = tile_read(&pool, tile, 1u, 2u);
//! ```
//!
//! To fill the same tile from two rows of a read-only storage array, use
//! [`tile_load`]. Here the rows start at elements 1 and 5.
//!
//! ```wesl
//! tile_load(&pool, tile, &input, 1u, 4u, ctx);
//! ```
//!
//! Transfers require `unrestricted_pointer_parameters`.

import nibe_gpu::collectives::tile::WorkgroupTile;
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext, require_workgroup_config};
import workgroup::scratch::SCRATCH_SIZE;

/// A borrowed rectangle of contiguous words. Both dimensions must be positive.
/// Their mathematical product must fit in `SCRATCH_SIZE`, with
/// `first <= SCRATCH_SIZE - rows * columns`. Each element stores the `f32`
/// bits at word `first + row * columns + column`.
public struct RawWorkgroupTile {
    /// Zero-based word offset in the supplied array.
    first: u32,
    /// Number of rows.
    rows: u32,
    /// Number of elements per row.
    columns: u32,
}

/// Borrows a live tile for use with `&scratch` until its owner destroys it.
/// Preserves workgroup uniformity and excludes trailing pool padding.
@must_use public fn tile_view(tile: WorkgroupTile) -> RawWorkgroupTile {
    return RawWorkgroupTile(tile.region.first, tile.rows, tile.columns);
}

/// Reads an initialized element of `tile` in `pool`. Invocation-local in
/// compute shaders. Use `row < tile.rows` and `column < tile.columns`.
/// Separate the read from other lanes' writes to the same word with a
/// workgroup barrier.
@must_use
public fn tile_read(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    row: u32,
    column: u32,
) -> f32 {
    return bitcast<f32>((*pool)[tile.first + row * tile.columns + column]);
}

/// Writes an element of `tile` in `pool`. Invocation-local in compute shaders.
/// Use `row < tile.rows` and `column < tile.columns`. Separate the write from
/// other lanes' accesses to the same word with a workgroup barrier.
public fn tile_write(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    row: u32,
    column: u32,
    value: f32,
) {
    (*pool)[tile.first + row * tile.columns + column] = bitcast<u32>(value);
}

/// Loads every element of `tile` from `input`. For edges, see [`tile_load_partial`].
/// For a `read_write` input, use [`tile_load_rw`].
///
/// The storage index is `first + row * row_stride + column` in `f32` elements.
/// Every accessed index must fit in `u32` without overflow and be in bounds.
/// For multiple nonempty rows, `row_stride` must be at least `tile.columns`.
///
/// Compute-stage workgroup collective. All lanes call in uniform control
/// flow with identical arguments except the entry point's unchanged `ctx`.
/// Borrows a live [`RawWorkgroupTile`] in `pool` without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    input: ptr<storage, array<f32>, read>,
    first: u32,
    row_stride: u32,
    ctx: WorkgroupContext,
) {
    tile_load_partial(pool, tile, input, first, row_stride, tile.rows, tile.columns, 0.0, ctx);
}

/// Loads the top-left `valid_rows × valid_columns` rectangle of `tile`
/// from `input` and fills every other element with `padding`.
/// Require `valid_rows <= tile.rows` and `valid_columns <= tile.columns`.
/// If either count is zero, no storage is accessed and any `first` and
/// `row_stride` are valid. The whole tile receives `padding`.
/// For a `read_write` input, use [`tile_load_partial_rw`].
///
/// The storage index is `first + row * row_stride + column` in `f32` elements.
/// Every accessed index must fit in `u32` without overflow and be in bounds.
/// For multiple nonempty rows, `row_stride` must be at least `valid_columns`.
///
/// Compute-stage workgroup collective. All lanes call in uniform control
/// flow with identical arguments except the entry point's unchanged `ctx`.
/// Borrows a live [`RawWorkgroupTile`] in `pool` without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load_partial(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    input: ptr<storage, array<f32>, read>,
    first: u32,
    row_stride: u32,
    valid_rows: u32,
    valid_columns: u32,
    padding: f32,
    ctx: WorkgroupContext,
) {
    require_workgroup_config();
    workgroupBarrier();

    for(var i = ctx.index; i < tile.rows * tile.columns; i += WORKGROUP_SIZE) {
        let row = i / tile.columns;
        let column = i % tile.columns;
        var value = padding;
        if row < valid_rows && column < valid_columns {
            value = (*input)[first + row * row_stride + column];
        }
        (*pool)[tile.first + i] = bitcast<u32>(value);
    }

    workgroupBarrier();
}

/// Loads every element of `tile` from `input`. For edges, see [`tile_load_partial_rw`].
/// Reads a `read_write` input without modifying it. For a `read` input,
/// use [`tile_load`].
///
/// The storage index is `first + row * row_stride + column` in `f32` elements.
/// Every accessed index must fit in `u32` without overflow and be in bounds.
/// For multiple nonempty rows, `row_stride` must be at least `tile.columns`.
///
/// Compute-stage workgroup collective. All lanes call in uniform control
/// flow with identical arguments except the entry point's unchanged `ctx`.
/// Borrows a live [`RawWorkgroupTile`] in `pool` without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load_rw(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    input: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    ctx: WorkgroupContext,
) {
    tile_load_partial_rw(pool, tile, input, first, row_stride, tile.rows, tile.columns, 0.0, ctx);
}

/// Loads the top-left `valid_rows × valid_columns` rectangle of `tile`
/// from `input` and fills every other element with `padding`.
/// Require `valid_rows <= tile.rows` and `valid_columns <= tile.columns`.
/// If either count is zero, no storage is accessed and any `first` and
/// `row_stride` are valid. The whole tile receives `padding`.
/// Reads a `read_write` input without modifying it. For a `read` input,
/// use [`tile_load_partial`].
///
/// The storage index is `first + row * row_stride + column` in `f32` elements.
/// Every accessed index must fit in `u32` without overflow and be in bounds.
/// For multiple nonempty rows, `row_stride` must be at least `valid_columns`.
///
/// Compute-stage workgroup collective. All lanes call in uniform control
/// flow with identical arguments except the entry point's unchanged `ctx`.
/// Borrows a live [`RawWorkgroupTile`] in `pool` without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load_partial_rw(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    input: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    valid_rows: u32,
    valid_columns: u32,
    padding: f32,
    ctx: WorkgroupContext,
) {
    require_workgroup_config();
    workgroupBarrier();

    for(var i = ctx.index; i < tile.rows * tile.columns; i += WORKGROUP_SIZE) {
        let row = i / tile.columns;
        let column = i % tile.columns;
        var value = padding;
        if row < valid_rows && column < valid_columns {
            value = (*input)[first + row * row_stride + column];
        }
        (*pool)[tile.first + i] = bitcast<u32>(value);
    }

    workgroupBarrier();
}

/// Stores every element of an initialized `tile` in `output`.
/// For edges, see [`tile_store_partial`].
///
/// The storage index is `first + row * row_stride + column` in `f32` elements.
/// Every accessed index must fit in `u32` without overflow and be in bounds.
/// For multiple nonempty rows, `row_stride` must be at least `tile.columns`.
///
/// Compute-stage workgroup collective. All lanes call in uniform control
/// flow with identical arguments except the entry point's unchanged `ctx`.
/// Borrows a live [`RawWorkgroupTile`] in `pool` without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// overlapping output and concurrent access to it. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_store(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    output: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    ctx: WorkgroupContext,
) {
    tile_store_partial(pool, tile, output, first, row_stride, tile.rows, tile.columns, ctx);
}

/// Stores only the top-left `valid_rows × valid_columns` rectangle of
/// `tile` in `output`. Only those tile elements must be initialized.
/// Require `valid_rows <= tile.rows` and `valid_columns <= tile.columns`.
/// If either count is zero, no storage is accessed and any `first` and
/// `row_stride` are valid. Nothing is written.
///
/// The storage index is `first + row * row_stride + column` in `f32` elements.
/// Every accessed index must fit in `u32` without overflow and be in bounds.
/// For multiple nonempty rows, `row_stride` must be at least `valid_columns`.
///
/// Compute-stage workgroup collective. All lanes call in uniform control
/// flow with identical arguments except the entry point's unchanged `ctx`.
/// Borrows a live [`RawWorkgroupTile`] in `pool` without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// overlapping output and concurrent access to it. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_store_partial(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    output: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    valid_rows: u32,
    valid_columns: u32,
    ctx: WorkgroupContext,
) {
    require_workgroup_config();
    workgroupBarrier();

    for(var i = ctx.index; i < valid_rows * valid_columns; i += WORKGROUP_SIZE) {
        let row = i / valid_columns;
        let column = i % valid_columns;
        (*output)[first + row * row_stride + column] = tile_read(pool, tile, row, column);
    }

    workgroupBarrier();
}

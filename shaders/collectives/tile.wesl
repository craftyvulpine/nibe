// Generated from src/shaders/collectives/tile.wesl.j2. Do not edit.
//! Share a row-major `f32` tile across workgroup operations. Each tile owns
//! ordinary scratch pool blocks until you destroy it. Tiles can outlive other
//! collectives and be destroyed in any order.
//!
//! Element access has no barriers. Separate conflicting accesses by different
//! invocations with `workgroupBarrier()`, including reads before an overwrite.
//! For example, one lane can write a value for every lane to read.
//!
//! ```wesl
//! let tile = tile_create(2u, 3u, ctx);
//! if tile_ok(tile) {
//!     if ctx.index == 0u {
//!         tile_write(tile, 1u, 2u, 3.5);
//!     }
//!     workgroupBarrier();
//!     let value = tile_read(tile, 1u, 2u);
//!     tile_destroy(tile, ctx);
//! }
//! ```
//!
//! Use [`tile_load_partial`] to pad an edge tile. For a live 2 × 3 tile,
//! this copies two columns from each row and fills the third with zeros.
//! [`tile_store_partial`] leaves the third column of the output untouched.
//!
//! ```wesl
//! tile_load_partial(tile, &input, 0u, 2u, 2u, 2u, 0.0, ctx);
//! tile_store_partial(tile, &output, 0u, 3u, 2u, 2u, ctx);
//! ```
//!
//! Creation, destruction, element access and transfers require `unrestricted_pointer_parameters`.

import nibe_gpu::collectives::raw::tile::{
    tile_load as raw_load,
    tile_load_partial as raw_load_partial,
    tile_load_partial_rw as raw_load_partial_rw,
    tile_load_rw as raw_load_rw,
    tile_read as raw_read,
    tile_store as raw_store,
    tile_store_partial as raw_store_partial,
    tile_view,
    tile_write as raw_write
};
import nibe_gpu::math::integer::wide::mul_hi_u32;
import workgroup::arena::{ARENA_EXHAUSTED, Allocation, allocation_ok};
import workgroup::context::WorkgroupContext;
import workgroup::scratch::{scratch, scratch_pool_acquire, scratch_release};

/// A tile created by [`tile_create`]. Copies share the same allocation.
public struct WorkgroupTile {
    /// Ordinary scratch region, including any padding after the last row.
    region: Allocation,
    /// Requested number of rows.
    rows: u32,
    /// Requested number of elements per row.
    columns: u32,
}

/// Reserves an uninitialized tile and returns a workgroup-uniform handle.
/// Compute-stage workgroup collective. All lanes call in uniform control flow
/// with the same compiler-uniform dimensions and the entry point's unchanged `ctx`.
///
/// Requires `rows * columns` contiguous ordinary scratch words rounded up to
/// whole blocks of `SCRATCH_POOL_BLOCK_WORDS`. Exhaustion records the pool
/// shortfall. A zero dimension or a product above 2^32 - 1 fails without
/// recording a shortfall. Neither failure reserves any words.
/// Valid shapes use two workgroup barriers even on exhaustion. Invalid
/// shapes use none.
///
/// Check [`tile_ok`] before use. Destroy each successful tile once with [`tile_destroy`].
public fn tile_create(rows: u32, columns: u32, ctx: WorkgroupContext) -> WorkgroupTile {
    if rows == 0u || columns == 0u || mul_hi_u32(rows, columns) != 0u {
        return WorkgroupTile(Allocation(ARENA_EXHAUSTED, 0u), rows, columns);
    }
    return WorkgroupTile(scratch_pool_acquire(rows * columns, ctx), rows, columns);
}

/// Returns whether [`tile_create`] succeeded. This workgroup-uniform result
/// does not track subsequent destruction.
@must_use public fn tile_ok(tile: WorkgroupTile) -> bool {
    return allocation_ok(tile.region);
}

/// Frees the tile's ordinary scratch blocks and returns true, or returns
/// false without freeing them if `scratch_release` rejects the allocation.
/// The result is workgroup-uniform.
///
/// Compute-stage workgroup collective. After all accesses, every lane calls
/// in uniform control flow with the same unchanged live tile and the entry
/// point's unchanged `ctx`. Release uses two workgroup barriers and
/// invalidates all copies and borrowed views of the released tile.
public fn tile_destroy(tile: WorkgroupTile, ctx: WorkgroupContext) -> bool {
    return scratch_release(tile.region, ctx);
}

/// Reads an initialized element of a live tile from ordinary scratch.
/// Invocation-local in compute shaders. Use zero-based coordinates with
/// `row < tile.rows` and `column < tile.columns`. Separate the read from
/// other lanes' writes to that element with a workgroup barrier.
@must_use public fn tile_read(tile: WorkgroupTile, row: u32, column: u32) -> f32 {
    return raw_read(&scratch, tile_view(tile), row, column);
}

/// Writes one element of a live tile in ordinary scratch. Invocation-local
/// in compute shaders. Use zero-based coordinates with `row < tile.rows` and
/// `column < tile.columns`. Separate the write from other lanes' accesses
/// to that element with a workgroup barrier.
public fn tile_write(tile: WorkgroupTile, row: u32, column: u32, value: f32) {
    raw_write(&scratch, tile_view(tile), row, column, value);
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
/// Borrows a live [`WorkgroupTile`] in ordinary scratch without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load(
    tile: WorkgroupTile,
    input: ptr<storage, array<f32>, read>,
    first: u32,
    row_stride: u32,
    ctx: WorkgroupContext,
) {
    raw_load(&scratch, tile_view(tile), input, first, row_stride, ctx);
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
/// Borrows a live [`WorkgroupTile`] in ordinary scratch without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load_partial(
    tile: WorkgroupTile,
    input: ptr<storage, array<f32>, read>,
    first: u32,
    row_stride: u32,
    valid_rows: u32,
    valid_columns: u32,
    padding: f32,
    ctx: WorkgroupContext,
) {
    raw_load_partial(
        &scratch,
        tile_view(tile),
        input,
        first,
        row_stride,
        valid_rows,
        valid_columns,
        padding,
        ctx,
    );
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
/// Borrows a live [`WorkgroupTile`] in ordinary scratch without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load_rw(
    tile: WorkgroupTile,
    input: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    ctx: WorkgroupContext,
) {
    raw_load_rw(&scratch, tile_view(tile), input, first, row_stride, ctx);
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
/// Borrows a live [`WorkgroupTile`] in ordinary scratch without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// concurrent writes to the input. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_load_partial_rw(
    tile: WorkgroupTile,
    input: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    valid_rows: u32,
    valid_columns: u32,
    padding: f32,
    ctx: WorkgroupContext,
) {
    raw_load_partial_rw(
        &scratch,
        tile_view(tile),
        input,
        first,
        row_stride,
        valid_rows,
        valid_columns,
        padding,
        ctx,
    );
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
/// Borrows a live [`WorkgroupTile`] in ordinary scratch without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// overlapping output and concurrent access to it. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_store(
    tile: WorkgroupTile,
    output: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    ctx: WorkgroupContext,
) {
    raw_store(&scratch, tile_view(tile), output, first, row_stride, ctx);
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
/// Borrows a live [`WorkgroupTile`] in ordinary scratch without extra scratch.
/// Entry and exit barriers synchronize workgroup memory only. Avoid
/// overlapping output and concurrent access to it. Use `storageBarrier()`
/// between dependent storage accesses by different lanes and separate
/// dispatches for dependencies across workgroups.
public fn tile_store_partial(
    tile: WorkgroupTile,
    output: ptr<storage, array<f32>, read_write>,
    first: u32,
    row_stride: u32,
    valid_rows: u32,
    valid_columns: u32,
    ctx: WorkgroupContext,
) {
    raw_store_partial(
        &scratch,
        tile_view(tile),
        output,
        first,
        row_stride,
        valid_rows,
        valid_columns,
        ctx,
    );
}

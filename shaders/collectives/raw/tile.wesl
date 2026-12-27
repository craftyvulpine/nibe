// Generated from src/shaders/collectives/raw/tile.wesl.j2. Do not edit.
//! Access a row-major `f32` tile in a caller-owned workgroup array.
//! Element access requires `unrestricted_pointer_parameters` and performs
//! no allocation or synchronization. Keep the region live throughout use.
//!
//! For example, with eight words available from the start of `words`,
//! leave two words free before a two-row tile.
//!
//! ```wesl
//! let tile = RawWorkgroupTile(2u, 2u, 3u);
//! if ctx.index == 0u {
//!     tile_write(&words, tile, 1u, 2u, 4.0);
//! }
//! workgroupBarrier();
//! let value = tile_read(&words, tile, 1u, 2u);
//! ```

import nibe_gpu::collectives::tile::WorkgroupTile;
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

/// Reads an initialized element of `tile` in `words`. Invocation-local in
/// compute shaders. Use `row < tile.rows` and `column < tile.columns`.
/// Separate the read from other lanes' writes to the same word with a
/// workgroup barrier.
@must_use
public fn tile_read(
    words: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    row: u32,
    column: u32,
) -> f32 {
    return bitcast<f32>((*words)[tile.first + row * tile.columns + column]);
}

/// Writes an element of `tile` in `words`. Invocation-local in compute shaders.
/// Use `row < tile.rows` and `column < tile.columns`. Separate the write from
/// other lanes' accesses to the same word with a workgroup barrier.
public fn tile_write(
    words: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    tile: RawWorkgroupTile,
    row: u32,
    column: u32,
    value: f32,
) {
    (*words)[tile.first + row * tile.columns + column] = bitcast<u32>(value);
}

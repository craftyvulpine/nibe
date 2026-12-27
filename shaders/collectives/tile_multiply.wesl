// Generated from src/shaders/collectives/tile_multiply.wesl.j2. Do not edit.
//! Multiply dense matrices in ordinary workgroup scratch.
//!
//! Given initialized 2 × 3 and 3 × 1 tiles, each lane can read the second
//! element of the product before releasing the output tile.
//!
//! ```wesl
//! let c = tile_create(2u, 1u, ctx);
//! if tile_ok(c) {
//!     tile_multiply(a, b, c, ctx);
//!     let second = tile_read(c, 1u, 0u);
//!     tile_destroy(c, ctx);
//! }
//! ```

import nibe_gpu::collectives::raw::tile_multiply::tile_multiply as raw_tile_multiply;
import nibe_gpu::collectives::raw::tile::tile_view;
import nibe_gpu::collectives::tile::WorkgroupTile;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::scratch;

/// Overwrites `c` (m × n) with the product of `a` (m × k) and `b` (k × n).
/// The shapes must match as shown, with positive dimensions. Both inputs
/// are preserved.
///
/// Compute-stage workgroup collective for any workgroup size. All lanes call
/// in uniform control flow with the same compiler-uniform tiles.
/// Pass the entry point’s `ctx` unchanged. Requires `unrestricted_pointer_parameters`.
///
/// Pass three distinct live tiles from [`nibe_gpu::collectives::tile::tile_create`].
/// They occupy `m * k`, `k * n` and `m * n` ordinary `scratch` words, each
/// rounded up to whole blocks of `SCRATCH_POOL_BLOCK_WORDS`. Creation can
/// fail, so check [`nibe_gpu::collectives::tile::tile_ok`] for each tile.
/// Initialize both inputs before calling.
/// Entry and exit barriers publish prior writes and let all lanes read or
/// reuse the tiles on return. The caller retains ownership. No additional
/// scratch is needed.
///
/// In source order, each `f32` dot product traverses the inner index from
/// zero through `k - 1`. Reassociation and multiply-add contraction can
/// affect rounding. Products and partial sums must stay finite.
/// Cancellation can cause large relative error.
/// For caller-owned arrays see [the raw version](nibe_gpu::collectives::raw::tile_multiply::tile_multiply).
public fn tile_multiply(
    a: WorkgroupTile,
    b: WorkgroupTile,
    c: WorkgroupTile,
    ctx: WorkgroupContext,
) {
    raw_tile_multiply(&scratch, tile_view(a), tile_view(b), tile_view(c), ctx);
}

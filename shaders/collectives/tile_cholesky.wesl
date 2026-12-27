// Generated from src/shaders/collectives/tile_cholesky.wesl.j2. Do not edit.
//! Factor a symmetric tile in ordinary workgroup scratch.
//!
//! ```wesl
//! let a = tile_create(2u, 2u, ctx);
//! if tile_ok(a) {
//!     if ctx.index == 0u {
//!         tile_write(a, 0u, 0u, 4.0);
//!         tile_write(a, 1u, 0u, 2.0);
//!         tile_write(a, 1u, 1u, 10.0);
//!     }
//!     if tile_cholesky(a, ctx) {
//!         let last_diagonal = tile_read(a, 1u, 1u); // Approximately 3.
//!     }
//!     tile_destroy(a, ctx);
//! }
//! ```

import nibe_gpu::collectives::raw::tile::tile_view;
import nibe_gpu::collectives::raw::tile_cholesky::tile_cholesky as raw_tile_cholesky;
import nibe_gpu::collectives::tile::WorkgroupTile;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::scratch;

/// Factors a symmetric positive definite matrix in place as $`A = LL^T`$.
/// Reads and replaces only the lower triangle, including the diagonal,
/// with the lower factor of positive diagonal. The strict upper triangle stays untouched.
///
/// Pass a live square tile `a` distinct from other live tiles. For order `n`,
/// [`nibe_gpu::collectives::tile::tile_create`] needs `n * n` contiguous ordinary
/// scratch words rounded up to whole blocks of `SCRATCH_POOL_BLOCK_WORDS`.
/// Creation can fail, so check [`nibe_gpu::collectives::tile::tile_ok`] first.
/// Factorization borrows the tile exclusively and needs no extra scratch.
/// Entry and exit barriers protect prior writes and subsequent reads or reuse.
///
/// Returns workgroup-uniform success. On the first nonpositive computed pivot,
/// returns `false` without its index, leaving completed columns and the remaining
/// lower residual after subtracting their outer products in increasing order.
///
/// The lower triangle may describe any finite symmetric matrix. Intermediates
/// must stay finite and computed pivots must be normal or zero.
/// Near singularity, `f32` cancellation can change success
/// or degrade accuracy. See [the raw operation](nibe_gpu::collectives::raw::tile_cholesky::tile_cholesky).
///
/// Compute only, any configured workgroup size. All lanes call in the same
/// order in uniform control flow with the same compiler-uniform
/// tile and the entry point's unchanged `ctx`.
/// Requires `unrestricted_pointer_parameters`.
@must_use public fn tile_cholesky(a: WorkgroupTile, ctx: WorkgroupContext) -> bool {
    return raw_tile_cholesky(&scratch, tile_view(a), ctx);
}

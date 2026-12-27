// Generated from src/shaders/collectives/tile_solve.wesl.j2. Do not edit.
//! Solve triangular systems in ordinary workgroup scratch. Given a lower
//! factor `l` and right-hand sides `b`, solve $`L L^T X = B`$ without
//! repacking the factor.
//!
//! ```wesl
//! tile_solve_lower(l, b, ctx);
//! tile_solve_lower_transpose(l, b, ctx);
//! ```
//!
//! Pass distinct live tiles. The factor `a` must be square with `n` rows.
//! The right-hand sides `b` must have the same number of rows, with one
//! right-hand side per column. Initialize all `r` columns of `b` and the
//! named triangle of `a`, including the diagonal. The other triangle is
//! ignored and the entire factor stays unchanged.
//!
//! [`nibe_gpu::collectives::tile::tile_create`] needs `n * n` and `n * r`
//! contiguous ordinary scratch words, each allocation rounded up to whole
//! blocks of `SCRATCH_POOL_BLOCK_WORDS`. Creation can fail, so check both
//! handles with [`nibe_gpu::collectives::tile::tile_ok`] before use.
//!
//! The named triangle and all right-hand sides must satisfy the library-wide
//! `f32` input limits. Diagonal magnitudes must be in the range `2^-60` to `2^60`,
//! excluding zero and subnormal divisors.
//! Intermediates must stay finite and normal or zero. Ill-conditioned
//! systems can amplify rounding error.
//!
//! Requires `unrestricted_pointer_parameters`.
//! Compute stage only, any configured workgroup size. All lanes call in
//! the same order in uniform control flow with the same compiler-uniform
//! tiles and the entry point's unchanged `ctx`.
//! Entry and exit barriers synchronize writes and publish results to all
//! lanes. Both tiles remain live and no extra scratch is needed.
//! The raw functions give the full numerical and storage requirements.

import nibe_gpu::collectives::tile::WorkgroupTile;
import nibe_gpu::collectives::raw::tile::tile_view;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::scratch;
import nibe_gpu::collectives::raw::tile_solve::{
    tile_solve_lower as raw_lower,
    tile_solve_lower_transpose as raw_lower_transpose,
    tile_solve_upper as raw_upper
};

/// Overwrites `b` with the solution using the lower triangle
/// of `a`, processing rows from first to last. Equivalent to
/// [the raw collective](nibe_gpu::collectives::raw::tile_solve::tile_solve_lower)
/// with `&scratch`. Borrows both tiles without allocating extra scratch.
public fn tile_solve_lower(a: WorkgroupTile, b: WorkgroupTile, ctx: WorkgroupContext) {
    raw_lower(&scratch, tile_view(a), tile_view(b), ctx);
}

/// Overwrites `b` with the solution using the upper triangle
/// of `a`, processing rows from last to first. Equivalent to
/// [the raw collective](nibe_gpu::collectives::raw::tile_solve::tile_solve_upper)
/// with `&scratch`. Borrows both tiles without allocating extra scratch.
public fn tile_solve_upper(a: WorkgroupTile, b: WorkgroupTile, ctx: WorkgroupContext) {
    raw_upper(&scratch, tile_view(a), tile_view(b), ctx);
}

/// Overwrites `b` with the solution using the transpose of the lower triangle
/// of `a`, processing rows from last to first. Equivalent to
/// [the raw collective](nibe_gpu::collectives::raw::tile_solve::tile_solve_lower_transpose)
/// with `&scratch`. Borrows both tiles without allocating extra scratch.
public fn tile_solve_lower_transpose(a: WorkgroupTile, b: WorkgroupTile, ctx: WorkgroupContext) {
    raw_lower_transpose(&scratch, tile_view(a), tile_view(b), ctx);
}

// Generated from src/shaders/collectives/tile_solve.wesl.j2. Do not edit.
//! Solve triangular systems in ordinary workgroup scratch. Given a lower
//! factor `l` and right-hand sides `b`, solve $`L L^T X = B`$ without
//! repacking the factor.
//!
//! ```wesl
//! tile_solve_lower(l, b, n, r, ctx);
//! tile_solve_lower_transpose(l, b, n, r, ctx);
//! ```
//!
//! For positive `n` and `r`, pass live disjoint allocations in `scratch`
//! holding a row-major `n × n` factor and `n × r` right-hand sides. Store
//! each `f32` as a bitcast `u32` at `first + row * columns + column`.
//! Only the named triangle is read.
//!
//! The named triangle and all right-hand sides must satisfy the library-wide
//! `f32` input limits. Diagonal magnitudes must be in the range `2^-60` to `2^60`,
//! excluding zero and subnormal divisors.
//! Intermediates must stay finite and normal or zero. Ill-conditioned
//! systems can amplify rounding error.
//!
//! Requires `unrestricted_pointer_parameters`.
//! Every compute invocation calls in uniform control flow in the same order
//! with uniform regions and dimensions and its own entry-point `ctx`.
//! Entry and exit barriers synchronize writes and publish results to all
//! lanes. Both allocations remain live and no extra scratch is needed.
//! The raw functions give the full numerical and storage requirements.

import workgroup::arena::Allocation;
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
/// with `&scratch`, borrowing `n * n + n * r` ordinary words.
public fn tile_solve_lower(a: Allocation, b: Allocation, n: u32, r: u32, ctx: WorkgroupContext) {
    raw_lower(&scratch, a, b, n, r, ctx);
}

/// Overwrites `b` with the solution using the upper triangle
/// of `a`, processing rows from last to first. Equivalent to
/// [the raw collective](nibe_gpu::collectives::raw::tile_solve::tile_solve_upper)
/// with `&scratch`, borrowing `n * n + n * r` ordinary words.
public fn tile_solve_upper(a: Allocation, b: Allocation, n: u32, r: u32, ctx: WorkgroupContext) {
    raw_upper(&scratch, a, b, n, r, ctx);
}

/// Overwrites `b` with the solution using the transpose of the lower triangle
/// of `a`, processing rows from last to first. Equivalent to
/// [the raw collective](nibe_gpu::collectives::raw::tile_solve::tile_solve_lower_transpose)
/// with `&scratch`, borrowing `n * n + n * r` ordinary words.
public fn tile_solve_lower_transpose(
    a: Allocation,
    b: Allocation,
    n: u32,
    r: u32,
    ctx: WorkgroupContext,
) {
    raw_lower_transpose(&scratch, a, b, n, r, ctx);
}

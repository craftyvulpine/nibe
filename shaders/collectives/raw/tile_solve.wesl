// Generated from src/shaders/collectives/raw/tile_solve.wesl.j2. Do not edit.
//! Solve triangular systems with one or more right-hand sides in a caller's
//! workgroup array. For a lower factor `l`, solve $`L L^T X = B`$ in place
//! with two calls on the same initialized regions.
//!
//! ```wesl
//! tile_solve_lower(&pool, l, b, ctx);
//! tile_solve_lower_transpose(&pool, l, b, ctx);
//! ```
//!
//! ### Shared contract
//!
//! Compute stage only. Requires `unrestricted_pointer_parameters`.
//! Every lane of any workgroup size calls in the same
//! order in uniform control flow with the entry point's unchanged `ctx`.
//! Pass the same pool and compiler-uniform tiles. Use constants, uniform
//! buffers or `workgroupUniformLoad` for offsets and dimensions.
//!
//! Pass disjoint live tiles in `pool`. The factor `a` must be square with
//! `n` rows. The right-hand sides `b` must have `n` rows and `r` columns,
//! one per right-hand side. Both dimensions must be positive. Each tile's
//! `rows * columns` must fit in `SCRATCH_SIZE` without overflow, with
//! `first <= SCRATCH_SIZE - rows * columns`.
//! Store each `f32` as one bitcast `u32` at `first + row * columns + column`.
//! Initialize the specified triangle including the diagonal and all of `b`.
//! The other triangle is ignored. The factor stays unchanged.
//!
//! Entry and exit barriers order prior writes and make the solution visible
//! to every lane before either region can be reused. No extra scratch is
//! needed and both tiles remain with the caller.
//!
//! The named triangle and all right-hand sides must satisfy the library-wide
//! `f32` input limits. Diagonal magnitudes must be in the range `2^-60` to `2^60`,
//! excluding zero and subnormal divisors.
//! Products, residuals and quotients must stay finite and normal or
//! zero in `f32`. Each step divides the pivot row
//! then subtracts its contribution from unsolved rows. Expect rounding error
//! to grow with cancellation and ill-conditioning. No singularity check or
//! fixed relative error bound is provided.

import nibe_gpu::collectives::raw::tile::RawWorkgroupTile;
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext, require_workgroup_config};
import workgroup::scratch::SCRATCH_SIZE;

fn solve(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    a: RawWorkgroupTile,
    b: RawWorkgroupTile,
    forward: bool,
    transposed: bool,
    ctx: WorkgroupContext,
) {
    require_workgroup_config();
    let n = a.rows;
    let r = b.columns;
    workgroupBarrier();
    for(var step = 0u; step < n; step++) {
        let remaining = n - step - 1u;
        let pivot = select(remaining, step, forward);
        let base = b.first + pivot * r;
        let diagonal = bitcast<f32>((*pool)[a.first + pivot * n + pivot]);
        for(var j = ctx.index; j < r; j += WORKGROUP_SIZE) {
            let x = bitcast<f32>((*pool)[base + j]) / diagonal;
            (*pool)[base + j] = bitcast<u32>(x);
        }
        workgroupBarrier();

        // Each lane updates distinct entries outside the now read-only pivot row.
        for(var i = ctx.index; i < remaining * r; i += WORKGROUP_SIZE) {
            let row = select(0u, pivot + 1u, forward) + i / r;
            let col = i % r;
            let at = b.first + row * r + col;
            let offset = select(row * n + pivot, pivot * n + row, transposed);
            let coefficient = bitcast<f32>((*pool)[a.first + offset]);
            let x = bitcast<f32>((*pool)[base + col]);
            (*pool)[at] = bitcast<u32>(bitcast<f32>((*pool)[at]) - coefficient * x);
        }
        workgroupBarrier();
    }
}

/// Overwrites `b` with the solution using the lower triangle
/// of `a`, processing rows from first to last. The module's shared contract
/// applies. This collective borrows `n * n + n * r` words in `pool`.
public fn tile_solve_lower(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    a: RawWorkgroupTile,
    b: RawWorkgroupTile,
    ctx: WorkgroupContext,
) {
    solve(pool, a, b, true, false, ctx);
}

/// Overwrites `b` with the solution using the upper triangle
/// of `a`, processing rows from last to first. The module's shared contract
/// applies. This collective borrows `n * n + n * r` words in `pool`.
public fn tile_solve_upper(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    a: RawWorkgroupTile,
    b: RawWorkgroupTile,
    ctx: WorkgroupContext,
) {
    solve(pool, a, b, false, false, ctx);
}

/// Overwrites `b` with the solution using the transpose of the lower triangle
/// of `a`, processing rows from last to first. The module's shared contract
/// applies. This collective borrows `n * n + n * r` words in `pool`.
public fn tile_solve_lower_transpose(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    a: RawWorkgroupTile,
    b: RawWorkgroupTile,
    ctx: WorkgroupContext,
) {
    solve(pool, a, b, false, true, ctx);
}

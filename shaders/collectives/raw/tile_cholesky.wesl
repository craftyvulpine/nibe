// Generated from src/shaders/collectives/raw/tile_cholesky.wesl.j2. Do not edit.
//! Factor a symmetric tile in a caller-owned workgroup array.
//! For example, with `var<workgroup> pool: array<u32, SCRATCH_SIZE>`
//! and at least five words, reserve words 1 through 4 for this tile.
//!
//! ```wesl
//! let a = RawWorkgroupTile(1u, 2u, 2u);
//! if ctx.index == 0u {
//!     pool[1] = bitcast<u32>(4.0);
//!     pool[3] = bitcast<u32>(2.0);
//!     pool[4] = bitcast<u32>(10.0);
//! }
//! if tile_cholesky(&pool, a, ctx) {
//!     let last_diagonal = bitcast<f32>(pool[4]); // Approximately 3.
//! }
//! ```

import nibe_gpu::collectives::raw::tile::RawWorkgroupTile;
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext, require_workgroup_config};
import workgroup::scratch::SCRATCH_SIZE;

/// Replaces the lower triangle of a symmetric positive definite matrix
/// with the lower factor $`L`$ of $`A = LL^T`$ with positive diagonal.
/// Only the lower triangle, including the diagonal, supplies input.
/// The strict upper triangle is neither read nor written.
///
/// Pass a live square tile `a` of positive order `n` in `pool`. Its words must
/// be disjoint from other live tiles, with `n * n <= SCRATCH_SIZE` and
/// `a.first <= SCRATCH_SIZE - n * n` without overflow.
/// Store each `f32` as a bitcast word at `a.first + row * n + column`.
/// No additional scratch is needed. Entry and exit barriers synchronize
/// prior writes and subsequent reads or reuse, including on failure.
///
/// Returns a workgroup-uniform `true` on success. At the first nonpositive
/// computed pivot, returns `false` without its index. Earlier columns contain the factor so
/// far. The remaining lower triangle holds the residual after subtracting
/// their outer products in increasing column order, including the failed pivot.
///
/// The lower triangle may describe any finite symmetric matrix. Intermediates
/// must stay finite and computed pivots must be normal or zero. Near singularity,
/// `f32` cancellation can spoil accuracy or change the pivot sign.
///
/// Compute only. Every lane calls in the same order in uniform control flow
/// with the same pool and compiler-uniform `a` (e.g. constants,
/// uniform data or `workgroupUniformLoad` results). Pass `ctx` unchanged.
/// Any configured workgroup size works. Requires `unrestricted_pointer_parameters`.
@must_use
public fn tile_cholesky(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    a: RawWorkgroupTile,
    ctx: WorkgroupContext,
) -> bool {
    require_workgroup_config();
    let n = a.rows;
    workgroupBarrier();
    for(var k = 0u; k < n; k++) {
        let diagonal = a.first + k * n + k;
        let pivot = bitcast<f32>(workgroupUniformLoad(&(*pool)[diagonal]));
        if pivot <= 0.0 {
            workgroupBarrier();
            return false;
        }

        // Finish all pivot reads before replacing the diagonal.
        let root = sqrt(pivot);
        workgroupBarrier();
        if ctx.index == 0u {
            (*pool)[diagonal] = bitcast<u32>(root);
        }
        for(var i = k + 1u + ctx.index; i < n; i += WORKGROUP_SIZE) {
            let at = a.first + i * n + k;
            (*pool)[at] = bitcast<u32>(bitcast<f32>((*pool)[at]) / root);
        }
        workgroupBarrier();

        // Each lane updates disjoint rows using the completed column.
        for(var i = k + 1u + ctx.index; i < n; i += WORKGROUP_SIZE) {
            let row = a.first + i * n;
            let x = bitcast<f32>((*pool)[row + k]);
            for(var j = k + 1u; j <= i; j++) {
                let y = bitcast<f32>((*pool)[a.first + j * n + k]);
                let value = bitcast<f32>((*pool)[row + j]);
                (*pool)[row + j] = bitcast<u32>(value - x * y);
            }
        }
        workgroupBarrier();
    }
    return true;
}

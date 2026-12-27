// Generated from src/shaders/collectives/raw/tile_multiply.wesl.j2. Do not edit.
//! Multiply dense matrices in a caller-owned workgroup array.
//!
//! With at least five words in `pool`, multiply a row by a column.
//! Every lane can read the result, 11.
//!
//! ```wesl
//! import nibe_gpu::collectives::raw::tile_multiply::tile_multiply;
//! import nibe_gpu::collectives::raw::tile::RawWorkgroupTile;
//! import workgroup::context::WorkgroupContext;
//! import workgroup::scratch::SCRATCH_SIZE;
//!
//! var<workgroup> pool: array<u32, SCRATCH_SIZE>;
//!
//! fn example(ctx: WorkgroupContext) -> f32 {
//!     if ctx.index == 0u {
//!         pool[0] = bitcast<u32>(1.0);
//!         pool[1] = bitcast<u32>(2.0);
//!         pool[2] = bitcast<u32>(3.0);
//!         pool[3] = bitcast<u32>(4.0);
//!     }
//!     let a = RawWorkgroupTile(0u, 1u, 2u);
//!     let b = RawWorkgroupTile(2u, 2u, 1u);
//!     let c = RawWorkgroupTile(4u, 1u, 1u);
//!     tile_multiply(&pool, a, b, c, ctx);
//!     return bitcast<f32>(pool[4]);
//! }
//! ```

import nibe_gpu::collectives::raw::tile::RawWorkgroupTile;
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext, require_workgroup_config};
import workgroup::scratch::SCRATCH_SIZE;

/// Overwrites `c` (m × n) with the product of `a` (m × k) and `b` (k × n).
/// The shapes must match as shown, with positive dimensions. Both inputs
/// are preserved.
///
/// Compute-stage workgroup collective for any workgroup size. All lanes call
/// in uniform control flow with the same pool and compiler-uniform tiles.
/// Pass the entry point’s `ctx` unchanged. Requires `unrestricted_pointer_parameters`.
///
/// Pass three disjoint live tiles in `pool`. They occupy `m * k`, `k * n`
/// and `m * n` words respectively. Each length must fit in `SCRATCH_SIZE`
/// without overflow, with `first <= SCRATCH_SIZE - length`. Store each
/// row-major `f32` as a bitcast `u32` at `first + row * columns + column`,
/// without padding.
/// Initialize both inputs before calling. Entry and exit barriers publish
/// prior writes and let all lanes read or reuse the tiles on return.
/// The caller retains ownership. No additional scratch is needed.
///
/// In source order, each `f32` dot product traverses the inner index from
/// zero through `k - 1`. Reassociation and multiply-add contraction can
/// affect rounding. Products and partial sums must stay finite.
/// Cancellation can cause large relative error.
public fn tile_multiply(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    a: RawWorkgroupTile,
    b: RawWorkgroupTile,
    c: RawWorkgroupTile,
    ctx: WorkgroupContext,
) {
    require_workgroup_config();
    let m = a.rows;
    let k = a.columns;
    let n = b.columns;
    workgroupBarrier();
    for(var i = ctx.index; i < m * n; i += WORKGROUP_SIZE) {
        let row_start = a.first + (i / n) * k;
        let column_start = b.first + i % n;
        var sum = 0.0;
        for(var j = 0u; j < k; j++) {
            let x = bitcast<f32>((*pool)[row_start + j]);
            let y = bitcast<f32>((*pool)[column_start + j * n]);
            sum += x * y;
        }
        (*pool)[c.first + i] = bitcast<u32>(sum);
    }
    workgroupBarrier();
}

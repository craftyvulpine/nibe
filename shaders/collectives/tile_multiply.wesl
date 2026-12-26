// Generated from src/shaders/collectives/tile_multiply.wesl.j2. Do not edit.
//! Multiply dense matrices in ordinary workgroup scratch.
//!
//! Given live tiles for two rows of three values and a three-element
//! column, each lane can read the second output after the call.
//!
//! ```wesl
//! tile_multiply(a, b, c, 2u, 3u, 1u, ctx);
//! let second = bitcast<f32>(scratch[c.first + 1u]);
//! ```

import nibe_gpu::collectives::raw::tile_multiply::tile_multiply as raw_tile_multiply;
import workgroup::arena::Allocation;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::scratch;

/// Overwrites `c` (m × n) with the product of `a` (m × k) and `b` (k × n).
/// Both inputs are preserved.
///
/// Compute-stage workgroup collective for any workgroup size. All lanes call
/// in uniform control flow with the same regions and positive dimensions.
/// Pass the entry point’s `ctx` unchanged. Requires `unrestricted_pointer_parameters`.
///
/// Borrow disjoint live `scratch` regions of at least `m * k`, `k * n` and
/// `m * n` words respectively. Store each `f32` as a bitcast `u32` at
/// `first + row * columns + column`. Initialize both inputs before calling.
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
    a: Allocation,
    b: Allocation,
    c: Allocation,
    m: u32,
    k: u32,
    n: u32,
    ctx: WorkgroupContext,
) {
    raw_tile_multiply(&scratch, a, b, c, m, k, n, ctx);
}

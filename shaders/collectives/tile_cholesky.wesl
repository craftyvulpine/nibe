// Generated from src/shaders/collectives/tile_cholesky.wesl.j2. Do not edit.
//! Factor a symmetric tile in ordinary workgroup scratch.
//!
//! ```wesl
//! let a = scratch_acquire(4u, ctx);
//! if allocation_ok(a) {
//!     if ctx.index == 0u {
//!         scratch[a.first] = bitcast<u32>(4.0);
//!         scratch[a.first + 2u] = bitcast<u32>(2.0);
//!         scratch[a.first + 3u] = bitcast<u32>(10.0);
//!     }
//!     if tile_cholesky(a, 2u, ctx) {
//!         let last_diagonal = bitcast<f32>(scratch[a.first + 3u]); // Approximately 3.
//!     }
//!     scratch_release(a, ctx);
//! }
//! ```

import nibe_gpu::collectives::raw::tile_cholesky::tile_cholesky as raw_tile_cholesky;
import workgroup::arena::Allocation;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::scratch;

/// Factors a symmetric positive definite matrix in place as $`A = LL^T`$.
/// Reads and replaces only the lower triangle, including the diagonal,
/// with the lower factor of positive diagonal. The strict upper triangle stays untouched.
///
/// Borrow an exclusive live `scratch` allocation of at least `n * n` words
/// for positive `n` without overflow. Store each `f32` as a bitcast word
/// at `region.first + row * n + column`. No extra scratch is needed.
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
/// order in uniform control flow with unchanged `ctx` and compiler-uniform
/// `region` and `n`, such as an allocation from `scratch_acquire` and a constant.
/// Requires `unrestricted_pointer_parameters`.
@must_use public fn tile_cholesky(region: Allocation, n: u32, ctx: WorkgroupContext) -> bool {
    return raw_tile_cholesky(&scratch, region, n, ctx);
}

// Generated from src/shaders/collectives/tile_fft.wesl.j2. Do not edit.
//! Transform a complex tile in place in ordinary workgroup scratch.
//! Both transforms require WGSL's `unrestricted_pointer_parameters` feature.
//!
//! To remove the mean from two initialized 4 × 8 tiles, clear the DC bin.
//!
//! ```wesl
//! tile_fft(real, imag, ctx);
//! if ctx.index == 0u {
//!     tile_write(real, 0u, 0u, 0.0);
//!     tile_write(imag, 0u, 0u, 0.0);
//! }
//! inverse_tile_fft(real, imag, ctx);
//! ```

import workgroup::context::WorkgroupContext;
import workgroup::scratch::scratch;
import nibe_gpu::collectives::tile::WorkgroupTile;
import nibe_gpu::collectives::raw::tile::tile_view;
import nibe_gpu::collectives::raw::tile_fft::{
    inverse_tile_fft as raw_inverse_tile_fft,
    tile_fft as raw_tile_fft
};

/// Replaces two row-major `f32` planes in `scratch` with their unscaled
/// negative-exponent 2D Fourier transform. Supply distinct live, initialized
/// tiles of the same shape. Both dimensions must be positive powers of two.
///
/// Each plane requires `rows * columns` ordinary scratch words rounded up
/// to whole blocks of `SCRATCH_POOL_BLOCK_WORDS`. Creation can fail, so
/// check both handles with [`nibe_gpu::collectives::tile::tile_ok`].
/// The caller keeps both tiles. The transform needs no extra storage.
///
/// Compute stage only. All lanes call in uniform control flow with the same
/// compiler-uniform handles and the entry point's unchanged `ctx`. Barriers
/// on entry and exit let any lane read the result immediately.
/// See the [raw transform](nibe_gpu::collectives::raw::tile_fft::tile_fft)
/// for frequency order and rounding.
public fn tile_fft(real: WorkgroupTile, imag: WorkgroupTile, ctx: WorkgroupContext) {
    raw_tile_fft(&scratch, tile_view(real), tile_view(imag), ctx);
}

/// Replaces two frequency planes in `scratch` with complex samples,
/// using a positive exponent and dividing by `rows * columns`.
/// The shape, ownership, scratch, participation and barrier requirements
/// of [`tile_fft`] apply. See the
/// [raw inverse](nibe_gpu::collectives::raw::tile_fft::inverse_tile_fft)
/// for rounding.
public fn inverse_tile_fft(real: WorkgroupTile, imag: WorkgroupTile, ctx: WorkgroupContext) {
    raw_inverse_tile_fft(&scratch, tile_view(real), tile_view(imag), ctx);
}

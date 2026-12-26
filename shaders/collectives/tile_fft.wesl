// Generated from src/shaders/collectives/tile_fft.wesl.j2. Do not edit.
//! Transform a complex tile in place in ordinary workgroup scratch.
//! Both transforms require WGSL's `unrestricted_pointer_parameters` feature.
//!
//! With two initialized 32-word allocations, use
//! `tile_fft(real, imag, 4u, 8u, ctx)` for a 4 × 8 spectrum.
//! See the [raw example](collectives.md#module-collectivesrawtile_fft)
//! for how to remove the mean before transforming back.

import workgroup::context::WorkgroupContext;
import workgroup::scratch::scratch;
import workgroup::arena::Allocation;
import nibe_gpu::collectives::raw::tile_fft::{
    inverse_tile_fft as raw_inverse_tile_fft,
    tile_fft as raw_tile_fft
};

/// Replaces two row-major `f32` planes in `scratch` with their unscaled
/// negative-exponent 2D Fourier transform. Use positive powers of two
/// for both dimensions. Supply disjoint live allocations of at least
/// `rows * columns` words each, with each component bitcast to `u32`
/// at `region.first + row * columns + column`. No extra space is needed.
/// The caller keeps both allocations.
///
/// Compute stage only. All lanes call in uniform control flow with the
/// same regions and compiler-uniform dimensions. Pass `ctx` unchanged.
/// See the [raw transform](nibe_gpu::collectives::raw::tile_fft::tile_fft)
/// for frequency order, entry and exit barriers and rounding.
public fn tile_fft(
    real: Allocation,
    imag: Allocation,
    rows: u32,
    columns: u32,
    ctx: WorkgroupContext,
) {
    raw_tile_fft(&scratch, real, imag, rows, columns, ctx);
}

/// Replaces two frequency planes in `scratch` with complex samples,
/// using a positive exponent and dividing by `rows * columns`.
/// The shape, layout, scratch, participation and barrier requirements
/// of [`tile_fft`] apply. See the
/// [raw inverse](nibe_gpu::collectives::raw::tile_fft::inverse_tile_fft)
/// for rounding.
public fn inverse_tile_fft(
    real: Allocation,
    imag: Allocation,
    rows: u32,
    columns: u32,
    ctx: WorkgroupContext,
) {
    raw_inverse_tile_fft(&scratch, real, imag, rows, columns, ctx);
}

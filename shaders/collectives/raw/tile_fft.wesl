// Generated from src/shaders/collectives/raw/tile_fft.wesl.j2. Do not edit.
//! Transform a complex tile in place in a caller's workgroup array.
//! Both transforms require WGSL's `unrestricted_pointer_parameters` feature.
//!
//! For example, after filling two 32-word regions in a pool with at least
//! 64 words, remove the mean of a 4 × 8 tile by clearing its DC bin.
//!
//! ```wesl
//! import workgroup::arena::Allocation;
//! import workgroup::scratch::SCRATCH_SIZE;
//! import workgroup::context::WorkgroupContext;
//! import nibe_gpu::collectives::raw::tile_fft::{tile_fft, inverse_tile_fft};
//!
//! var<workgroup> pool: array<u32, SCRATCH_SIZE>;
//!
//! fn remove_mean(ctx: WorkgroupContext) {
//!     let re = Allocation(0u, 32u);
//!     let im = Allocation(32u, 32u);
//!     tile_fft(&pool, re, im, 4u, 8u, ctx);
//!     if ctx.index == 0u {
//!         pool[0] = 0u;
//!         pool[32] = 0u;
//!     }
//!     inverse_tile_fft(&pool, re, im, 4u, 8u, ctx);
//! }
//! ```

import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext, require_workgroup_config};
import workgroup::scratch::SCRATCH_SIZE;
import workgroup::arena::Allocation;
import nibe_gpu::math::complex::{complex_mul_vec2f, complex_root_of_unity_pow2};

/// Replaces the real and imaginary planes in `pool` with their unscaled
/// 2D Fourier transform. Input at `(r, c)` contributes to bin `(u, v)`
/// with phase $`-2\pi(ru/\mathrm{rows} + cv/\mathrm{columns})`$ radians.
/// Both axes start at frequency zero and wrap in increasing index order.
///
/// Use positive powers of two for `rows` and `columns`. A length of one
/// leaves that axis unchanged. Reserve two live, disjoint regions in
/// `pool`, one per plane. Each must satisfy `rows * columns <= region.length`,
/// `region.length <= SCRATCH_SIZE` and `region.first <= SCRATCH_SIZE - region.length`
/// in mathematical integers. Initialize each component as a bitcast `f32`
/// at word `region.first + r * columns + c`. Output uses the same layout.
/// The call borrows only those words and allocates and releases nothing.
///
/// Compute stage only. All lanes of any workgroup size must call in
/// uniform control flow with identical arguments except for the unchanged
/// entry-point context. Dimensions must be compiler-uniform across the
/// workgroup, for example constants, uniform buffer values or results of
/// `workgroupUniformLoad`. Barriers on entry and exit publish prior writes
/// and let any lane read or reuse the planes immediately on return.
///
/// Expect `f32` rounding from each radix-2 stage and its rotations. Error
/// grows with the number of stages and the sum of input magnitudes.
/// Cancellation can leave little relative accuracy in small components.
public fn tile_fft(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    real: Allocation,
    imag: Allocation,
    rows: u32,
    columns: u32,
    ctx: WorkgroupContext,
) {
    transform(pool, real.first, imag.first, rows, columns, false, ctx);
}

/// Replaces the frequency planes in `pool` with complex samples. Uses
/// the positive exponent and divides by `rows * columns`. The shape,
/// layout, ownership, participation, barriers and rounding rules of
/// [`tile_fft`] apply, with rounding error scaled by the same divisor.
public fn inverse_tile_fft(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    real: Allocation,
    imag: Allocation,
    rows: u32,
    columns: u32,
    ctx: WorkgroupContext,
) {
    transform(pool, real.first, imag.first, rows, columns, true, ctx);
}

fn read_cell(pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>, re: u32, im: u32, i: u32) -> vec2f {
    return bitcast<vec2f>(vec2u((*pool)[re + i], (*pool)[im + i]));
}

fn write_cell(pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>, re: u32, im: u32, i: u32, z: vec2f) {
    (*pool)[re + i] = bitcast<u32>(z.x);
    (*pool)[im + i] = bitcast<u32>(z.y);
}

fn transform(
    pool: ptr<workgroup, array<u32, SCRATCH_SIZE>>,
    re: u32,
    im: u32,
    rows: u32,
    columns: u32,
    inverse: bool,
    ctx: WorkgroupContext,
) {
    require_workgroup_config();
    let count = rows * columns;
    let width = countTrailingZeros(columns);
    let height = countTrailingZeros(rows);
    workgroupBarrier();

    // Reverse each coordinate's bits in one permutation. Only the lower
    // index swaps a pair. Split the shifts for axes with zero index bits.
    for(var i = ctx.index; i < count; i += WORKGROUP_SIZE) {
        let r = (reverseBits(i >> width) >> (31u - height)) >> 1u;
        let c = (reverseBits(i & (columns - 1u)) >> (31u - width)) >> 1u;
        let j = (r << width) | c;
        if i < j {
            let a = read_cell(pool, re, im, i);
            let b = read_cell(pool, re, im, j);
            write_cell(pool, re, im, i, b);
            write_cell(pool, re, im, j, a);
        }
    }
    workgroupBarrier();

    // Low bits pair columns within rows, then high bits pair rows within
    // columns. Restart the rotation period at the change of axis.
    let scale = select(1.0, 0.5, inverse);
    for(var bit = 0u; bit < width + height; bit++) {
        let stride = 1u << bit;
        let axis_start = select(0u, width, bit >= width);
        for(var p = ctx.index; p < count / 2u; p += WORKGROUP_SIZE) {
            // Insert a zero bit into p. Setting it gives the other cell.
            let low = p & (stride - 1u);
            let i = 2u * p - low;
            let j = i + stride;
            let k = low >> axis_start;
            let w = complex_root_of_unity_pow2(select(0u - k, k, inverse), bit - axis_start + 1u);
            let a = read_cell(pool, re, im, i);
            let b = complex_mul_vec2f(w, read_cell(pool, re, im, j));
            write_cell(pool, re, im, i, (a + b) * scale);
            write_cell(pool, re, im, j, (a - b) * scale);
        }
        workgroupBarrier();
    }
}

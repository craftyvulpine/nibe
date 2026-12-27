# Workgroup integration

Nibe's workgroup collectives and collections build on
[`workgroup`](https://phayes.github.io/workgroup/), a small WESL package that
gives an entry point and the libraries it calls one shared workgroup
configuration and one pool of shared scratch memory. Install it next to Nibe,
as [getting started](getting-started.md) shows, and import it as
`workgroup::...`.

The `workgroup` book covers the package itself:

- [Workgroup size and context](https://phayes.github.io/workgroup/integration.html):
  `WORKGROUP_SIZE`, the X, Y and Z sizes, the `require_*` checks, and
  `WorkgroupContext`.
- [Shared scratch memory](https://phayes.github.io/workgroup/scratch-memory.html):
  the `scratch` and `atomic_scratch` buffers, their sizes, and how to acquire
  and release regions.
- [Allocation failures and retries](https://phayes.github.io/workgroup/exhaustion.html):
  how a shader reports that scratch ran out and how the host retries with
  larger buffers.
- [Toolchain support](https://phayes.github.io/workgroup/compatibility.html)
  and host examples in
  [Rust](https://phayes.github.io/workgroup/rust-applications.html) and
  [TypeScript](https://phayes.github.io/workgroup/js-ts-applications.html).

## Compiler support

The scratch allocators pass pointers to workgroup memory into functions, which
needs WGSL's `unrestricted_pointer_parameters` language feature. So does every
Nibe function that acquires scratch, and every function that takes a pointer
to a buffer the caller declares. Chrome's WebGPU supports the feature. Released
Naga, the compiler in wgpu, does not yet
([gfx-rs/wgpu#5158](https://github.com/gfx-rs/wgpu/issues/5158)): it rejects a
shader that calls one of these functions.

## WorkgroupContext and subgroups

Take `WorkgroupContext` as a compute entry-point parameter and pass it
unchanged to Nibe's workgroup collectives:

```wesl
public import workgroup::context::WORKGROUP_SIZE;
import workgroup::context::WorkgroupContext;
import nibe_gpu::collectives::reduce::reduce_sum_u32;

@group(0) @binding(0) var<storage, read_write> output: array<u32>;

@compute @workgroup_size(WORKGROUP_SIZE)
fn main(ctx: WorkgroupContext) {
    output[ctx.index] = reduce_sum_u32(1u, ctx);
}
```

The same entry point works with the WESL `subgroups` flag off or on:

- With `subgroups` off (the default), collectives combine values through
  workgroup memory, and support one-dimensional and multidimensional
  workgroups.
- With `subgroups` on, collectives use subgroup operations first, then combine
  the partial results. Enable the matching device feature too; the `workgroup`
  book's [subgroup setup](https://phayes.github.io/workgroup/compatibility.html#enable-subgroups)
  describes both. Set the flag consistently across the linked shader.
  On DX12, a [Naga bug](known_issues.md#naga-dx12-subgroup-inputs-in-a-struct)
  can stop these shaders from compiling with the flag on.

The hardware chooses the subgroup size. Collectives stay correct with partial
subgroups and with workgroups smaller than a subgroup. Collectives that need
lanes in `ctx.index` order, such as the workgroup scans, check the layout at
run time and fall back to their workgroup path when it does not match.

All invocations must reach a workgroup collective in uniform control flow.
A reduction gives every lane the same result, which counts as
workgroup-uniform for branches and loops containing more collectives. Scans,
ranks and other per-lane results are not uniform; each function's documentation
says which of its results are. Floating-point operations may run in a different
order with and without subgroups, so results can differ.

## How Nibe uses scratch memory

Nibe's reductions, scans, segmented operations and sorts borrow temporary
regions from the ordinary `scratch` buffer and release them before they
return. Scalar collectives need `WORKGROUP_SIZE` free words; vector reductions
and scans need `4 * WORKGROUP_SIZE`. Each function's documentation states what
it needs. Sequential calls reuse the same memory. Your code may keep its own
regions acquired across Nibe calls, as long as enough free capacity remains
for each callee; nested live regions add up.

The collections in `collections::workgroup` and the [tiles](#workgroup-tiles)
in `collectives::tile` keep their storage in the pool ends of the scratch
buffers. The default histogram in `collectives::histogram` borrows a
temporary region from the stack end of `atomic_scratch`. Each handle
records its allocations. Release and destroy functions return `false` if
a release check fails. The raw operations under `collectives::raw` and
`collections::workgroup::raw` take pointers and region descriptors, so
they can use `scratch`, `atomic_scratch` or matching arrays declared by
your shader.

When a collective fails to acquire scratch, it records the shortfall and
returns without touching the failed region. Discard its result if `scratch_max_missing(ctx)`
(or `atomic_scratch_max_missing(ctx)` for atomic storage) is nonzero, and
follow [allocation failures and retries](https://phayes.github.io/workgroup/exhaustion.html)
to report the shortfall to the host and retry with larger buffers.

At 1024 lanes, the default ordinary buffer alone uses 16384 bytes of
workgroup storage and the default atomic buffer another 4096, so use a device
with a higher `maxComputeWorkgroupStorageSize`, reduce the workgroup size, or
set smaller capacities for algorithms that need fewer words.

Some collectives also use additional workgroup storage. Each workgroup variable is
rounded up to 16 bytes for the device storage limit. Linking keeps only the
variables a shader reaches.

## Workgroup tiles

Use a [`WorkgroupTile`](lib/collectives.md#module-collectivestile) for
a matrix or one plane of a complex grid. Each tile stores its own shape
and owns ordinary scratch pool blocks. You can pass it between operations
and destroy tiles in any order. For example, after multiplying two
matrices, you can free both inputs and use the product as the real plane
of a 2D FFT if both dimensions are powers of two.

Call `tile_create(rows, columns, ctx)` for each tile. Use positive dimensions
whose product fits in `u32`. Check `tile_ok` before use and call `tile_destroy`
once for every successful creation, even when another tile failed. The pool
rounds **each tile** up to a multiple of `SCRATCH_POOL_BLOCK_WORDS`.
Account for this rounding and other live allocations when choosing
`SCRATCH_SIZE`. For example, with four-word blocks, a 2 × 3 tile uses eight
words. The operations below borrow the tiles without allocating extra space.

| Operation | Required shapes | Result |
| --- | --- | --- |
| [Multiply](lib/collectives.md#module-collectivestile_multiply) | `m × k`, `k × n`, `m × n` | The product replaces the third tile. |
| [Cholesky](lib/collectives.md#module-collectivestile_cholesky) | `n × n` | The lower factor replaces the lower triangle. |
| [Triangular solve](lib/collectives.md#module-collectivestile_solve) | `n × n`, `n × r` | The solutions replace the `r` right-hand sides. |
| [Forward or inverse FFT](lib/collectives.md#module-collectivestile_fft) | Two matching planes with power-of-two dimensions | Both planes change in place. |

Use distinct, live tiles. The operations assume their shapes match the
table and do not check them. All lanes call `tile_create`, `tile_destroy`
and the math operations in uniform control flow with the same handles and
compiler-uniform dimensions. Pass the entry point's `ctx` unchanged.
The math operations synchronize workgroup memory on entry
and exit. Each lane can call `tile_read` and `tile_write` independently.
Between element accesses by different lanes to the same location, use
`workgroupBarrier()` if either access writes.

For a symmetric positive definite matrix `a` and right-hand sides `b`,
solve $`A X = B`$ in place. The factor must meet the
[triangular solver's bounds](lib/collectives.md#module-collectivestile_solve)
on diagonal values.

```wesl
import nibe_gpu::collectives::tile::WorkgroupTile;
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::collectives::tile_solve::{tile_solve_lower, tile_solve_lower_transpose};
import workgroup::context::WorkgroupContext;

fn solve(a: WorkgroupTile, b: WorkgroupTile, ctx: WorkgroupContext) -> bool {
    if !tile_cholesky(a, ctx) { return false; }
    tile_solve_lower(a, b, ctx);
    tile_solve_lower_transpose(a, b, ctx);
    return true;
}
```

The success flag is uniform across the workgroup. A nonpositive computed
pivot leaves a partial factor in `a` and the original right-hand sides in
`b`. The caller still owns both tiles. The
[complete compute shader](https://github.com/phayes/nibe/blob/master/tests/shaders/workgroup_tiles.wesl)
reads the dimensions from a uniform buffer and frees the tiles after the solve.
It leaves the output untouched if creation or factorization fails. To
distinguish a fresh solution from stale output on the host, have one lane
write a success flag to a storage buffer on every run. Only pool exhaustion
records a scratch shortfall. Invalid dimensions and failed pivots do not.

### Caller-owned storage

For an existing workgroup array, use
[`RawWorkgroupTile(first, rows, columns)`](lib/collectives.md#module-collectivesrawtile)
and pass a pointer to your `array<u32, SCRATCH_SIZE>` before the tile
descriptors to the matching `collectives::raw` operations. Each `f32`
occupies one word at `first + row * columns + column`, with no row padding.
For example, two 4 × 8 planes fit in 64 words.

```wesl
import nibe_gpu::collectives::raw::tile::RawWorkgroupTile;
import nibe_gpu::collectives::raw::tile_fft::tile_fft;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::SCRATCH_SIZE;

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

fn spectrum(ctx: WorkgroupContext) {
    // The caller has already populated both planes in pool.
    let re = RawWorkgroupTile(0u, 4u, 8u);
    let im = RawWorkgroupTile(32u, 4u, 8u);
    tile_fft(&pool, re, im, ctx);
}
```

Keep each region live for the duration of the call. To borrow a default
tile in a raw operation, pass `&scratch` and `tile_view(tile)`. The view
expires when you destroy its owner. Both interfaces require
[`unrestricted_pointer_parameters`](#compiler-support).

## Dispatch helpers

`nibe_gpu::dispatch` chooses workgroup counts and gives each invocation a
linear item index or a grid-stride loop. See its
[reference](lib/dispatch.md).

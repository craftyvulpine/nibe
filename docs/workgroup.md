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
| [Load or store](#loading-and-storing-tiles) | Any tile | Copy a full tile or a rectangle between the tile and a storage buffer. |
| [Multiply](lib/collectives.md#module-collectivestile_multiply) | `m × k`, `k × n`, `m × n` | The product replaces the third tile. |
| [Cholesky](lib/collectives.md#module-collectivestile_cholesky) | `n × n` | The lower factor replaces the lower triangle. |
| [Triangular solve](lib/collectives.md#module-collectivestile_solve) | `n × n`, `n × r` | The solutions replace the `r` right-hand sides. |
| [Forward or inverse FFT](lib/collectives.md#module-collectivestile_fft) | Two matching planes with power-of-two dimensions | Both planes change in place. |

Use distinct, live tiles. The operations assume their shapes match the
table and do not check them. All lanes call `tile_create`, `tile_destroy`
and the operations above in uniform control flow with the same handles and
compiler-uniform dimensions. Pass the entry point's `ctx` unchanged.
The operations in the table synchronize workgroup memory on entry
and exit. Each lane can call `tile_read` and `tile_write` independently.
Between element accesses by different lanes to the same location, use
`workgroupBarrier()` if either access writes.

### Loading and storing tiles

Use [`tile_load`](lib/collectives.md#collectives-tile--fn-tile_load) to copy
from a read-only storage buffer into a live tile and
[`tile_store`](lib/collectives.md#collectives-tile--fn-tile_store) to copy
back to a writable buffer. Both use the tile's shape. Pass the same arguments
in every lane except `ctx`. The storage index is
`first + row * row_stride + column`, measured in `f32` elements.
The tile stays tightly packed even when the storage rows have gaps.

At the edge of a matrix, pass the number of valid rows and columns to
[`tile_load_partial`](lib/collectives.md#collectives-tile--fn-tile_load_partial)
and [`tile_store_partial`](lib/collectives.md#collectives-tile--fn-tile_store_partial).
For example, suppose only five rows and three columns remain for an
8 × 8 tile. The rows in each buffer start 64 elements apart.

```wesl
tile_load_partial(tile, &input, first, 64u, 5u, 3u, 0.0, ctx);
// Compute on all 64 elements, including the zero padding.
tile_store_partial(tile, &output, first, 64u, 5u, 3u, ctx);
```

Only the top-left 5 × 3 rectangle reaches the output. Both counts must
fit the tile. If either is zero, the load fills the entire tile with the
padding value and the store writes nothing. Transfers never clip the
rectangle to the buffer. Every copied index must fit in `u32` and lie
within the buffer. For multiple rows the stride must be at least the
copied width. For a single row it can be zero.

In both the default and raw APIs, the `_rw` suffix means the input buffer
is bound as `read_write`. Use [`tile_load_rw`](lib/collectives.md#collectives-tile--fn-tile_load_rw)
or [`tile_load_partial_rw`](lib/collectives.md#collectives-tile--fn-tile_load_partial_rw).
All loads leave the input unchanged.

Tile transfers synchronize workgroup memory only.
Use `storageBarrier()` between dependent storage accesses by different
lanes, including before overwriting data other lanes just loaded.
Use separate dispatches for dependencies across workgroups.

For per-lane vectors, the [blocked and striped loads and stores](tutorial/exchange.md)
clip the item count to the available buffer elements.

### Solving a linear system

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
reads the dimensions from a uniform buffer, loads both matrices with
`tile_load`, writes the solution with `tile_store` and frees the tiles.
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

The [raw transfers](lib/collectives.md#collectives-raw-tile--fn-tile_load)
take the same arguments as the default transfers with `&pool` before the raw tile.
The tile's `first` selects a word in the pool. The transfer's `first`
selects an element in the storage buffer.

For example, dispatch one workgroup to transform two 4 × 8 planes in place.
The real and imaginary planes each take 32 consecutive elements in
`samples`. Set `SCRATCH_SIZE` to at least 64 words for the pool.

```wesl
public import workgroup::context::WORKGROUP_SIZE;
import nibe_gpu::collectives::raw::tile::{RawWorkgroupTile, tile_load_rw, tile_store};
import nibe_gpu::collectives::raw::tile_fft::tile_fft;
import workgroup::context::WorkgroupContext;
import workgroup::scratch::SCRATCH_SIZE;

@group(0) @binding(0) var<storage, read_write> samples: array<f32>;
var<workgroup> pool: array<u32, SCRATCH_SIZE>;

@compute @workgroup_size(WORKGROUP_SIZE)
fn spectrum(ctx: WorkgroupContext) {
    let re = RawWorkgroupTile(0u, 4u, 8u);
    let im = RawWorkgroupTile(32u, 4u, 8u);
    tile_load_rw(&pool, re, &samples, 0u, 8u, ctx);
    tile_load_rw(&pool, im, &samples, 32u, 8u, ctx);
    tile_fft(&pool, re, im, ctx);
    storageBarrier();
    tile_store(&pool, re, &samples, 0u, 8u, ctx);
    tile_store(&pool, im, &samples, 32u, 8u, ctx);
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

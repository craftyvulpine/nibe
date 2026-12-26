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

The collections in `collections::workgroup` keep their storage in the pool
ends of the scratch buffers; the default histogram in `collectives::histogram`
borrows a temporary region from the stack end of `atomic_scratch`. Their
handles hold the `Allocation` they own, and their release and destroy
functions return the release function's result: `false` means one of the
release checks failed. Their raw forms, `collectives::raw::histogram` and
`collections::workgroup::raw`, take a buffer pointer and a region instead, so
they can use regions of `atomic_scratch` or storage your application declares.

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

The tile collectives share one row-major layout and require
[`unrestricted_pointer_parameters`](#compiler-support). Each matrix or
plane occupies a contiguous region with no padding. Store each `f32` as a
`bitcast<u32>` at word `region.first + row * columns + column`. The FFT
requires both dimensions to be powers of two. A matrix product with that
shape can serve as its real plane without copying.

| Operation | Live words | Result |
| --- | --- | --- |
| [Multiply](lib/collectives.md#module-collectivestile_multiply) | `m * k + k * n + m * n` | The product of the first two matrices goes in the third. |
| [Cholesky](lib/collectives.md#module-collectivestile_cholesky) | `n * n` | The lower factor replaces the lower triangle. |
| [Triangular solve](lib/collectives.md#module-collectivestile_solve) | `n * n + n * r` | The solutions replace the `r` right-hand sides. |
| [Forward or inverse FFT](lib/collectives.md#module-collectivestile_fft) | `2 * rows * columns` | The real and imaginary planes change in place. |

Reserve disjoint regions in `scratch` and check each with `allocation_ok`
before use. The functions borrow these regions without checking them or
allocating temporary space. Include all other live regions when choosing
`SCRATCH_SIZE`. The matching `collectives::raw` functions take a pointer to
your own workgroup `array<u32, SCRATCH_SIZE>` as their first argument.

All lanes call in uniform control flow with the same regions and positive
dimensions. Use values the compiler recognizes as uniform, such as
allocations from `scratch_acquire` and dimensions from a uniform buffer.
Pass the entry point's `ctx` unchanged. The calls synchronize workgroup
memory on entry and exit, so you can pass results directly to the next
operation.

For example, given a symmetric positive definite matrix `a` and right-hand
sides `b`, solve $`A X = B`$ in place. The factor must meet the
[triangular solver's bounds](lib/collectives.md#module-collectivestile_solve)
on diagonal values.

```wesl
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::collectives::tile_solve::{tile_solve_lower, tile_solve_lower_transpose};
import workgroup::arena::Allocation;
import workgroup::context::WorkgroupContext;

fn solve(a: Allocation, b: Allocation, n: u32, r: u32, ctx: WorkgroupContext) -> bool {
    if !tile_cholesky(a, n, ctx) { return false; }
    tile_solve_lower(a, b, n, r, ctx);
    tile_solve_lower_transpose(a, b, n, r, ctx);
    return true;
}
```

The success flag is uniform across the workgroup. A nonpositive computed
pivot leaves a partial factor in `a` and the original right-hand sides in
`b`. In either case, release stack allocations in reverse order once you
finish using them.

## Dispatch helpers

`nibe_gpu::dispatch` chooses workgroup counts and gives each invocation a
linear item index or a grid-stride loop. See its
[reference](lib/dispatch.md).

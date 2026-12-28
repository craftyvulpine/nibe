// Generated from src/shaders/device/weighted_runs.wesl.j2. Do not edit.
//! Split an ordered list into runs of consecutive items. The cap is the
//! maximum total weight of a run. Both functions preserve the input order.
//! For Morton order, sort the items first. Neither function needs the keys.
//!
//! ### Choosing a split
//!
//! - Use [`weighted_runs`] for the fewest runs. It takes three dispatches
//!   and uses only the weights, so a run can span a large gap between items.
//! - Use [`weighted_box_runs`] to keep nearby items together. Supply a
//!   bounding box for each item. Each level of cuts takes two dispatches
//!   and can leave room in a run to avoid crossing a gap.
//!
//! Both functions write the same output format. If any item weighs more
//! than the cap, the whole split fails. A nonempty list of zero weights
//! forms one run even when the cap is zero. Weight sums are exact even
//! when the total exceeds `u32`, and the cuts do not depend on lane count.
//!
//! ### Greedy runs
//!
//! [`weighted_runs`] starts a new run only when adding the next item would
//! exceed the cap. A full run can still take zero-weight items. For example,
//! with weights `[3, 2, 0, 4]` and a cap of 5, the first run includes the
//! zero and the offsets are `[0, 3, 4]`.
//!
//! ### Buffers and result
//!
//! For `n` items let `t = ceil(n / 256)`. Bind disjoint storage arrays of
//! `u32` (4-byte alignment and stride). All word counts must fit `u32`.
//! Supply at least `max(1, n)` read-only weights, `max(1, 3*n + 2*t)`
//! read-write work words and `n + 2` read-write output words. No clearing
//! is needed. Keep all three bindings unchanged through the last dispatch.
//!
//! Read the run count from `cuts[0]` and the offsets including the exclusive
//! end from `cuts[1]` through `cuts[count + 1]`. Empty input writes `[0, 0]`.
//! If any weight exceeds the cap, the entire split fails and also writes
//! `[0, 0]`. A zero count for nonempty input therefore signals failure.
//! Ignore remaining words. Reuse work storage after the last dispatch.
//!
//! ### Dispatch order
//!
//! Dispatch [`weighted_runs`] once per phase in order 0, 1, 2. Only phase 1
//! is required for empty input. Cover at least `t` invocations in phases 0
//! and 2. Phase 1 needs just one workgroup. Extra invocations are harmless.
//! Use a grid whose total invocation count fits `u32`.
//!
//! Keep the weights, count and cap fixed. Make writes to `work` and `cuts`
//! visible to the next dispatch and read the result only after the final
//! writes are visible. Phase 1 overwrites tile summaries. On retry or any
//! input change, restart the full sequence for the new input.
//!
//! ```wesl
//! public import workgroup::context::WORKGROUP_SIZE;
//! import nibe_gpu::device::weighted_runs::weighted_runs;
//! import nibe_gpu::dispatch::linear_invocation_index;
//!
//! @group(0) @binding(0) var<uniform> params: vec4u;
//! @group(0) @binding(1) var<storage, read> weights: array<u32>;
//! @group(0) @binding(2) var<storage, read_write> work: array<u32>;
//! @group(0) @binding(3) var<storage, read_write> cuts: array<u32>;
//!
//! @compute @workgroup_size(WORKGROUP_SIZE)
//! fn split(@builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u,
//!          @builtin(local_invocation_index) lane: u32) {
//!     let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
//!     weighted_runs(params.x, params.y, params.z, i, &weights, &work, &cuts);
//! }
//! ```
//!
//! The outer passes process tiles in parallel. The middle pass walks the
//! tiles serially with at most nine binary search probes per tile. Account
//! for this linear growth in tile count when budgeting dispatch time.
//!
//! ### Box runs
//!
//! [`weighted_box_runs`] starts with the whole list as one part. Each level
//! splits every part over the cap in two. A part that fits becomes a run
//! and is never split again. The only guaranteed upper bound on the number
//! of runs is `n`, the number of items.
//!
//! For the first $`2 \lceil \log_2 n \rceil`$ levels, a cut can fall between
//! any two items in a part. This lets a cut isolate even a single item
//! across a large gap.
//!
//! Later levels halve each remaining part by item count. For a part of
//! $`c`$ items, each side must keep at least $`\lfloor c/2 \rfloor`$ items.
//! An even count leaves just the middle cut. With an odd count, either
//! side can take the extra item.
//!
//! At every level, the function chooses the allowed cut with the lowest
//! cost.
//!
//! ```math
//! A_L W_L + A_R W_R + u \, x \, A \cdot \mathrm{cap}
//! ```
//!
//! - $`W_L`$ and $`W_R`$ are the total weights to the left and right of
//!   the cut. $`W`$ is the weight of the whole part.
//! - $`A_L`$, $`A_R`$ and $`A`$ are half the surface areas of the bounding
//!   boxes of the left side, the right side and the whole part. For side
//!   lengths $`d, e, f`$, half the surface area is $`de + ef + fd`$.
//! - $`x`$ is 1 if the cut wastes a run and 0 otherwise.
//! - $`u`$ is `underfill` clamped to the range 0 through 2^32.
//!
//! The last term adds a penalty of $`u \, A \cdot \mathrm{cap}`$ only when
//! a cut wastes a run. It uses one full run's weight regardless of the
//! part's total weight. A cut that wastes a run must save more than this
//! penalty in weighted area to beat one that avoids waste. In exact
//! arithmetic, that is impossible when $`W \le u \cdot \mathrm{cap}`$.
//!
//! - At 0, only the weighted areas affect the cost. Waste still breaks ties.
//! - At 0.1, the penalty is one tenth of a full run's weight times the
//!   part's half-area. It matters most when only a few runs remain in a part.
//! - At 1, the penalty uses a full run's weight. A large gap can still
//!   justify an extra run if cutting there saves enough weighted area.
//! - At 2^32, the function avoids waste whenever an allowed cut can do so,
//!   even for the largest input. If every allowed cut wastes a run, adding
//!   such a large penalty can round different costs to the same `f32` value.
//!   The tie rules then decide.
//!
//! To estimate how many runs a part needs, divide its weight by the cap
//! and round up. A cut wastes a run if it increases this estimate. For
//! example, with a cap of 5, the estimate for a total weight of 10 is
//! two runs. Splitting it into 3 and 7 raises the estimate to three.
//!
//! ```math
//! \left\lceil W_L / \mathrm{cap} \right\rceil +
//! \left\lceil W_R / \mathrm{cap} \right\rceil >
//! \left\lceil W / \mathrm{cap} \right\rceil
//! ```
//!
//! For equal costs, prefer a cut that wastes no run, then the one closest
//! to the middle by item count, then the lowest cut index. These tie
//! rules apply even when `underfill` is 0.
//!
//! A box with zero surface area contributes nothing to the cost. If the
//! whole part lies at one point or along a line parallel to an axis, all
//! costs are zero and the tie rules alone decide. For 2D data, keep one
//! coordinate constant to use rectangle areas.
//!
//! Weight sums and bounding boxes are exact. Costs use `f32`. The same
//! input gives the same cuts at every workgroup size, with or without
//! subgroups and regardless of execution order. Rounding can change the
//! choice between nearly equal costs on different devices.
//!
//! ### Box run buffers
//!
//! For `n` items, let $`t = \lceil n / 256 \rceil`$ be the number of tiles.
//! Bind four disjoint storage arrays with at least the following lengths.
//! All word counts must fit `u32`. Each `u32` word has 4-byte alignment
//! and stride.
//!
//! - `weights` holds $`\max(1, n)`$ read-only `u32` weights.
//! - `boxes` holds $`\max(1, n)`$ read-only
//!   [`nibe_gpu::geom::box::Box_3d_f32`] values in weight order. Each box
//!   has 16-byte alignment and a 32-byte stride. Its `vec3f` corners `low`
//!   and `high` start at byte offsets 0 and 16. On each axis,
//!   $`\mathrm{low} \le \mathrm{high}`$ must hold. Each coordinate must
//!   have magnitude at most 2^28.
//! - `work` needs $`n + 72t + 1`$ read-write `u32` words. The last word,
//!   after the tile records, holds the level counter.
//! - `cuts` holds $`n + 2`$ read-write `u32` words for the result.
//!
//! No clearing is needed. Keep all four bindings unchanged through the
//! last dispatch. After each phase 1, an unfinished split has zero in
//! `cuts[0]` and the number of parts still over the cap in `cuts[1]`.
//! The final count and offsets use the format in "Buffers and result",
//! including `[0, 0]` for empty input or failure.
//!
//! ### Box run dispatch order
//!
//! For nonempty input, dispatch [`weighted_box_runs`] once per phase.
//!
//! 1. Run phase 0 to prepare the tiles, then phase 1 to check the list.
//! 2. For each level, run phase 2 to find cuts, then phase 1 to resolve them
//!    and update the counts.
//! 3. Run phase 3 to write the run starts. If the split is unfinished,
//!    phase 3 writes nothing and leaves both counts intact.
//!
//! Empty input needs only phase 1. For phases 0, 2 and 3, use at least
//! $`t`$ invocations each. Phase 1 needs only one workgroup.
//! Extra invocations are harmless. The total invocation count in each
//! dispatch must fit `u32`.
//!
//! There are two ways to choose the number of levels.
//!
//! - To avoid reading back counts, run $`3 \lceil \log_2 n \rceil`$ levels
//!   for nonempty input. The final $`\lceil \log_2 n \rceil`$ levels can
//!   halve even the whole list down to single items. This bound is 0 for
//!   one item, 30 for 1,024 items and 60 for 2^20 items. It never exceeds
//!   96. Extra levels leave a finished split unchanged.
//! - To stop early, check `cuts[0]` and `cuts[1]` after any phase 1. Stop
//!   adding levels if `cuts[0]` is nonzero or `cuts[1]` is zero. Otherwise
//!   run phase 2 followed by phase 1 again.
//!
//! Each level cuts every part over the cap, so every level makes progress.
//! A list that cuts evenly needs about $`\log_2`$ of the run count. Once
//! every part fits, phases 1 and 2 return without reading the items.
//!
//! For nonempty input, phase 0 resets the level counter. Phase 1 increments
//! it after a successful initial check and after each level. Phase 2
//! reads it to decide when to start halving. Keep the phases in order.
//! Repeating phase 1 while the split is unfinished can start halving too
//! early.
//!
//! Keep `n`, `cap`, `underfill`, weights and boxes fixed. Make writes to
//! `work` and `cuts` visible before the next dispatch and wait for phase 3
//! writes to be visible before reading the offsets. To retry or change
//! the input, restart at phase 0.
//!
//! ```wesl
//! public import workgroup::context::WORKGROUP_SIZE;
//! import nibe_gpu::device::weighted_runs::weighted_box_runs;
//! import nibe_gpu::dispatch::linear_invocation_index;
//! import nibe_gpu::geom::box::Box_3d_f32;
//!
//! struct Params { n: u32, cap: u32, phase: u32, underfill: f32 }
//!
//! @group(0) @binding(0) var<uniform> params: Params;
//! @group(0) @binding(1) var<storage, read> weights: array<u32>;
//! @group(0) @binding(2) var<storage, read> boxes: array<Box_3d_f32>;
//! @group(0) @binding(3) var<storage, read_write> work: array<u32>;
//! @group(0) @binding(4) var<storage, read_write> cuts: array<u32>;
//!
//! @compute @workgroup_size(WORKGROUP_SIZE)
//! fn split(@builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u,
//!          @builtin(local_invocation_index) lane: u32) {
//!     let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
//!     weighted_box_runs(params.n, params.cap, params.underfill, params.phase, i,
//!                       &weights, &boxes, &work, &cuts);
//! }
//! ```
//!
//! When budgeting dispatch time, allow for three serial passes over the
//! tiles in phase 1. Phases 0, 2 and 3 process tiles in parallel.

import nibe_gpu::geom::box::{Box_3d_f32, box_empty_3d_f32};
import nibe_gpu::collections::search::{
    sorted_search_begin,
    sorted_search_done,
    sorted_search_probe,
    sorted_search_result,
    sorted_search_upper_step_u32
};
import nibe_gpu::math::integer::division::div_ceil_u32;

const tile_size = 256u;

// Store the next cut, run count and final run weight for every suffix.
// Moving the start left can only move the first cut left. Shrink the
// window until the new item fits, then reuse the already solved suffix
// beyond the cut. Each item leaves the window at most once.
fn summarize(
    start: u32,
    end: u32,
    header: u32,
    cap: u32,
    weights: ptr<storage, array<u32>, read>,
    work: ptr<storage, array<u32>, read_write>,
    cuts: ptr<storage, array<u32>, read_write>,
) {
    var stop = end;
    var sum = 0u;
    var i = end;
    while i > start {
        i--;
        let w = (*weights)[i];
        if w > cap {
            (*work)[header] = start;
            return;
        }
        while sum > cap - w {
            stop--;
            sum -= (*weights)[stop];
        }
        sum += w;
        (*work)[3u * i] = stop;
        var runs = 1u;
        var last = sum;
        if stop < end {
            runs += (*work)[3u * stop + 1u];
            last = (*work)[3u * stop + 2u];
        }
        (*work)[3u * i + 1u] = runs;
        (*work)[3u * i + 2u] = last;
    }
    // Only prefixes that fit an empty run can extend the incoming run.
    (*work)[header] = stop;
    var prefix = 0u;
    for(var j = start; j < stop; j++) {
        prefix += (*weights)[j];
        (*cuts)[2u + j] = prefix;
    }
}

// Resolve the first new run in each tile. Its suffix summary gives
// everything the next tile needs, even if every item starts a run.
fn resolve_tiles(
    n: u32,
    cap: u32,
    work: ptr<storage, array<u32>, read_write>,
    cuts: ptr<storage, array<u32>, read_write>,
) {
    var count = 0u;
    var carry = 0u;
    (*cuts)[0] = 0u;
    (*cuts)[1] = 0u;
    for(var start = 0u; start < n; start += tile_size) {
        let end = min(n, start + tile_size);
        let header = 3u * n + 2u * (start / tile_size);
        let stop = (*work)[header];
        if stop == start {
            return;
        }
        var first = start;
        if start != 0u {
            var search = sorted_search_begin(start, stop);
            while !sorted_search_done(search) {
                let at = sorted_search_probe(search);
                search = sorted_search_upper_step_u32(search, (*cuts)[2u + at], cap - carry);
            }
            first = sorted_search_result(search);
        }
        (*work)[header] = first;
        (*work)[header + 1u] = count;
        if first == end {
            carry += (*cuts)[end + 1u];
        } else {
            count += (*work)[3u * first + 1u];
            carry = (*work)[3u * first + 2u];
        }
    }
    (*cuts)[0] = count;
    (*cuts)[count + 1u] = n;
}

/// Performs one dispatch of the device-wide split described above.
/// Pass the same item count `n` and weight limit `cap` throughout, the
/// current `phase` (0 summarize, 1 resolve, 2 emit) and the zero-based
/// linear invocation index `i`. Each invocation calls once. Use the module's
/// storage layout with `cuts` as output. Compute only. Requires
/// `unrestricted_pointer_parameters`.
public fn weighted_runs(
    n: u32,
    cap: u32,
    phase: u32,
    i: u32,
    weights: ptr<storage, array<u32>, read>,
    work: ptr<storage, array<u32>, read_write>,
    cuts: ptr<storage, array<u32>, read_write>,
) {
    if phase == 1u {
        if i == 0u {
            resolve_tiles(n, cap, work, cuts);
        }
        return;
    }
    if i >= div_ceil_u32(n, tile_size) {
        return;
    }
    let start = tile_size * i;
    let end = min(n, start + tile_size);
    let header = 3u * n + 2u * i;
    if phase == 0u {
        summarize(start, end, header, cap, weights, work, cuts);
    } else if (*cuts)[0] != 0u {
        var pos = (*work)[header];
        var dst = (*work)[header + 1u] + 1u;
        while pos < end {
            (*cuts)[dst] = pos;
            dst++;
            pos = (*work)[3u * pos];
        }
    }
}

// `work` stores one half-area per item, then one 72-word record per tile,
// then a single level counter shared by all tiles. The first eight words
// of each record mark run starts, one bit per item. The offsets below
// count words from the start of the record.
const record_words = 72u;
const no_index = 0xffffffffu;
// First start index in the tile (`no_index` if none), the start of the
// part that continues past the tile's end, and the number of starts in
// the tile. The second is kept current only while such a part exists.
const rec_first = 8u;
const rec_last = 9u;
const rec_starts = 10u;
// Set to 1 if any item in this tile is too heavy to fit in a run.
const rec_invalid = 11u;
// Count of parts over the cap that fit entirely within this tile.
const rec_open = 12u;
// Number of starts before this tile, used to place its output offsets.
const rec_base = 13u;
// Start of the part containing the tile's first item and exclusive end
// of the part containing its last item.
const rec_enter = 14u;
const rec_leave = 15u;
// The head covers items before the first start, or the whole tile if
// there is no start. The tail runs from `rec_last` to the tile end.
const rec_head = 16u;
const rec_tail = 24u;
// Totals outside this tile for the parts that continue across its left
// and right edges, respectively.
const rec_before = 32u;
const rec_after = 40u;
// Best cuts for parts crossing the tile edges. Each slot holds four cut
// words followed by the eight-word head or tail total if that cut wins.
const rec_head_cut = 48u;
const rec_tail_cut = 60u;

// A bounding box and an exact weight sum. For a positive cap, `weight.x`
// counts full caps and `weight.y` holds the remainder. Both are zero for
// valid input at cap zero.
struct Total {
    box: Box_3d_f32,
    weight: vec2u,
}

// A cut before item `at`. Bit 0 marks a wasted run. Bits 1 and 2 mark
// the left and right sides respectively if they still exceed the cap.
// `spread` is the absolute difference in item counts across the cut.
struct Cut {
    at: u32,
    cost: f32,
    bits: u32,
    spread: u32,
}

fn weight_add(a: vec2u, b: vec2u, cap: u32) -> vec2u {
    let carry = b.y != 0u && b.y >= cap - a.y;
    return vec2u(a.x + b.x + u32(carry), select(a.y + b.y, b.y - (cap - a.y), carry));
}

// Subtract a weight no greater than `whole`, borrowing one full cap if
// the remainder is too small.
fn weight_sub(whole: vec2u, part: vec2u, cap: u32) -> vec2u {
    let borrow = whole.y < part.y;
    return vec2u(
            whole.x - part.x - u32(borrow),
            select(whole.y - part.y, cap - (part.y - whole.y), borrow),
        );
}

fn weight_over(w: vec2u) -> bool {
    return w.x > 1u || (w.x == 1u && w.y != 0u);
}

fn weight_f32(w: vec2u, cap: u32) -> f32 {
    return f32(w.x) * f32(cap) + f32(w.y);
}

fn half_area(box: Box_3d_f32) -> f32 {
    let d = box.high - box.low;
    return d.x * d.y + d.y * d.z + d.z * d.x;
}

fn total_empty() -> Total {
    return Total(box_empty_3d_f32(), vec2u(0u));
}

fn total_merge(a: Total, b: Total, cap: u32) -> Total {
    return Total(
            Box_3d_f32(min(a.box.low, b.box.low), max(a.box.high, b.box.high)),
            weight_add(a.weight, b.weight, cap),
        );
}

fn total_item(
    k: u32,
    cap: u32,
    weights: ptr<storage, array<u32>, read>,
    boxes: ptr<storage, array<Box_3d_f32>, read>,
) -> Total {
    let w = (*weights)[k];
    let full = w == cap && cap != 0u;
    return Total((*boxes)[k], vec2u(u32(full), select(w, 0u, full)));
}

fn total_load(work: ptr<storage, array<u32>, read_write>, at: u32) -> Total {
    let low = vec3u((*work)[at], (*work)[at + 1u], (*work)[at + 2u]);
    let high = vec3u((*work)[at + 3u], (*work)[at + 4u], (*work)[at + 5u]);
    return Total(
            Box_3d_f32(bitcast<vec3f>(low), bitcast<vec3f>(high)),
            vec2u((*work)[at + 6u], (*work)[at + 7u]),
        );
}

fn total_store(work: ptr<storage, array<u32>, read_write>, at: u32, total: Total) {
    let low = bitcast<vec3u>(total.box.low);
    let high = bitcast<vec3u>(total.box.high);
    (*work)[at] = low.x;
    (*work)[at + 1u] = low.y;
    (*work)[at + 2u] = low.z;
    (*work)[at + 3u] = high.x;
    (*work)[at + 4u] = high.y;
    (*work)[at + 5u] = high.z;
    (*work)[at + 6u] = total.weight.x;
    (*work)[at + 7u] = total.weight.y;
}

fn cut_load(work: ptr<storage, array<u32>, read_write>, at: u32) -> Cut {
    return Cut((*work)[at], bitcast<f32>((*work)[at + 1u]), (*work)[at + 2u], (*work)[at + 3u]);
}

fn cut_store(work: ptr<storage, array<u32>, read_write>, at: u32, cut: Cut) {
    (*work)[at] = cut.at;
    (*work)[at + 1u] = bitcast<u32>(cut.cost);
    (*work)[at + 2u] = cut.bits;
    (*work)[at + 3u] = cut.spread;
}

// Compare cost first, then waste, then distance from the middle. Callers
// visit cuts in index order, so keeping `best` on a tie picks the first.
fn cut_beats(cut: Cut, best: Cut) -> bool {
    let waste = cut.bits & 1u;
    let best_waste = best.bits & 1u;
    let tie = waste < best_waste || (waste == best_waste && cut.spread < best.spread);
    return cut.cost < best.cost || (cut.cost == best.cost && tie);
}

fn starts_at(work: ptr<storage, array<u32>, read_write>, block: u32, k: u32) -> bool {
    return (((*work)[block + ((k & 255u) >> 5u)] >> (k & 31u)) & 1u) != 0u;
}

fn mark_start(work: ptr<storage, array<u32>, read_write>, block: u32, k: u32) {
    (*work)[block + ((k & 255u) >> 5u)] |= 1u << (k & 31u);
}

// Phase 0 totals each tile and flags any item that cannot fit on its own.
// The whole list starts as a single part.
fn box_prepare(
    n: u32,
    cap: u32,
    i: u32,
    weights: ptr<storage, array<u32>, read>,
    boxes: ptr<storage, array<Box_3d_f32>, read>,
    work: ptr<storage, array<u32>, read_write>,
) {
    let start = tile_size * i;
    let end = min(n, start + tile_size);
    let block = n + record_words * i;
    var whole = total_empty();
    var invalid = 0u;
    for(var k = start; k < end; k++) {
        if (*weights)[k] > cap {
            invalid = 1u;
        }
        whole = total_merge(whole, total_item(k, cap, weights, boxes), cap);
    }
    // Clear all start bits except the one for item 0.
    for(var word = 0u; word < 8u; word++) {
        (*work)[block + word] = u32(i == 0u && word == 0u);
    }
    // Only the first tile has a start, so its total belongs to the tail.
    // Every other tile belongs entirely to the head.
    (*work)[block + rec_first] = select(no_index, 0u, i == 0u);
    (*work)[block + rec_last] = select(no_index, 0u, i == 0u);
    (*work)[block + rec_starts] = u32(i == 0u);
    (*work)[block + rec_invalid] = invalid;
    (*work)[block + rec_open] = u32(n <= tile_size && weight_over(whole.weight));
    if i == 0u {
        total_store(work, block + rec_head, total_empty());
        total_store(work, block + rec_tail, whole);
    } else {
        total_store(work, block + rec_head, whole);
        total_store(work, block + rec_tail, total_empty());
    }
    (*work)[block + rec_head_cut] = no_index;
    (*work)[block + rec_tail_cut] = no_index;
}

// Mark the winning cut of a part `[a, b)` spanning tiles. Return the number
// of new parts over the cap that lie entirely within one tile.
fn box_apply(n: u32, cut: Cut, a: u32, b: u32, work: ptr<storage, array<u32>, read_write>) -> u32 {
    let tile = cut.at / tile_size;
    let start = tile_size * tile;
    let end = min(n, start + tile_size);
    let block = n + record_words * tile;
    let first = (*work)[block + rec_first];
    mark_start(work, block, cut.at);
    (*work)[block + rec_starts] += 1u;
    // A new first or last start changes the tile's head or tail. Phase 2
    // saved both totals when the tile had no starts.
    if first == no_index || cut.at < first {
        (*work)[block + rec_first] = cut.at;
        total_store(work, block + rec_head, total_load(work, block + rec_head_cut + 4u));
    }
    if first == no_index || cut.at > first {
        (*work)[block + rec_last] = cut.at;
        total_store(work, block + rec_tail, total_load(work, block + rec_tail_cut + 4u));
    }
    // Check the tile containing the last item on the left. When the cut
    // falls at the start of a tile, that item is in the previous tile.
    let left_within = a >= ((cut.at - 1u) & ~255u);
    let right_within = b <= end;
    return u32(left_within) * ((cut.bits >> 1u) & 1u) + u32(right_within) * ((cut.bits >> 2u) & 1u);
}

// Phase 1 chooses cuts for parts that span tiles. It then counts starts
// and unfinished parts and supplies the totals each tile needs from its
// neighbours for the next level.
fn box_resolve(
    n: u32,
    cap: u32,
    work: ptr<storage, array<u32>, read_write>,
    cuts: ptr<storage, array<u32>, read_write>,
) {
    if n == 0u {
        (*cuts)[0] = 0u;
        (*cuts)[1] = 0u;
        return;
    }
    if (*cuts)[0] != 0u || (*cuts)[1] == 0u {
        return;
    }
    let tiles = div_ceil_u32(n, tile_size);
    var open = 0u;

    // A start ends the preceding part. Compare its last candidate with
    // those from earlier tiles before applying the winning cut.
    var best = Cut(no_index, 0.0, 0u, 0u);
    var part_start = 0u;
    for(var tile = 0u; tile < tiles; tile++) {
        let start = tile_size * tile;
        let block = n + record_words * tile;
        if (*work)[block + rec_invalid] != 0u {
            (*cuts)[1] = 0u;
            return;
        }
        let first = (*work)[block + rec_first];
        if first != start {
            let cut = cut_load(work, block + rec_head_cut);
            if cut.at != no_index && (best.at == no_index || cut_beats(cut, best)) {
                best = cut;
            }
        }
        if first != no_index {
            if best.at != no_index {
                open += box_apply(n, best, part_start, first, work);
            }
            part_start = (*work)[block + rec_last];
            best = cut_load(work, block + rec_tail_cut);
        }
        (*work)[block + rec_head_cut] = no_index;
        (*work)[block + rec_tail_cut] = no_index;
    }
    if best.at != no_index {
        open += box_apply(n, best, part_start, n, work);
    }

    // Walk forward to give each tile the portion of its first part that
    // lies before the tile. Count starts to find each tile's output range.
    var run = total_empty();
    var starts = 0u;
    part_start = 0u;
    for(var tile = 0u; tile < tiles; tile++) {
        let start = tile_size * tile;
        let block = n + record_words * tile;
        let first = (*work)[block + rec_first];
        (*work)[block + rec_base] = starts;
        starts += (*work)[block + rec_starts];
        open += (*work)[block + rec_open];
        if first == start {
            total_store(work, block + rec_before, total_empty());
            (*work)[block + rec_enter] = start;
        } else {
            total_store(work, block + rec_before, run);
            (*work)[block + rec_enter] = part_start;
        }
        run = total_merge(run, total_load(work, block + rec_head), cap);
        if first != no_index {
            // Count a part here only if its first and last items are in
            // different tiles.
            if first != 0u && part_start < ((first - 1u) & ~255u) && weight_over(run.weight) {
                open++;
            }
            run = total_load(work, block + rec_tail);
            part_start = (*work)[block + rec_last];
        }
    }
    if part_start < ((n - 1u) & ~255u) && weight_over(run.weight) {
        open++;
    }

    // Walk backward to give each tile the portion of its last part that
    // lies beyond the tile.
    var part_end = n;
    var enters = false;
    for(var tile = tiles; tile > 0u;) {
        tile--;
        let start = tile_size * tile;
        let block = n + record_words * tile;
        let first = (*work)[block + rec_first];
        if !enters {
            run = total_empty();
            part_end = min(n, start + tile_size);
        }
        total_store(work, block + rec_after, run);
        (*work)[block + rec_leave] = part_end;
        let head = total_load(work, block + rec_head);
        if first != no_index {
            run = head;
            part_end = first;
        } else {
            run = total_merge(run, head, cap);
        }
        enters = first != start;
    }

    // Save the run count and exclusive end once all parts fit. Until
    // then, leave the count at zero and report how many parts need cuts.
    if open == 0u {
        (*cuts)[0] = starts;
        (*cuts)[1] = 0u;
        (*cuts)[starts + 1u] = n;
    } else {
        (*cuts)[1] = open;
    }
    // Count the initial pass as well as each level resolved here.
    (*work)[n + record_words * tiles] += 1u;
}

// Phase 2 finds the best cut in this tile for each part over the cap.
// Apply a cut locally if the whole part is here. Otherwise phase 1 must
// compare candidates from all the tiles the part touches.
fn box_split(
    n: u32,
    cap: u32,
    underfill: f32,
    i: u32,
    weights: ptr<storage, array<u32>, read>,
    boxes: ptr<storage, array<Box_3d_f32>, read>,
    work: ptr<storage, array<u32>, read_write>,
) {
    let start = tile_size * i;
    let end = min(n, start + tile_size);
    let block = n + record_words * i;
    let enter = (*work)[block + rec_enter];
    let leave = (*work)[block + rec_leave];
    let before = total_load(work, block + rec_before);
    let after = total_load(work, block + rec_after);
    let strength = clamp(underfill, 0.0, 4294967296.0);
    // Subtract the initial phase 1 pass to get the zero-based level.
    // The bit length of `n - 1` is `ceil(log2(n))`. Twice that many levels
    // allow any cut between items.
    let level = (*work)[n + record_words * div_ceil_u32(n, tile_size)] - 1u;
    let free = level < 2u * (32u - countLeadingZeros(n - 1u));
    var head = Cut(no_index, 0.0, 0u, 0u);
    var tail = Cut(no_index, 0.0, 0u, 0u);
    var added = 0u;
    var open = 0u;

    var p = start;
    while p < end {
        // Find the part's range `[p, stop)` here and `[a, b)` across all tiles.
        var stop = p + 1u;
        while stop < end && !starts_at(work, block, stop) {
            stop++;
        }
        let from_before = p == start && enter < start;
        let to_after = stop == end && leave > end;
        let a = select(p, enter, from_before);
        let b = select(stop, leave, to_after);

        // Walk backward so each possible cut before item `k` has the
        // half-area of its entire right side ready in `work[k]`.
        var right = total_empty();
        if to_after {
            right = after;
        }
        for(var k = stop; k > p;) {
            k--;
            right = total_merge(right, total_item(k, cap, weights, boxes), cap);
            (*work)[k] = bitcast<u32>(half_area(right.box));
        }
        var whole = right;
        if from_before {
            whole = total_merge(before, right, cap);
        }

        if weight_over(whole.weight) {
            // Each side needs one item on a free level and half the part,
            // rounded down, thereafter. Use the full range across all tiles.
            let margin = select((b - a) >> 1u, 1u, free);
            let fine = strength * half_area(whole.box) * f32(cap);
            var left = total_empty();
            if from_before {
                left = before;
            }
            var best = Cut(no_index, 0.0, 0u, 0u);
            for(var k = p; k < stop; k++) {
                if k - a >= margin && b - k >= margin {
                    let rest = weight_sub(whole.weight, left.weight, cap);
                    // A cut wastes a run if both sides have leftover weight
                    // and the two remainders fit in one run.
                    let wasted = left.weight.y != 0u && rest.y != 0u
                        && rest.y <= cap - left.weight.y;
                    var cost = half_area(left.box) * weight_f32(left.weight, cap)
                        + bitcast<f32>((*work)[k]) * weight_f32(rest, cap);
                    if wasted {
                        cost += fine;
                    }
                    let bits = u32(wasted) | (u32(weight_over(left.weight)) << 1u)
                        | (u32(weight_over(rest)) << 2u);
                    let cut = Cut(k, cost, bits, max(k - a, b - k) - min(k - a, b - k));
                    if best.at == no_index || cut_beats(cut, best) {
                        best = cut;
                    }
                }
                left = total_merge(left, total_item(k, cap, weights, boxes), cap);
            }

            // Save candidates for parts crossing a tile edge. For a local
            // cut, count the children that still need splitting.
            if best.at != no_index {
                if from_before {
                    head = best;
                } else if to_after {
                    tail = best;
                } else {
                    mark_start(work, block, best.at);
                    added++;
                    open += ((best.bits >> 1u) & 1u) + ((best.bits >> 2u) & 1u);
                }
            }
        }
        p = stop;
    }

    // Save the new head total in case phase 1 chooses this cut.
    if head.at != no_index {
        var sum = total_empty();
        for(var k = start; k < head.at; k++) {
            sum = total_merge(sum, total_item(k, cap, weights, boxes), cap);
        }
        total_store(work, block + rec_head_cut + 4u, sum);
    }
    // Save the new tail total too. With no existing start, a winning head
    // cut also creates the tail.
    var tail_from = tail.at;
    if (*work)[block + rec_first] == no_index {
        tail_from = head.at;
    }
    if tail_from != no_index {
        var sum = total_empty();
        for(var k = tail_from; k < end; k++) {
            sum = total_merge(sum, total_item(k, cap, weights, boxes), cap);
        }
        total_store(work, block + rec_tail_cut + 4u, sum);
    }
    cut_store(work, block + rec_head_cut, head);
    cut_store(work, block + rec_tail_cut, tail);
    (*work)[block + rec_starts] += added;
    (*work)[block + rec_open] = open;
}

/// Runs one phase of a device-wide split into consecutive runs of weight
/// at most `cap`. The split favours small bounding boxes. Use [`weighted_runs`]
/// when the fewest runs matter most.
///
/// Supply `n` weights and matching boxes in input order. Use `work` for
/// temporary storage and `cuts` for the count and offsets as described in
/// "Box run buffers". Keep the inputs fixed across dispatches.
///
/// `underfill` controls the penalty for wasting a run. The function clamps
/// it to 0 through 2^32. Use 0 to compare weighted areas alone before
/// breaking ties. Values from 0.1 to 1 increasingly favour fuller runs.
/// At 2^32, a cut wastes a run only if every allowed cut does. See "Box runs"
/// for the cost and tie rules.
///
/// Each invocation calls once with its zero-based linear index `i` and the
/// current `phase`. Follow "Box run dispatch order" for phases 0 (prepare),
/// 1 (resolve), 2 (split) and 3 (emit). Other phase values do nothing.
///
/// Compute stage only. Requires `unrestricted_pointer_parameters`.
public fn weighted_box_runs(
    n: u32,
    cap: u32,
    underfill: f32,
    phase: u32,
    i: u32,
    weights: ptr<storage, array<u32>, read>,
    boxes: ptr<storage, array<Box_3d_f32>, read>,
    work: ptr<storage, array<u32>, read_write>,
    cuts: ptr<storage, array<u32>, read_write>,
) {
    if phase == 1u {
        if i == 0u {
            box_resolve(n, cap, work, cuts);
        }
        return;
    }
    if phase == 0u && i == 0u {
        (*cuts)[0] = 0u;
        (*cuts)[1] = min(n, 1u);
        // Reset the shared counter once. Empty input never uses it.
        if n != 0u {
            (*work)[n + record_words * div_ceil_u32(n, tile_size)] = 0u;
        }
    }
    if i >= div_ceil_u32(n, tile_size) {
        return;
    }
    if phase == 0u {
        box_prepare(n, cap, i, weights, boxes, work);
    } else if phase == 2u {
        if (*cuts)[0] == 0u && (*cuts)[1] != 0u {
            box_split(n, cap, underfill, i, weights, boxes, work);
        }
    } else if phase == 3u && (*cuts)[0] != 0u {
        let block = n + record_words * i;
        var dst = (*work)[block + rec_base] + 1u;
        let end = min(n, tile_size * i + tile_size);
        for(var k = tile_size * i; k < end; k++) {
            if starts_at(work, block, k) {
                (*cuts)[dst] = k;
                dst++;
            }
        }
    }
}

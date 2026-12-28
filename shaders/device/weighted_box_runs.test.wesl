// Generated from src/shaders/device/weighted_box_runs.test.wesl.j2. Do not edit.
import workgroup::context::WORKGROUP_SIZE;
import nibe_gpu::device::weighted_runs::{weighted_box_runs, weighted_runs};
import nibe_gpu::dispatch::linear_invocation_index;
import nibe_gpu::geom::box::Box_3d_f32;
import nibe_gpu::math::integer::division::div_ceil_u32;

@group(1) @binding(0)
var<storage, read_write> seed: array<u32>;
@group(1) @binding(1)
var<storage, read> weights: array<u32>;
@group(1) @binding(2)
var<storage, read_write> box_seed: array<u32>;
@group(1) @binding(3)
var<storage, read> boxes: array<Box_3d_f32>;
@group(1) @binding(4)
var<storage, read_write> work: array<u32>;
@group(1) @binding(5)
var<storage, read_write> cuts: array<u32>;
@group(1) @binding(6)
var<storage, read_write> marks: array<u32>;

fn put_box(i: u32, low: vec3f, high: vec3f) {
    let a = bitcast<vec3u>(low);
    let b = bitcast<vec3u>(high);
    box_seed[8u * i] = a.x;
    box_seed[8u * i + 1u] = a.y;
    box_seed[8u * i + 2u] = a.z;
    box_seed[8u * i + 4u] = b.x;
    box_seed[8u * i + 5u] = b.y;
    box_seed[8u * i + 6u] = b.z;
}

// Set the x bounds to `x` and `x + 1`. The other two sides have length 1,
// so a row spanning distance `d` along x has half-area `2*d + 1`.
fn put_cube(i: u32, x: f32) {
    put_box(i, vec3f(x, 0.0, 0.0), vec3f(x + 1.0, 1.0, 1.0));
}

// Leave a gap of 97 units between the first three cubes and the last
// seven. Cutting at the gap keeps both bounding boxes small.
fn fill_gap(lane: u32) {
    if lane != 0u {
        return;
    }
    for(var i = 0u; i < 10u; i++) {
        put_cube(i, f32(i) + select(0.0, 97.0, i >= 3u));
    }
}

// Double the starting x coordinate at each step so a few distant items
// can dominate the cost of a cut. The largest is 2^23, so `x + 1` is exact.
fn fill_doubling(lane: u32) {
    if lane != 0u {
        return;
    }
    for(var i = 0u; i < 24u; i++) {
        put_cube(i, f32(1u << i));
    }
}

// A gap of 99 units separates the first cube from the other nine.
// The cheapest first cut leaves that one cube on its own.
fn fill_outlier(lane: u32) {
    if lane != 0u {
        return;
    }
    for(var i = 0u; i < 10u; i++) {
        put_cube(i, f32(i) + select(0.0, 99.0, i >= 1u));
    }
}

// Alternate between two positions 10 units apart. Every group of two
// or more consecutive cubes spans both positions. Only isolating one
// cube can reduce the weighted area when each item weighs 1.
fn fill_alternating(lane: u32) {
    if lane != 0u {
        return;
    }
    for(var i = 0u; i < 32u; i++) {
        put_cube(i, f32(10u * (i % 2u)));
    }
}

// A gap of 99 units separates the first cube from a row of twelve.
fn fill_far_row(lane: u32) {
    if lane != 0u {
        return;
    }
    for(var i = 0u; i < 13u; i++) {
        put_cube(i, f32(i) + select(0.0, 99.0, i >= 1u));
    }
}

// Each box extends from -2^28 to 2^28 on y and z. Vary the x ranges
// so the whole list spans the same limits on x but cuts differ in cost.
fn fill_domain_edge(lane: u32) {
    if lane != 0u {
        return;
    }
    let p = 268435456.0;
    let x = array<vec2f, 6>(
            vec2f(-134217728.0, p),
            vec2f(134217728.0, p),
            vec2f(-201326592.0, -134217728.0),
            vec2f(-201326592.0, 134217728.0),
            vec2f(-p, -134217728.0),
            vec2f(-p, -134217728.0),
        );
    for(var i = 0u; i < 6u; i++) {
        put_box(i, vec3f(x[i].x, -p, -p), vec3f(x[i].y, p, p));
    }
}

fn fill_invalid(lane: u32) {
    if lane == 0u {
        seed[512] = 11u;
    }
}

// Weight 2 in the first tile and weight 1 in the second.
fn fill_step(lane: u32) {
    for(var i = 256u + lane; i < 512u; i += WORKGROUP_SIZE) {
        seed[i] = 1u;
    }
}

fn mixed_weight(i: u32) -> u32 {
    return (i * 13u + i / 17u) % 4u;
}

// Vary the weights, positions and box sizes across five tiles. Small
// integers keep the costs exact in `f32` for all three penalty values.
fn fill_mixed(lane: u32) {
    for(var i = lane; i < 1100u; i += WORKGROUP_SIZE) {
        seed[i] = mixed_weight(i);
        // Shift the range of x coordinates by one unit every 100 items.
        let low = vec3u(
                (i / 100u) + (i * 7u) % 3u,
                (i * 5u + i / 9u) % 13u,
                (i * 11u + i / 31u) % 12u,
            );
        let size = vec3u(1u + i % 2u, 1u + (i / 3u) % 2u, 1u + (i / 7u) % 3u);
        put_box(i, vec3f(low), vec3f(low + size));
    }
}

fn half_area(low: vec3f, high: vec3f) -> f32 {
    let d = high - low;
    return d.x * d.y + d.y * d.z + d.z * d.x;
}

fn empty_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(0u, 0u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn empty_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(0u, 0u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn empty_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(0u, 0u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn empty_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(0u, 0u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 1u, 1u)
@buffer(box_seed, 8u, 0u)
@buffer(work, 2u, 0xdeadbeefu)
@buffer(cuts, 3u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(empty_0, 1, 1, 1)
@setup(empty_1)
@setup(empty_2, 1, 1, 1)
@setup(empty_1)
@setup(empty_3, 1, 1, 1)
fn test_empty(lane: u32) -> bool {
    let expected = array(0u, 0u);
    for(var i = 0u; i < 2u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[1] == 0xdeadbeefu && cuts[2] == 0xdeadbeefu;
}

fn singleton_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1u, 7u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn singleton_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1u, 7u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn singleton_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1u, 7u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn singleton_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1u, 7u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 1u, 7u)
@buffer(box_seed, 8u, 0u)
@buffer(work, 75u, 0xdeadbeefu)
@buffer(cuts, 4u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(singleton_0, 2, 1, 1)
@setup(singleton_1)
@setup(singleton_2, 2, 1, 1)
@setup(singleton_1)
@setup(singleton_3, 2, 1, 1)
fn test_singleton(lane: u32) -> bool {
    let expected = array(1u, 0u, 1u);
    for(var i = 0u; i < 3u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[74] == 0xdeadbeefu && cuts[3] == 0xdeadbeefu;
}

fn fits_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 513u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn fits_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 513u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn fits_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 513u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn fits_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 513u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 513u, 1u)
@buffer(box_seed, 4104u, 0u)
@buffer(work, 731u, 0xdeadbeefu)
@buffer(cuts, 516u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fits_0, 4, 1, 1)
@setup(fits_1)
@setup(fits_2, 4, 1, 1)
@setup(fits_1)
@setup(fits_2, 4, 1, 1)
@setup(fits_1)
@setup(fits_3, 4, 1, 1)
fn test_fits(lane: u32) -> bool {
    let expected = array(1u, 0u, 513u);
    for(var i = 0u; i < 3u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[730] == 0xdeadbeefu && cuts[515] == 0xdeadbeefu;
}

fn zeros_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 0u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn zeros_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 0u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn zeros_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 0u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn zeros_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 0u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 513u, 0u)
@buffer(box_seed, 4104u, 0u)
@buffer(work, 731u, 0xdeadbeefu)
@buffer(cuts, 516u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(zeros_0, 4, 1, 1)
@setup(zeros_1)
@setup(zeros_2, 4, 1, 1)
@setup(zeros_1)
@setup(zeros_2, 4, 1, 1)
@setup(zeros_1)
@setup(zeros_3, 4, 1, 1)
fn test_zeros(lane: u32) -> bool {
    let expected = array(1u, 0u, 513u);
    for(var i = 0u; i < 3u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[730] == 0xdeadbeefu && cuts[515] == 0xdeadbeefu;
}

fn invalid_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 10u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn invalid_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 10u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn invalid_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 10u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn invalid_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(513u, 10u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(seed, 513u, 2u)
@buffer(box_seed, 4104u, 0u)
@buffer(work, 731u, 0xdeadbeefu)
@buffer(cuts, 516u, 0xdeadbeefu)
@buffer_view(weights, seed)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_invalid)
@setup(invalid_0, 4, 1, 1)
@setup(invalid_1)
@setup(invalid_2, 4, 1, 1)
@setup(invalid_1)
@setup(invalid_2, 4, 1, 1)
@setup(invalid_1)
@setup(invalid_3, 4, 1, 1)
fn test_invalid(lane: u32) -> bool {
    let expected = array(0u, 0u);
    for(var i = 0u; i < 2u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[730] == 0xdeadbeefu && cuts[515] == 0xdeadbeefu;
}

fn gap_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn gap_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn gap_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn gap_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 10u, 1u)
@buffer(box_seed, 80u, 0u)
@buffer(work, 84u, 0xdeadbeefu)
@buffer(cuts, 13u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_gap)
@setup(gap_0, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_2, 2, 1, 1)
@setup(gap_1)
@setup(gap_3, 2, 1, 1)
fn test_gap(lane: u32) -> bool {
    let expected = array(3u, 0u, 3u, 6u, 10u);
    for(var i = 0u; i < 5u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[83] == 0xdeadbeefu && cuts[12] == 0xdeadbeefu;
}

fn gap_mild_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.25, 0u, i, &weights, &boxes, &work, &cuts);
}

fn gap_mild_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.25, 1u, i, &weights, &boxes, &work, &cuts);
}

fn gap_mild_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.25, 2u, i, &weights, &boxes, &work, &cuts);
}

fn gap_mild_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.25, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 10u, 1u)
@buffer(box_seed, 80u, 0u)
@buffer(work, 84u, 0xdeadbeefu)
@buffer(cuts, 13u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_gap)
@setup(gap_mild_0, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_2, 2, 1, 1)
@setup(gap_mild_1)
@setup(gap_mild_3, 2, 1, 1)
fn test_gap_mild(lane: u32) -> bool {
    let expected = array(3u, 0u, 3u, 6u, 10u);
    for(var i = 0u; i < 5u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[83] == 0xdeadbeefu && cuts[12] == 0xdeadbeefu;
}

fn gap_full_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn gap_full_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn gap_full_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn gap_full_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 10u, 1u)
@buffer(box_seed, 80u, 0u)
@buffer(work, 84u, 0xdeadbeefu)
@buffer(cuts, 13u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_gap)
@setup(gap_full_0, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_2, 2, 1, 1)
@setup(gap_full_1)
@setup(gap_full_3, 2, 1, 1)
fn test_gap_full(lane: u32) -> bool {
    let expected = array(2u, 0u, 5u, 10u);
    for(var i = 0u; i < 4u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[83] == 0xdeadbeefu && cuts[12] == 0xdeadbeefu;
}

fn gap_negative_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, -1.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn gap_negative_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, -1.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn gap_negative_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, -1.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn gap_negative_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, -1.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 10u, 1u)
@buffer(box_seed, 80u, 0u)
@buffer(work, 84u, 0xdeadbeefu)
@buffer(cuts, 13u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_gap)
@setup(gap_negative_0, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_2, 2, 1, 1)
@setup(gap_negative_1)
@setup(gap_negative_3, 2, 1, 1)
fn test_gap_negative(lane: u32) -> bool {
    let expected = array(3u, 0u, 3u, 6u, 10u);
    for(var i = 0u; i < 5u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[83] == 0xdeadbeefu && cuts[12] == 0xdeadbeefu;
}

fn gap_never_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0e38, 0u, i, &weights, &boxes, &work, &cuts);
}

fn gap_never_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0e38, 1u, i, &weights, &boxes, &work, &cuts);
}

fn gap_never_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0e38, 2u, i, &weights, &boxes, &work, &cuts);
}

fn gap_never_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 1.0e38, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 10u, 1u)
@buffer(box_seed, 80u, 0u)
@buffer(work, 84u, 0xdeadbeefu)
@buffer(cuts, 13u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_gap)
@setup(gap_never_0, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_2, 2, 1, 1)
@setup(gap_never_1)
@setup(gap_never_3, 2, 1, 1)
fn test_gap_never(lane: u32) -> bool {
    let expected = array(2u, 0u, 5u, 10u);
    for(var i = 0u; i < 4u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[83] == 0xdeadbeefu && cuts[12] == 0xdeadbeefu;
}

fn outlier_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn outlier_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn outlier_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn outlier_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(10u, 5u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 10u, 1u)
@buffer(box_seed, 80u, 0u)
@buffer(work, 84u, 0xdeadbeefu)
@buffer(cuts, 13u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_outlier)
@setup(outlier_0, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_2, 2, 1, 1)
@setup(outlier_1)
@setup(outlier_3, 2, 1, 1)
fn test_outlier(lane: u32) -> bool {
    let expected = array(3u, 0u, 1u, 5u, 10u);
    for(var i = 0u; i < 5u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[83] == 0xdeadbeefu && cuts[12] == 0xdeadbeefu;
}

fn one_place_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(8u, 2u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn one_place_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(8u, 2u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn one_place_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(8u, 2u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn one_place_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(8u, 2u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 8u, 1u)
@buffer(box_seed, 64u, 0u)
@buffer(work, 82u, 0xdeadbeefu)
@buffer(cuts, 11u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(one_place_0, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_2, 2, 1, 1)
@setup(one_place_1)
@setup(one_place_3, 2, 1, 1)
fn test_one_place(lane: u32) -> bool {
    let expected = array(4u, 0u, 2u, 4u, 6u, 8u);
    for(var i = 0u; i < 6u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[81] == 0xdeadbeefu && cuts[10] == 0xdeadbeefu;
}

fn across_tiles_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn across_tiles_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn across_tiles_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn across_tiles_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 600u, 1u)
@buffer(box_seed, 4800u, 0u)
@buffer(work, 818u, 0xdeadbeefu)
@buffer(cuts, 603u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(across_tiles_0, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_2, 4, 1, 1)
@setup(across_tiles_1)
@setup(across_tiles_3, 4, 1, 1)
fn test_across_tiles(lane: u32) -> bool {
    let expected = array(6u, 0u, 100u, 200u, 300u, 400u, 500u, 600u);
    for(var i = 0u; i < 8u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[817] == 0xdeadbeefu && cuts[602] == 0xdeadbeefu;
}

fn tile_edge_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(512u, 256u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn tile_edge_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(512u, 256u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn tile_edge_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(512u, 256u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn tile_edge_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(512u, 256u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(seed, 512u, 2u)
@buffer(box_seed, 4096u, 0u)
@buffer(work, 658u, 0xdeadbeefu)
@buffer(cuts, 515u, 0xdeadbeefu)
@buffer_view(weights, seed)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_step)
@setup(tile_edge_0, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_2, 3, 1, 1)
@setup(tile_edge_1)
@setup(tile_edge_3, 3, 1, 1)
fn test_tile_edge(lane: u32) -> bool {
    let expected = array(3u, 0u, 128u, 256u, 512u);
    for(var i = 0u; i < 5u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[657] == 0xdeadbeefu && cuts[514] == 0xdeadbeefu;
}

fn aligned_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1024u, 64u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn aligned_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1024u, 64u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn aligned_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1024u, 64u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn aligned_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1024u, 64u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 1024u, 1u)
@buffer(box_seed, 8192u, 0u)
@buffer(work, 1314u, 0xdeadbeefu)
@buffer(cuts, 1027u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(aligned_0, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_2, 5, 1, 1)
@setup(aligned_1)
@setup(aligned_3, 5, 1, 1)
fn test_aligned(lane: u32) -> bool {
    let expected = array(
            16u,
            0u,
            64u,
            128u,
            192u,
            256u,
            320u,
            384u,
            448u,
            512u,
            576u,
            640u,
            704u,
            768u,
            832u,
            896u,
            960u,
            1024u,
        );
    for(var i = 0u; i < 18u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[1313] == 0xdeadbeefu && cuts[1026] == 0xdeadbeefu;
}

fn pending_start_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn pending_start_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn pending_start_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn pending_start_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 600u, 1u)
@buffer(box_seed, 4800u, 0u)
@buffer(work, 818u, 0xdeadbeefu)
@buffer(cuts, 603u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(pending_start_0, 4, 1, 1)
@setup(pending_start_1)
@setup(pending_start_3, 4, 1, 1)
fn test_pending_start(lane: u32) -> bool {
    let expected = array(0u, 1u);
    for(var i = 0u; i < 2u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[817] == 0xdeadbeefu && cuts[602] == 0xdeadbeefu;
}

fn pending_one_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn pending_one_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn pending_one_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn pending_one_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 600u, 1u)
@buffer(box_seed, 4800u, 0u)
@buffer(work, 818u, 0xdeadbeefu)
@buffer(cuts, 603u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(pending_one_0, 4, 1, 1)
@setup(pending_one_1)
@setup(pending_one_2, 4, 1, 1)
@setup(pending_one_1)
@setup(pending_one_3, 4, 1, 1)
fn test_pending_one(lane: u32) -> bool {
    let expected = array(0u, 2u);
    for(var i = 0u; i < 2u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[817] == 0xdeadbeefu && cuts[602] == 0xdeadbeefu;
}

fn pending_two_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn pending_two_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn pending_two_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn pending_two_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 600u, 1u)
@buffer(box_seed, 4800u, 0u)
@buffer(work, 818u, 0xdeadbeefu)
@buffer(cuts, 603u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(pending_two_0, 4, 1, 1)
@setup(pending_two_1)
@setup(pending_two_2, 4, 1, 1)
@setup(pending_two_1)
@setup(pending_two_2, 4, 1, 1)
@setup(pending_two_1)
@setup(pending_two_3, 4, 1, 1)
fn test_pending_two(lane: u32) -> bool {
    let expected = array(0u, 2u);
    for(var i = 0u; i < 2u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[817] == 0xdeadbeefu && cuts[602] == 0xdeadbeefu;
}

fn three_levels_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn three_levels_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn three_levels_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn three_levels_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(weights, 600u, 1u)
@buffer(box_seed, 4800u, 0u)
@buffer(work, 818u, 0xdeadbeefu)
@buffer(cuts, 603u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(three_levels_0, 4, 1, 1)
@setup(three_levels_1)
@setup(three_levels_2, 4, 1, 1)
@setup(three_levels_1)
@setup(three_levels_2, 4, 1, 1)
@setup(three_levels_1)
@setup(three_levels_2, 4, 1, 1)
@setup(three_levels_1)
@setup(three_levels_3, 4, 1, 1)
fn test_three_levels(lane: u32) -> bool {
    let expected = array(6u, 0u, 100u, 200u, 300u, 400u, 500u, 600u);
    for(var i = 0u; i < 8u; i++) {
        if cuts[i] != expected[i] {
            return false;
        }
    }
    return work[817] == 0xdeadbeefu && cuts[602] == 0xdeadbeefu;
}

fn greedy_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    weighted_runs(
        10u,
        5u,
        0u,
        linear_invocation_index(group, grid, lane, WORKGROUP_SIZE),
        &weights,
        &work,
        &cuts,
    );
}

fn greedy_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    weighted_runs(
        10u,
        5u,
        1u,
        linear_invocation_index(group, grid, lane, WORKGROUP_SIZE),
        &weights,
        &work,
        &cuts,
    );
}

fn greedy_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    weighted_runs(
        10u,
        5u,
        2u,
        linear_invocation_index(group, grid, lane, WORKGROUP_SIZE),
        &weights,
        &work,
        &cuts,
    );
}

// With the weights from the gap case, the greedy split fills the first
// run with five items. Two of them lie across the gap.
@buffer(weights, 10u, 1u)
@buffer(work, 32u, 0u)
@buffer(cuts, 12u, 0u)
@expects(array<u32, 4>(2u, 0u, 5u, 10u))
@setup(greedy_0, 2, 1, 1)
@setup(greedy_1)
@setup(greedy_2, 2, 1, 1)
fn test_greedy_runs_straddle_gap(lane: u32) -> array<u32, 4> {
    return array<u32, 4>(cuts[0], cuts[1], cuts[2], cuts[3]);
}

fn heavy_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn heavy_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn heavy_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn heavy_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

// The total is three full caps plus 1, too large for `u32`. All costs
// are zero. Items 0 and 1 fill one run exactly, so cutting before item 2
// avoids waste. For the last three items both cuts tie and index 4 wins.
@buffer(weights, array(0xfffffffeu, 1u, 0xffffffffu, 0x80000000u, 0x7fffffffu, 1u))
@buffer(box_seed, 48u, 0u)
@buffer(work, 80u, 0xdeadbeefu)
@buffer(cuts, 9u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(array<u32, 6>(4u, 0u, 2u, 3u, 4u, 6u))
@setup(heavy_0, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_2, 2, 1, 1)
@setup(heavy_1)
@setup(heavy_3, 2, 1, 1)
fn test_heavy(lane: u32) -> array<u32, 6> {
    return array<u32, 6>(cuts[0], cuts[1], cuts[2], cuts[3], cuts[4], cuts[5]);
}

fn domain_edge_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 1.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn domain_edge_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 1.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn domain_edge_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 1.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn domain_edge_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(6u, 4294967295u, 1.0, 3u, i, &weights, &boxes, &work, &cuts);
}

// Every first cut wastes a run, so each cost includes the same penalty.
// At these coordinate and weight limits the costs exceed 2^93. The
// cheapest cut is before item 4, then the left part splits before item 2
// and finally before item 1. A tie on the first cut would pick item 3.
@buffer(weights, array(0x80000000u, 0xffffffffu, 0u, 0xaaaaaaaau, 0x7fffffffu, 0x40000000u))
@buffer(box_seed, 48u, 0u)
@buffer(work, 80u, 0xdeadbeefu)
@buffer(cuts, 9u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(array<u32, 6>(4u, 0u, 1u, 2u, 4u, 6u))
@setup(fill_domain_edge)
@setup(domain_edge_0, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_2, 2, 1, 1)
@setup(domain_edge_1)
@setup(domain_edge_3, 2, 1, 1)
fn test_domain_edge(lane: u32) -> array<u32, 6> {
    return array<u32, 6>(cuts[0], cuts[1], cuts[2], cuts[3], cuts[4], cuts[5]);
}

fn peeling_0(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(32u, 1u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn peeling_1(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(32u, 1u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn peeling_2(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(32u, 1u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn peeling_3(lane: u32, @builtin(workgroup_id) group: vec3u, @builtin(num_workgroups) grid: vec3u) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(32u, 1u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

// Isolating one item per level would take 31 levels. After 10 such cuts,
// halving splits the remaining 22 items into singletons in 5 more levels.
// That is exactly the bound of 15, so halving cannot start a level late.
@buffer(weights, 32u, 1u)
@buffer(box_seed, 256u, 0u)
@buffer(work, 106u, 0xdeadbeefu)
@buffer(cuts, 35u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_alternating)
@setup(peeling_0, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_2, 2, 1, 1)
@setup(peeling_1)
@setup(peeling_3, 2, 1, 1)
fn test_peeling_finishes_by_halving(lane: u32) -> bool {
    for(var i = 0u; i <= 32u; i++) {
        if cuts[i + 1u] != i {
            return false;
        }
    }
    return cuts[0] == 32u;
}

fn underfill_eight_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 8.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn underfill_eight_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 8.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn underfill_eight_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 8.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn underfill_eight_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 8.0, 3u, i, &weights, &boxes, &work, &cuts);
}

// The list weighs 12 caps. Cutting off the distant first item wastes a
// run but saves about 11 caps' worth of cost, so it wins at 8 and loses
// at 64. The only cut that wastes nothing is before the last item. Two
// levels later the first choice leaves two parts over the cap and the
// second leaves one.
@buffer(weights, array(3u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 2u, 5u))
@buffer(box_seed, 104u, 0u)
@buffer(work, 87u, 0xdeadbeefu)
@buffer(cuts, 16u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(vec2u(0u, 2u))
@setup(fill_far_row)
@setup(underfill_eight_0, 2, 1, 1)
@setup(underfill_eight_1)
@setup(underfill_eight_2, 2, 1, 1)
@setup(underfill_eight_1)
@setup(underfill_eight_2, 2, 1, 1)
@setup(underfill_eight_1)
@setup(underfill_eight_3, 2, 1, 1)
fn test_underfill_eight(lane: u32) -> vec2u {
    return vec2u(cuts[0], cuts[1]);
}

fn underfill_above_eight_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 64.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn underfill_above_eight_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 64.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn underfill_above_eight_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 64.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn underfill_above_eight_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(13u, 5u, 64.0, 3u, i, &weights, &boxes, &work, &cuts);
}

// The list weighs 12 caps. Cutting off the distant first item wastes a
// run but saves about 11 caps' worth of cost, so it wins at 8 and loses
// at 64. The only cut that wastes nothing is before the last item. Two
// levels later the first choice leaves two parts over the cap and the
// second leaves one.
@buffer(weights, array(3u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 5u, 2u, 5u))
@buffer(box_seed, 104u, 0u)
@buffer(work, 87u, 0xdeadbeefu)
@buffer(cuts, 16u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(vec2u(0u, 1u))
@setup(fill_far_row)
@setup(underfill_above_eight_0, 2, 1, 1)
@setup(underfill_above_eight_1)
@setup(underfill_above_eight_2, 2, 1, 1)
@setup(underfill_above_eight_1)
@setup(underfill_above_eight_2, 2, 1, 1)
@setup(underfill_above_eight_1)
@setup(underfill_above_eight_3, 2, 1, 1)
fn test_underfill_above_eight(lane: u32) -> vec2u {
    return vec2u(cuts[0], cuts[1]);
}

fn doubling_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(24u, 1u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn doubling_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(24u, 1u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn doubling_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(24u, 1u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn doubling_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(24u, 1u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

// The widening gaps favour uneven cuts. With a cap of 1, all 24 items
// must have their own runs by the end of level 15.
@buffer(weights, 24u, 1u)
@buffer(box_seed, 192u, 0u)
@buffer(work, 98u, 0xdeadbeefu)
@buffer(cuts, 27u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_doubling)
@setup(doubling_0, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_2, 2, 1, 1)
@setup(doubling_1)
@setup(doubling_3, 2, 1, 1)
fn test_doubling(lane: u32) -> bool {
    for(var i = 0u; i <= 24u; i++) {
        if cuts[i + 1u] != i {
            return false;
        }
    }
    return cuts[0] == 24u;
}

fn unfinished_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn unfinished_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn unfinished_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn unfinished_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(600u, 100u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

// Two parts still exceed the cap after two levels. Phase 3 must preserve
// both status words and leave the next word untouched.
@buffer(weights, 600u, 1u)
@buffer(box_seed, 4800u, 0u)
@buffer(work, 818u, 0xdeadbeefu)
@buffer(cuts, 603u, 0xdeadbeefu)
@buffer_view(boxes, box_seed)
@expects(array<u32, 3>(0u, 2u, 0xdeadbeefu))
@setup(unfinished_0, 4, 1, 1)
@setup(unfinished_1)
@setup(unfinished_2, 4, 1, 1)
@setup(unfinished_1)
@setup(unfinished_2, 4, 1, 1)
@setup(unfinished_1)
@setup(unfinished_3, 4, 1, 1)
fn test_unfinished_emit_writes_nothing(lane: u32) -> array<u32, 3> {
    return array<u32, 3>(cuts[0], cuts[1], cuts[2]);
}

fn mixed_small_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 5u, 0.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_small_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 5u, 0.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_small_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 5u, 0.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_small_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 5u, 0.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(seed, 1100u, 0u)
@buffer(box_seed, 8800u, 0u)
@buffer(marks, 1101u, 0u)
@buffer(work, 1462u, 0xdeadbeefu)
@buffer(cuts, 1103u, 0xdeadbeefu)
@buffer_view(weights, seed)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_mixed)
@setup(mixed_small_0, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_2, 6, 1, 1)
@setup(mixed_small_1)
@setup(mixed_small_3, 6, 1, 1)
fn test_mixed_small(lane: u32) -> bool {
    if lane != 0u {
        return true;
    }
    let n = 1100u;
    let cap = 5u;
    let underfill = 0.0;
    let far = vec3f(1.0e30);
    // Compute the expected starts directly from the cut rule. Sum the
    // weights as integers and rebuild the right box for each candidate
    // without dividing the list into tiles.
    marks[0] = 1u;
    for(var level = 0u; level < 33u; level++) {
        var a = 0u;
        while a < n {
            var b = a + 1u;
            while b < n && marks[b] == 0u {
                b++;
            }
            var total = 0u;
            var low = far;
            var high = -far;
            for(var i = a; i < b; i++) {
                total += weights[i];
                low = min(low, boxes[i].low);
                high = max(high, boxes[i].high);
            }
            if total > cap {
                // For 1,100 items, the first 22 levels allow a single item
                // on either side. Later cuts must halve the part.
                var margin = 1u;
                if level >= 22u {
                    margin = (b - a) / 2u;
                }
                let fine = underfill * half_area(low, high) * f32(cap);
                var best = 0u;
                var best_cost = 0.0;
                var best_waste = 0u;
                var best_spread = 0u;
                var left = 0u;
                var left_low = far;
                var left_high = -far;
                for(var k = a + 1u; k < b; k++) {
                    left += weights[k - 1u];
                    left_low = min(left_low, boxes[k - 1u].low);
                    left_high = max(left_high, boxes[k - 1u].high);
                    if k - a < margin || b - k < margin {
                        continue;
                    }
                    var right_low = far;
                    var right_high = -far;
                    for(var i = k; i < b; i++) {
                        right_low = min(right_low, boxes[i].low);
                        right_high = max(right_high, boxes[i].high);
                    }
                    let right = total - left;
                    let waste = u32(
                            div_ceil_u32(left, cap) + div_ceil_u32(right, cap)
                            > div_ceil_u32(total, cap),
                        );
                    let cost =
                        half_area(left_low, left_high) * f32(left)
                        + half_area(right_low, right_high) * f32(right) + f32(waste) * fine;
                    let spread = max(k - a, b - k) - min(k - a, b - k);
                    var wins = best == 0u || cost < best_cost;
                    if cost == best_cost && waste < best_waste {
                        wins = true;
                    }
                    if cost == best_cost && waste == best_waste && spread < best_spread {
                        wins = true;
                    }
                    if wins {
                        best = k;
                        best_cost = cost;
                        best_waste = waste;
                        best_spread = spread;
                    }
                }
                marks[best] = 1u;
            }
            a = b;
        }
    }
    var runs = 0u;
    for(var i = 0u; i < n; i++) {
        if marks[i] != 0u {
            runs++;
            if cuts[runs] != i {
                return false;
            }
        }
    }
    return cuts[0] == runs && cuts[runs + 1u] == n && cuts[n + 2u] == 0xdeadbeefu;
}

fn mixed_medium_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 37u, 0.25, 0u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_medium_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 37u, 0.25, 1u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_medium_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 37u, 0.25, 2u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_medium_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 37u, 0.25, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(seed, 1100u, 0u)
@buffer(box_seed, 8800u, 0u)
@buffer(marks, 1101u, 0u)
@buffer(work, 1462u, 0xdeadbeefu)
@buffer(cuts, 1103u, 0xdeadbeefu)
@buffer_view(weights, seed)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_mixed)
@setup(mixed_medium_0, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_2, 6, 1, 1)
@setup(mixed_medium_1)
@setup(mixed_medium_3, 6, 1, 1)
fn test_mixed_medium(lane: u32) -> bool {
    if lane != 0u {
        return true;
    }
    let n = 1100u;
    let cap = 37u;
    let underfill = 0.25;
    let far = vec3f(1.0e30);
    // Compute the expected starts directly from the cut rule. Sum the
    // weights as integers and rebuild the right box for each candidate
    // without dividing the list into tiles.
    marks[0] = 1u;
    for(var level = 0u; level < 33u; level++) {
        var a = 0u;
        while a < n {
            var b = a + 1u;
            while b < n && marks[b] == 0u {
                b++;
            }
            var total = 0u;
            var low = far;
            var high = -far;
            for(var i = a; i < b; i++) {
                total += weights[i];
                low = min(low, boxes[i].low);
                high = max(high, boxes[i].high);
            }
            if total > cap {
                // For 1,100 items, the first 22 levels allow a single item
                // on either side. Later cuts must halve the part.
                var margin = 1u;
                if level >= 22u {
                    margin = (b - a) / 2u;
                }
                let fine = underfill * half_area(low, high) * f32(cap);
                var best = 0u;
                var best_cost = 0.0;
                var best_waste = 0u;
                var best_spread = 0u;
                var left = 0u;
                var left_low = far;
                var left_high = -far;
                for(var k = a + 1u; k < b; k++) {
                    left += weights[k - 1u];
                    left_low = min(left_low, boxes[k - 1u].low);
                    left_high = max(left_high, boxes[k - 1u].high);
                    if k - a < margin || b - k < margin {
                        continue;
                    }
                    var right_low = far;
                    var right_high = -far;
                    for(var i = k; i < b; i++) {
                        right_low = min(right_low, boxes[i].low);
                        right_high = max(right_high, boxes[i].high);
                    }
                    let right = total - left;
                    let waste = u32(
                            div_ceil_u32(left, cap) + div_ceil_u32(right, cap)
                            > div_ceil_u32(total, cap),
                        );
                    let cost =
                        half_area(left_low, left_high) * f32(left)
                        + half_area(right_low, right_high) * f32(right) + f32(waste) * fine;
                    let spread = max(k - a, b - k) - min(k - a, b - k);
                    var wins = best == 0u || cost < best_cost;
                    if cost == best_cost && waste < best_waste {
                        wins = true;
                    }
                    if cost == best_cost && waste == best_waste && spread < best_spread {
                        wins = true;
                    }
                    if wins {
                        best = k;
                        best_cost = cost;
                        best_waste = waste;
                        best_spread = spread;
                    }
                }
                marks[best] = 1u;
            }
            a = b;
        }
    }
    var runs = 0u;
    for(var i = 0u; i < n; i++) {
        if marks[i] != 0u {
            runs++;
            if cuts[runs] != i {
                return false;
            }
        }
    }
    return cuts[0] == runs && cuts[runs + 1u] == n && cuts[n + 2u] == 0xdeadbeefu;
}

fn mixed_large_0(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 700u, 1.0, 0u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_large_1(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 700u, 1.0, 1u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_large_2(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 700u, 1.0, 2u, i, &weights, &boxes, &work, &cuts);
}

fn mixed_large_3(
    lane: u32,
    @builtin(workgroup_id) group: vec3u,
    @builtin(num_workgroups) grid: vec3u,
) {
    let i = linear_invocation_index(group, grid, lane, WORKGROUP_SIZE);
    weighted_box_runs(1100u, 700u, 1.0, 3u, i, &weights, &boxes, &work, &cuts);
}

@buffer(seed, 1100u, 0u)
@buffer(box_seed, 8800u, 0u)
@buffer(marks, 1101u, 0u)
@buffer(work, 1462u, 0xdeadbeefu)
@buffer(cuts, 1103u, 0xdeadbeefu)
@buffer_view(weights, seed)
@buffer_view(boxes, box_seed)
@expects(true)
@setup(fill_mixed)
@setup(mixed_large_0, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_2, 6, 1, 1)
@setup(mixed_large_1)
@setup(mixed_large_3, 6, 1, 1)
fn test_mixed_large(lane: u32) -> bool {
    if lane != 0u {
        return true;
    }
    let n = 1100u;
    let cap = 700u;
    let underfill = 1.0;
    let far = vec3f(1.0e30);
    // Compute the expected starts directly from the cut rule. Sum the
    // weights as integers and rebuild the right box for each candidate
    // without dividing the list into tiles.
    marks[0] = 1u;
    for(var level = 0u; level < 33u; level++) {
        var a = 0u;
        while a < n {
            var b = a + 1u;
            while b < n && marks[b] == 0u {
                b++;
            }
            var total = 0u;
            var low = far;
            var high = -far;
            for(var i = a; i < b; i++) {
                total += weights[i];
                low = min(low, boxes[i].low);
                high = max(high, boxes[i].high);
            }
            if total > cap {
                // For 1,100 items, the first 22 levels allow a single item
                // on either side. Later cuts must halve the part.
                var margin = 1u;
                if level >= 22u {
                    margin = (b - a) / 2u;
                }
                let fine = underfill * half_area(low, high) * f32(cap);
                var best = 0u;
                var best_cost = 0.0;
                var best_waste = 0u;
                var best_spread = 0u;
                var left = 0u;
                var left_low = far;
                var left_high = -far;
                for(var k = a + 1u; k < b; k++) {
                    left += weights[k - 1u];
                    left_low = min(left_low, boxes[k - 1u].low);
                    left_high = max(left_high, boxes[k - 1u].high);
                    if k - a < margin || b - k < margin {
                        continue;
                    }
                    var right_low = far;
                    var right_high = -far;
                    for(var i = k; i < b; i++) {
                        right_low = min(right_low, boxes[i].low);
                        right_high = max(right_high, boxes[i].high);
                    }
                    let right = total - left;
                    let waste = u32(
                            div_ceil_u32(left, cap) + div_ceil_u32(right, cap)
                            > div_ceil_u32(total, cap),
                        );
                    let cost =
                        half_area(left_low, left_high) * f32(left)
                        + half_area(right_low, right_high) * f32(right) + f32(waste) * fine;
                    let spread = max(k - a, b - k) - min(k - a, b - k);
                    var wins = best == 0u || cost < best_cost;
                    if cost == best_cost && waste < best_waste {
                        wins = true;
                    }
                    if cost == best_cost && waste == best_waste && spread < best_spread {
                        wins = true;
                    }
                    if wins {
                        best = k;
                        best_cost = cost;
                        best_waste = waste;
                        best_spread = spread;
                    }
                }
                marks[best] = 1u;
            }
            a = b;
        }
    }
    var runs = 0u;
    for(var i = 0u; i < n; i++) {
        if marks[i] != 0u {
            runs++;
            if cuts[runs] != i {
                return false;
            }
        }
    }
    return cuts[0] == runs && cuts[runs + 1u] == n && cuts[n + 2u] == 0xdeadbeefu;
}

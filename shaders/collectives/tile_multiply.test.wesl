// Generated from src/shaders/collectives/tile_multiply.test.wesl.j2. Do not edit.
import nibe_gpu::collectives::tile_multiply::tile_multiply;
import nibe_gpu::collectives::raw::tile_multiply::tile_multiply as raw_tile_multiply;
import workgroup::arena::{Allocation, allocation_ok};
import workgroup::context::{WORKGROUP_SIZE, WorkgroupContext};
import workgroup::scratch::{SCRATCH_SIZE, scratch, scratch_acquire, scratch_release};

var<workgroup> pool: array<u32, SCRATCH_SIZE>;

// Every product and partial sum is exactly representable.
fn check_scratch(base: u32, ctx: WorkgroupContext) -> vec4<bool> {
    let a = Allocation(base + 1u, 15u);
    let b = Allocation(base + 17u, 10u);
    let c = Allocation(base + 28u, 6u);
    let left = array<f32, 15>(
            1.0,
            -2.0,
            3.0,
            0.0,
            0.5,
            -1.0,
            4.0,
            0.0,
            2.0,
            -3.0,
            2.0,
            1.0,
            -1.0,
            3.0,
            2.0,
        );
    let right = array<f32, 10>(2.0, 1.0, -1.0, 3.0, 4.0, -2.0, 3.0, 2.0, -2.0, 4.0);
    let guards = array<u32, 4>(0u, 16u, 27u, 34u);
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            scratch[base + guards[i]] = 0xdeadbeefu;
        }
    }
    for(var i = ctx.index; i < 15u; i += WORKGROUP_SIZE) {
        scratch[a.first + i] = bitcast<u32>(left[i]);
        if i < 10u {
            scratch[b.first + i] = bitcast<u32>(right[i]);
        }
    }
    tile_multiply(a, b, c, 3u, 5u, 2u, ctx);

    let expected = array<f32, 6>(15.0, -9.0, 6.0, 3.0, 4.0, 21.0);
    var product_ok = true;
    var inputs_ok = true;
    for(var i = 0u; i < 15u; i++) {
        inputs_ok &= bitcast<f32>(scratch[a.first + i]) == left[i];
        if i < 10u {
            inputs_ok &= bitcast<f32>(scratch[b.first + i]) == right[i];
        }
        if i < 6u {
            product_ok &= bitcast<f32>(scratch[c.first + i]) == expected[i];
        }
    }

    // Reuse the first output as input and overwrite just the first word of a.
    tile_multiply(c, b, a, 1u, 1u, 1u, ctx);
    let reused = bitcast<f32>(scratch[a.first]) == 30.0
        && bitcast<f32>(scratch[a.first + 1u]) == -2.0;
    var intact = true;
    for(var i = 0u; i < 4u; i++) {
        intact &= scratch[base + guards[i]] == 0xdeadbeefu;
    }
    return vec4(product_ok, inputs_ok, reused, intact);
}

@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 35u)
fn test_tile_multiply_scratch(ctx: WorkgroupContext) -> vec4<bool> {
    let parent = scratch_acquire(35u, ctx);
    if !allocation_ok(parent) {
        return vec4<bool>(false);
    }
    var result = check_scratch(parent.first, ctx);
    result.w &= scratch_release(parent, ctx);
    return result;
}

// Every product and partial sum is exactly representable.
fn check_pool(base: u32, ctx: WorkgroupContext) -> vec4<bool> {
    let a = Allocation(base + 1u, 15u);
    let b = Allocation(base + 17u, 10u);
    let c = Allocation(base + 28u, 6u);
    let left = array<f32, 15>(
            1.0,
            -2.0,
            3.0,
            0.0,
            0.5,
            -1.0,
            4.0,
            0.0,
            2.0,
            -3.0,
            2.0,
            1.0,
            -1.0,
            3.0,
            2.0,
        );
    let right = array<f32, 10>(2.0, 1.0, -1.0, 3.0, 4.0, -2.0, 3.0, 2.0, -2.0, 4.0);
    let guards = array<u32, 4>(0u, 16u, 27u, 34u);
    if ctx.index == 0u {
        for(var i = 0u; i < 4u; i++) {
            pool[base + guards[i]] = 0xdeadbeefu;
        }
    }
    for(var i = ctx.index; i < 15u; i += WORKGROUP_SIZE) {
        pool[a.first + i] = bitcast<u32>(left[i]);
        if i < 10u {
            pool[b.first + i] = bitcast<u32>(right[i]);
        }
    }
    raw_tile_multiply(&pool, a, b, c, 3u, 5u, 2u, ctx);

    let expected = array<f32, 6>(15.0, -9.0, 6.0, 3.0, 4.0, 21.0);
    var product_ok = true;
    var inputs_ok = true;
    for(var i = 0u; i < 15u; i++) {
        inputs_ok &= bitcast<f32>(pool[a.first + i]) == left[i];
        if i < 10u {
            inputs_ok &= bitcast<f32>(pool[b.first + i]) == right[i];
        }
        if i < 6u {
            product_ok &= bitcast<f32>(pool[c.first + i]) == expected[i];
        }
    }

    // Reuse the first output as input and overwrite just the first word of a.
    raw_tile_multiply(&pool, c, b, a, 1u, 1u, 1u, ctx);
    let reused = bitcast<f32>(pool[a.first]) == 30.0 && bitcast<f32>(pool[a.first + 1u]) == -2.0;
    var intact = true;
    for(var i = 0u; i < 4u; i++) {
        intact &= pool[base + guards[i]] == 0xdeadbeefu;
    }
    return vec4(product_ok, inputs_ok, reused, intact);
}

@expects(vec4<bool>(true))
@pipeline_override(SCRATCH_SIZE, 35u)
fn test_tile_multiply_pool(ctx: WorkgroupContext) -> vec4<bool> {
    return check_pool(0u, ctx);
}

// A[r,t] = r + t and B[t,c] = t - c. For t = 0..7, the sum of t is 28
// and the sum of its squares is 140. All arithmetic is exact in f32.
@expects(true)
@pipeline_override(SCRATCH_SIZE, 192u)
fn test_tile_multiply_cross_lane_8x8(ctx: WorkgroupContext) -> bool {
    for(var i = ctx.index; i < 64u; i += WORKGROUP_SIZE) {
        let row = f32(i / 8u);
        let col = f32(i % 8u);
        pool[i] = bitcast<u32>(row + col);
        pool[64u + i] = bitcast<u32>(row - col);
    }
    raw_tile_multiply(
        &pool,
        Allocation(0u, 64u),
        Allocation(64u, 64u),
        Allocation(128u, 64u),
        8u,
        8u,
        8u,
        ctx,
    );

    // Swap the two halves so 32-lane subgroups read each other's outputs.
    var ok = true;
    for(var i = ctx.index % 64u; i < 64u; i += WORKGROUP_SIZE) {
        let index = i ^ 32u;
        let r = f32(index / 8u);
        let c = f32(index % 8u);
        let expected = 140.0 + 28.0 * (r - c) - 8.0 * r * c;
        ok &= bitcast<f32>(pool[128u + index]) == expected;
    }
    return ok;
}

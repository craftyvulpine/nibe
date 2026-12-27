public import workgroup::context::WORKGROUP_SIZE;
import workgroup::context::WorkgroupContext;
import nibe_gpu::collectives::tile::{
    WorkgroupTile, tile_create, tile_destroy, tile_ok, tile_read, tile_write,
};
import nibe_gpu::collectives::tile_cholesky::tile_cholesky;
import nibe_gpu::collectives::tile_solve::{tile_solve_lower, tile_solve_lower_transpose};

@group(0) @binding(0) var<uniform> shape: vec2u;
@group(0) @binding(1) var<storage, read> matrix: array<f32>;
@group(0) @binding(2) var<storage, read> rhs: array<f32>;
@group(0) @binding(3) var<storage, read_write> result: array<f32>;

fn solve(a: WorkgroupTile, b: WorkgroupTile, ctx: WorkgroupContext) -> bool {
    if !tile_cholesky(a, ctx) { return false; }
    tile_solve_lower(a, b, ctx);
    tile_solve_lower_transpose(a, b, ctx);
    return true;
}

// Dispatch one workgroup for an n × n positive definite matrix and r
// right-hand sides in row-major order. Leave the output untouched on failure.
@compute @workgroup_size(WORKGROUP_SIZE)
fn main(ctx: WorkgroupContext) {
    let n = shape.x;
    let r = shape.y;
    let a = tile_create(n, n, ctx);
    let b = tile_create(n, r, ctx);
    if tile_ok(a) && tile_ok(b) {
        for (var i = ctx.index; i < n * n; i += WORKGROUP_SIZE) {
            tile_write(a, i / n, i % n, matrix[i]);
        }
        for (var i = ctx.index; i < n * r; i += WORKGROUP_SIZE) {
            tile_write(b, i / r, i % r, rhs[i]);
        }
        if solve(a, b, ctx) {
            for (var i = ctx.index; i < n * r; i += WORKGROUP_SIZE) {
                result[i] = tile_read(b, i / r, i % r);
            }
        }
    }
    if tile_ok(a) { tile_destroy(a, ctx); }
    if tile_ok(b) { tile_destroy(b, ctx); }
}

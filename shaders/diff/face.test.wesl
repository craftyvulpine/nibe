// Generated from src/shaders/diff/face.test.wesl.j2. Do not edit.
import nibe_gpu::diff::stencil::{
    central_divergence_2d,
    central_divergence_3d,
    central_gradient_2d,
    central_gradient_3d,
    central_laplacian_2d,
    central_laplacian_3d,
    face_divergence_2d,
    face_divergence_3d,
    face_gradient_2d,
    face_gradient_3d
};

// The spacings are distinct powers of two, so the expected quotients
// are exactly representable in `f32`.
@expects(vec2f(4.0, -3.0))
fn test_face_gradient_2d() -> vec2f {
    return face_gradient_2d(3.0, vec2f(1.0, 9.0), vec2f(0.5, 2.0));
}

@expects(vec3f(4.0, -3.0, 2.0))
fn test_face_gradient_3d() -> vec3f {
    return face_gradient_3d(3.0, vec3f(1.0, 9.0, -5.0), vec3f(0.5, 2.0, 4.0));
}

@expects(9.5)
fn test_face_divergence_2d() -> f32 {
    return face_divergence_2d(vec2f(1.0, 9.0), vec2f(10.0, -8.0), vec2f(0.5, 2.0));
}

@expects(12.5)
fn test_face_divergence_3d() -> f32 {
    return face_divergence_3d(vec3f(1.0, 9.0, -5.0), vec3f(10.0, -8.0, 7.0), vec3f(0.5, 2.0, 4.0));
}

// The cell stores +1 and all its neighbours store -1, for both the
// centre scalar and the low-face components.
@expects(vec4f(2.0, 1.0, 0.0, 0.0))
fn test_alternating_gradient_2d() -> vec4f {
    let h = vec2f(1.0, 2.0);
    return vec4f(
            face_gradient_2d(1.0, vec2f(-1.0), h),
            central_gradient_2d(-1.0, -1.0, -1.0, -1.0, h),
        );
}

@expects(mat2x3f(vec3f(2.0, 1.0, 0.5), vec3f(0.0)))
fn test_alternating_gradient_3d() -> mat2x3f {
    let h = vec3f(1.0, 2.0, 4.0);
    return mat2x3f(
            face_gradient_3d(1.0, vec3f(-1.0), h),
            central_gradient_3d(-1.0, -1.0, -1.0, -1.0, -1.0, -1.0, h),
        );
}

@expects(vec2f(-3.0, 0.0))
fn test_alternating_divergence_2d() -> vec2f {
    let h = vec2f(1.0, 2.0);
    let n = vec2f(-1.0);
    return vec2f(face_divergence_2d(vec2f(1.0), n, h), central_divergence_2d(n, n, n, n, h));
}

@expects(vec2f(-3.5, 0.0))
fn test_alternating_divergence_3d() -> vec2f {
    let h = vec3f(1.0, 2.0, 4.0);
    let n = vec3f(-1.0);
    return vec2f(face_divergence_3d(vec3f(1.0), n, h), central_divergence_3d(n, n, n, n, n, n, h));
}

// The axial second differences are 1 / 0.25, -4 / 4 and (in 3D) 32 / 16.
@expects(vec2f(3.0))
fn test_face_laplacian_2d() -> vec2f {
    let h = vec2f(0.5, 2.0);
    let low = face_gradient_2d(3.0, vec2f(1.0, 9.0), h);
    let high = vec2f(
            face_gradient_2d(6.0, vec2f(3.0), h).x,
            face_gradient_2d(-7.0, vec2f(3.0), h).y,
        );
    return vec2f(
            face_divergence_2d(low, high, h),
            central_laplacian_2d(3.0, 1.0, 6.0, 9.0, -7.0, h),
        );
}

@expects(vec2f(5.0))
fn test_face_laplacian_3d() -> vec2f {
    let h = vec3f(0.5, 2.0, 4.0);
    let low = face_gradient_3d(3.0, vec3f(1.0, 9.0, -5.0), h);
    let high = vec3f(
            face_gradient_3d(6.0, vec3f(3.0), h).x,
            face_gradient_3d(-7.0, vec3f(3.0), h).y,
            face_gradient_3d(43.0, vec3f(3.0), h).z,
        );
    return vec2f(
            face_divergence_3d(low, high, h),
            central_laplacian_3d(3.0, 1.0, 6.0, 9.0, -7.0, -5.0, 43.0, h),
        );
}

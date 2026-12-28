"""Compute reference values for the GGX reflection tests in
`src/shaders/light/ggx_sampling.test.wesl.j2`.

The script requires NumPy and typically runs in less than a minute.

    python3 -I misc/tools/references/light/ggx_sampling.py

The script prints reflection densities, mean directions, weights and reflected
light. It also compares how often rays point into the surface when sampling
all visible facets and when skipping a range of facet orientations.

Stretching the surface maps reflections from visible facets uniformly onto
part of a sphere called a cap. To find how much of the cap the sampler can
skip, the script searches directions on and above the horizon. The lowest
point they reach on the stretched sphere sets the lower edge of the sampled
cap. This gives an independent check on the shader's formula.

Within the sampled cap, divide the full density D G1 / (4 n·v) by the
fraction of cap area kept. Here `v` points to the viewer, `l` points to the
light, `n` is the surface normal and `a` is the GGX width.
"""

import numpy as np

EX, EZ = np.array([1.0, 0, 0]), np.array([0, 0, 1.0])
OBLIQUE = np.array([0.48, -0.64, 0.6])
SHALLOW = np.array([0.59699246, -0.79598995, 0.1])


def unit(x):
    return x / np.linalg.norm(x, axis=-1, keepdims=True)


def view(z):
    return np.array([np.sqrt((1 - z) * (1 + z)), 0, z])


def directions(z, turn):
    side = np.sqrt(np.clip((1 - z) * (1 + z), 0, 1))
    return np.stack([side * np.cos(turn), side * np.sin(turn), z + 0 * turn], -1)


def mirror(v, m):
    return 2 * (m @ v)[..., None] * m - v


# Find the highest edge that keeps every upward reflection.


def stretch(v, l, a):
    """Map the reflection from `v` to `l` onto the stretched unit sphere."""
    return mirror(unit(v * [a, a, 1]), unit((v + l) / [a, a, 1]))


def lowest(v, a):
    """Find the minimum stretched height over rays on or above the horizon."""
    azimuth = np.arctan2(v[1], v[0])
    # Start with the upper hemisphere, then refine the grid around each minimum.
    z_range, turn_range = (0.0, 1.0), (azimuth, azimuth + 2 * np.pi)
    best = np.inf
    for _ in range(14):
        z, turn = np.meshgrid(np.linspace(*z_range, 201), np.linspace(*turn_range, 201), indexing="ij")
        height = stretch(v, directions(z, turn), a)[..., 2]
        i = np.unravel_index(np.nanargmin(height), height.shape)
        best = min(best, height[i])
        dz, dt = 3 * np.ptp(z_range) / 200, 3 * np.ptp(turn_range) / 200
        z_range = max(z[i] - dz, 0), min(z[i] + dz, 1)
        turn_range = turn[i] - dt, turn[i] + dt
    return best


def cap(v, a, bounded=True):
    """Return the lower edge's height and the fraction of cap area above it.

    Set `bounded=False` to include every visible facet.
    """
    rim = -unit(v * [a, a, 1])[2]
    low = lowest(v, a) if bounded else rim
    return low, (1 - low) / (1 - rim)


# Probability of sampling a direction and the light it reflects


def pdf(v, l, a, limits=None):
    """Return the probability density per steradian of reflecting `v` towards `l`.

    Pass the pair from `cap` as `limits` to reuse a previous search.
    """
    low, kept = limits or cap(v, a)
    h = unit(v + l)
    d = a * a / (np.pi * (a * a * h[..., 2] ** 2 + h[..., 0] ** 2 + h[..., 1] ** 2) ** 2)
    # Evaluate G1 / (4 n·v) without dividing by zero at a grazing view.
    factor = 1 / (2 * (v[2] + np.sqrt(v[2] ** 2 + a * a * (1 - v[2] ** 2))))
    drawn = (h[..., 2] > 0) & ((l[..., 2] > 0) | (stretch(v, l, a)[..., 2] >= low))
    return np.where(drawn, d * factor / kept, 0)


def highlight(v, l, a):
    """Return the specular BRDF before Fresnel weighting, D G2 / (4 (n·l)(n·v))."""
    tail = lambda c: (np.sqrt(1 + a * a * (1 - c * c) / (c * c)) - 1) / 2
    h = unit(v + l)
    d = a * a / (np.pi * (a * a * h[..., 2] ** 2 + h[..., 0] ** 2 + h[..., 1] ** 2) ** 2)
    return d / (1 + tail(l[..., 2]) + tail(v[2])) / (4 * l[..., 2] * v[2])


# Integrate over light directions to check the sampler's averages.


def above(v, a, f, n=600, turns=600):
    """Integrate `f(l)` over solid angle on the upper hemisphere."""
    x, w = np.polynomial.legendre.leggauss(n)
    angle, w = (x + 1) * np.pi / 4, w * np.pi / 4
    turn = 2 * np.pi * (np.arange(turns) + 0.5) / turns
    total = 0
    for part in np.array_split(np.arange(n), 30):
        grid, spin = np.meshgrid(angle[part], turn, indexing="ij")
        values = np.asarray(f(directions(np.cos(grid), spin)))
        values = values.reshape(*grid.shape, -1)
        total = total + np.einsum("i,ijk->k", w[part] * np.sin(angle[part]), values) * 2 * np.pi / turns
    return total


def below_share(v, a, bounded=True):
    limits = cap(v, a, bounded)
    return 1 - above(v, a, lambda l: pdf(v, l, a, limits))[0]


def mean_direction(v, a, n=1000):
    """Average reflected directions over the sampled cap, including downward rays."""
    low, _ = cap(v, a)
    x, w = np.polynomial.legendre.leggauss(400)
    z, spin = np.meshgrid(low + (1 - low) * (x + 1) / 2, 2 * np.pi * (np.arange(n) + 0.5) / n, indexing="ij")
    m = unit((unit(v * [a, a, 1]) + directions(z, spin)) * [a, a, 1])
    return np.einsum("i,ijk->k", w / 2, mirror(v, m)) / n


def sphere_sum(f, heights, turns):
    """Estimate the integral of `f` over the sphere using equal-area cell midpoints."""
    z = 2 * (np.arange(heights) + 0.5) / heights - 1
    grid, turn = np.meshgrid(z, 2 * np.pi * (np.arange(turns) + 0.5) / turns, indexing="ij")
    return f(directions(grid, turn)).sum() * 4 * np.pi / (heights * turns)


def cell_shares(v, a, heights, turns):
    """Estimate the fraction of reflected rays in each of 12 cells on the sphere.

    The three rows cover z > 0.5, 0 < z <= 0.5 and z <= 0, in that order.
    The four columns cover the xy quadrants (+x, +y), (-x, +y), (+x, -y)
    and (-x, -y). Use multiples of 4 for both `heights` and `turns` so
    the grid midpoints stay off cell boundaries.
    """
    limits = cap(v, a)
    z = 2 * (np.arange(heights) + 0.5) / heights - 1
    turn = 2 * np.pi * (np.arange(turns) + 0.5) / turns
    shares = np.zeros((3, 4))
    for part in np.array_split(z, 40):
        l = directions(*np.meshgrid(part, turn, indexing="ij"))
        band = (l[..., 2] <= 0.5) + 1 * (l[..., 2] <= 0)
        quadrant = (l[..., 0] < 0) + 2 * (l[..., 1] < 0)
        np.add.at(shares, (band, quadrant), pdf(v, l, a, limits))
    return shares * 4 * np.pi / (heights * turns)


def main():
    np.set_printoptions(precision=9, suppress=True, linewidth=140)

    print("density of reflections:")
    for name, v, l, a in (
        ("mirror direction", OBLIQUE, [-0.48, 0.64, 0.6], 0.4),
        ("up", OBLIQUE, EZ, 0.4),
        ("beside", OBLIQUE, [0.64, 0.48, 0.6], 0.4),
        ("just below, still drawn", OBLIQUE, unit(np.array([-0.6, 0.8, -0.05])), 0.4),
        ("below, never drawn", OBLIQUE, [0.96, 0, -0.28], 0.4),
        ("wide", OBLIQUE, [-0.48, 0.64, 0.6], 2.5),
        ("wide, just below", OBLIQUE, unit(np.array([0.0, 1.0, -0.05])), 2.5),
        ("grazing view", EX, EZ, 0.4),
        ("grazing view, width 4", EX, EZ, 4),
        ("grazing view, opposite", np.array([1, 0, 1e-9]), [-1, 0, 1e-9], 0.4),
        ("narrow", EZ, [0.00107421844, 0, np.sqrt(1 - 0.00107421844**2)], 2.0**-11),
        ("narrowest peak", EZ, EZ, 2.0**-20),
        ("widest peak", EZ, EZ, 4),
    ):
        l = np.array(l, float)
        print(f"  {name}: {pdf(v, l, a):.9g}, without the cut {pdf(v, l, a, cap(v, a, False)):.9g}")

    print("lowest stretched height that is useful, over the height of the view:")
    for a in (2.0**-20, 0.01, 0.4, 0.999, 1, 1.001, 2.5, 4):
        rows = [cap(view(z), a)[0] / unit(view(z) * [a, a, 1])[2] for z in (0.01, 0.1, 0.6, 0.9, 1)]
        print(f"  width {a:.4g}: {np.array(rows)}")

    print("share of rays below the surface, without and with the cut:")
    for a in (0.04, 0.25, 0.4, 0.64, 1, 2, 4):
        for z in (0.1, 0.3, 0.6, 0.9, 1):
            before, after = (below_share(view(z), a, bounded) for bounded in (False, True))
            print(f"  width {a}, cosine {z}: {before:.4f} {after:.4f}")

    print("integral of the density over the sphere:")
    for v, a in ((OBLIQUE, 0.4), (OBLIQUE, 2.5), (SHALLOW, 0.8), (EZ, 1), (EZ, 4)):
        limits = cap(v, a)
        density = lambda l: pdf(v, l, a, limits)
        lit = lambda l: np.where(l[..., 2] > 0, density(l), 0)
        exact = 1 - below_share(v, a)
        print(f"  {v} {a}: {sphere_sum(density, 2000, 1000):.6f}, above {exact:.8f}")
        print(f"    on 128 by 64 midpoints {sphere_sum(density, 128, 64):.6f}, above {sphere_sum(lit, 128, 64):.6f}")

    print("fraction of rays in each cell, by height band and xy quadrant:")
    for v, a in ((OBLIQUE, 0.4), (OBLIQUE, 2.5)):
        print(f"  {v} {a}:\n{cell_shares(v, a, 8000, 4000)}")

    print("mean sampled direction:")
    for v, a in ((OBLIQUE, 0.4), (OBLIQUE, 2.5)):
        print(f"  {v} {a}: {mean_direction(v, a)}")

    print("weights, from the highlight times n.l over the density:")
    for l_z, v_z, a in ((0.6, 8 / 17, 0.4), (8 / 17, 0.6, 0.4), (0.5, 0.25, 1), (0.3, 1e-7, 0.4), (0.5, 0.6, 2.5), (1, 1, 4)):
        v, l = view(v_z), directions(np.array(l_z), np.array(2.0))
        print(f"  {l_z:.4f} {v_z:.4f} {a}: {highlight(v, l, a) * l_z / pdf(v, l, a):.9g}")

    print("light reflected, as (direction, 1) times the highlight and n.l:")
    for v, a in ((OBLIQUE, 0.4), (SHALLOW, 0.8), (OBLIQUE, 2.5), (EZ, 4)):
        f = lambda l: (highlight(v, l, a) * l[..., 2])[..., None] * np.append(l, np.ones_like(l[..., :1]), -1)
        print(f"  {v} {a}: {above(v, a, f)}")


if __name__ == "__main__":
    np.seterr(all="ignore")
    main()

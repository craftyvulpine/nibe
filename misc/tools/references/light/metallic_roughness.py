"""Reference values for `light::metallic_roughness`.

Prints the expected values of `metallic_roughness_brdf.test` and
`metallic_roughness_sample.test`, and measures the figures in the documentation.

The expected values integrate the GGX highlight in double precision with
`ggx_energy.py`, and use none of the shader's fitted formulas. The figures under
"Measured" use the fitted formulas, as the shader does.

Needs NumPy. Takes about a minute:

    python3 -I misc/tools/references/light/metallic_roughness.py

Notation: `v` and `l` point to the viewer and the light, with cosines `v[2]` and `l[2]`.
`a` is the GGX width, `m` the metallic blend and `c` the base colour.
"""

import importlib.util
import sys
from functools import lru_cache
from pathlib import Path
from typing import NamedTuple

import numpy as np

# Import the neighbouring script without leaving a cache folder beside it.
sys.dont_write_bytecode = True


def neighbour(name):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


energy, sampling = neighbour("ggx_energy"), neighbour("ggx_sampling")


class Material(NamedTuple):
    metallic: float
    roughness: float
    dielectric_f0: float
    colour: tuple

    @property
    def width(self):
        return max(self.roughness, 2.0**-5) ** 2

    @property
    def base_colour(self):
        return np.array(self.colour, float)

    @property
    def matte(self):
        return self.base_colour * (1 - self.metallic)

    @property
    def f0(self):
        return self.dielectric_f0 * (1 - self.metallic) + self.base_colour * self.metallic


# The light lost by the first bounce, 1 - E, and the Schlick part B


class Exact:
    """Integrals of the highlight."""

    @staticmethod
    @lru_cache(None)
    def one(mu, a):
        return energy.integrals(mu, a)[:2]

    @classmethod
    def lost_and_schlick(cls, mu, a):
        pairs = np.array([cls.one(float(x), a) for x in np.ravel(mu)])
        return 1 - pairs[:, 0], pairs[:, 1]

    @classmethod
    @lru_cache(None)
    def averages(cls, a):
        mu, w = energy.average_nodes()
        lost, schlick = cls.lost_and_schlick(mu, a)
        return lost @ w, schlick @ w


class Fitted:
    """The shader's formulas."""

    @staticmethod
    def lost_and_schlick(mu, a):
        mu = np.ravel(mu)
        lost = energy.loss(mu, a)
        return lost, (1 - lost) * energy.schlick_weight(mu, a)

    @staticmethod
    def averages(a):
        return energy.loss_average(a), energy.schlick_average(a)


# The BRDF


def highlight(v, l, a):
    """Return the highlight before Fresnel weighting and the cosine used for Fresnel.

    The cosine measures the angle between the view and the facet normal.
    """
    h = v + l
    h = h / np.linalg.norm(h, axis=-1, keepdims=True)
    d = a * a / (np.pi * (a * a * h[..., 2] ** 2 + h[..., 0] ** 2 + h[..., 1] ** 2) ** 2)
    root_v = np.sqrt(v[2] ** 2 + a * a * (1 - v[2] ** 2))
    root_l = np.sqrt(l[..., 2] ** 2 + a * a * (1 - l[..., 2] ** 2))
    lit = l[..., 2] > 0
    visibility = 0.5 / np.where(lit, l[..., 2] * root_v + v[2] * root_l, 1)
    return np.where(lit, d * visibility, 0), np.sqrt(np.clip((1 + l @ v) / 2, 0, 1))


def bounced_and_base(material, v, light, model):
    """Return the BRDF of the extra bounces and of the matte base at light cosines `light`."""
    a, d0 = material.width, material.dielectric_f0
    lost_average, schlick_average = model.averages(a)
    lost_v, schlick_v = model.lost_and_schlick(v[2], a)
    lost_l, schlick_l = model.lost_and_schlick(light, a)

    lobe = lost_l * lost_v / (np.pi * lost_average)
    fresnel, back = energy.share(np.array(material.base_colour), lost_average)
    metal = lobe[:, None] * fresnel * back
    fresnel, back = energy.share(d0, lost_average)
    nonmetal = (lobe * fresnel * back)[:, None]
    bounced = (1 - material.metallic) * nonmetal + material.metallic * metal

    through = lambda lost, schlick: energy.through(d0, lost_average, lost, schlick)
    weight = (1 - d0) * through(lost_l, schlick_l) * through(lost_v, schlick_v) / through(lost_average, schlick_average)
    return bounced, weight[:, None] * material.matte / np.pi


def fresnel(material, cosine):
    return material.f0 + (1 - material.f0) * (1 - cosine[..., None]) ** 5


def brdf(material, v, l, model=Exact):
    v, l = np.array(v, float), np.atleast_2d(np.array(l, float))
    shape, cosine = highlight(v, l, material.width)
    bounced, base = bounced_and_base(material, v, np.maximum(l[:, 2], 0), model)
    return np.where(l[:, 2:] > 0, fresnel(material, cosine) * shape[:, None] + bounced + base, 0)


# The sampler


@lru_cache(None)
def cap(v, a):
    """Return the lower edge height and fraction of cap area sampled for the highlight."""
    return sampling.cap(np.array(v), a)


def chances(material, v, model=Exact):
    """Return the chances of drawing the highlight, the extra bounces and the matte base."""
    a, f0, d0 = material.width, material.f0, material.dielectric_f0
    lost_average = model.averages(a)[0]
    lost, schlick = (x[0] for x in model.lost_and_schlick(v[2], a))

    def reflected(f0):
        first = f0 * (1 - lost) + (1 - f0) * schlick
        return first, first * energy.share(f0, lost_average)[1] * lost / (1 - lost)

    first, extra = reflected(f0)
    matte = material.matte.sum() * max(1 - sum(reflected(d0)), 0)
    parts = np.array([first.sum(), extra.sum(), matte])
    return parts / parts.sum() if parts.sum() > 0 else np.array([1, 0, 0])


def pdf(material, v, l, model=Exact):
    v, l = np.array(v, float), np.atleast_2d(np.array(l, float))
    first, extra, matte = chances(material, v, model)
    q, z = material.width**2, np.maximum(l[:, 2], 0)
    ring = z / (np.pi * (z * z + q) * np.log1p(1 / q))
    reflection = sampling.pdf(v, l, material.width, cap(tuple(v), material.width))
    return first * reflection + extra * ring + matte * z / np.pi


def draw(material, v, u, model=Fitted):
    """Return the directions for random numbers `u`, and their weights."""
    a, q = material.width, material.width**2
    _, extra, matte = chances(material, v, model)
    turn = 2 * np.pi * u[:, 1]

    # Sample the cap above its lower edge to find the facet that reflects the view.
    stretched = v * [a, a, 1]
    stretched = stretched / np.linalg.norm(stretched)
    z = 1 - u[:, 0] * (1 - cap(tuple(v), a)[0])
    ring = np.sqrt(np.clip(1 - z * z, 0, 1))
    normal = (stretched + np.stack([ring * np.cos(turn), ring * np.sin(turn), z], 1)) * [a, a, 1]
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    reflected = 2 * (normal @ v)[:, None] * normal - v

    # Choose the height for the other two parts.
    z2 = np.where(u[:, 2] < matte, 1 - u[:, 0], np.clip(q * np.expm1(u[:, 0] * np.log1p(1 / q)), 0, 1))
    side = np.sqrt(1 - z2)
    others = np.stack([side * np.cos(turn), side * np.sin(turn), np.sqrt(z2)], 1)
    l = np.where((u[:, 2] < matte + extra)[:, None], others, reflected)

    with np.errstate(invalid="ignore", divide="ignore"):
        weight = brdf(material, v, l, model) * (l[:, 2] / pdf(material, v, l, model))[:, None]
    return l, np.where(l[:, 2:] > 0, weight, 0)


# Integrals over the light


def reflected(material, v):
    """Return the light reflected towards `v`, and the red channel weighted by its height."""
    v, a = np.array(v, float), material.width

    # The highlight, over a grid in height and azimuth.
    x, w = np.polynomial.legendre.leggauss(600)
    t, w = (x + 1) / 2, w / 2
    z, dz = t * t, 2 * t * w
    turn = 2 * np.pi * (np.arange(1200) + 0.5) / 1200
    grid_z, grid_turn = np.meshgrid(z, turn, indexing="ij")
    side = np.sqrt(1 - grid_z**2)
    l = np.stack([side * np.cos(grid_turn), side * np.sin(grid_turn), grid_z], -1)
    shape, cosine = highlight(v, l, a)
    rows = (fresnel(material, cosine) * shape[..., None]).mean(1) * (2 * np.pi * z * dz)[:, None]

    # The other parts depend on the light's height alone.
    mu, average = energy.average_nodes()
    bounced, base = bounced_and_base(material, v, mu, Exact)
    broad = (bounced + base) * (np.pi * average)[:, None]
    return np.append(rows.sum(0) + broad.sum(0), rows[:, 0] @ z + broad[:, 0] @ mu)


def view(z):
    return np.array([np.sqrt(1 - z * z), 0, z])


def print_expected():
    np.set_printoptions(precision=9, suppress=False, linewidth=160)
    plastic = Material(0, 0.5, 0.04, (0.8, 0.4, 0.1))
    metal = Material(1, 0.5, 0.04, (0.9, 0.6, 0.3))
    blend = Material(0.5, 0.7, 0.08, (0.8, 0.4, 0.1))
    reflective = Material(0, 1, 1, (0.8, 0.4, 0.1))
    rough_metal, mirror = metal._replace(roughness=1), metal._replace(roughness=0)
    up, side = np.array([0, 0, 1.0]), np.array([1.0, 0, 0])
    oblique, opposite, beside = np.array([0.48, -0.64, 0.6]), np.array([-0.48, 0.64, 0.6]), np.array([0.64, 0.48, 0.6])
    below, tilted = np.array([0.96, 0, -0.28]), np.array([0.6, 0, 0.8])
    just_below = np.array([-0.59925117, 0.79900156, -0.04993760])
    shallow, near = np.array([0.59699246, -0.79598995, 0.1]), np.array([-0.47, 0.64, 0.60786512])

    print("BRDF, with the relative error of the shader's fits:")
    for name, material, v, l in (
        ("plastic in highlight", plastic, oblique, opposite),
        ("plastic beside highlight", plastic, oblique, beside),
        ("metal", metal, oblique, up),
        ("rough metal", rough_metal, oblique, beside),
        ("smooth metal near its peak", metal._replace(roughness=0.1), oblique, near),
        ("blend", blend, oblique, beside),
        ("mirror peak", mirror, up, up),
        ("plastic at grazing view", plastic, side, up),
        ("reflective nonmetal", reflective, up, up),
    ):
        value = brdf(material, v, l)[0]
        print(f"  {name}: {value} {abs(brdf(material, v, l, Fitted)[0] / value - 1).max():.1e}")

    print("density, with the relative error of the shader's fits:")
    for name, material, v, l in (
        ("plastic opposite", plastic, oblique, opposite),
        ("plastic up", plastic, oblique, up),
        ("plastic beside", plastic, oblique, beside),
        ("plastic below", plastic, oblique, below),
        ("plastic just below", plastic, oblique, just_below),
        ("metal up", metal, oblique, up),
        ("metal below", metal, oblique, below),
        ("metal just below", metal, oblique, just_below),
        ("blend opposite", blend, oblique, opposite),
        ("blend beside", blend, oblique, beside),
        ("mirror peak", mirror, up, up),
        ("mirror tilted", mirror, up, tilted),
        ("plastic at grazing view", plastic, side, up),
        ("rough metal up", rough_metal, oblique, up),
        ("rough metal tilted away", rough_metal, oblique, np.array([-0.6, 0, 0.8])),
        ("plastic tilted", plastic, oblique, tilted),
        ("black", Material(0, 1, 0, (0, 0, 0)), up, up),
    ):
        value = pdf(material, v, l)[0]
        print(f"  {name}: {value:.9g} {abs(pdf(material, v, l, Fitted)[0] / value - 1):.1e}")
        if l[2] > 0:
            weight, fitted = (brdf(material, v, l, x)[0] * l[2] / pdf(material, v, l, x)[0] for x in (Exact, Fitted))
            print(f"    weight {weight} {abs(fitted / weight - 1).max():.1e}")

    print("chances of the highlight, the extra bounces and the matte base:")
    for name, material in (("plastic", plastic), ("metal", metal), ("rough metal", rough_metal), ("blend", blend)):
        print(f"  {name}: {chances(material, oblique)} fitted {chances(material, oblique, Fitted)}")

    print("light reflected in each channel, then red weighted by height:")
    for name, material in (("plastic", plastic), ("metal", metal), ("rough metal", rough_metal), ("blend", blend)):
        for where, v in (("oblique", oblique), ("shallow", shallow)):
            print(f"  {name} {where}: {reflected(material, v)}")


def measure():
    """Print the largest weights and the spread of the weights, by material."""
    rng = np.random.default_rng(1)
    print("\nMeasured:")
    for name, colours in (
        ("grey and white", ((1, 1, 1), (0.5, 0.5, 0.5), (0.1, 0.1, 0.1))),
        ("coloured", ((1, 0, 0), (1, 0.7, 0.3), (0.05, 0.05, 1), (0, 1, 1))),
    ):
        for metallic in (0, 0.5, 0.97, 1):
            largest, spread = (0,), 0
            for colour in colours:
                for f0 in (0, 0.04, 0.3, 0.9):
                    for roughness in (0.02, 0.06, 0.12, 0.25, 0.4, 0.6, 0.8, 1):
                        for z in (1e-4, 0.001, 0.004, 0.02, 0.1, 0.3, 0.7, 1):
                            material = Material(metallic, roughness, f0, colour)
                            weight = draw(material, view(z), rng.random((4000, 3)))[1]
                            largest = max(largest, (weight.max(), roughness, f0, z, colour))
                            spread = max(spread, weight.std(0).max())
            print(f"  {name}, metallic {metallic}: largest weight {largest}, largest deviation {spread:.2f}")


if __name__ == "__main__":
    np.seterr(all="ignore")
    print_expected()
    measure()

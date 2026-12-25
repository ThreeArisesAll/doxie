import bpy
import bmesh
import math
import sys
import json
import struct
from pathlib import Path
from math import sin, cos, pi, exp
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

home = Path(__file__).resolve().parent
bundle = home.parent / "Resources"
bundle.mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.name = "Doxie  •  Fetch"
scene.render.fps = 60
scene.render.resolution_x = 1400
scene.render.resolution_y = 1100
scene.render.film_transparent = True
scene.unit_settings.system = "NONE"
bpy.context.preferences.filepaths.save_version = 0
coat = {
    "Black velvet": ("181420", "2c2533", "403748", "514859"),
    "Satin ear": ("100e19", "211d2b", "342f40", "484252"),
    "Burnt caramel": ("8f3b22", "da7036", "f3a455", "ffc476"),
    "Honey biscuit": ("b35630", "ea904e", "ffc375", "ffe099"),
    "Chin": ("a74c2e", "dc8140", "f9ae5f", "ffc786"),
    "Ink": ("090611", "0d0a12", "110f1a", "15111b"),
    "Licorice": ("080710", "100e18", "201f2a", "494553"),
    "Toffee iris": ("47201d", "894225", "c47434", "ffb955"),
    "Espresso": ("381e27", "57313a", "744236", "96533f"),
    "Light": ("ffd7af", "fff0d1", "fff9ed", "ffffff"),
    "Nose light": ("494454", "5a5361", "77707a", "978e91"),
    "Watermelon": ("ae354d", "ed5f73", "ff8c90", "ffb6a7"),
    "Jam": ("62172f", "932a39", "c53750", "db4e63"),
    "Poppy": ("861625", "cb2632", "fe4a3e", "ff7961"),
    "Butterscotch": ("a64e23", "ec9c2b", "ffda62", "fff2a8"),
    "Cuff": ("44222b", "8c3e2c", "b86036", "d0773c"),
}


def color(hex):
    return [int(hex[k : k + 2], 16) / 255 for k in (0, 2, 4)]


def linear(hex):
    return tuple(s / 12.92 if s <= 0.04045 else ((s + 0.055) / 1.055) ** 2.4 for s in color(hex)) + (1,)


materials = {}
for name, ramp in coat.items():
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    mat.diffuse_color = linear(ramp[2 if name in ["Burnt caramel", "Honey biscuit", "Poppy"] else 1])
    shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Roughness"].default_value = 0.34 if name in ("Licorice", "Ink") else 0.68
    shader.inputs["Specular IOR Level"].default_value = 0.24
    for idx, tone in enumerate(ramp):
        mat["band_" + str(idx)] = tone
    materials[name] = mat

bones = []
lookup = {}


def joint(name, parent, head, tip):
    lookup[name] = len(bones)
    bones.append(dict(name=name, parent=lookup.get(parent, -1), head=list(head), tip=list(tip)))


joint("Root", None, (0, 0, 0), (0, 0, 0.32))
joint("Loin", "Root", (0, 0, 0.81), (0.43, 0, 0.81))
joint("Pelvis", "Loin", (-0.96, 0, 0.85), (-1.36, 0, 0.85))
joint("Ribs", "Loin", (0.48, 0, 0.83), (0.94, 0, 0.83))
joint("Chest", "Ribs", (0.96, 0, 0.88), (1.18, 0, 1.02))
joint("Neck", "Chest", (1.10, 0, 1.0), (1.10, 0, 1.411))
joint("Head", "Neck", (1.37, 0, 1.40), (2.23, 0, 1.40))
joint("Mouth", "Head", (1.85, 0, 1.27), (2.39, 0, 1.11))
joint("Lick", "Mouth", (2.24, 0, 1.14), (2.56, 0, 1.14))
joint("Tag", "Neck", (1.67, 0, 0.99), (1.67, 0, 0.79))
tails = [
    (-1.337, 0, 0.958),
    (-1.612, 0, 1.003),
    (-1.858, 0, 1.134),
    (-2.069, 0, 1.350),
    (-2.218, 0, 1.635),
    (-2.282, 0, 1.883),
    (-2.275, 0, 2.035),
]
for k, (a, b) in enumerate(zip(tails, tails[1:])):
    joint("Tail.%02d" % k, "Pelvis" if k == 0 else "Tail.%02d" % (k - 1), a, b)
for side, s in [("L", 1), ("R", -1)]:
    joint("Ear." + side, "Head", (1.47, 0.553 * s, 1.98), (1.34, 0.764 * s, 1.455))
    joint("Flop." + side, "Ear." + side, (1.34, 0.764 * s, 1.455), (1.16, 0.78 * s, 0.891))
    joint("Blink." + side, "Head", (2.054, 0.379 * s, 1.670), (2.142, 0.379 * s, 1.670))
    joint("Eye." + side, "Blink." + side, (2.054, 0.379 * s, 1.670), (2.174, 0.379 * s, 1.670))
    joint("Brow." + side, "Head", (1.974, 0.366 * s, 1.903), (2.067, 0.412 * s, 1.93))
    joint("Arm." + side, "Chest", (0.962, 0.285 * s, 0.865), (0.813, 0.29 * s, 0.497))
    joint("Radius." + side, "Arm." + side, (0.813, 0.29 * s, 0.497), (0.981, 0.296 * s, 0.172))
    joint("Paw." + side, "Radius." + side, (0.981, 0.296 * s, 0.172), (1.245, 0.296 * s, 0.104))
    joint("Thigh." + side, "Pelvis", (-0.963, 0.285 * s, 0.865), (-0.744, 0.306 * s, 0.518))
    joint("Shin." + side, "Thigh." + side, (-0.744, 0.306 * s, 0.518), (-1.06, 0.295 * s, 0.293))
    joint("Hock." + side, "Shin." + side, (-1.06, 0.295 * s, 0.293), (-0.997, 0.291 * s, 0.155))
    joint("Foot." + side, "Hock." + side, (-0.997, 0.291 * s, 0.155), (-0.76, 0.291 * s, 0.076))


def blend(a, b, t):
    t = min(1, max(0, t))
    return {a: 1 - t, b: t}


def curve(x, knots):
    if x <= knots[0][0]:
        return {knots[0][1]: 1.0}
    for (start, a), (end, b) in zip(knots, knots[1:]):
        if x <= end:
            t = (x - start) / (end - start)
            t = t * t * (3 - 2 * t)
            return {a: 1.0} if a == b else blend(a, b, t)
    return {knots[-1][1]: 1.0}


def merge(a, b, t):
    return {k: (1 - t) * a.get(k, 0) + t * b.get(k, 0) for k in set(a) | set(b)}


def signed(x, p):
    return math.copysign(abs(x) ** p, x)


objects = []


class Cage:
    def __init__(self, name):
        self.name = name
        self.v = []
        self.w = []
        self.faces = []
        self.material = []

    def point(self, p, weights):
        self.v.append(p)
        self.w.append({weights: 1} if type(weights) == str else weights)
        return len(self.v) - 1

    def polygon(self, f, m):
        self.faces.append(f)
        self.material.append(m)

    def join(self, a, b, m, omit=()):
        for i in range(len(a)):
            if i in omit:
                continue
            j = (i + 1) % len(a)
            self.polygon((a[i], a[j], b[j], b[i]), m(i) if callable(m) else m)

    def close(self, ring, m):
        self.polygon(tuple(ring), m)

    def build(self, sub=1):
        mesh = bpy.data.meshes.new(self.name)
        keep = sorted({i for f in self.faces for i in f})
        new = {i: k for k, i in enumerate(keep)}
        mesh.from_pydata([self.v[i] for i in keep], [], [tuple(new[i] for i in f) for f in self.faces])
        self.w = [self.w[i] for i in keep]
        obj = bpy.data.objects.new(self.name, mesh)
        scene.collection.objects.link(obj)
        objects.append(obj)
        used = list(dict.fromkeys(self.material))
        for k in used:
            mesh.materials.append(materials[k])
        for face, key in zip(mesh.polygons, self.material):
            face.material_index = used.index(key)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        for f in bm.faces:
            f.smooth = True
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        groups = {}
        for i, w in enumerate(self.w):
            for name, value in w.items():
                if value < 0.00001:
                    continue
                if name not in groups:
                    groups[name] = obj.vertex_groups.new(name=name)
                groups[name].add([i], value, "REPLACE")
        if sub:
            mod = obj.modifiers.new("Soft contours", "SUBSURF")
            mod.levels = sub
            mod.render_levels = sub + 1
        return obj


def sections(name, rings, n, point, material, weight, sub=1):
    c = Cage(name)
    prev = None
    for j, r in enumerate(rings):
        loop = []
        for i in range(n):
            t = 2 * pi * i / n
            pt = point(r, t)
            w = weight(r, t, pt) if callable(weight) else weight
            loop.append(c.point(pt, w))
        mat = (lambda i: material(j, i)) if callable(material) else material
        if prev is None:
            c.close(loop, mat(0) if callable(mat) else mat)
        else:
            c.join(prev, loop, mat)
        prev = loop
    c.close(prev, mat(0) if callable(mat) else mat)
    return c.build(sub)


def ribbon(name, pts, radii, mat, weights, n=8, flat=1.0, up=(0, 0, 1), sub=1):
    pts = list(map(Vector, pts))
    circles = []
    old = None
    for j, p in enumerate(pts):
        tangent = (pts[min(j + 1, len(pts) - 1)] - pts[max(0, j - 1)]).normalized()
        a = (
            tangent.cross(Vector(up)).normalized()
            if old is None
            else (old - tangent * tangent.dot(old)).normalized()
        )
        if a.length < 0.01:
            a = tangent.cross(Vector((0, 1, 0))).normalized()
        b = tangent.cross(a).normalized()
        old = a
        circles.append((j, p, a * radii[j], b * radii[j] * flat))

    def profile(r, t):
        return r[1] + r[2] * cos(t) + r[3] * sin(t)

    return sections(
        name, circles, n, profile, mat, lambda r, t, p: weights[r[0]] if type(weights) == list else weights, sub
    )


def lozenge(name, center, axis, width, height, depth, mat, weights, n=14, tilt=0, pear=0, sub=1):
    axis = Vector(axis).normalized()
    right = Vector((0, 0, 1)).cross(axis).normalized()
    if right.length < 0.01:
        right = Vector((0, 1, 0))
    up = axis.cross(right)
    a = right * cos(tilt) + up * sin(tilt)
    b = up * cos(tilt) - right * sin(tilt)

    def point(r, t):
        c = cos(r)
        return (
            Vector(center)
            + axis * (depth * sin(r))
            + a * (width * c * cos(t) * (1 + pear * sin(t)))
            + b * (height * c * sin(t))
        )

    return sections(name, [-1.47, -1.1, -0.55, 0, 0.55, 1.1, 1.47], n, point, mat, weights, sub)


body = Cage("01  •  Continuous coat & paws")
axial = [
    (-1.488, 0.071, 0.970, 0.747),
    (-1.450, 0.230, 1.101, 0.603),
    (-1.331, 0.355, 1.196, 0.501),
    (-1.198, 0.430, 1.244, 0.422),
    (-1.014, 0.466, 1.266, 0.401),
    (-0.804, 0.456, 1.271, 0.418),
    (-0.615, 0.420, 1.254, 0.457),
    (-0.438, 0.382, 1.241, 0.486),
    (-0.220, 0.369, 1.231, 0.491),
    (0.054, 0.392, 1.229, 0.462),
    (0.315, 0.434, 1.259, 0.419),
    (0.571, 0.474, 1.292, 0.374),
    (0.764, 0.485, 1.321, 0.341),
    (0.966, 0.489, 1.358, 0.341),
    (1.151, 0.462, 1.380, 0.378),
    (1.310, 0.375, 1.363, 0.441),
    (1.408, 0.273, 1.321, 0.509),
    (1.485, 0.141, 1.241, 0.645),
    (1.506, 0.046, 1.041, 0.786),
]


def trunk(x):
    return curve(x, [(-0.931, "Pelvis"), (-0.07, "Loin"), (0.523, "Ribs"), (0.976, "Chest")])


rows = []
N = 28
hip_ranges = [(2, 6), (11, 15)]
for j, (x, ry, hi, lo) in enumerate(axial):
    row = []
    for i in range(N):
        t = 2 * pi * i / N
        z = (hi + lo) * 0.5 - (hi - lo) * 0.5 * signed(cos(t), 0.91)
        y = ry * signed(sin(t), 0.95) * (1 - 0.032 * cos(t))
        w = trunk(x)
        if x > 0.6 and z > 1.02:
            w = merge(w, {"Neck": 1}, min(0.74, (z - 1.02) * 1.8) * min(1, (x - 0.6) * 2.5))
        row.append(body.point((x, y, z), w))
    if j:
        holes = set()
        if any(a < j <= b for a, b in hip_ranges):
            holes = set(range(1, 7)) | set(range(N - 7, N - 1))

        def bib(i):
            if j >= 16 and min(i, N - 1 - i) < 6:
                return "Burnt caramel"
            return "Black velvet"

        body.join(rows[-1], row, bib, holes)
    rows.append(row)
body.close(rows[0], "Black velvet")
body.close(rows[-1], "Burnt caramel")
for front, (a, b) in enumerate(hip_ranges):
    for side, s in [("L", 1), ("R", -1)]:
        ids = (
            [(j, 1) for j in range(a, b)]
            + [(b, i) for i in range(1, 7)]
            + [(j, 7) for j in range(b, a, -1)]
            + [(a, i) for i in range(7, 1, -1)]
        )
        prev = [rows[j][s * i % N] for j, i in ids]
        names = [
            p + "." + side for p in (["Arm", "Radius", "Paw"] if front else ["Thigh", "Shin", "Hock", "Foot"])
        ]
        upper = names[0]
        base = "Chest" if front else "Pelvis"
        for idx in prev:
            body.w[idx] = merge(body.w[idx], {upper: 1}, 0.14 if front else 0.21)
        if front:
            arm, low, paw = names
            bands = [
                (0.924, 0.305, 0.618, 0.274, 0.202, 0.107, blend(base, arm, 0.55)),
                (0.870, 0.321, 0.531, 0.223, 0.177, 0.046, blend(arm, low, 0.19)),
                (0.862, 0.316, 0.461, 0.188, 0.147, 0.008, blend(arm, low, 0.56)),
                (0.897, 0.301, 0.395, 0.174, 0.135, 0.003, blend(arm, low, 0.84)),
                (0.925, 0.299, 0.325, 0.152, 0.130, 0.006, low),
                (0.954, 0.296, 0.259, 0.148, 0.130, 0.017, blend(low, paw, 0.13)),
                (0.982, 0.296, 0.210, 0.153, 0.136, 0.006, blend(low, paw, 0.32)),
                (1.038, 0.296, 0.190, 0.201, 0.153, 0.000, blend(low, paw, 0.67)),
                (1.067, 0.296, 0.155, 0.234, 0.166, 0.000, blend(low, paw, 0.88)),
                (1.079, 0.296, 0.092, 0.241, 0.171, 0.000, paw),
                (1.081, 0.296, 0.038, 0.225, 0.168, 0.000, paw),
                (1.075, 0.296, 0.012, 0.205, 0.152, 0.000, paw),
                (1.066, 0.296, 0.010, 0.136, 0.094, 0.000, paw),
            ]
            boot = 6
        else:
            arm, low, ankle, paw = names
            bands = [
                (-0.945, 0.316, 0.697, 0.342, 0.232, 0.135, blend(base, arm, 0.58)),
                (-0.884, 0.329, 0.568, 0.296, 0.205, 0.068, blend(arm, low, 0.18)),
                (-0.852, 0.329, 0.482, 0.256, 0.182, 0.038, blend(arm, low, 0.54)),
                (-0.913, 0.316, 0.413, 0.206, 0.142, 0.012, blend(arm, low, 0.82)),
                (-1.018, 0.299, 0.348, 0.158, 0.125, 0.006, blend(low, ankle, 0.19)),
                (-1.063, 0.295, 0.293, 0.144, 0.121, 0.000, blend(low, ankle, 0.55)),
                (-1.043, 0.294, 0.237, 0.126, 0.117, 0.012, blend(low, ankle, 0.86)),
                (-1.008, 0.291, 0.193, 0.138, 0.129, 0.002, blend(ankle, paw, 0.29)),
                (-0.949, 0.291, 0.161, 0.189, 0.154, 0.000, blend(ankle, paw, 0.74)),
                (-0.922, 0.291, 0.117, 0.217, 0.157, 0.000, paw),
                (-0.908, 0.291, 0.061, 0.224, 0.161, 0.000, paw),
                (-0.914, 0.291, 0.022, 0.206, 0.154, 0.000, paw),
                (-0.923, 0.291, 0.009, 0.162, 0.122, 0.000, paw),
            ]
            boot = 7
        for j, (xc, yc, zc, rx, ry, slant, w) in enumerate(bands):
            ring = []
            for k in range(20):
                ang = (k - 7.0) * 2 * pi / 20
                f, u = cos(ang), sin(ang)
                notch = 0.15 * exp(-(((abs(u) - 0.33) / 0.100) ** 2)) if f > 0 and j >= 9 else 0
                toe = signed(f, 0.82) * (1 - notch)
                x = xc + rx * toe * (1.06 if j >= 6 else 1.0)
                y = s * (yc + ry * 1.044 * signed(u, 0.88) * (1 + max(0, j - 7) * 0.017 * f))
                z = zc + slant * u
                if j < 2:
                    z -= 0.048 * (1 - u) * (1 - j * 0.6)
                if j == boot - 1:
                    z += 0.043 * f + 0.017 * sin(ang * 3)
                if j in (8, 9) and f > 0.57:
                    z -= 0.013 * f
                ring.append(body.point((x, y, z), w))
            body.join(prev, ring, "Black velvet" if j < boot else "Burnt caramel")
            prev = ring
        body.close(prev, "Cuff")
        x0 = 1.315 if front else -0.698
        for sig in [-1, 1]:
            y0 = 0.296 if front else 0.291
            ribbon(
                ("Toe F" if front else "Toe H") + side + str(sig),
                [
                    (x0 - 0.054, s * (y0 + sig * 0.052), 0.162 if front else 0.142),
                    (x0 - 0.01, s * (y0 + sig * 0.054), 0.135 if front else 0.108),
                    (x0 + 0.002, s * (y0 + sig * 0.055), 0.083),
                    (x0 - 0.010, s * (y0 + sig * 0.054), 0.047),
                ],
                [0.001, 0.010, 0.009, 0.001],
                "Cuff",
                paw,
                n=6,
                sub=1,
            )
body.build()

neck = [
    (0.616, 0.937, 0.429, 0.297),
    (0.773, 1.001, 0.505, 0.422),
    (0.924, 1.074, 0.519, 0.458),
    (1.030, 1.135, 0.495, 0.441),
    (1.125, 1.207, 0.444, 0.416),
    (1.230, 1.254, 0.411, 0.393),
    (1.467, 1.362, 0.387, 0.394),
    (1.605, 1.400, 0.324, 0.345),
]


def collar_pt(r, t):
    z, x, a, b = r
    return (x + a * cos(t), b * sin(t), z - (0.18 if z > 0.94 else 0.11) * a * cos(t))


sections(
    "02  •  Throat",
    neck,
    24,
    collar_pt,
    lambda j, i: "Burnt caramel" if j <= 4 and min(i, 23 - i) < 4 else "Black velvet",
    lambda r, t, p: curve(r[0], [(0.78, "Chest"), (1.16, "Neck"), (1.48, "Head")]),
)
sections(
    "03  •  Vermilion collar",
    [
        (1.009, 1.09, 0.537, 0.482),
        (1.024, 1.101, 0.548, 0.488),
        (1.041, 1.105, 0.564, 0.505),
        (1.19, 1.167, 0.546, 0.483),
        (1.214, 1.195, 0.523, 0.471),
        (1.225, 1.211, 0.476, 0.426),
    ],
    32,
    collar_pt,
    "Poppy",
    "Neck",
)
ribbon(
    "Leather loop",
    [(1.659, 0, 1.033), (1.680, 0, 0.965), (1.679, 0, 0.873)],
    [0.029, 0.035, 0.028],
    "Butterscotch",
    "Tag",
    up=(0, 1, 0),
)
lozenge("Golden tag", (1.684, 0, 0.836), (1, 0, 0.06), 0.106, 0.111, 0.032, "Butterscotch", "Tag", n=20)
lozenge("Button on tag", (1.715, 0, 0.845), (1, 0, 0.06), 0.031, 0.031, 0.008, "Poppy", "Tag", n=10)
tail_path = []
tail_w = []
for i in range(len(tails) - 1):
    a, b = map(Vector, tails[i : i + 2])
    tail_path += [a, (a + b) / 2]
    tail_w += [blend("Tail.%02d" % (i - 1) if i else "Pelvis", "Tail.%02d" % i, 0.50), "Tail.%02d" % i]
tail_path.extend([Vector(tails[-1]), Vector(tails[-1]) + Vector((0.004, 0, 0.035))])
tail_w.extend(["Tail.05"] * 2)
ribbon(
    "04  •  Whip tail",
    tail_path,
    [0.145, 0.129, 0.111, 0.103, 0.096, 0.09, 0.084, 0.079, 0.071, 0.064, 0.056, 0.051, 0.038, 0.015],
    "Black velvet",
    tail_w,
    n=12,
)

skull = [
    (0.955, 0.102, 1.75, 1.42),
    (0.987, 0.252, 1.938, 1.24),
    (1.062, 0.431, 2.037, 1.145),
    (1.216, 0.552, 2.151, 1.067),
    (1.397, 0.637, 2.202, 1.028),
    (1.606, 0.702, 2.201, 1.009),
    (1.778, 0.704, 2.159, 1.015),
    (1.916, 0.636, 2.093, 1.045),
    (2.036, 0.530, 1.986, 1.071),
    (2.116, 0.434, 1.866, 1.084),
    (2.149, 0.387, 1.747, 1.091),
    (2.184, 0.356, 1.597, 1.094),
    (2.240, 0.343, 1.535, 1.090),
    (2.382, 0.322, 1.519, 1.090),
    (2.511, 0.284, 1.510, 1.119),
    (2.586, 0.204, 1.484, 1.152),
    (2.622, 0.120, 1.404, 1.198),
    (2.628, 0.040, 1.33, 1.232),
]


def face_point(r, t):
    x, w, hi, lo = r
    if r in skull:
        idx = skull.index(r)
        ang = [
            0.46,
            0.46,
            0.50,
            0.53,
            0.63,
            0.78,
            0.96,
            1.111,
            1.14,
            1.22,
            1.396,
            1.78,
            2.01,
            2.07,
            2.15,
            2.19,
            2.26,
            2.30,
        ][idx]
        u = min(t, 2 * pi - t) / pi
        a = u * 2 * ang if u <= 0.5 else ang + (u - 0.5) * 2 * (pi - ang)
        t = a if t < pi else (2 * pi - a)
    a = cos(t)
    cheek = exp(-(((x - 1.934) / 0.28) ** 2))
    lip = exp(-(((x - 2.410) / 0.245) ** 2))
    y = w * signed(sin(t), 0.948 - 0.11 * lip) * (1 + 0.109 * a * cheek)
    z = (lo + hi) * 0.5 - (hi - lo) * 0.5 * signed(a, 0.945 - 0.18 * lip)
    if a > 0.3:
        z -= 0.026 * lip * exp(-(((abs(y) - 0.149) / 0.083) ** 2)) * a
    if x > 2.02:
        z += 0.022 * (x - 2.02)
    return (x, y, z)


def markings(j, i):
    k = min(i, 31 - i)
    if k < 8 and j >= 4:
        return "Honey biscuit" if j >= 11 else "Burnt caramel"
    return "Black velvet"


muzzle = sections("05  •  Cheeks, stop & muzzle", skull, 32, face_point, markings, "Head")


def bvh(obj):
    return BVHTree.FromObject(obj, bpy.context.evaluated_depsgraph_get())


skin_surface = bvh(muzzle)


def settle(surface, point, direction, depth):
    axis = Vector(direction).normalized()
    pos, normal, index, distance = surface.ray_cast(Vector(point) + axis * 0.22, -axis, 0.46)
    if pos is None:
        return (Vector(point), axis)
    return (pos - normal * depth, normal)


for side, s in [("L", 1), ("R", -1)]:
    ear = [
        (2.124, 1.528, 0.537, 0.108, 0.062, 0.010),
        (2.096, 1.501, 0.563, 0.245, 0.120, 0.015),
        (2.029, 1.478, 0.602, 0.335, 0.158, 0.012),
        (1.959, 1.462, 0.634, 0.368, 0.174, 0.006),
        (1.867, 1.434, 0.682, 0.378, 0.171, 0.008),
        (1.718, 1.396, 0.722, 0.379, 0.151, 0.020),
        (1.558, 1.350, 0.749, 0.381, 0.147, 0.024),
        (1.377, 1.299, 0.768, 0.383, 0.150, 0.040),
        (1.198, 1.229, 0.769, 0.393, 0.154, 0.051),
        (1.040, 1.206, 0.759, 0.382, 0.166, 0.059),
        (0.925, 1.21, 0.761, 0.311, 0.166, 0.051),
        (0.860, 1.240, 0.783, 0.192, 0.117, 0.032),
        (0.850, 1.262, 0.799, 0.063, 0.043, 0.016),
    ]

    def ear_point(r, t):
        z, x, y, w, b, slant = r
        a = cos(t)
        u = sin(t)
        fold = exp(-(((a - 0.49) / 0.248) ** 2))
        return (
            x + w * signed(a, 0.96),
            s * (y + b * signed(u, 0.87) + 0.070 * a - 0.043 * fold * max(u, 0) - 0.057 * a * a),
            z + slant * a - 0.028 * u,
        )

    sections(
        "06  •  Velvet ear " + side,
        ear,
        20,
        ear_point,
        "Satin ear",
        lambda r, t, p: curve(p[2], [(1.10, "Flop." + side), (1.76, "Ear." + side), (2.18, "Head")]),
    )
    normal = Vector((0.85, 0.496 * s, 0.168)).normalized()
    u = Vector((-0.506, 0.862 * s, 0))
    v = Vector((-0.15, -0.081 * s, 0.984))
    center = Vector((2.054, 0.379 * s, 1.670))
    lid = "Blink." + side
    eye = "Eye." + side
    lozenge(
        "Lash " + side,
        center - normal * 0.006,
        normal,
        0.175,
        0.195,
        0.085,
        "Ink",
        lid,
        18,
        tilt=0.08 * s,
        pear=-0.03,
    )
    lozenge(
        "Chestnut " + side,
        center + normal * 0.021 - v * 0.010,
        normal,
        0.159,
        0.169,
        0.08,
        "Toffee iris",
        lid,
        18,
        tilt=0.06 * s,
    )
    pupil = lozenge(
        "Pupil " + side,
        center + normal * 0.040 + v * 0.015 - u * 0.009,
        normal,
        0.143,
        0.151,
        0.075,
        "Ink",
        eye,
        18,
    )
    cornea = bvh(pupil)
    large, na = settle(cornea, center + normal * 0.111 + v * 0.060 - u * 0.051 * s, normal, 0.006)
    small, nb = settle(cornea, center + normal * 0.110 - v * 0.054 + u * 0.032 * s, normal, 0.003)
    lozenge("Window " + side, large, na, 0.051, 0.056, 0.020, "Light", eye, 12)
    lozenge("Catchlight " + side, small, nb, 0.019, 0.019, 0.009, "Light", eye, 8, sub=0)
    browNormal = (0.68, 0.478 * s, 0.63)
    arch, axis = settle(skin_surface, (1.974, 0.366 * s, 1.903), browNormal, 0.008)
    lozenge(
        "Biscuit brow " + side,
        arch,
        axis,
        0.135,
        0.076,
        0.052,
        "Burnt caramel",
        "Brow." + side,
        18,
        tilt=-0.30 * s,
        pear=0.02,
    )
    ribbon(
        "Smile " + side,
        [
            (2.609, 0, 1.208),
            (2.594, 0.106 * s, 1.175),
            (2.533, 0.204 * s, 1.158),
            (2.438, 0.264 * s, 1.150),
            (2.317, 0.298 * s, 1.151),
            (2.234, 0.330 * s, 1.178),
            (2.186, 0.350 * s, 1.235),
            (2.183, 0.348 * s, 1.254),
        ],
        [0.012, 0.020, 0.020, 0.020, 0.022, 0.020, 0.014, 0.004],
        "Espresso",
        "Head",
        up=(0, 0, 1),
    )
    for k, (x, y, z) in enumerate([(2.500, 0.288, 1.324), (2.417, 0.318, 1.281), (2.467, 0.305, 1.244)]):
        spot, axis = settle(skin_surface, (x, y * s, z), (0.42, 0.92 * s, 0), 0.003)
        lozenge("Freckle " + side + str(k), spot, axis, 0.014, 0.014, 0.008, "Cuff", "Head", 8, sub=0)
nose = [
    (2.487, 0.091, 1.548, 1.388),
    (2.526, 0.191, 1.585, 1.34),
    (2.615, 0.225, 1.599, 1.286),
    (2.709, 0.211, 1.578, 1.276),
    (2.750, 0.143, 1.538, 1.31),
    (2.758, 0.069, 1.471, 1.358),
]


def nose_pt(r, t):
    x, ry, top, bot = r
    return (
        x - 0.026 * cos(t),
        signed(sin(t), 0.82) * ry * (1 - 0.219 * cos(t)),
        (top + bot) * 0.5 - (top - bot) * 0.5 * signed(cos(t), 0.87),
    )


sections("07  •  Licorice nose", nose, 20, nose_pt, "Licorice", "Head")
for side, s in [("L", 1), ("R", -1)]:
    lozenge(
        "Nostril " + side,
        (2.747, 0.117 * s, 1.444),
        (0.92, 0.395 * s, 0.12),
        0.046,
        0.031,
        0.013,
        "Ink",
        "Head",
        12,
        -0.34 * s,
    )
lozenge(
    "Nose gleam",
    (2.700, -0.058, 1.569),
    (0.38, -0.16, 0.94),
    0.067,
    0.024,
    0.013,
    "Nose light",
    "Head",
    16,
    -0.12,
)
ribbon(
    "Philtrum",
    [(2.638, 0, 1.337), (2.630, 0, 1.251), (2.608, 0, 1.210)],
    [0.018, 0.014, 0.008],
    "Espresso",
    "Head",
)
jaw = [
    (1.782, 0.156, 1.290, 1.080),
    (1.887, 0.276, 1.269, 1.015),
    (2.078, 0.300, 1.230, 1.000),
    (2.261, 0.274, 1.219, 1.001),
    (2.411, 0.218, 1.211, 1.033),
    (2.484, 0.132, 1.182, 1.083),
    (2.503, 0.032, 1.142, 1.105),
]
sections("08  •  Chin", jaw, 16, face_point, lambda j, i: "Espresso" if 4 <= i <= 11 else "Chin", "Mouth")
tongue = [
    (2.205, 0.053, 1.155, 1.12),
    (2.318, 0.109, 1.158, 1.069),
    (2.445, 0.133, 1.138, 1.053),
    (2.531, 0.126, 1.111, 1.008),
    (2.570, 0.092, 1.043, 0.985),
    (2.573, 0.031, 1.009, 0.982),
]
sections("09  •  Rosy tongue", tongue, 16, face_point, "Watermelon", "Lick")
ribbon(
    "Tongue line",
    [(2.391, 0, 1.148), (2.515, 0, 1.116), (2.564, 0, 1.069)],
    [0.003, 0.010, 0.001],
    "Jam",
    "Lick",
)


def export():
    graph = bpy.context.evaluated_depsgraph_get()
    vertices = bytearray()
    triangles = bytearray()
    accumulated = 0
    palette = list(coat.keys())
    sizes = {}
    for obj in objects:
        evaluated = obj.evaluated_get(graph)
        mesh = evaluated.to_mesh(preserve_all_data_layers=True, depsgraph=graph)
        mesh.calc_loop_triangles()
        indices = {}
        groups = [lookup[g.name] for g in obj.vertex_groups]
        used = [palette.index(m.name) for m in mesh.materials]
        sizes[obj.name] = [len(mesh.vertices), len(mesh.loop_triangles)]
        for face in mesh.loop_triangles:
            mat = used[face.material_index]
            for index in face.vertices:
                k = (index, mat)
                if k not in indices:
                    indices[k] = accumulated
                    accumulated += 1
                    v = mesh.vertices[index]
                    pairs = sorted(
                        [(p.weight, groups[p.group]) for p in v.groups if p.weight > 0.00001], reverse=True
                    )[:4]
                    pairs += [(0.0, 0)] * (4 - len(pairs))
                    total = sum(a for a, b in pairs)
                    assert total > 0.95, (obj.name, total)
                    vertices.extend(
                        struct.pack(
                            "<12f4I",
                            *v.co,
                            float(mat),
                            *v.normal,
                            0.0,
                            *[a / total for a, b in pairs],
                            *[b for a, b in pairs],
                        )
                    )
                triangles.extend(struct.pack("<I", indices[k]))
        evaluated.to_mesh_clear()
    meta = dict(
        version=1,
        vertices=accumulated,
        indices=len(triangles) // 4,
        bones=bones,
        materials=[dict(name=k, tones=[color(val) for val in coat[k]]) for k in palette],
        parts=sizes,
    )
    (bundle / "Doxie.mesh").write_bytes(vertices + triangles)
    (bundle / "Doxie.json").write_text(json.dumps(meta, indent=2, ensure_ascii=False))
    print("Mesh", accumulated, len(triangles) // 12, "faces", len(bones), "joints", len(objects), "objects")


export()
arm = bpy.data.armatures.new("Doxie • deformation")
rig = bpy.data.objects.new("Biscuit", arm)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
rig.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
for b in bones:
    edit = arm.edit_bones.new(b["name"])
    edit.head = b["head"]
    edit.tail = b["tip"]
    if b["parent"] >= 0:
        edit.parent = arm.edit_bones[bones[b["parent"]]["name"]]
    edit.inherit_scale = "NONE"
bpy.ops.object.mode_set(mode="OBJECT")
arm.display_type = "OCTAHEDRAL"
rig.show_in_front = False
rig.hide_render = False
for obj in objects:
    obj.parent = rig
    mod = obj.modifiers.new("Biscuit", "ARMATURE")
    mod.object = rig
    mod.use_deform_preserve_volume = False


def bake(path):
    actions = json.loads(path.read_text())
    rig.animation_data_create()
    for name, frames in actions.items():
        action = bpy.data.actions.new(name=name)
        action.use_fake_user = True
        rig.animation_data.action = action
        last = {}
        for step in frames:
            frame = step["frame"]
            poses = {}
            for b, a in zip(bones, step["matrices"]):
                m = Matrix([a[i : i + 4] for i in range(0, 16, 4)]).transposed()
                bone = rig.pose.bones[b["name"]]
                rest = bone.bone.matrix_local
                target = m @ rest
                if bone.parent:
                    local = bone.bone.convert_local_to_pose(
                        target,
                        rest,
                        parent_matrix=poses[bone.parent.name],
                        parent_matrix_local=bone.parent.bone.matrix_local,
                        invert=True,
                    )
                else:
                    local = bone.bone.convert_local_to_pose(target, rest, invert=True)
                loc, rot, scl = local.decompose()
                if bone.name in last and rot.dot(last[bone.name]) < 0:
                    rot.negate()
                last[bone.name] = rot.copy()
                bone.rotation_mode = "QUATERNION"
                bone.location = loc
                bone.rotation_quaternion = rot
                bone.scale = scl
                trs = Matrix.LocRotScale(loc, rot, scl)
                if bone.parent:
                    poses[bone.name] = bone.bone.convert_local_to_pose(
                        trs,
                        rest,
                        parent_matrix=poses[bone.parent.name],
                        parent_matrix_local=bone.parent.bone.matrix_local,
                    )
                else:
                    poses[bone.name] = bone.bone.convert_local_to_pose(trs, rest)
                for key in ["location", "rotation_quaternion", "scale"]:
                    bone.keyframe_insert(data_path=key, frame=frame, group=bone.name)
        print("Action", name, len(frames))
    rig.animation_data.action = bpy.data.actions.get("Idle")
    scene.frame_start = 1
    scene.frame_end = int(rig.animation_data.action.frame_range[1])
    scene.frame_set(1)


if "--" in sys.argv:
    options = sys.argv[sys.argv.index("--") + 1 :]
    if options:
        bake(Path(options[0]))


def look(o, p):
    o.rotation_euler = (Vector(p) - o.location).to_track_quat("-Z", "Y").to_euler()


def soft(name, pos, power, width, col):
    light = bpy.data.lights.new(name, type="AREA")
    light.energy = power
    light.shape = "DISK"
    light.size = width
    light.color = col
    obj = bpy.data.objects.new(name, light)
    scene.collection.objects.link(obj)
    obj.location = pos
    look(obj, (0, 0, 1))
    obj.hide_set(True)


soft("Apricot", (4, -4, 7), 700, 5.0, (1, 0.87, 0.78))
soft("Skylight", (2, 6, 5), 520, 5, (0.77, 0.88, 1))
soft("Bounce", (-4, -3, 3), 300, 4, (0.8, 0.8, 1))
camera = bpy.data.cameras.new("Orthographic")
cam = bpy.data.objects.new("Fetch", camera)
scene.collection.objects.link(cam)
cam.location = (6, -9, 6.8)
look(cam, (0.12, 0, 1.04))
camera.type = "ORTHO"
camera.ortho_scale = 5.63
cam.hide_set(True)
scene.camera = cam
scene.world = bpy.data.worlds.new("Cloud")
scene.world.color = (0.52, 0.52, 0.55)
scene.view_settings.view_transform = "Standard"
rig.select_set(False)
for screen in bpy.data.screens:
    for area in screen.areas:
        for space in area.spaces:
            if space.type == "FILE_BROWSER" and space.params:
                space.params.directory = b"//"
        if area.type != "VIEW_3D":
            continue
        view = area.spaces.active
        view.shading.type = "SOLID"
        view.shading.color_type = "MATERIAL"
        view.shading.light = "STUDIO"
        view.overlay.show_floor = False
        view.overlay.show_axis_x = False
        view.overlay.show_axis_y = False
        view.overlay.show_cursor = False
        view.overlay.show_bones = False
        view.region_3d.view_rotation = cam.rotation_euler.to_quaternion()
        view.region_3d.view_location = (0.10, 0, 1.1)
        view.region_3d.view_distance = 5.9
bpy.ops.wm.save_as_mainfile(filepath=str(home / "Biscuit.blend"), compress=True)

#!/usr/bin/env python3
"""
TacticalDark — Procedural Hard-Surface Tactical Power-Up 3D Model Generator
Generates all 10 production-ready glTF 2.0 binary (.glb) assets in `asset model/`:
  1. PowerUp_Grenade.glb      (Type.BOMB = 0)
  2. PowerUp_Health.glb       (Type.HEAL = 1)
  3. PowerUp_Satellite.glb    (Type.INTEL_SAT = 2)
  4. PowerUp_TeamSat.glb      (Type.ENEMY_SAT = 3)
  5. PowerUp_Flashbang.glb    (Type.FLASH = 4)
  6. PowerUp_Smoke.glb        (Type.SMOKE = 5)
  7. PowerUp_Trap.glb         (Type.TRAP = 6)
  8. PowerUp_Invis.glb        (Type.INVIS = 7, with named node/mesh Core_Crystal)
  9. PowerUp_SpecialGun.glb   (Type.SPECIAL_GUN = 8)
 10. PowerUp_TrapBreaker.glb  (Type.TRAP_BREAKER = 9)

Visual Identity: "Sis & Cam" (docs/SANAT_KITABI.md)
Standards:
  - Python 3.14 standard library only (math, struct, json, os, sys)
  - 500–1,200 triangles per model, centered at (0, 0, 0), +Y up, max axis = 0.65 m
  - Outward-facing CCW winding, unit-length normals, valid UVs, doubleSided=False
  - No pedestal/base plate geometry
"""

import json
import math
import os
import struct
import sys

TARGET_SIZE = 0.65
PI = math.pi
TAU = 2.0 * math.pi


# ==============================================================================
# 3D Math Utilities
# ==============================================================================

def v_add(a, b):
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_scale(a, s):
    return (a[0] * s, a[1] * s, a[2] * s)


def v_dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_len(a):
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def v_norm(a, fallback=(0.0, 1.0, 0.0)):
    l = v_len(a)
    if l < 1e-12:
        return fallback
    inv = 1.0 / l
    return (a[0] * inv, a[1] * inv, a[2] * inv)


def rot_matrix_euler(rx=0.0, ry=0.0, rz=0.0):
    """Intrinsic Z-Y-X Euler rotation matrix (radians) as 3 row tuples."""
    cx, sx = math.cos(rx), math.sin(rx)
    cy, sy = math.cos(ry), math.sin(ry)
    cz, sz = math.cos(rz), math.sin(rz)
    # R = Rz * Ry * Rx
    return (
        (cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx),
        (sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx),
        (-sy, cy * sx, cy * cx),
    )


def mat_mul_vec(m, v):
    return (
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    )


def xform_point(p, center=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0)):
    if rot != (0.0, 0.0, 0.0):
        m = rot_matrix_euler(rot[0], rot[1], rot[2])
        p = mat_mul_vec(m, p)
    return v_add(p, center)


def xform_normal(n, rot=(0.0, 0.0, 0.0)):
    if rot != (0.0, 0.0, 0.0):
        m = rot_matrix_euler(rot[0], rot[1], rot[2])
        n = mat_mul_vec(m, n)
    return v_norm(n)


# ==============================================================================
# 2D Polygon Triangulation (Ear Clipping for Non-Convex Extrusions)
# ==============================================================================

def poly_area_2d(pts):
    area = 0.0
    n = len(pts)
    for i in range(n):
        x0, y0 = pts[i]
        x1, y1 = pts[(i + 1) % n]
        area += x0 * y1 - x1 * y0
    return 0.5 * area


def _point_in_tri_2d(p, a, b, c):
    def sign(p1, p2, p3):
        return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])
    d1 = sign(p, a, b)
    d2 = sign(p, b, c)
    d3 = sign(p, c, a)
    has_neg = (d1 < -1e-9) or (d2 < -1e-9) or (d3 < -1e-9)
    has_pos = (d1 > 1e-9) or (d2 > 1e-9) or (d3 > 1e-9)
    return not (has_neg and has_pos)


def triangulate_2d(pts):
    """Ear-clipping triangulator for simple 2D polygon. Returns CCW index triples."""
    n = len(pts)
    if n < 3:
        return []
    # Ensure CCW
    indices = list(range(n))
    if poly_area_2d(pts) < 0.0:
        indices.reverse()

    tris = []
    guard = 0
    while len(indices) > 3 and guard < 1000:
        guard += 1
        ear_found = False
        m = len(indices)
        for i in range(m):
            i_prev = indices[(i - 1) % m]
            i_curr = indices[i]
            i_next = indices[(i + 1) % m]
            a, b, c = pts[i_prev], pts[i_curr], pts[i_next]
            cross = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
            if cross <= 1e-9:
                continue
            inside = False
            for j in range(m):
                idx = indices[j]
                if idx in (i_prev, i_curr, i_next):
                    continue
                if _point_in_tri_2d(pts[idx], a, b, c):
                    inside = True
                    break
            if not inside:
                tris.append((i_prev, i_curr, i_next))
                indices.pop(i)
                ear_found = True
                break
        if not ear_found:
            # Fallback fan
            for k in range(1, len(indices) - 1):
                tris.append((indices[0], indices[k], indices[k + 1]))
            break
    if len(indices) == 3:
        tris.append((indices[0], indices[1], indices[2]))
    return tris


# ==============================================================================
# Hard-Surface Mesh Builder
# ==============================================================================

class PrimitiveBuffer:
    """Stores vertices and triangle indices for one material primitive."""

    def __init__(self, material_name):
        self.material_name = material_name
        self.positions = []
        self.normals = []
        self.uvs = []
        self.indices = []

    def add_tri(self, p0, p1, p2, n0=None, n1=None, n2=None,
                uv0=(0.0, 0.0), uv1=(1.0, 0.0), uv2=(0.0, 1.0),
                hint_outward=None):
        e1 = v_sub(p1, p0)
        e2 = v_sub(p2, p0)
        face_n = v_cross(e1, e2)
        area2 = v_len(face_n)
        if area2 < 1e-10:
            return
        fn = (face_n[0] / area2, face_n[1] / area2, face_n[2] / area2)

        if n0 is None or n1 is None or n2 is None:
            # Flat shading
            if hint_outward is not None and v_dot(fn, hint_outward) < 0.0:
                p1, p2 = p2, p1
                uv1, uv2 = uv2, uv1
                fn = (-fn[0], -fn[1], -fn[2])
            n0 = n1 = n2 = fn
        else:
            n0 = v_norm(n0, fn)
            n1 = v_norm(n1, fn)
            n2 = v_norm(n2, fn)
            avg_n = v_add(v_add(n0, n1), n2)
            if v_dot(fn, avg_n) < 0.0:
                p1, p2 = p2, p1
                n1, n2 = n2, n1
                uv1, uv2 = uv2, uv1

        base = len(self.positions)
        self.positions.extend([p0, p1, p2])
        self.normals.extend([n0, n1, n2])
        self.uvs.extend([uv0, uv1, uv2])
        self.indices.extend([base, base + 1, base + 2])

    def add_quad(self, p0, p1, p2, p3, n0=None, n1=None, n2=None, n3=None,
                 uv0=(0.0, 0.0), uv1=(1.0, 0.0), uv2=(1.0, 1.0), uv3=(0.0, 1.0),
                 hint_outward=None):
        self.add_tri(p0, p1, p2, n0, n1, n2, uv0, uv1, uv2, hint_outward)
        self.add_tri(p0, p2, p3, n0, n2, n3, uv0, uv2, uv3, hint_outward)


class MeshPart:
    """One named node/mesh in the glTF scene, with multiple material primitives."""

    def __init__(self, name):
        self.name = name
        self.prims = {}

    def _get(self, mat):
        if mat not in self.prims:
            self.prims[mat] = PrimitiveBuffer(mat)
        return self.prims[mat]

    def tri_count(self):
        return sum(len(p.indices) // 3 for p in self.prims.values())

    # ---- Hard-Surface Primitives ----

    def add_box(self, size, center=(0.0, 0.0, 0.0), rot=(0.0, 0.0, 0.0), mat="default"):
        """Crisp flat-shaded box centered at `center` with Euler `rot`."""
        pb = self._get(mat)
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        faces = [
            # (+X)
            ([(hx, -hy, hz), (hx, -hy, -hz), (hx, hy, -hz), (hx, hy, hz)], (1, 0, 0)),
            # (-X)
            ([(-hx, -hy, -hz), (-hx, -hy, hz), (-hx, hy, hz), (-hx, hy, -hz)], (-1, 0, 0)),
            # (+Y)
            ([(-hx, hy, hz), (hx, hy, hz), (hx, hy, -hz), (-hx, hy, -hz)], (0, 1, 0)),
            # (-Y)
            ([(-hx, -hy, -hz), (hx, -hy, -hz), (hx, -hy, hz), (-hx, -hy, hz)], (0, -1, 0)),
            # (+Z)
            ([(-hx, -hy, hz), (hx, -hy, hz), (hx, hy, hz), (-hx, hy, hz)], (0, 0, 1)),
            # (-Z)
            ([(hx, -hy, -hz), (-hx, -hy, -hz), (-hx, hy, -hz), (hx, hy, -hz)], (0, 0, -1)),
        ]
        for pts, nrm in faces:
            tp = [xform_point(p, center, rot) for p in pts]
            tn = xform_normal(nrm, rot)
            pb.add_quad(tp[0], tp[1], tp[2], tp[3], hint_outward=tn)

    def add_chamfer_box(self, size, chamfer=0.015, center=(0.0, 0.0, 0.0),
                        rot=(0.0, 0.0, 0.0), mat="default"):
        """Octagonal-profile chamfered box extruded along Y (chamfered on X/Z corners)."""
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        c = min(chamfer, hx * 0.45, hz * 0.45)
        poly = [
            (hx - c, -hz),
            (hx, -hz + c),
            (hx, hz - c),
            (hx - c, hz),
            (-hx + c, hz),
            (-hx, hz - c),
            (-hx, -hz + c),
            (-hx + c, -hz),
        ]
        self.add_extruded_poly(poly, size[1], center=center, rot=rot, mat=mat)

    def add_extruded_poly(self, poly_xz, height, center=(0.0, 0.0, 0.0),
                          rot=(0.0, 0.0, 0.0), mat="default",
                          cap_top=True, cap_bot=True):
        """
        Extrudes a 2D polygon in the XZ plane along Y from -height/2 to +height/2.
        poly_xz: list of (x, z) tuples.
        """
        pb = self._get(mat)
        # Ensure consistent CCW in (x, z) where +Y is up -> when looking from +Y down,
        # (x, -z) is standard 2D; let's work in (x, z) and compute outward normals explicitly.
        pts = list(poly_xz)
        # Normalize to positive signed area in (x, z)
        if poly_area_2d(pts) < 0.0:
            pts.reverse()
        hy = height * 0.5
        n = len(pts)

        # Compute bounding box for UVs
        xs = [p[0] for p in pts]
        zs = [p[1] for p in pts]
        min_x, max_x = min(xs), max(xs)
        min_z, max_z = min(zs), max(zs)
        dx = max(max_x - min_x, 1e-6)
        dz = max(max_z - min_z, 1e-6)

        # Side walls: for positive area in (x, z), outward normal is (dz_e, 0, -dx_e)
        for i in range(n):
            x0, z0 = pts[i]
            x1, z1 = pts[(i + 1) % n]
            ex, ez = x1 - x0, z1 - z0
            out_n = xform_normal(v_norm((ez, 0.0, -ex)), rot)
            p0 = xform_point((x0, -hy, z0), center, rot)
            p1 = xform_point((x1, -hy, z1), center, rot)
            p2 = xform_point((x1, hy, z1), center, rot)
            p3 = xform_point((x0, hy, z0), center, rot)
            u0 = i / n
            u1 = (i + 1) / n
            pb.add_quad(p0, p1, p2, p3,
                        uv0=(u0, 0.0), uv1=(u1, 0.0), uv2=(u1, 1.0), uv3=(u0, 1.0),
                        hint_outward=out_n)

        # Caps
        tris = triangulate_2d(pts)
        top_n = xform_normal((0.0, 1.0, 0.0), rot)
        bot_n = xform_normal((0.0, -1.0, 0.0), rot)
        for i0, i1, i2 in tris:
            a, b, c = pts[i0], pts[i1], pts[i2]
            uva = ((a[0] - min_x) / dx, (a[1] - min_z) / dz)
            uvb = ((b[0] - min_x) / dx, (b[1] - min_z) / dz)
            uvc = ((c[0] - min_x) / dx, (c[1] - min_z) / dz)
            if cap_top:
                pa = xform_point((a[0], hy, a[1]), center, rot)
                pb_ = xform_point((b[0], hy, b[1]), center, rot)
                pc = xform_point((c[0], hy, c[1]), center, rot)
                pb.add_tri(pa, pb_, pc, uv0=uva, uv1=uvb, uv2=uvc, hint_outward=top_n)
            if cap_bot:
                pa = xform_point((a[0], -hy, a[1]), center, rot)
                pb_ = xform_point((b[0], -hy, b[1]), center, rot)
                pc = xform_point((c[0], -hy, c[1]), center, rot)
                pb.add_tri(pa, pc, pb_, uv0=uva, uv1=uvc, uv2=uvb, hint_outward=bot_n)

    def add_lathe(self, profile_ry, segs=16, center=(0.0, 0.0, 0.0),
                  rot=(0.0, 0.0, 0.0), mat="default",
                  smooth_radial=True, phase=0.0):
        """
        Revolves a profile [(r0, y0), (r1, y1), ...] around the Y axis.
        Profile should be ordered from bottom to top so outward normal is (dy, -dr) in (r, y).
        Each segment between profile[k] and profile[k+1] is crisp along the profile
        (sharp hard-surface edges) and optionally smooth radially.
        """
        pb = self._get(mat)
        n_prof = len(profile_ry)
        if n_prof < 2:
            return

        # Precompute ring angles
        angles = [phase + TAU * i / segs for i in range(segs)]
        ca = [math.cos(a) for a in angles]
        sa = [math.sin(a) for a in angles]

        for k in range(n_prof - 1):
            r0, y0 = profile_ry[k]
            r1, y1 = profile_ry[k + 1]
            dr = r1 - r0
            dy = y1 - y0
            seg_len = math.hypot(dr, dy)
            if seg_len < 1e-8:
                continue
            # Outward radial/vertical normal components for bottom->top profile
            nr = dy / seg_len
            ny = -dr / seg_len
            v0 = k / (n_prof - 1)
            v1 = (k + 1) / (n_prof - 1)

            for i in range(segs):
                j = (i + 1) % segs
                u0 = i / segs
                u1 = (i + 1) / segs

                p00 = xform_point((r0 * ca[i], y0, r0 * sa[i]), center, rot)
                p10 = xform_point((r0 * ca[j], y0, r0 * sa[j]), center, rot)
                p11 = xform_point((r1 * ca[j], y1, r1 * sa[j]), center, rot)
                p01 = xform_point((r1 * ca[i], y1, r1 * sa[i]), center, rot)

                if smooth_radial and abs(nr) > 1e-5:
                    ni = xform_normal((nr * ca[i], ny, nr * sa[i]), rot)
                    nj = xform_normal((nr * ca[j], ny, nr * sa[j]), rot)
                    if r0 < 1e-6 and r1 >= 1e-6:
                        mid_a = 0.5 * (angles[i] + angles[j])
                        n_pole = xform_normal((nr * math.cos(mid_a), ny, nr * math.sin(mid_a)), rot)
                        pb.add_tri(p00, p11, p01, n_pole, nj, ni,
                                   (u0, v0), (u1, v1), (u0, v1))
                    elif r1 < 1e-6 and r0 >= 1e-6:
                        mid_a = 0.5 * (angles[i] + angles[j])
                        n_pole = xform_normal((nr * math.cos(mid_a), ny, nr * math.sin(mid_a)), rot)
                        pb.add_tri(p00, p10, p11, ni, nj, n_pole,
                                   (u0, v0), (u1, v0), (u1, v1))
                    else:
                        pb.add_quad(p00, p10, p11, p01, ni, nj, nj, ni,
                                    (u0, v0), (u1, v0), (u1, v1), (u0, v1))
                else:
                    # Flat face (e.g. horizontal caps or octagonal facets)
                    mid_a = phase + TAU * (i + 0.5) / segs
                    hint = xform_normal((nr * math.cos(mid_a), ny, nr * math.sin(mid_a)), rot)
                    if r0 < 1e-6 and r1 >= 1e-6:
                        pb.add_tri(p00, p11, p01, uv0=(u0, v0), uv1=(u1, v1), uv2=(u0, v1),
                                   hint_outward=hint)
                    elif r1 < 1e-6 and r0 >= 1e-6:
                        pb.add_tri(p00, p10, p11, uv0=(u0, v0), uv1=(u1, v0), uv2=(u1, v1),
                                   hint_outward=hint)
                    else:
                        pb.add_quad(p00, p10, p11, p01,
                                    uv0=(u0, v0), uv1=(u1, v0), uv2=(u1, v1), uv3=(u0, v1),
                                    hint_outward=hint)

    def add_cylinder(self, r_bot, r_top, height, segs=16, center=(0.0, 0.0, 0.0),
                     rot=(0.0, 0.0, 0.0), mat="default", smooth=True,
                     cap_bot=True, cap_top=True, phase=0.0):
        hy = height * 0.5
        prof = []
        if cap_bot and r_bot > 1e-6:
            prof.append((0.0, -hy))
        prof.append((r_bot, -hy))
        prof.append((r_top, hy))
        if cap_top and r_top > 1e-6:
            prof.append((0.0, hy))
        self.add_lathe(prof, segs=segs, center=center, rot=rot, mat=mat,
                       smooth_radial=smooth, phase=phase)

    def add_tube_arc(self, major_r, minor_r, maj_segs=16, min_segs=8,
                     arc_start=0.0, arc_end=TAU, center=(0.0, 0.0, 0.0),
                     rot=(0.0, 0.0, 0.0), mat="default", smooth=True, cap_ends=True):
        """
        Torus or partial circular tube arc in the XZ plane (centered at origin).
        """
        pb = self._get(mat)
        closed = abs((arc_end - arc_start) - TAU) < 1e-5
        n_rings = maj_segs if closed else maj_segs + 1
        rings = []
        norms = []
        for i in range(n_rings):
            t = i / maj_segs
            theta = arc_start + (arc_end - arc_start) * t
            ct, st = math.cos(theta), math.sin(theta)
            ring_p = []
            ring_n = []
            for j in range(min_segs):
                phi = TAU * j / min_segs
                cp, sp = math.cos(phi), math.sin(phi)
                r = major_r + minor_r * cp
                p_local = (r * ct, minor_r * sp, r * st)
                n_local = (cp * ct, sp, cp * st)
                ring_p.append(xform_point(p_local, center, rot))
                ring_n.append(xform_normal(n_local, rot))
            rings.append(ring_p)
            norms.append(ring_n)

        seg_count = maj_segs
        for i in range(seg_count):
            i_next = (i + 1) % maj_segs if closed else i + 1
            u0 = i / seg_count
            u1 = (i + 1) / seg_count
            for j in range(min_segs):
                j_next = (j + 1) % min_segs
                v0 = j / min_segs
                v1 = (j + 1) / min_segs
                p00 = rings[i][j]
                p10 = rings[i_next][j]
                p11 = rings[i_next][j_next]
                p01 = rings[i][j_next]
                if smooth:
                    pb.add_quad(p00, p10, p11, p01,
                                norms[i][j], norms[i_next][j], norms[i_next][j_next], norms[i][j_next],
                                (u0, v0), (u1, v0), (u1, v1), (u0, v1))
                else:
                    hint = v_norm(v_add(v_add(norms[i][j], norms[i_next][j]),
                                        v_add(norms[i_next][j_next], norms[i][j_next])))
                    pb.add_quad(p00, p10, p11, p01,
                                uv0=(u0, v0), uv1=(u1, v0), uv2=(u1, v1), uv3=(u0, v1),
                                hint_outward=hint)

        if not closed and cap_ends:
            # Cap start and end
            for end_idx, theta, sign in [(0, arc_start, -1.0), (-1, arc_end, 1.0)]:
                ct, st = math.cos(theta), math.sin(theta)
                c_pt = xform_point((major_r * ct, 0.0, major_r * st), center, rot)
                # Tangent along increasing theta is (-st, 0, ct)
                cap_n = xform_normal((-st * sign, 0.0, ct * sign), rot)
                ring = rings[end_idx]
                for j in range(min_segs):
                    jn = (j + 1) % min_segs
                    pb.add_tri(c_pt, ring[j], ring[jn], hint_outward=cap_n)

    def add_strut(self, p0, p1, w0, h0=None, w1=None, h1=None,
                  up_hint=(0.0, 1.0, 0.0), mat="default", cap_ends=True):
        """Crisp 4-sided rectangular/tapered strut connecting 3D points p0 -> p1."""
        if h0 is None:
            h0 = w0
        if w1 is None:
            w1 = w0
        if h1 is None:
            h1 = h0
        pb = self._get(mat)
        axis = v_sub(p1, p0)
        length = v_len(axis)
        if length < 1e-8:
            return
        fwd = v_scale(axis, 1.0 / length)
        if abs(v_dot(fwd, up_hint)) > 0.98:
            up_hint = (1.0, 0.0, 0.0) if abs(fwd[0]) < 0.9 else (0.0, 0.0, 1.0)
        right = v_norm(v_cross(fwd, up_hint))
        up = v_norm(v_cross(right, fwd))

        def ring(pt, w, h):
            hw, hh = w * 0.5, h * 0.5
            return [
                v_add(pt, v_add(v_scale(right, -hw), v_scale(up, -hh))),
                v_add(pt, v_add(v_scale(right, hw), v_scale(up, -hh))),
                v_add(pt, v_add(v_scale(right, hw), v_scale(up, hh))),
                v_add(pt, v_add(v_scale(right, -hw), v_scale(up, hh))),
            ]

        r0 = ring(p0, w0, h0)
        r1 = ring(p1, w1, h1)
        out_dirs = [v_scale(up, -1.0), right, up, v_scale(right, -1.0)]
        for i in range(4):
            j = (i + 1) % 4
            pb.add_quad(r0[i], r0[j], r1[j], r1[i], hint_outward=out_dirs[i])
        if cap_ends:
            pb.add_quad(r0[0], r0[3], r0[2], r0[1], hint_outward=v_scale(fwd, -1.0))
            pb.add_quad(r1[0], r1[1], r1[2], r1[3], hint_outward=fwd)


# ==============================================================================
# Scene Container & Normalization
# ==============================================================================

class ModelScene:
    def __init__(self, name):
        self.name = name
        self.materials = {}
        self.parts = []

    def add_material(self, name, base_color, metallic=0.5, roughness=0.5, emissive=None):
        mat = {
            "name": name,
            "pbrMetallicRoughness": {
                "baseColorFactor": [float(c) for c in base_color],
                "metallicFactor": float(metallic),
                "roughnessFactor": float(roughness),
            },
            "doubleSided": False,
        }
        if emissive is not None:
            mat["emissiveFactor"] = [
                max(0.0, min(1.0, float(emissive[0]))),
                max(0.0, min(1.0, float(emissive[1]))),
                max(0.0, min(1.0, float(emissive[2]))),
            ]
        self.materials[name] = mat

    def add_part(self, name):
        part = MeshPart(name)
        self.parts.append(part)
        return part

    def total_tris(self):
        return sum(p.tri_count() for p in self.parts)

    def normalize(self, target_size=TARGET_SIZE):
        """Centers entire scene bounding box at (0, 0, 0) and scales max extent to target_size."""
        mn = [1e30, 1e30, 1e30]
        mx = [-1e30, -1e30, -1e30]
        for part in self.parts:
            for pb in part.prims.values():
                for p in pb.positions:
                    for k in range(3):
                        if p[k] < mn[k]:
                            mn[k] = p[k]
                        if p[k] > mx[k]:
                            mx[k] = p[k]
        center = [(mn[k] + mx[k]) * 0.5 for k in range(3)]
        extents = [mx[k] - mn[k] for k in range(3)]
        max_ext = max(extents)
        scale = target_size / max_ext if max_ext > 1e-8 else 1.0

        for part in self.parts:
            for pb in part.prims.values():
                pb.positions = [
                    (
                        (p[0] - center[0]) * scale,
                        (p[1] - center[1]) * scale,
                        (p[2] - center[2]) * scale,
                    )
                    for p in pb.positions
                ]

    def export_glb(self, out_path):
        """Writes a strict glTF 2.0 binary (.glb) file."""
        bin_data = bytearray()
        buffer_views = []
        accessors = []
        mat_names = list(self.materials.keys())
        mat_index = {name: idx for idx, name in enumerate(mat_names)}
        gltf_materials = [self.materials[name] for name in mat_names]

        def append_buffer(raw_bytes, target):
            # Align to 4 bytes
            while len(bin_data) % 4 != 0:
                bin_data.append(0)
            offset = len(bin_data)
            bin_data.extend(raw_bytes)
            bv_idx = len(buffer_views)
            buffer_views.append({
                "buffer": 0,
                "byteOffset": offset,
                "byteLength": len(raw_bytes),
                "target": target,
            })
            return bv_idx

        gltf_meshes = []
        gltf_nodes = []

        for part in self.parts:
            primitives = []
            for mat_name, pb in part.prims.items():
                if not pb.indices:
                    continue
                if mat_name not in mat_index:
                    raise ValueError(f"Unknown material '{mat_name}' in {self.name}")

                vc = len(pb.positions)
                # Positions
                pos_bytes = struct.pack(f"<{vc * 3}f", *[c for p in pb.positions for c in p])
                bv_pos = append_buffer(pos_bytes, 34962)
                p_min = [min(p[k] for p in pb.positions) for k in range(3)]
                p_max = [max(p[k] for p in pb.positions) for k in range(3)]
                acc_pos = len(accessors)
                accessors.append({
                    "bufferView": bv_pos,
                    "componentType": 5126,
                    "count": vc,
                    "type": "VEC3",
                    "min": p_min,
                    "max": p_max,
                })

                # Normals
                nrm_bytes = struct.pack(f"<{vc * 3}f", *[c for n in pb.normals for c in n])
                bv_nrm = append_buffer(nrm_bytes, 34962)
                acc_nrm = len(accessors)
                accessors.append({
                    "bufferView": bv_nrm,
                    "componentType": 5126,
                    "count": vc,
                    "type": "VEC3",
                })

                # UVs
                uv_bytes = struct.pack(f"<{vc * 2}f", *[c for uv in pb.uvs for c in uv])
                bv_uv = append_buffer(uv_bytes, 34962)
                acc_uv = len(accessors)
                accessors.append({
                    "bufferView": bv_uv,
                    "componentType": 5126,
                    "count": vc,
                    "type": "VEC2",
                })

                # Indices (UNSIGNED_INT 5125)
                ic = len(pb.indices)
                idx_bytes = struct.pack(f"<{ic}I", *pb.indices)
                bv_idx = append_buffer(idx_bytes, 34963)
                acc_idx = len(accessors)
                accessors.append({
                    "bufferView": bv_idx,
                    "componentType": 5125,
                    "count": ic,
                    "type": "SCALAR",
                })

                primitives.append({
                    "attributes": {
                        "POSITION": acc_pos,
                        "NORMAL": acc_nrm,
                        "TEXCOORD_0": acc_uv,
                    },
                    "indices": acc_idx,
                    "material": mat_index[mat_name],
                    "mode": 4,
                })

            mesh_idx = len(gltf_meshes)
            gltf_meshes.append({
                "name": part.name,
                "primitives": primitives,
            })
            gltf_nodes.append({
                "name": part.name,
                "mesh": mesh_idx,
            })

        # Pad binary buffer to 4 bytes
        while len(bin_data) % 4 != 0:
            bin_data.append(0)

        gltf = {
            "asset": {
                "version": "2.0",
                "generator": "TacticalDark build_powerup_models.py",
            },
            "scene": 0,
            "scenes": [{
                "name": self.name,
                "nodes": list(range(len(gltf_nodes))),
            }],
            "nodes": gltf_nodes,
            "meshes": gltf_meshes,
            "materials": gltf_materials,
            "accessors": accessors,
            "bufferViews": buffer_views,
            "buffers": [{
                "byteLength": len(bin_data),
            }],
        }

        json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
        while len(json_bytes) % 4 != 0:
            json_bytes += b" "

        total_length = 12 + 8 + len(json_bytes) + 8 + len(bin_data)
        header = struct.pack("<III", 0x46546C67, 2, total_length)
        chunk0 = struct.pack("<II", len(json_bytes), 0x4E4F534A) + json_bytes
        chunk1 = struct.pack("<II", len(bin_data), 0x004E4942) + bytes(bin_data)

        os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
        with open(out_path, "wb") as f:
            f.write(header)
            f.write(chunk0)
            f.write(chunk1)


# ==============================================================================
# Model 1: PowerUp_Smoke.glb — M18 Tactical Smoke Grenade Canister
# ==============================================================================

def build_smoke():
    sc = ModelScene("PowerUp_Smoke")
    sc.add_material("Canister_OliveGunmetal", (0.15, 0.19, 0.16, 1.0), metallic=0.45, roughness=0.56)
    sc.add_material("Brushed_Steel", (0.60, 0.63, 0.68, 1.0), metallic=0.88, roughness=0.30)
    sc.add_material("Smoke_Stripe", (0.78, 0.84, 0.90, 1.0), metallic=0.10, roughness=0.55)
    sc.add_material("Smoke_Emissive", (0.72, 0.78, 0.86, 1.0), metallic=0.12, roughness=0.22,
                    emissive=(0.62, 0.70, 0.82))
    sc.add_material("Dark_Recess", (0.05, 0.06, 0.07, 1.0), metallic=0.35, roughness=0.82)

    p = sc.add_part("Smoke_Canister")

    # Main canister body (M18 cylindrical canister, chamfered crimped rims)
    # Bottom recessed base + lower body
    body_low = [
        (0.0, -0.225),
        (0.112, -0.225),
        (0.118, -0.240),
        (0.132, -0.240),
        (0.138, -0.226),
        (0.138, -0.205),
        (0.130, -0.198),
        (0.130, 0.040),
    ]
    p.add_lathe(body_low, segs=14, mat="Canister_OliveGunmetal", smooth_radial=True)

    # Cool smoke-white painted identification stripe band
    stripe = [
        (0.130, 0.040),
        (0.132, 0.044),
        (0.132, 0.118),
        (0.130, 0.122),
    ]
    p.add_lathe(stripe, segs=14, mat="Smoke_Stripe", smooth_radial=True)

    # Upper canister wall + crimped top rim + recessed top deck
    body_top = [
        (0.130, 0.122),
        (0.130, 0.155),
        (0.138, 0.162),
        (0.138, 0.184),
        (0.132, 0.196),
        (0.118, 0.196),
        (0.112, 0.182),
        (0.0, 0.182),
    ]
    p.add_lathe(body_top, segs=14, mat="Canister_OliveGunmetal", smooth_radial=True)

    # Subtle emissive tactical status ring tucked under top crimped rim
    em_ring = [
        (0.132, 0.140),
        (0.137, 0.143),
        (0.137, 0.155),
        (0.132, 0.158),
    ]
    p.add_lathe(em_ring, segs=14, mat="Smoke_Emissive", smooth_radial=True)

    # 4 recessed smoke vent ports on top deck
    for k in range(4):
        ang = PI * 0.25 + k * PI * 0.5
        vx = 0.078 * math.cos(ang)
        vz = 0.078 * math.sin(ang)
        # Raised bevel collar
        p.add_cylinder(0.022, 0.020, 0.014, segs=6, center=(vx, 0.187, vz),
                       mat="Brushed_Steel", smooth=False)
        # Dark recessed vent hole
        p.add_cylinder(0.014, 0.014, 0.008, segs=6, center=(vx, 0.192, vz),
                       mat="Dark_Recess", smooth=False)

    # Threaded fuse neck & striker head on top center
    p.add_cylinder(0.044, 0.044, 0.028, segs=6, center=(0.0, 0.196, 0.0),
                   mat="Brushed_Steel", smooth=False)  # Hex collar nut
    p.add_cylinder(0.032, 0.032, 0.038, segs=10, center=(0.0, 0.228, 0.0),
                   mat="Brushed_Steel", smooth=True)   # Threaded neck
    # Striker head housing (chamfered tactical block)
    p.add_chamfer_box((0.082, 0.048, 0.056), chamfer=0.010, center=(0.006, 0.264, 0.0),
                      mat="Brushed_Steel")
    # Hinge ears on +X side of striker head
    p.add_box((0.036, 0.032, 0.010), center=(0.046, 0.270, 0.020), mat="Brushed_Steel")
    p.add_box((0.036, 0.032, 0.010), center=(0.046, 0.270, -0.020), mat="Brushed_Steel")

    # Curved tactical safety spoon / lever hugging +X side
    spoon_pts = [
        (0.018, 0.292),
        (0.076, 0.290),
        (0.132, 0.256),
        (0.164, 0.195),
        (0.166, 0.075),
        (0.158, -0.055),
        (0.172, -0.105),
    ]
    for i in range(len(spoon_pts) - 1):
        a = (spoon_pts[i][0], spoon_pts[i][1], 0.0)
        b = (spoon_pts[i + 1][0], spoon_pts[i + 1][1], 0.0)
        w = 0.038 if i < 5 else 0.032
        p.add_strut(a, b, w0=w, h0=0.010, w1=w, h1=0.010,
                    up_hint=(0.0, 0.0, 1.0), mat="Brushed_Steel")

    # Pull-pin collar & prominent pull-pin ring on -X side
    p.add_cylinder(0.010, 0.010, 0.044, segs=6, center=(-0.050, 0.262, 0.0),
                   rot=(0.0, 0.0, PI * 0.5), mat="Brushed_Steel", smooth=True)
    # Ring oriented in XY plane (rotate torus by 90 deg around X)
    p.add_tube_arc(major_r=0.056, minor_r=0.0085, maj_segs=12, min_segs=6,
                   center=(-0.118, 0.262, 0.0), rot=(PI * 0.5, 0.0, 0.0),
                   mat="Brushed_Steel", smooth=True)

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 2: PowerUp_Trap.glb — Tactical Military Bear Trap / Mechanical Snare
# ==============================================================================

def build_trap():
    sc = ModelScene("PowerUp_Trap")
    sc.add_material("Gunmetal_Frame", (0.17, 0.16, 0.15, 1.0), metallic=0.80, roughness=0.46)
    sc.add_material("Tactical_Bronze", (0.52, 0.46, 0.36, 1.0), metallic=0.72, roughness=0.40)
    sc.add_material("Cold_Steel_Teeth", (0.68, 0.71, 0.75, 1.0), metallic=0.92, roughness=0.24)
    sc.add_material("Matte_Rubber", (0.08, 0.085, 0.09, 1.0), metallic=0.03, roughness=0.88)
    sc.add_material("Amber_LED", (0.95, 0.62, 0.22, 1.0), metallic=0.05, roughness=0.18,
                    emissive=(0.95, 0.54, 0.14))

    p = sc.add_part("Tactical_BearTrap")

    # 1. Heavy octagonal beveled steel base ring (8 frame segments)
    base_r = 0.245
    ring_w = 0.044
    ring_h = 0.036
    for i in range(8):
        a0 = TAU * i / 8.0 + PI / 8.0
        a1 = TAU * (i + 1) / 8.0 + PI / 8.0
        p0 = (base_r * math.cos(a0), 0.0, base_r * math.sin(a0))
        p1 = (base_r * math.cos(a1), 0.0, base_r * math.sin(a1))
        p.add_strut(p0, p1, w0=ring_w, h0=ring_h, up_hint=(0.0, 1.0, 0.0),
                    mat="Gunmetal_Frame")

    # Cross-frame structural bar (X and Z braces)
    p.add_box((0.46, 0.026, 0.042), center=(0.0, -0.008, 0.0), mat="Gunmetal_Frame")
    p.add_box((0.046, 0.030, 0.50), center=(0.0, -0.006, 0.0), mat="Tactical_Bronze")

    # 2. Central circular/octagonal pressure trigger plate + rubber pad + glowing amber LED
    p.add_cylinder(0.118, 0.106, 0.024, segs=8, center=(0.0, 0.016, 0.0),
                   mat="Tactical_Bronze", smooth=False, phase=PI / 8.0)
    p.add_cylinder(0.084, 0.080, 0.012, segs=8, center=(0.0, 0.030, 0.0),
                   mat="Matte_Rubber", smooth=False, phase=PI / 8.0)
    # LED bezel + glowing amber arming LED dome
    p.add_cylinder(0.032, 0.026, 0.014, segs=8, center=(0.0, 0.040, 0.0),
                   mat="Gunmetal_Frame", smooth=False)
    p.add_lathe([
        (0.020, 0.044),
        (0.020, 0.056),
        (0.013, 0.064),
        (0.0, 0.068),
    ], segs=8, center=(0.0, 0.0, 0.0), mat="Amber_LED", smooth_radial=True)

    # 3. Two heavy hinged serrated steel jaws (left -X, right +X), tilted open ~35 deg
    jaw_r = 0.215
    tilt_rad = math.radians(36.0)
    for side in (-1.0, 1.0):
        # Semi-octagonal jaw arc from -Z to +Z through side*X
        # Hinge axis is along Z at (0, 0.024, +/- 0.23)
        n_segs = 6
        arc_pts = []
        for k in range(n_segs + 1):
            # angle from -pi/2 to +pi/2 in XZ plane on `side`
            ang = -PI * 0.5 + PI * (k / n_segs)
            lx = side * jaw_r * math.cos(ang)
            lz = jaw_r * math.sin(ang)
            # Tilt upward around Z axis: rotate (lx, ly) by tilt
            # For side=+1, tilt CCW around Z lifts +X upward; for side=-1, tilt CW lifts -X upward
            x_rot = lx * math.cos(tilt_rad)
            y_rot = abs(lx) * math.sin(tilt_rad) + 0.024
            arc_pts.append((x_rot, y_rot, lz))

        for k in range(n_segs):
            p.add_strut(arc_pts[k], arc_pts[k + 1], w0=0.032, h0=0.026,
                        up_hint=(0.0, 1.0, 0.0), mat="Gunmetal_Frame")

        # 5 sharp interlocking serrated steel teeth along each jaw (inner edge pointing up-inward)
        for k in range(1, n_segs):
            pt = arc_pts[k]
            # Tooth base & tip pointing upward and slightly inward toward center
            inward_x = -side * 0.026
            base_c = (pt[0] + inward_x * 0.35, pt[1] + 0.008, pt[2])
            tip = (pt[0] + inward_x * 1.15, pt[1] + 0.072, pt[2])
            # Pyramid tooth (4 triangular faces)
            pb = p._get("Cold_Steel_Teeth")
            dx_t = 0.014
            dz_t = 0.017
            b0 = (base_c[0] - dx_t, base_c[1], base_c[2] - dz_t)
            b1 = (base_c[0] + dx_t, base_c[1], base_c[2] - dz_t)
            b2 = (base_c[0] + dx_t, base_c[1], base_c[2] + dz_t)
            b3 = (base_c[0] - dx_t, base_c[1], base_c[2] + dz_t)
            pb.add_tri(b0, b1, tip, hint_outward=(0, 0.2, -1))
            pb.add_tri(b1, b2, tip, hint_outward=(1, 0.2, 0))
            pb.add_tri(b2, b3, tip, hint_outward=(0, 0.2, 1))
            pb.add_tri(b3, b0, tip, hint_outward=(-1, 0.2, 0))
            pb.add_quad(b0, b3, b2, b1, hint_outward=(0, -1, 0))

    # 4. Dual U-spring housings & hinge pivot bolts at +/-Z ends
    for sz in (-1.0, 1.0):
        # Hinge block + hex pivot pin
        p.add_chamfer_box((0.068, 0.048, 0.056), chamfer=0.010,
                          center=(0.0, 0.020, sz * 0.235), mat="Tactical_Bronze")
        p.add_cylinder(0.016, 0.016, 0.074, segs=6, center=(0.0, 0.026, sz * 0.235),
                       rot=(PI * 0.5, 0.0, 0.0), mat="Cold_Steel_Teeth", smooth=False)
        # U-spring loop extending outward along +/-Z
        p.add_tube_arc(major_r=0.052, minor_r=0.012, maj_segs=10, min_segs=6,
                       arc_start=-PI * 0.5 if sz > 0 else PI * 0.5,
                       arc_end=PI * 0.5 if sz > 0 else 1.5 * PI,
                       center=(0.0, 0.016, sz * 0.285),
                       rot=(0.0, PI * 0.5, 0.0), mat="Tactical_Bronze", smooth=True)

    # 5. Anchor chain ring / shackle attached to +X side of base frame
    p.add_chamfer_box((0.038, 0.032, 0.036), chamfer=0.006,
                      center=(0.268, 0.0, 0.0), mat="Gunmetal_Frame")
    p.add_tube_arc(major_r=0.046, minor_r=0.010, maj_segs=12, min_segs=6,
                   center=(0.318, 0.0, 0.0), mat="Cold_Steel_Teeth", smooth=True)

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 3: PowerUp_Invis.glb — Optical Camouflage / Stealth Emitter Module
# IMPORTANT: Central crystal core is in separate node/mesh `Core_Crystal`
# ==============================================================================

def build_invis():
    sc = ModelScene("PowerUp_Invis")
    sc.add_material("Dark_Titanium", (0.12, 0.13, 0.16, 1.0), metallic=0.84, roughness=0.36)
    sc.add_material("Brushed_Aluminum", (0.64, 0.67, 0.72, 1.0), metallic=0.90, roughness=0.26)
    sc.add_material("Optical_Crystal", (0.72, 0.62, 1.0, 1.0), metallic=0.14, roughness=0.10,
                    emissive=(0.62, 0.48, 1.0))
    sc.add_material("Projector_Lens", (0.62, 0.52, 0.96, 1.0), metallic=0.18, roughness=0.14,
                    emissive=(0.54, 0.42, 0.96))

    # --- Part 1: Exo_Frame (Dark titanium octagonal cage + 3 projector lens housings) ---
    frame = sc.add_part("Exo_Frame")

    # Top and bottom beveled octagonal protective rings
    for sy in (-1.0, 1.0):
        ring_y = sy * 0.215
        # Outer octagonal rim (built via lathe with 8 segments & flat radial facets)
        r_prof = [
            (0.110, ring_y - 0.026 * sy),
            (0.172, ring_y - 0.026 * sy),
            (0.194, ring_y - 0.008 * sy),
            (0.194, ring_y + 0.016 * sy),
            (0.168, ring_y + 0.032 * sy),
            (0.102, ring_y + 0.032 * sy),
            (0.095, ring_y + 0.010 * sy),
            (0.110, ring_y - 0.026 * sy),
        ]
        # Ensure bottom->top order for outward normals
        if sy < 0:
            r_prof = list(reversed(r_prof))
        frame.add_lathe(r_prof, segs=8, mat="Dark_Titanium", smooth_radial=False, phase=PI / 8.0)

        # Brushed aluminum emitter cap plate (recessed at pole)
        frame.add_cylinder(0.088, 0.068 if sy > 0 else 0.088, 0.024, segs=8,
                           center=(0.0, sy * 0.258, 0.0), mat="Brushed_Aluminum",
                           smooth=False, phase=PI / 8.0)
        # Small glowing pole emitter dot
        frame.add_cylinder(0.036, 0.028, 0.010, segs=8,
                           center=(0.0, sy * 0.273, 0.0), mat="Projector_Lens",
                           smooth=False, phase=PI / 8.0)

    # 3 vertical exo-frame ribs + angled micro-projector lens housings at 0, 120, 240 deg
    for k in range(3):
        ang = k * TAU / 3.0
        ca, sa = math.cos(ang), math.sin(ang)

        # Upper & lower angled exo-struts bowing slightly outward around the crystal
        p_bot = (0.165 * ca, -0.205, 0.165 * sa)
        p_mid = (0.212 * ca, 0.0, 0.212 * sa)
        p_top = (0.165 * ca, 0.205, 0.165 * sa)
        frame.add_strut(p_bot, p_mid, w0=0.042, h0=0.032, w1=0.052, h1=0.038,
                        up_hint=(ca, 0.0, sa), mat="Dark_Titanium")
        frame.add_strut(p_mid, p_top, w0=0.052, h0=0.038, w1=0.042, h1=0.032,
                        up_hint=(ca, 0.0, sa), mat="Dark_Titanium")

        # Micro-projector lens housing mounted at mid-rib pointing outward
        # Cylinder axis along +Y rotated to point along (ca, 0, sa)
        # Rotate around Z by -pi/2 gives +X, then around Y by -ang gives (cos(ang), 0, sin(ang))
        rot_out = (0.0, -ang, -PI * 0.5)
        frame.add_cylinder(0.046, 0.040, 0.048, segs=8,
                           center=(0.228 * ca, 0.0, 0.228 * sa),
                           rot=rot_out, mat="Brushed_Aluminum", smooth=False)
        frame.add_cylinder(0.028, 0.024, 0.016, segs=8,
                           center=(0.252 * ca, 0.0, 0.252 * sa),
                           rot=rot_out, mat="Projector_Lens", smooth=False)

    # --- Part 2: Core_Crystal (Separately named node/mesh for InvisibilityShimmer shader) ---
    crystal = sc.add_part("Core_Crystal")
    # Faceted octagonal double-ended optical crystal core
    crystal_prof = [
        (0.0, -0.200),
        (0.092, -0.115),
        (0.128, -0.028),
        (0.128, 0.028),
        (0.092, 0.115),
        (0.0, 0.200),
    ]
    crystal.add_lathe(crystal_prof, segs=8, mat="Optical_Crystal",
                      smooth_radial=False, phase=0.0)

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 4: PowerUp_SpecialGun.glb — Heavy Anti-Materiel / Tactical Railgun Rifle
# ==============================================================================

def build_special_gun():
    sc = ModelScene("PowerUp_SpecialGun")
    sc.add_material("Gunmetal_Receiver", (0.13, 0.14, 0.16, 1.0), metallic=0.80, roughness=0.40)
    sc.add_material("Polymer_Matte", (0.09, 0.095, 0.105, 1.0), metallic=0.05, roughness=0.84)
    sc.add_material("Brushed_Steel_Rail", (0.54, 0.57, 0.62, 1.0), metallic=0.90, roughness=0.28)
    sc.add_material("Infrared_Crimson", (1.0, 0.12, 0.12, 1.0), metallic=0.10, roughness=0.18,
                    emissive=(1.0, 0.10, 0.10))

    p = sc.add_part("Tactical_Railgun")

    # Oriented horizontally along +X (muzzle at +X, stock at -X, scope at +Y)

    # 1. Heavy angular upper & lower receiver
    p.add_chamfer_box((0.26, 0.072, 0.058), chamfer=0.010, center=(-0.03, 0.024, 0.0),
                      mat="Gunmetal_Receiver")
    p.add_chamfer_box((0.22, 0.048, 0.048), chamfer=0.008, center=(-0.04, -0.024, 0.0),
                      mat="Gunmetal_Receiver")
    # Top Picatinny rail spine
    p.add_box((0.36, 0.014, 0.026), center=(0.03, 0.065, 0.0), mat="Brushed_Steel_Rail")
    # Side charging handle nub
    p.add_box((0.028, 0.014, 0.024), center=(-0.05, 0.034, 0.038), mat="Brushed_Steel_Rail")

    # 2. Long twin-rail fluted barrel assembly (+X)
    # Upper & lower magnetic rails
    p.add_chamfer_box((0.36, 0.024, 0.034), chamfer=0.005, center=(0.26, 0.044, 0.0),
                      mat="Gunmetal_Receiver")
    p.add_chamfer_box((0.34, 0.022, 0.032), chamfer=0.005, center=(0.25, -0.006, 0.0),
                      mat="Gunmetal_Receiver")
    # Central inner magnetic accelerator barrel
    p.add_cylinder(0.012, 0.012, 0.38, segs=8, center=(0.27, 0.019, 0.0),
                   rot=(0.0, 0.0, -PI * 0.5), mat="Brushed_Steel_Rail", smooth=False)
    # 3 cooling bridge clamps connecting upper & lower rails
    for cx in (0.14, 0.25, 0.36):
        p.add_box((0.022, 0.054, 0.042), center=(cx, 0.019, 0.0), mat="Brushed_Steel_Rail")

    # Glowing crimson rail-charge strips along both sides of the twin-rail gap
    for sz in (-1.0, 1.0):
        p.add_box((0.30, 0.010, 0.006), center=(0.25, 0.019, sz * 0.018), mat="Infrared_Crimson")

    # Heavy angular muzzle brake at +X tip
    p.add_chamfer_box((0.068, 0.052, 0.048), chamfer=0.009, center=(0.468, 0.019, 0.0),
                      mat="Brushed_Steel_Rail")
    p.add_cylinder(0.014, 0.014, 0.018, segs=8, center=(0.506, 0.019, 0.0),
                   rot=(0.0, 0.0, -PI * 0.5), mat="Polymer_Matte", smooth=False)

    # 3. Under-barrel infrared laser targeter module near muzzle
    p.add_chamfer_box((0.095, 0.030, 0.032), chamfer=0.006, center=(0.355, -0.032, 0.0),
                      mat="Polymer_Matte")
    # Bright crimson emissive laser aperture lens + subtle laser emitter nub
    p.add_cylinder(0.012, 0.012, 0.014, segs=8, center=(0.408, -0.032, 0.0),
                   rot=(0.0, 0.0, -PI * 0.5), mat="Infrared_Crimson", smooth=False)

    # 4. Top tactical scope with lens hoods, mounting rings & turrets
    # Two scope mounting rings
    for sx in (-0.06, 0.05):
        p.add_box((0.022, 0.034, 0.034), center=(sx, 0.084, 0.0), mat="Gunmetal_Receiver")
    # Main scope tube + flared objective (+X) & ocular (-X) hoods via lathe rotated along +X
    scope_prof = [
        (0.0, -0.120),
        (0.024, -0.120),
        (0.024, -0.085),
        (0.018, -0.072),
        (0.018, 0.065),
        (0.028, 0.085),
        (0.028, 0.132),
        (0.022, 0.132),
        (0.0, 0.122),
    ]
    p.add_lathe(scope_prof, segs=10, center=(0.0, 0.114, 0.0),
                rot=(0.0, 0.0, -PI * 0.5), mat="Gunmetal_Receiver", smooth_radial=True)
    # Scope elevation & windage turrets
    p.add_cylinder(0.012, 0.012, 0.018, segs=8, center=(-0.005, 0.138, 0.0),
                   mat="Brushed_Steel_Rail", smooth=False)
    p.add_cylinder(0.010, 0.010, 0.016, segs=8, center=(-0.005, 0.114, 0.024),
                   rot=(PI * 0.5, 0.0, 0.0), mat="Brushed_Steel_Rail", smooth=False)
    # Subtle crimson optical reticle glint on front objective lens
    p.add_cylinder(0.020, 0.020, 0.006, segs=10, center=(0.130, 0.114, 0.0),
                   rot=(0.0, 0.0, -PI * 0.5), mat="Infrared_Crimson", smooth=True)

    # 5. Angled energy-cell magazine protruding downward-forward
    p.add_strut((0.02, -0.042, 0.0), (0.048, -0.142, 0.0),
                w0=0.036, h0=0.056, w1=0.034, h1=0.052,
                up_hint=(1.0, 0.0, 0.0), mat="Polymer_Matte")
    # Crimson magazine charge indicator strips
    for sz in (-1.0, 1.0):
        p.add_strut((0.024, -0.060, sz * 0.019), (0.044, -0.126, sz * 0.018),
                    w0=0.008, h0=0.006, up_hint=(0.0, 0.0, sz), mat="Infrared_Crimson")

    # 6. Ergonomic angled pistol grip + trigger guard
    p.add_strut((-0.095, -0.042, 0.0), (-0.132, -0.140, 0.0),
                w0=0.032, h0=0.040, w1=0.030, h1=0.036,
                up_hint=(1.0, 0.0, 0.0), mat="Polymer_Matte")
    p.add_box((0.056, 0.010, 0.016), center=(-0.055, -0.078, 0.0), mat="Gunmetal_Receiver")

    # 7. Tactical skeletonized stock (-X)
    # Upper cheek-rest beam
    p.add_chamfer_box((0.185, 0.030, 0.036), chamfer=0.006, center=(-0.245, 0.034, 0.0),
                      mat="Polymer_Matte")
    # Lower angled strut
    p.add_strut((-0.145, -0.032, 0.0), (-0.332, -0.072, 0.0),
                w0=0.024, h0=0.022, up_hint=(0.0, 1.0, 0.0), mat="Gunmetal_Receiver")
    # Rubberized tactical buttpad
    p.add_chamfer_box((0.028, 0.132, 0.042), chamfer=0.006, center=(-0.342, -0.018, 0.0),
                      mat="Polymer_Matte")

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 5: PowerUp_TrapBreaker.glb — Tactical Heavy Bolt Cutter / Trap Shear
# ==============================================================================

def build_trap_breaker():
    sc = ModelScene("PowerUp_TrapBreaker")
    sc.add_material("Hardened_Steel", (0.64, 0.67, 0.72, 1.0), metallic=0.92, roughness=0.25)
    sc.add_material("Dark_Steel_Link", (0.19, 0.21, 0.24, 1.0), metallic=0.82, roughness=0.40)
    sc.add_material("Polymer_Grip", (0.09, 0.10, 0.10, 1.0), metallic=0.04, roughness=0.85)
    sc.add_material("Acid_Lime_Accent", (0.80, 0.92, 0.36, 1.0), metallic=0.08, roughness=0.26,
                    emissive=(0.64, 0.78, 0.22))

    p = sc.add_part("Tactical_BoltCutter")

    # Vertical open X silhouette in XY plane (depth along Z)
    # Pivot center around y = +0.10; jaws open upward to +0.32; handles angle downward to -0.32

    # 1. Two crossed hardened-steel cutter jaws (mirrored left/right)
    # Extruded along Z (rotate extruded XZ poly by +90 deg around X so Y->Z, Z->-Y)
    for side in (-1.0, 1.0):
        # Jaw silhouette in (x, y) coordinates -> map to (x, -y) in XZ then rotate X by +pi/2
        # Left jaw (side=-1) starts at right-lower pivot and curves up-left with inner cutting edge
        jaw_xy = [
            (side * 0.012, 0.085),
            (side * 0.072, 0.115),
            (side * 0.115, 0.195),
            (side * 0.098, 0.295),
            (side * 0.068, 0.315),   # Nose tip
            (side * 0.042, 0.225),   # Beveled inner cutting edge
            (side * 0.010, 0.145),
        ]
        jaw_xz = [(x, -y) for (x, y) in jaw_xy]
        # Offset slightly in Z so jaws shear cleanly past each other
        p.add_extruded_poly(jaw_xz, height=0.024, center=(0.0, 0.0, side * 0.008),
                            rot=(PI * 0.5, 0.0, 0.0), mat="Hardened_Steel")

        # Beveled inner cutting edge highlight strip
        p.add_strut((side * 0.014, 0.148, side * 0.008),
                    (side * 0.068, 0.308, side * 0.008),
                    w0=0.012, h0=0.026, up_hint=(0.0, 0.0, 1.0), mat="Hardened_Steel")

    # 2. Compound linkage plates (front & back bolted plates) + 4 hex pivot bolts
    link_xy = [
        (-0.072, 0.015),
        (0.072, 0.015),
        (0.092, 0.085),
        (0.064, 0.148),
        (-0.064, 0.148),
        (-0.092, 0.085),
    ]
    link_xz = [(x, -y) for (x, y) in link_xy]
    for sz in (-1.0, 1.0):
        p.add_extruded_poly(link_xz, height=0.012, center=(0.0, 0.0, sz * 0.026),
                            rot=(PI * 0.5, 0.0, 0.0), mat="Dark_Steel_Link")

    # 4 heavy hexagonal pivot bolts spanning through the linkage plates
    bolt_coords = [
        (0.0, 0.122, 0.020),
        (-0.046, 0.078, 0.016),
        (0.046, 0.078, 0.016),
        (0.0, 0.036, 0.015),
    ]
    for bx, by, br in bolt_coords:
        p.add_cylinder(br, br, 0.076, segs=6, center=(bx, by, 0.0),
                       rot=(PI * 0.5, 0.0, 0.0), mat="Hardened_Steel", smooth=False)

    # 3. Two angled tubular steel handle shafts + ribbed ergonomic polymer grips + acid-lime bands
    for side in (-1.0, 1.0):
        p_top = (side * 0.046, 0.030, 0.0)
        p_mid = (side * 0.106, -0.105, 0.0)
        p_bot = (side * 0.175, -0.305, 0.0)

        # Upper exposed steel arm shaft
        p.add_strut(p_top, p_mid, w0=0.034, h0=0.030, w1=0.030, h1=0.028,
                    up_hint=(0.0, 0.0, 1.0), mat="Dark_Steel_Link")

        # Handle axis direction for grip & rings
        h_vec = v_sub(p_bot, p_mid)
        h_len = v_len(h_vec)
        # Angle of handle relative to -Y axis
        h_ang = math.atan2(h_vec[0], -h_vec[1])  # positive for +X side

        # Acid-lime tactical collar band at top of grip (high-vis indicator)
        collar_pos = v_add(p_mid, v_scale(h_vec, 0.08))
        p.add_cylinder(0.025, 0.026, 0.032, segs=8, center=collar_pos,
                       rot=(0.0, 0.0, h_ang), mat="Acid_Lime_Accent", smooth=False)

        # Main matte polymer ergonomic grip body
        grip_c = v_add(p_mid, v_scale(h_vec, 0.54))
        p.add_cylinder(0.024, 0.022, h_len * 0.78, segs=8, center=grip_c,
                       rot=(0.0, 0.0, h_ang), mat="Polymer_Grip", smooth=False)

        # 3 raised tactical grip ribs along each handle
        for frac in (0.34, 0.54, 0.74):
            rc = v_add(p_mid, v_scale(h_vec, frac))
            p.add_cylinder(0.028, 0.028, 0.016, segs=8, center=rc,
                           rot=(0.0, 0.0, h_ang), mat="Polymer_Grip", smooth=False)

        # Glowing acid-lime side indicator strips along outer edge of each grip
        s0 = v_add(p_mid, v_scale(h_vec, 0.22))
        s1 = v_add(p_mid, v_scale(h_vec, 0.84))
        out_n = (side * math.cos(h_ang), math.sin(abs(h_ang)) * 0.2, 0.0)
        s0 = v_add(s0, v_scale(v_norm(out_n), 0.024))
        s1 = v_add(s1, v_scale(v_norm(out_n), 0.024))
        p.add_strut(s0, s1, w0=0.012, h0=0.008, up_hint=(0.0, 0.0, 1.0),
                    mat="Acid_Lime_Accent")

        # Flared butt cap at bottom of handle
        cap_pos = v_add(p_mid, v_scale(h_vec, 0.96))
        p.add_cylinder(0.029, 0.024, 0.022, segs=8, center=cap_pos,
                       rot=(0.0, 0.0, h_ang), mat="Acid_Lime_Accent", smooth=False)

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 6: PowerUp_TeamSat.glb — Compact Tactical Recon Micro-Satellite
# ==============================================================================

def build_team_sat():
    sc = ModelScene("PowerUp_TeamSat")
    sc.add_material("Aerospace_Chassis", (0.14, 0.16, 0.19, 1.0), metallic=0.80, roughness=0.38)
    sc.add_material("Solar_Cell_Blue", (0.06, 0.14, 0.32, 1.0), metallic=0.70, roughness=0.22)
    sc.add_material("Brushed_Aluminum", (0.68, 0.71, 0.76, 1.0), metallic=0.90, roughness=0.26)
    sc.add_material("Recon_Purple", (0.80, 0.45, 1.0, 1.0), metallic=0.12, roughness=0.18,
                    emissive=(0.74, 0.36, 0.98))

    p = sc.add_part("Recon_MicroSatellite")

    # 1. Beveled octagonal aerospace core bus
    bus_prof = [
        (0.0, -0.105),
        (0.072, -0.105),
        (0.104, -0.078),
        (0.104, -0.022),
        (0.094, -0.018),
        (0.094, 0.018),
        (0.104, 0.022),
        (0.104, 0.078),
        (0.072, 0.105),
        (0.0, 0.105),
    ]
    p.add_lathe(bus_prof, segs=8, mat="Aerospace_Chassis", smooth_radial=False, phase=PI / 8.0)

    # Glowing purple recon scanner belt around recessed waist of core bus
    belt_prof = [
        (0.096, -0.018),
        (0.106, -0.014),
        (0.106, 0.014),
        (0.096, 0.018),
    ]
    p.add_lathe(belt_prof, segs=8, mat="Recon_Purple", smooth_radial=False, phase=PI / 8.0)

    # Bottom optical recon scanner lens assembly (-Y)
    p.add_cylinder(0.052, 0.044, 0.028, segs=8, center=(0.0, -0.118, 0.0),
                   mat="Brushed_Aluminum", smooth=False, phase=PI / 8.0)
    p.add_cylinder(0.032, 0.036, 0.012, segs=8, center=(0.0, -0.134, 0.0),
                   mat="Recon_Purple", smooth=False, phase=PI / 8.0)

    # Front & rear micro-sensor pods (+/-Z)
    for sz in (-1.0, 1.0):
        p.add_chamfer_box((0.044, 0.044, 0.026), chamfer=0.008,
                          center=(0.0, 0.0, sz * 0.106), mat="Brushed_Aluminum")
        p.add_cylinder(0.014, 0.014, 0.010, segs=8, center=(0.0, 0.0, sz * 0.120),
                       rot=(PI * 0.5, 0.0, 0.0), mat="Recon_Purple", smooth=False)

    # 2. Two symmetric deployed solar-array wing panels (+/-X) with structural ribs
    for side in (-1.0, 1.0):
        # Hinged aluminum yoke arm connecting bus to panel
        p.add_cylinder(0.014, 0.014, 0.068, segs=6, center=(side * 0.122, 0.0, 0.0),
                       rot=(0.0, 0.0, -PI * 0.5), mat="Brushed_Aluminum", smooth=False)
        # Solar panel tilted slightly (~22 deg around X) so it catches overhead/isometric light crisply
        tilt_x = math.radians(22.0)
        panel_c = (side * 0.258, 0.0, 0.0)
        # Aluminum backing frame
        p.add_chamfer_box((0.215, 0.014, 0.148), chamfer=0.008, center=panel_c,
                          rot=(tilt_x, 0.0, 0.0), mat="Brushed_Aluminum")
        # Deep-blue metallic solar cell surface (both top & bottom faces slightly proud)
        p.add_box((0.196, 0.018, 0.130), center=panel_c,
                  rot=(tilt_x, 0.0, 0.0), mat="Solar_Cell_Blue")
        # Raised brushed-aluminum structural ribs (2 cross-ribs + 1 longitudinal spine)
        for rx_off in (-0.055, 0.055):
            rc = (side * 0.258 + rx_off, 0.0, 0.0)
            p.add_box((0.010, 0.022, 0.144), center=rc,
                      rot=(tilt_x, 0.0, 0.0), mat="Brushed_Aluminum")
        p.add_box((0.208, 0.022, 0.010), center=panel_c,
                  rot=(tilt_x, 0.0, 0.0), mat="Brushed_Aluminum")

    # 3. Top parabolic recon dish (+Y) + 3 feed tripod struts + receiver needle & beacon tip
    # Dish pedestal mast
    p.add_cylinder(0.024, 0.020, 0.048, segs=8, center=(0.0, 0.126, 0.0),
                   mat="Aerospace_Chassis", smooth=False)
    # Closed thin-walled parabolic dish (outer back -> rim -> inner concave face, doubleSided=False!)
    dish_prof = [
        (0.0, 0.142),
        (0.052, 0.150),
        (0.098, 0.172),
        (0.114, 0.194),
        (0.114, 0.202),
        (0.104, 0.202),
        (0.088, 0.180),
        (0.046, 0.160),
        (0.0, 0.154),
    ]
    p.add_lathe(dish_prof, segs=14, mat="Brushed_Aluminum", smooth_radial=True)

    # Central receiver needle & glowing purple recon beacon tip
    p.add_cylinder(0.010, 0.006, 0.096, segs=8, center=(0.0, 0.202, 0.0),
                   mat="Aerospace_Chassis", smooth=False)
    p.add_lathe([
        (0.0, 0.246),
        (0.016, 0.258),
        (0.016, 0.270),
        (0.0, 0.284),
    ], segs=8, mat="Recon_Purple", smooth_radial=False)

    # 3 tripod feed struts from dish rim to receiver tip
    for k in range(3):
        ang = k * TAU / 3.0 + PI / 6.0
        p0 = (0.092 * math.cos(ang), 0.184, 0.092 * math.sin(ang))
        p1 = (0.010 * math.cos(ang), 0.248, 0.010 * math.sin(ang))
        p.add_strut(p0, p1, w0=0.007, h0=0.007, mat="Brushed_Aluminum")

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 7: PowerUp_Grenade.glb — Tactical M67 / Fragmentation Grenade
# ==============================================================================

def build_grenade():
    sc = ModelScene("PowerUp_Grenade")
    sc.add_material("Frag_OliveGunmetal", (0.14, 0.17, 0.14, 1.0), metallic=0.52, roughness=0.50)
    sc.add_material("Brushed_Steel", (0.60, 0.63, 0.68, 1.0), metallic=0.88, roughness=0.30)
    sc.add_material("Tactical_Orange_Paint", (0.86, 0.34, 0.14, 1.0), metallic=0.10, roughness=0.50)
    sc.add_material("Orange_Fuse_LED", (0.95, 0.42, 0.18, 1.0), metallic=0.10, roughness=0.22,
                    emissive=(0.64, 0.22, 0.06))

    p = sc.add_part("Tactical_FragGrenade")

    # 1. Chunky ovoid faceted/ribbed fragmentation body (12 radial facets, flat-shaded
    #    for crisp hard-surface fragmentation ridges that catch night-ops rim lighting)
    frag_low = [
        (0.0, -0.215),
        (0.078, -0.215),
        (0.118, -0.185),
        (0.152, -0.132),
        (0.144, -0.122),  # Lower frag groove
        (0.166, -0.092),
        (0.176, -0.025),
        (0.166, -0.015),  # Mid frag groove
        (0.178, 0.015),
        (0.172, 0.072),
    ]
    p.add_lathe(frag_low, segs=12, mat="Frag_OliveGunmetal", smooth_radial=False)

    # Tactical orange identification danger stripe around upper shoulder
    orange_band = [
        (0.172, 0.072),
        (0.164, 0.104),
        (0.148, 0.130),
    ]
    p.add_lathe(orange_band, segs=12, mat="Tactical_Orange_Paint", smooth_radial=False)

    # Upper dome + chamfered fuse shoulder
    frag_top = [
        (0.148, 0.130),
        (0.120, 0.164),
        (0.078, 0.186),
        (0.0, 0.186),
    ]
    p.add_lathe(frag_top, segs=12, mat="Frag_OliveGunmetal", smooth_radial=False)

    # Subtle restrained orange emissive fuse indicator ring at fuse collar base
    em_ring = [
        (0.056, 0.182),
        (0.064, 0.186),
        (0.064, 0.198),
        (0.056, 0.202),
    ]
    p.add_lathe(em_ring, segs=12, mat="Orange_Fuse_LED", smooth_radial=True)

    # 2. Threaded brushed-steel fuse neck & striker head
    p.add_cylinder(0.048, 0.048, 0.026, segs=6, center=(0.0, 0.208, 0.0),
                   mat="Brushed_Steel", smooth=False)  # Hex collar nut
    p.add_cylinder(0.034, 0.034, 0.034, segs=10, center=(0.0, 0.236, 0.0),
                   mat="Brushed_Steel", smooth=True)   # Fuse neck
    p.add_chamfer_box((0.088, 0.048, 0.056), chamfer=0.010, center=(0.006, 0.272, 0.0),
                      mat="Brushed_Steel")
    # Hinge ears on +X side
    p.add_box((0.036, 0.030, 0.010), center=(0.048, 0.278, 0.020), mat="Brushed_Steel")
    p.add_box((0.036, 0.030, 0.010), center=(0.048, 0.278, -0.020), mat="Brushed_Steel")

    # 3. Curved tactical safety spoon hugging the ovoid +X belly
    spoon_pts = [
        (0.016, 0.300),
        (0.078, 0.296),
        (0.144, 0.258),
        (0.192, 0.188),
        (0.214, 0.085),
        (0.214, -0.030),
        (0.196, -0.118),
    ]
    for i in range(len(spoon_pts) - 1):
        a = (spoon_pts[i][0], spoon_pts[i][1], 0.0)
        b = (spoon_pts[i + 1][0], spoon_pts[i + 1][1], 0.0)
        w = 0.038 if i < 5 else 0.032
        p.add_strut(a, b, w0=w, h0=0.010, w1=w, h1=0.010,
                    up_hint=(0.0, 0.0, 1.0), mat="Brushed_Steel")

    # 4. Pull-pin collar & pull-pin ring on -X side
    p.add_cylinder(0.010, 0.010, 0.044, segs=6, center=(-0.052, 0.270, 0.0),
                   rot=(0.0, 0.0, PI * 0.5), mat="Brushed_Steel", smooth=True)
    p.add_tube_arc(major_r=0.058, minor_r=0.0085, maj_segs=12, min_segs=6,
                   center=(-0.122, 0.270, 0.0), rot=(PI * 0.5, 0.0, 0.0),
                   mat="Brushed_Steel", smooth=True)

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 8: PowerUp_Health.glb — Tactical Combat Auto-Injector / Med-Stimpack
# ==============================================================================

def build_health():
    sc = ModelScene("PowerUp_Health")
    sc.add_material("Dark_Titanium", (0.13, 0.15, 0.17, 1.0), metallic=0.80, roughness=0.40)
    sc.add_material("Med_SlateWhite", (0.64, 0.68, 0.72, 1.0), metallic=0.16, roughness=0.48)
    sc.add_material("Brushed_Steel", (0.64, 0.68, 0.73, 1.0), metallic=0.90, roughness=0.26)
    sc.add_material("Emerald_BioSerum", (0.24, 0.86, 0.42, 1.0), metallic=0.10, roughness=0.16,
                    emissive=(0.14, 0.52, 0.24))
    sc.add_material("Emerald_Cross", (0.30, 0.92, 0.48, 1.0), metallic=0.12, roughness=0.22,
                    emissive=(0.16, 0.56, 0.26))

    p = sc.add_part("Tactical_MedStimpack")

    # 1. Bottom tactical injector nozzle & armored guard collar (-Y)
    nozzle_prof = [
        (0.0, -0.320),
        (0.014, -0.320),
        (0.018, -0.255),
        (0.036, -0.240),
        (0.036, -0.215),
    ]
    p.add_lathe(nozzle_prof, segs=10, mat="Brushed_Steel", smooth_radial=True)

    # Lower armored octagonal base collar
    bot_collar = [
        (0.036, -0.215),
        (0.088, -0.215),
        (0.114, -0.190),
        (0.114, -0.140),
        (0.086, -0.130),
    ]
    p.add_lathe(bot_collar, segs=8, mat="Dark_Titanium", smooth_radial=False, phase=PI / 8.0)

    # 2. Central glowing emerald bio-serum core cylinder (visible through side slots)
    p.add_cylinder(0.076, 0.076, 0.285, segs=12, center=(0.0, 0.012, 0.0),
                   mat="Emerald_BioSerum", smooth=True, cap_bot=False, cap_top=False)

    # 3. Outer beveled slate-white & dark titanium protective chassis
    # Upper & lower matte slate-white armored sleeves framing the side view slots
    for sy in (-1.0, 1.0):
        p.add_chamfer_box((0.184, 0.068, 0.164), chamfer=0.028,
                          center=(0.0, 0.012 + sy * 0.115, 0.0), mat="Med_SlateWhite")

    # 4 vertical dark-titanium protective window ribs around the bio-serum core
    for ang in (PI * 0.25, 3 * PI * 0.25, 5 * PI * 0.25, 7 * PI * 0.25):
        rx = 0.094 * math.cos(ang)
        rz = 0.086 * math.sin(ang)
        p.add_box((0.026, 0.260, 0.026), center=(rx, 0.012, rz),
                  rot=(0.0, -ang, 0.0), mat="Dark_Titanium")

    # Front & back recessed dark titanium armor badge plates (+/-Z)
    for sz in (-1.0, 1.0):
        p.add_chamfer_box((0.126, 0.132, 0.024), chamfer=0.014,
                          center=(0.0, 0.012, sz * 0.086), mat="Dark_Titanium")
        # Raised crisp emerald medical cross (+) emblem on front & back
        p.add_box((0.086, 0.026, 0.014), center=(0.0, 0.012, sz * 0.102), mat="Emerald_Cross")
        p.add_box((0.026, 0.086, 0.014), center=(0.0, 0.012, sz * 0.102), mat="Emerald_Cross")

    # 4. Top plunger activation cap & ergonomic side finger wings (+Y)
    top_collar = [
        (0.086, 0.155),
        (0.114, 0.165),
        (0.114, 0.205),
        (0.090, 0.222),
        (0.0, 0.222),
    ]
    p.add_lathe(top_collar, segs=8, mat="Dark_Titanium", smooth_radial=False, phase=PI / 8.0)

    # Ergonomic T-handle finger wings extending along +/-X
    for sx in (-1.0, 1.0):
        p.add_strut((sx * 0.085, 0.194, 0.0), (sx * 0.175, 0.208, 0.0),
                    w0=0.056, h0=0.026, w1=0.044, h1=0.020,
                    up_hint=(0.0, 1.0, 0.0), mat="Med_SlateWhite")

    # Plunger stem + top safety activation cap
    p.add_cylinder(0.046, 0.046, 0.052, segs=8, center=(0.0, 0.248, 0.0),
                   mat="Brushed_Steel", smooth=False, phase=PI / 8.0)
    p.add_chamfer_box((0.126, 0.036, 0.086), chamfer=0.014, center=(0.0, 0.288, 0.0),
                      mat="Dark_Titanium")
    # Emerald activation indicator strip on top cap
    p.add_box((0.072, 0.010, 0.036), center=(0.0, 0.308, 0.0), mat="Emerald_Cross")

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 9: PowerUp_Satellite.glb — Tactical Intel Recon Satellite
# (Distinct from PowerUp_TeamSat.glb: elongated octagonal bus + dual-tier X-wings + large dish)
# ==============================================================================

def build_satellite():
    sc = ModelScene("PowerUp_Satellite")
    sc.add_material("Aerospace_Dark", (0.12, 0.14, 0.17, 1.0), metallic=0.82, roughness=0.38)
    sc.add_material("Solar_Cell_DeepBlue", (0.05, 0.13, 0.30, 1.0), metallic=0.72, roughness=0.22)
    sc.add_material("Brushed_Aluminum", (0.66, 0.70, 0.75, 1.0), metallic=0.90, roughness=0.26)
    sc.add_material("Intel_Cyan", (0.30, 0.85, 1.00, 1.0), metallic=0.12, roughness=0.20,
                    emissive=(0.14, 0.50, 0.64))

    p = sc.add_part("Intel_ReconSatellite")

    # 1. Sleek elongated octagonal aerospace core bus
    bus_prof = [
        (0.0, -0.155),
        (0.058, -0.155),
        (0.088, -0.125),
        (0.088, 0.025),
        (0.078, 0.030),
        (0.078, 0.062),
        (0.088, 0.067),
        (0.088, 0.125),
        (0.062, 0.148),
        (0.0, 0.148),
    ]
    p.add_lathe(bus_prof, segs=8, mat="Aerospace_Dark", smooth_radial=False, phase=PI / 8.0)

    # Crisp cyan emissive telemetry band tucked in upper waist recess
    tel_band = [
        (0.080, 0.030),
        (0.090, 0.034),
        (0.090, 0.058),
        (0.080, 0.062),
    ]
    p.add_lathe(tel_band, segs=8, mat="Intel_Cyan", smooth_radial=False, phase=PI / 8.0)

    # 2. Dual-tier angled solar wing arrays on +/-X (4 wing blades total — distinct X-wing profile!)
    for side in (-1.0, 1.0):
        # Central mounting boom
        p.add_cylinder(0.013, 0.013, 0.066, segs=6, center=(side * 0.112, -0.020, 0.0),
                       rot=(0.0, 0.0, -PI * 0.5), mat="Brushed_Aluminum", smooth=False)
        for tier_y, tilt_x in ((0.038, math.radians(28.0)), (-0.078, math.radians(-28.0))):
            # Diagonal yoke strut from boom to each wing tier
            p.add_strut((side * 0.118, -0.020, 0.0), (side * 0.148, tier_y, 0.0),
                        w0=0.012, h0=0.012, mat="Brushed_Aluminum")
            wing_c = (side * 0.268, tier_y, 0.0)
            # Brushed aluminum wing frame
            p.add_chamfer_box((0.232, 0.012, 0.086), chamfer=0.006, center=wing_c,
                              rot=(tilt_x, 0.0, 0.0), mat="Brushed_Aluminum")
            # Deep metallic blue solar cell panel
            p.add_box((0.214, 0.015, 0.070), center=wing_c,
                      rot=(tilt_x, 0.0, 0.0), mat="Solar_Cell_DeepBlue")
            # Central structural aluminum rib
            p.add_box((0.010, 0.019, 0.082), center=wing_c,
                      rot=(tilt_x, 0.0, 0.0), mat="Brushed_Aluminum")

    # 3. Large high-gain top parabolic dish (+Y) + tri-strut feed horn + cyan beacon tip
    p.add_cylinder(0.022, 0.018, 0.042, segs=8, center=(0.0, 0.168, 0.0),
                   mat="Aerospace_Dark", smooth=False)
    dish_prof = [
        (0.0, 0.180),
        (0.064, 0.190),
        (0.118, 0.216),
        (0.144, 0.244),
        (0.144, 0.252),
        (0.132, 0.252),
        (0.108, 0.226),
        (0.056, 0.200),
        (0.0, 0.192),
    ]
    p.add_lathe(dish_prof, segs=14, mat="Brushed_Aluminum", smooth_radial=True)

    # Central feed horn mast + cyan telemetry beacon tip
    p.add_cylinder(0.010, 0.007, 0.098, segs=6, center=(0.0, 0.240, 0.0),
                   mat="Aerospace_Dark", smooth=False)
    p.add_lathe([
        (0.0, 0.286),
        (0.018, 0.298),
        (0.018, 0.310),
        (0.0, 0.324),
    ], segs=8, mat="Intel_Cyan", smooth_radial=False)

    # 3 tripod feed struts from dish rim to feed horn
    for k in range(3):
        ang = k * TAU / 3.0
        p0 = (0.118 * math.cos(ang), 0.232, 0.118 * math.sin(ang))
        p1 = (0.012 * math.cos(ang), 0.290, 0.012 * math.sin(ang))
        p.add_strut(p0, p1, w0=0.007, h0=0.007, mat="Brushed_Aluminum")

    # 4. Bottom optical sensor turret (-Y) with brushed aluminum bezel & cyan lens ring
    p.add_cylinder(0.052, 0.042, 0.036, segs=8, center=(0.0, -0.173, 0.0),
                   mat="Brushed_Aluminum", smooth=False, phase=PI / 8.0)
    p.add_cylinder(0.032, 0.034, 0.014, segs=8, center=(0.0, -0.196, 0.0),
                   mat="Intel_Cyan", smooth=False, phase=PI / 8.0)

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Model 10: PowerUp_Flashbang.glb — M84 Tactical Stun / Flashbang Grenade
# ==============================================================================

def build_flashbang():
    sc = ModelScene("PowerUp_Flashbang")
    sc.add_material("M84_DarkGunmetal", (0.11, 0.12, 0.14, 1.0), metallic=0.76, roughness=0.44)
    sc.add_material("Brushed_Steel", (0.62, 0.65, 0.70, 1.0), metallic=0.90, roughness=0.28)
    sc.add_material("Flash_IceAccent", (0.76, 0.86, 0.96, 1.0), metallic=0.10, roughness=0.24,
                    emissive=(0.38, 0.48, 0.58))
    sc.add_material("Flash_PortGlow", (0.85, 0.93, 1.00, 1.0), metallic=0.08, roughness=0.18,
                    emissive=(0.48, 0.58, 0.68))

    p = sc.add_part("Tactical_M84Flashbang")

    # 1. Iconic M84 hexagonal dark-gunmetal body with recessed upper & lower flash-port rings
    # Bottom brushed-steel end-cap
    bot_cap = [
        (0.0, -0.230),
        (0.104, -0.230),
        (0.124, -0.208),
        (0.124, -0.182),
    ]
    p.add_lathe(bot_cap, segs=6, mat="Brushed_Steel", smooth_radial=False)

    # Thin bottom ice-blue accent strip
    bot_strip = [
        (0.124, -0.182),
        (0.127, -0.178),
        (0.127, -0.162),
        (0.124, -0.158),
    ]
    p.add_lathe(bot_strip, segs=6, mat="Flash_IceAccent", smooth_radial=False)

    # Main hexagonal dark gunmetal sleeve with recessed lower & upper port channels
    body_hex = [
        (0.124, -0.158),
        (0.124, -0.128),
        (0.104, -0.118),  # Lower flash-port recess
        (0.104, -0.072),
        (0.124, -0.062),  # Solid middle dark-gunmetal grip band
        (0.124, 0.042),
        (0.104, 0.052),   # Upper flash-port recess
        (0.104, 0.098),
        (0.124, 0.108),
        (0.124, 0.132),
    ]
    p.add_lathe(body_hex, segs=6, mat="M84_DarkGunmetal", smooth_radial=False)

    # Thin top ice-blue accent strip
    top_strip = [
        (0.124, 0.132),
        (0.127, 0.136),
        (0.127, 0.152),
        (0.124, 0.156),
    ]
    p.add_lathe(top_strip, segs=6, mat="Flash_IceAccent", smooth_radial=False)

    # Top brushed-steel beveled end-cap
    top_cap = [
        (0.124, 0.156),
        (0.124, 0.182),
        (0.104, 0.202),
        (0.0, 0.202),
    ]
    p.add_lathe(top_cap, segs=6, mat="Brushed_Steel", smooth_radial=False)

    # 2. 12 recessed glowing ice-cyan flash-port apertures (6 upper + 6 lower, centered on hex faces)
    for port_y in (-0.095, 0.075):
        for k in range(6):
            # Face midpoint angle of flat-sided hex (vertices at k*60 deg -> face centers at 30 + k*60 deg)
            ang = PI / 6.0 + k * TAU / 6.0
            r_port = 0.098
            px = r_port * math.cos(ang)
            pz = r_port * math.sin(ang)
            # Small rectangular recessed charge port plate on each hex face
            p.add_box((0.018, 0.032, 0.042), center=(px, port_y, pz),
                      rot=(0.0, -ang, 0.0), mat="Flash_PortGlow")

    # 3. Brushed-steel fuse collar, neck & striker head
    p.add_cylinder(0.046, 0.046, 0.026, segs=6, center=(0.0, 0.214, 0.0),
                   mat="Brushed_Steel", smooth=False)
    p.add_cylinder(0.032, 0.032, 0.034, segs=10, center=(0.0, 0.242, 0.0),
                   mat="Brushed_Steel", smooth=True)
    p.add_chamfer_box((0.084, 0.046, 0.054), chamfer=0.010, center=(0.006, 0.276, 0.0),
                      mat="Brushed_Steel")
    p.add_box((0.034, 0.028, 0.010), center=(0.046, 0.282, 0.019), mat="Brushed_Steel")
    p.add_box((0.034, 0.028, 0.010), center=(0.046, 0.282, -0.019), mat="Brushed_Steel")

    # 4. Curved tactical safety spoon hugging +X side
    spoon_pts = [
        (0.016, 0.302),
        (0.074, 0.298),
        (0.128, 0.264),
        (0.156, 0.200),
        (0.156, 0.065),
        (0.152, -0.065),
        (0.166, -0.118),
    ]
    for i in range(len(spoon_pts) - 1):
        a = (spoon_pts[i][0], spoon_pts[i][1], 0.0)
        b = (spoon_pts[i + 1][0], spoon_pts[i + 1][1], 0.0)
        w = 0.036 if i < 5 else 0.030
        p.add_strut(a, b, w0=w, h0=0.010, w1=w, h1=0.010,
                    up_hint=(0.0, 0.0, 1.0), mat="Brushed_Steel")

    # 5. Pull-pin collar & pull-pin ring on -X side
    p.add_cylinder(0.010, 0.010, 0.044, segs=6, center=(-0.050, 0.274, 0.0),
                   rot=(0.0, 0.0, PI * 0.5), mat="Brushed_Steel", smooth=True)
    p.add_tube_arc(major_r=0.056, minor_r=0.0085, maj_segs=12, min_segs=6,
                   center=(-0.118, 0.274, 0.0), rot=(PI * 0.5, 0.0, 0.0),
                   mat="Brushed_Steel", smooth=True)

    sc.normalize(TARGET_SIZE)
    return sc


# ==============================================================================
# Thorough glTF 2.0 Binary (.glb) Validator
# ==============================================================================

def validate_glb(path, require_node=None):
    errors = []
    data = open(path, "rb").read()
    if len(data) < 28:
        return {"ok": False, "errors": ["File too short"]}

    magic, version, total_len = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67:
        errors.append(f"Invalid GLB magic: {hex(magic)}")
    if version != 2:
        errors.append(f"Invalid glTF version: {version}")
    if total_len != len(data):
        errors.append(f"Header length {total_len} != file size {len(data)}")

    j_len, j_type = struct.unpack_from("<II", data, 12)
    if j_type != 0x4E4F534A:
        errors.append(f"Chunk 0 type != JSON: {hex(j_type)}")
    if j_len % 4 != 0:
        errors.append(f"JSON chunk length {j_len} not 4-byte aligned")
    j_str = data[20:20 + j_len].decode("utf-8")
    gltf = json.loads(j_str)

    off = 20 + j_len
    b_len, b_type = struct.unpack_from("<II", data, off)
    if b_type != 0x004E4942:
        errors.append(f"Chunk 1 type != BIN: {hex(b_type)}")
    if b_len % 4 != 0:
        errors.append(f"BIN chunk length {b_len} not 4-byte aligned")
    bin_buf = data[off + 8:off + 8 + b_len]
    if len(bin_buf) != b_len:
        errors.append("BIN chunk truncated")

    # Materials check
    mats = gltf.get("materials", [])
    for mi, m in enumerate(mats):
        if m.get("doubleSided", False) is not False:
            errors.append(f"Material {mi} ({m.get('name')}) has doubleSided != False")

    # Node/mesh name check
    node_names = [n.get("name", "") for n in gltf.get("nodes", [])]
    mesh_names = [m.get("name", "") for m in gltf.get("meshes", [])]
    if require_node is not None:
        if require_node not in node_names or require_node not in mesh_names:
            errors.append(f"Required node/mesh '{require_node}' missing (nodes={node_names}, meshes={mesh_names})")

    def read_acc(ai):
        a = gltf["accessors"][ai]
        bv = gltf["bufferViews"][a["bufferView"]]
        if bv["byteOffset"] % 4 != 0:
            errors.append(f"bufferView {a['bufferView']} byteOffset not 4-byte aligned")
        fmt_map = {5123: "H", 5125: "I", 5126: "f"}
        fmt = fmt_map[a["componentType"]]
        n_comp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        vals = struct.unpack_from(f"<{a['count'] * n_comp}{fmt}", bin_buf, bv["byteOffset"])
        return vals, n_comp, a["count"], a

    total_tris = 0
    total_deg = 0
    flipped_winding = 0
    bad_normals = 0
    bad_values = 0
    g_min = [1e30, 1e30, 1e30]
    g_max = [-1e30, -1e30, -1e30]

    for mesh in gltf.get("meshes", []):
        for prim in mesh.get("primitives", []):
            pos, _, vc, pos_acc = read_acc(prim["attributes"]["POSITION"])
            nrm, _, nc, _ = read_acc(prim["attributes"]["NORMAL"])
            uv, _, uc, _ = read_acc(prim["attributes"]["TEXCOORD_0"])
            idx, _, ic, _ = read_acc(prim["indices"])

            if not (vc == nc == uc):
                errors.append(f"Attribute vertex count mismatch: pos={vc}, nrm={nc}, uv={uc}")

            # Check NaN/Inf
            for arr in (pos, nrm, uv):
                for val in arr:
                    if math.isnan(val) or math.isinf(val):
                        bad_values += 1

            # Check min/max accuracy
            p_min = [min(pos[k::3]) for k in range(3)]
            p_max = [max(pos[k::3]) for k in range(3)]
            for k in range(3):
                if abs(p_min[k] - pos_acc["min"][k]) > 1e-4 or abs(p_max[k] - pos_acc["max"][k]) > 1e-4:
                    errors.append("POSITION accessor min/max mismatch")
                g_min[k] = min(g_min[k], p_min[k])
                g_max[k] = max(g_max[k], p_max[k])

            # Check unit-length normals
            for i in range(0, len(nrm), 3):
                nl = math.sqrt(nrm[i] ** 2 + nrm[i + 1] ** 2 + nrm[i + 2] ** 2)
                if abs(nl - 1.0) > 1e-3:
                    bad_normals += 1

            # Check indices, degenerate triangles, and CCW winding agreement with vertex normals
            if ic % 3 != 0:
                errors.append(f"Index count {ic} not divisible by 3")
            if max(idx) >= vc:
                errors.append(f"Index out of bounds: max {max(idx)} >= vc {vc}")
            tris = ic // 3
            total_tris += tris
            for t in range(0, ic, 3):
                i0, i1, i2 = idx[t], idx[t + 1], idx[t + 2]
                if i0 == i1 or i1 == i2 or i0 == i2:
                    total_deg += 1
                    continue
                v0 = (pos[i0 * 3], pos[i0 * 3 + 1], pos[i0 * 3 + 2])
                v1 = (pos[i1 * 3], pos[i1 * 3 + 1], pos[i1 * 3 + 2])
                v2 = (pos[i2 * 3], pos[i2 * 3 + 1], pos[i2 * 3 + 2])
                fn = v_cross(v_sub(v1, v0), v_sub(v2, v0))
                if v_len(fn) < 1e-10:
                    total_deg += 1
                    continue
                an = (
                    nrm[i0 * 3] + nrm[i1 * 3] + nrm[i2 * 3],
                    nrm[i0 * 3 + 1] + nrm[i1 * 3 + 1] + nrm[i2 * 3 + 1],
                    nrm[i0 * 3 + 2] + nrm[i1 * 3 + 2] + nrm[i2 * 3 + 2],
                )
                if v_dot(fn, an) <= 0.0:
                    flipped_winding += 1

    if bad_values > 0:
        errors.append(f"Found {bad_values} NaN/Inf values")
    if bad_normals > 0:
        errors.append(f"Found {bad_normals} non-unit normals")
    if total_deg > 0:
        errors.append(f"Found {total_deg} degenerate triangles")
    if flipped_winding > 0:
        errors.append(f"Found {flipped_winding} inverted-winding triangles")
    if not (500 <= total_tris <= 1200):
        errors.append(f"Triangle count {total_tris} outside 500–1200 budget")

    extents = [g_max[k] - g_min[k] for k in range(3)]
    center = [(g_max[k] + g_min[k]) * 0.5 for k in range(3)]
    max_ext = max(extents)
    if abs(max_ext - TARGET_SIZE) > 1e-3:
        errors.append(f"Max extent {max_ext:.4f} != {TARGET_SIZE}")
    if any(abs(c) > 1e-3 for c in center):
        errors.append(f"Bounding box not centered at origin: {center}")

    return {
        "ok": len(errors) == 0,
        "errors": errors,
        "file_size": len(data),
        "tris": total_tris,
        "materials": len(mats),
        "nodes": node_names,
        "extents": extents,
        "center": center,
    }


# ==============================================================================
# Main Entrypoint
# ==============================================================================

def main():
    script_dir = os.path.dirname(os.path.abspath(__file__))
    project_root = os.path.dirname(script_dir)
    out_dir = os.path.join(project_root, "asset model")

    jobs = [
        ("PowerUp_Grenade.glb", build_grenade, None),
        ("PowerUp_Health.glb", build_health, None),
        ("PowerUp_Satellite.glb", build_satellite, None),
        ("PowerUp_TeamSat.glb", build_team_sat, None),
        ("PowerUp_Flashbang.glb", build_flashbang, None),
        ("PowerUp_Smoke.glb", build_smoke, None),
        ("PowerUp_Trap.glb", build_trap, None),
        ("PowerUp_Invis.glb", build_invis, "Core_Crystal"),
        ("PowerUp_SpecialGun.glb", build_special_gun, None),
        ("PowerUp_TrapBreaker.glb", build_trap_breaker, None),
    ]

    all_ok = True
    print(f"{'Model':<26} {'Bytes':>8} {'Tris':>6} {'Mats':>5} {'BBox (X x Y x Z m)':<24} {'Status'}")
    print("-" * 86)

    for filename, builder, req_node in jobs:
        scene = builder()
        out_path = os.path.join(out_dir, filename)
        scene.export_glb(out_path)
        res = validate_glb(out_path, require_node=req_node)
        ext = res["extents"]
        bbox_str = f"{ext[0]:.3f} x {ext[1]:.3f} x {ext[2]:.3f}"
        status = "PASS" if res["ok"] else "FAIL: " + "; ".join(res["errors"])
        if not res["ok"]:
            all_ok = False
        print(f"{filename:<26} {res['file_size']:>8} {res['tris']:>6} {res['materials']:>5} {bbox_str:<24} {status}")
        if req_node:
            print(f"   -> nodes: {res['nodes']}")

    if not all_ok:
        sys.exit(1)
    print(f"\nAll {len(jobs)} tactical power-up .glb models generated and validated successfully.")


if __name__ == "__main__":
    main()

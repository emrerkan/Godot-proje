"""
TacticalDark — Gercekci Dusuk Poligonlu Mermi (.glb) Ureticisi
Pafta R-1 (R1: 7.62 NATO FMJ, R2: M62 Izli) & Pafta R-2 (R3: 9mm SMG, R4: .308 Sniper)

Yon sozlesmesi (Godot 4):
  - Mermi ucu -Z yonune bakar (Bullet.gd: Basis.looking_at(direction, Vector3.UP))
  - Dip/kuyruk +Z yonundedir
  - doubleSided = False (backface culling acik)
  - Tek PBR materyal + vertex color (COLOR_0) → cekirdek basina 1 draw call
"""

import json
import math
import os
import struct


def vec_norm(x, y, z):
    l = math.sqrt(x * x + y * y + z * z)
    if l < 1e-8:
        return (0.0, 1.0, 0.0)
    return (x / l, y / l, z / l)


def build_lathe_bullet(rings, sides=8):
    """
    rings: list of tuples (z, radius, (r, g, b, a))
      z: -Z (uc) -> +Z (dip) sirali
      radius: 0.0 ise tek tepe noktasi (uc/dip merkezi) yerine kucuk kapak/fan uretilir
    Dondurur: positions, normals, uvs, colors, indices (CCW disari bakan)
    """
    positions = []
    normals = []
    uvs = []
    colors = []
    indices = []

    z_min = min(r[0] for r in rings)
    z_max = max(r[0] for r in rings)
    z_span = max(z_max - z_min, 1e-6)

    # Her halka icin tegetten radyal normal egimi hesapla
    slopes = []
    n_rings = len(rings)
    for i in range(n_rings):
        z0, r0, _ = rings[max(0, i - 1)]
        z1, r1, _ = rings[min(n_rings - 1, i + 1)]
        dz = z1 - z0
        dr = r1 - r0
        # Yuzey tegeti (dr, dz) -> disa bakan normal (dz, -dr)
        # z artarken (-Z'den +Z'ye) r artiyorsa normal -Z'ye egilir (nz < 0)
        slopes.append((dz, -dr))

    ring_starts = []
    for i, (z, rad, col) in enumerate(rings):
        v_coord = (z - z_min) / z_span
        if rad <= 1e-6:
            # Merkez tek vertex (uc veya dip merkezi)
            ring_starts.append(("point", len(positions)))
            nz = -1.0 if i == 0 else 1.0
            positions.append((0.0, 0.0, z))
            normals.append((0.0, 0.0, nz))
            uvs.append((0.5, v_coord))
            colors.append(col)
        else:
            ring_starts.append(("ring", len(positions)))
            nr_comp, nz_comp = slopes[i]
            for s in range(sides):
                ang = (2.0 * math.pi * s) / sides
                ca = math.cos(ang)
                sa = math.sin(ang)
                positions.append((rad * ca, rad * sa, z))
                nx, ny, nz = vec_norm(nr_comp * ca, nr_comp * sa, nz_comp)
                normals.append((nx, ny, nz))
                uvs.append((s / float(sides), v_coord))
                colors.append(col)

    # Ucgenleri bagla (disa bakan CCW: sag-el koordinat sisteminde normal disari)
    for i in range(n_rings - 1):
        t0, s0 = ring_starts[i]
        t1, s1 = ring_starts[i + 1]
        if t0 == "point" and t1 == "ring":
            # Uc (-Z) -> ilk halka (disa ve -Z'ye bakan normal)
            for s in range(sides):
                sn = (s + 1) % sides
                indices.extend([s0, s1 + sn, s1 + s])
        elif t0 == "ring" and t1 == "point":
            # Son halka -> dip merkezi (+Z'ye bakan normal)
            for s in range(sides):
                sn = (s + 1) % sides
                indices.extend([s0 + s, s0 + sn, s1])
        elif t0 == "ring" and t1 == "ring":
            for s in range(sides):
                sn = (s + 1) % sides
                a = s0 + s
                b = s0 + sn
                c = s1 + s
                d = s1 + sn
                indices.extend([a, d, c])
                indices.extend([a, b, d])

    return positions, normals, uvs, colors, indices


def write_glb(filepath, name, positions, normals, uvs, colors, indices, material_dict):
    pos_bytes = b"".join(struct.pack("<3f", *p) for p in positions)
    nrm_bytes = b"".join(struct.pack("<3f", *n) for n in normals)
    uv_bytes = b"".join(struct.pack("<2f", *u) for u in uvs)
    col_bytes = b"".join(struct.pack("<4f", *c) for c in colors)
    idx_bytes = b"".join(struct.pack("<H", idx) for idx in indices)
    if len(idx_bytes) % 4 != 0:
        idx_bytes += b"\x00" * (4 - (len(idx_bytes) % 4))

    chunks = [pos_bytes, nrm_bytes, uv_bytes, col_bytes, idx_bytes]
    offsets = []
    cur = 0
    for ch in chunks:
        offsets.append(cur)
        cur += len(ch)
    bin_blob = b"".join(chunks)

    min_p = [min(p[k] for p in positions) for k in range(3)]
    max_p = [max(p[k] for p in positions) for k in range(3)]

    gltf = {
        "asset": {"version": "2.0", "generator": "TacticalDark Bullet Generator"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"name": name, "mesh": 0}],
        "materials": [material_dict],
        "meshes": [
            {
                "name": name,
                "primitives": [
                    {
                        "attributes": {
                            "POSITION": 0,
                            "NORMAL": 1,
                            "TEXCOORD_0": 2,
                            "COLOR_0": 3,
                        },
                        "indices": 4,
                        "material": 0,
                        "mode": 4,
                    }
                ],
            }
        ],
        "buffers": [{"byteLength": len(bin_blob)}],
        "bufferViews": [
            {"buffer": 0, "byteOffset": offsets[0], "byteLength": len(pos_bytes), "target": 34962},
            {"buffer": 0, "byteOffset": offsets[1], "byteLength": len(nrm_bytes), "target": 34962},
            {"buffer": 0, "byteOffset": offsets[2], "byteLength": len(uv_bytes), "target": 34962},
            {"buffer": 0, "byteOffset": offsets[3], "byteLength": len(col_bytes), "target": 34962},
            {"buffer": 0, "byteOffset": offsets[4], "byteLength": len(indices) * 2, "target": 34963},
        ],
        "accessors": [
            {
                "bufferView": 0,
                "componentType": 5126,
                "count": len(positions),
                "type": "VEC3",
                "min": min_p,
                "max": max_p,
            },
            {"bufferView": 1, "componentType": 5126, "count": len(normals), "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": len(uvs), "type": "VEC2"},
            {"bufferView": 3, "componentType": 5126, "count": len(colors), "type": "VEC4"},
            {"bufferView": 4, "componentType": 5123, "count": len(indices), "type": "SCALAR"},
        ],
    }

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    while len(json_bytes) % 4 != 0:
        json_bytes += b" "

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_blob)
    header = struct.pack("<3I", 0x46546C67, 2, total_len)
    json_chunk = struct.pack("<2I", len(json_bytes), 0x4E4F534A) + json_bytes
    bin_chunk = struct.pack("<2I", len(bin_blob), 0x004E4942) + bin_blob

    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    with open(filepath, "wb") as f:
        f.write(header + json_chunk + bin_chunk)

    return len(indices) // 3, len(positions)


def main():
    out_dir = os.path.join("asset model", "mermiler")

    # Ortak PBR materyal: parlak pirinc / altin-sari (karanlik haritada hafif sicak gorunurluklu)
    brass_material = {
        "name": "BrassProjectileMat",
        "pbrMetallicRoughness": {
            "baseColorFactor": [1.0, 0.84, 0.42, 1.0],
            "metallicFactor": 0.82,
            "roughnessFactor": 0.24,
        },
        # Zifiri karanlikta da hafifce secilebilsin ama bilimkurgu/neon durmasin
        "emissiveFactor": [0.24, 0.17, 0.05],
        "doubleSided": False,
    }

    # Vertex color tonlari (baseColorFactor ile carpilir)
    C_BRIGHT = (1.00, 0.96, 0.86, 1.0)   # parlak pirinc uc / govde
    C_BODY   = (0.95, 0.86, 0.72, 1.0)   # govde orta pirinc
    C_GROOVE = (0.55, 0.44, 0.30, 1.0)   # cannelure (oluk) koyu golge
    C_REDTIP = (0.78, 0.22, 0.16, 1.0)   # M62 gercekci kirmizi uc boyasi
    C_BASE   = (0.62, 0.54, 0.42, 1.0)   # dip pirinc/kursun
    C_LEAD   = (0.38, 0.38, 0.42, 1.0)   # 9mm kursun dip
    C_HOT    = (1.00, 0.76, 0.38, 1.0)   # M62 dip fosfor pariltisi

    # 1) R1 — 7.62 NATO FMJ (Saf Pirinc, 0.26 m boy, 0.068 m cap)
    r1_rings = [
        (-0.130, 0.000, C_BRIGHT),   # sivri uc (-Z)
        (-0.085, 0.019, C_BRIGHT),   # ogive ust
        (-0.030, 0.033, C_BODY),     # ogive omuz
        ( 0.025, 0.034, C_BODY),     # govde
        ( 0.036, 0.030, C_GROOVE),   # cannelure olugu
        ( 0.047, 0.034, C_BODY),     # govde arka
        ( 0.095, 0.034, C_BODY),     # boat-tail baslangici
        ( 0.130, 0.024, C_BASE),     # boat-tail dip kenari (+Z)
        ( 0.130, 0.000, C_BASE),     # dip merkezi
    ]

    # 2) R2 — M62 Askeri Izli (Parlak Pirinc + gercekci M62 uc isareti + sicak dip)
    r2_rings = [
        (-0.130, 0.000, C_REDTIP),   # kirmizi uc isareti (-Z)
        (-0.090, 0.018, C_REDTIP),   # uc boyasi sonu
        (-0.030, 0.033, C_BRIGHT),   # pirinc omuz
        ( 0.025, 0.034, C_BODY),     # govde
        ( 0.036, 0.030, C_GROOVE),   # cannelure olugu
        ( 0.047, 0.034, C_BODY),     # govde arka
        ( 0.095, 0.034, C_BODY),     # boat-tail baslangici
        ( 0.130, 0.024, C_HOT),      # dip kenari
        ( 0.130, 0.000, C_HOT),      # fosfor dip merkezi (+Z)
    ]

    # 3) R3 — 9mm / .45 ACP Round-Nose FMJ (SMG, 0.18 m boy, 0.066 m cap)
    r3_rings = [
        (-0.090, 0.000, C_BRIGHT),   # yuvarlak uc tepesi (-Z)
        (-0.076, 0.020, C_BRIGHT),   # yuvarlak kavis 1
        (-0.048, 0.031, C_BRIGHT),   # yuvarlak kavis 2
        (-0.012, 0.033, C_BODY),     # govde on
        ( 0.065, 0.033, C_BODY),     # govde arka
        ( 0.090, 0.030, C_LEAD),     # dip pah
        ( 0.090, 0.000, C_LEAD),     # kursun dip merkezi (+Z)
    ]

    # 4) R4 — .308 / .338 Keskin Nisanci Boat-Tail Spitzer (0.34 m boy, 0.064 m cap)
    r4_rings = [
        (-0.170, 0.000, C_BRIGHT),   # uzun ince uc (-Z)
        (-0.105, 0.017, C_BRIGHT),   # uzun ogive 1
        (-0.035, 0.030, C_BRIGHT),   # ogive omuz
        ( 0.065, 0.032, C_BODY),     # govde
        ( 0.115, 0.032, C_BODY),     # boat-tail baslangici
        ( 0.170, 0.021, C_BASE),     # belirgin boat-tail dip (+Z)
        ( 0.170, 0.000, C_BASE),     # dip merkezi
    ]

    specs = [
        ("bullet_r1_762_fmj.glb", "BulletR1_762_FMJ", r1_rings),
        ("bullet_r2_m62_tracer.glb", "BulletR2_M62_Tracer", r2_rings),
        ("bullet_r3_9mm_smg.glb", "BulletR3_9mm_SMG", r3_rings),
        ("bullet_r4_308_sniper.glb", "BulletR4_308_Sniper", r4_rings),
    ]

    for fname, node_name, rings in specs:
        pos, nrm, uv, col, idx = build_lathe_bullet(rings, sides=8)
        path = os.path.join(out_dir, fname)
        tris, verts = write_glb(path, node_name, pos, nrm, uv, col, idx, brass_material)
        size_kb = os.path.getsize(path) / 1024.0
        print(f"{fname:28s} | {tris:3d} tris | {verts:3d} verts | {size_kb:5.2f} KB")


if __name__ == "__main__":
    main()

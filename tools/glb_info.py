#!/usr/bin/env python3
"""Read-only inspector for binary glTF (GLB) files. Standard library only."""
import json
import os
import struct
import sys


def load_glb(path):
    with open(path, "rb") as fh:
        data = fh.read()
    magic, version, _length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2:
        raise SystemExit(f"{path}: not a glTF 2.0 binary")
    gltf, bin_chunk, off = None, None, 12
    while off + 8 <= len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        off += 8
        chunk = data[off:off + clen]
        off += clen
        if ctype == 0x4E4F534A:  # JSON
            gltf = json.loads(chunk.decode("utf-8"))
        elif ctype == 0x004E4942:  # BIN
            bin_chunk = chunk
    return gltf, bin_chunk


def mat_identity():
    return [[1.0 if r == c else 0.0 for c in range(4)] for r in range(4)]


def mat_mul(a, b):
    return [[sum(a[r][k] * b[k][c] for k in range(4)) for c in range(4)] for r in range(4)]


def node_local(node):
    if "matrix" in node:
        m = node["matrix"]
        return [[m[c * 4 + r] for c in range(4)] for r in range(4)]
    tx, ty, tz = node.get("translation", [0.0, 0.0, 0.0])
    x, y, z, w = node.get("rotation", [0.0, 0.0, 0.0, 1.0])
    sx, sy, sz = node.get("scale", [1.0, 1.0, 1.0])
    r = [
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ]
    return [
        [r[0][0] * sx, r[0][1] * sy, r[0][2] * sz, tx],
        [r[1][0] * sx, r[1][1] * sy, r[1][2] * sz, ty],
        [r[2][0] * sx, r[2][1] * sy, r[2][2] * sz, tz],
        [0.0, 0.0, 0.0, 1.0],
    ]


def xform(m, p):
    x, y, z = p
    return [m[r][0] * x + m[r][1] * y + m[r][2] * z + m[r][3] for r in range(3)]


def describe_transform(node):
    if "matrix" in node:
        return "matrix"
    parts = []
    for key in ("translation", "rotation", "scale"):
        if key in node:
            parts.append(f"{key[0]}={[round(v, 3) for v in node[key]]}")
    return " ".join(parts) or "identity"


def print_tree(g, idx, depth, worlds):
    node = g["nodes"][idx]
    mesh = node.get("mesh")
    skin = node.get("skin")
    tag = f" mesh={mesh}" if mesh is not None else ""
    tag += f" skin={skin}" if skin is not None else ""
    print(f"  {'  ' * depth}[{idx}] {node.get('name', '')!r}{tag} {describe_transform(node)}")
    for child in node.get("children", []):
        print_tree(g, child, depth + 1, worlds)


def collect_worlds(g, idx, parent, worlds):
    node = g["nodes"][idx]
    world = mat_mul(parent, node_local(node))
    worlds[idx] = world
    for child in node.get("children", []):
        collect_worlds(g, child, world, worlds)


def main(paths):
    for path in paths:
        g, _bin = load_glb(path)
        print("=" * 72)
        print(os.path.basename(path), f"{os.path.getsize(path) / 1e6:.2f} MB")
        asset = g.get("asset", {})
        print("generator:", asset.get("generator", "?"), "| glTF", asset.get("version"))
        print("extensionsUsed:", g.get("extensionsUsed", []), "| extensionsRequired:", g.get("extensionsRequired", []))
        print(
            "counts -> nodes:", len(g.get("nodes", [])),
            "meshes:", len(g.get("meshes", [])),
            "skins:", len(g.get("skins", [])),
            "animations:", len(g.get("animations", [])),
            "materials:", len(g.get("materials", [])),
            "textures:", len(g.get("textures", [])),
            "images:", len(g.get("images", [])),
        )
        for i, im in enumerate(g.get("images", [])):
            print("  image", i, im.get("mimeType"), repr(im.get("name", "")))
        for i, mat in enumerate(g.get("materials", [])):
            pbr = mat.get("pbrMetallicRoughness", {})
            print(
                "  material", i, repr(mat.get("name", "")),
                "baseColorFactor", pbr.get("baseColorFactor"),
                "baseColorTexture", "baseColorTexture" in pbr,
                "doubleSided", mat.get("doubleSided", False),
            )

        scenes = g.get("scenes", [])
        scene_idx = g.get("scene", 0)
        roots = scenes[scene_idx]["nodes"] if scenes else list(range(len(g.get("nodes", []))))
        print("scene roots:", roots)
        worlds = {}
        for root in roots:
            collect_worlds(g, root, mat_identity(), worlds)
        print("node tree:")
        for root in roots:
            print_tree(g, root, 0, worlds)

        print("meshes:")
        total_tris = 0
        total_verts = 0
        bmin = [float("inf")] * 3
        bmax = [-float("inf")] * 3
        for mi, mesh in enumerate(g.get("meshes", [])):
            for pi, prim in enumerate(mesh.get("primitives", [])):
                attrs = prim.get("attributes", {})
                pos = g["accessors"][attrs["POSITION"]]
                nverts = pos["count"]
                mode = prim.get("mode", 4)
                if "indices" in prim:
                    nidx = g["accessors"][prim["indices"]]["count"]
                else:
                    nidx = nverts
                ntris = nidx // 3 if mode == 4 else max(nidx - 2, 0)
                total_verts += nverts
                total_tris += ntris
                print(
                    f"  mesh {mi} {mesh.get('name', '')!r} prim {pi}: verts={nverts} tris={ntris}"
                    f" attrs={sorted(attrs.keys())} material={prim.get('material')}"
                )
                print("    local min", [round(v, 3) for v in pos.get("min", [])],
                      "max", [round(v, 3) for v in pos.get("max", [])])
            # world bounds of every node that uses this mesh
            for ni, node in enumerate(g.get("nodes", [])):
                if node.get("mesh") != mi or ni not in worlds:
                    continue
                prim0 = mesh["primitives"][0]
                pos = g["accessors"][prim0["attributes"]["POSITION"]]
                lo, hi = pos["min"], pos["max"]
                for cx in (lo[0], hi[0]):
                    for cy in (lo[1], hi[1]):
                        for cz in (lo[2], hi[2]):
                            wp = xform(worlds[ni], [cx, cy, cz])
                            for k in range(3):
                                bmin[k] = min(bmin[k], wp[k])
                                bmax[k] = max(bmax[k], wp[k])
        print("TOTAL verts:", total_verts, "tris:", total_tris)
        if bmin[0] != float("inf"):
            size = [round(bmax[k] - bmin[k], 3) for k in range(3)]
            print("WORLD bounds min", [round(v, 3) for v in bmin], "max", [round(v, 3) for v in bmax], "size", size)
        print()


if __name__ == "__main__":
    main(sys.argv[1:])

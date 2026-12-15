"""Shared GLB helpers: read geometry and textures, draw preview sheets.

Uses only the standard library, numpy and Pillow. Input files are never modified.
"""
import io
import json
import struct

import numpy as np
from PIL import Image, ImageDraw

COMP_DTYPE = {5120: np.int8, 5121: np.uint8, 5122: np.int16,
              5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4,
         "MAT2": 4, "MAT3": 9, "MAT4": 16}


def load_glb(path):
    with open(path, "rb") as fh:
        data = fh.read()
    magic, version, _length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2:
        raise ValueError(f"{path}: not a glTF 2.0 binary")
    gltf, bin_chunk, off = None, b"", 12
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


def read_accessor(gltf, binc, idx):
    acc = gltf["accessors"][idx]
    bv = gltf["bufferViews"][acc["bufferView"]]
    dtype = np.dtype(COMP_DTYPE[acc["componentType"]])
    ncomp = NCOMP[acc["type"]]
    offset = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = bv.get("byteStride", ncomp * dtype.itemsize)
    view = np.ndarray(shape=(acc["count"], ncomp), dtype=dtype,
                      buffer=binc, offset=offset, strides=(stride, dtype.itemsize))
    return np.array(view)


def read_mesh(path):
    """Return geometry of the first primitive of the first mesh (all Tripo models have one)."""
    gltf, binc = load_glb(path)
    prim = gltf["meshes"][0]["primitives"][0]
    attrs = prim["attributes"]
    pos = read_accessor(gltf, binc, attrs["POSITION"]).astype(np.float64)
    uv = read_accessor(gltf, binc, attrs["TEXCOORD_0"]).astype(np.float64) if "TEXCOORD_0" in attrs else None
    if "indices" in prim:
        tris = read_accessor(gltf, binc, prim["indices"]).reshape(-1, 3).astype(np.int64)
    else:
        tris = np.arange(len(pos)).reshape(-1, 3)
    tex = None
    mat = gltf["materials"][prim["material"]] if "material" in prim else {}
    bct = mat.get("pbrMetallicRoughness", {}).get("baseColorTexture")
    if bct is not None:
        image = gltf["images"][gltf["textures"][bct["index"]]["source"]]
        bv = gltf["bufferViews"][image["bufferView"]]
        start = bv.get("byteOffset", 0)
        raw = binc[start:start + bv["byteLength"]]
        tex = Image.open(io.BytesIO(raw)).convert("RGB")
    return {"pos": pos, "uv": uv, "tris": tris, "tex": tex}


VIEWS = {
    # name: (screen_x axis, screen_y axis, depth axis), direction the camera looks FROM
    "front": ((0, 1, 2), (0.0, 0.0, 1.0)),
    "side": ((2, 1, 0), (1.0, 0.0, 0.0)),
}


def _fit(sx, sy, panel_w, panel_h, margin=0.07):
    minx, maxx = float(sx.min()), float(sx.max())
    miny, maxy = float(sy.min()), float(sy.max())
    scale = min(panel_w * (1 - 2 * margin) / (maxx - minx),
                panel_h * (1 - 2 * margin) / (maxy - miny))
    cx, cy = (minx + maxx) / 2.0, (miny + maxy) / 2.0

    def to_px(x, y):
        return panel_w / 2.0 + (x - cx) * scale, panel_h / 2.0 - (y - cy) * scale

    return to_px


def render_panel(mesh, view, panel=(420, 640), joints=None, bones=None):
    axes, cam = VIEWS[view]
    pos, tris = mesh["pos"], mesh["tris"]
    sx, sy, dp = pos[:, axes[0]], pos[:, axes[1]], pos[:, axes[2]]
    to_px = _fit(sx, sy, *panel)
    px, py = to_px(sx, sy)

    v0, v1, v2 = pos[tris[:, 0]], pos[tris[:, 1]], pos[tris[:, 2]]
    fn = np.cross(v1 - v0, v2 - v0)
    fn /= np.linalg.norm(fn, axis=1, keepdims=True) + 1e-12
    light = np.array(cam) + np.array([0.0, 0.6, 0.0])
    light /= np.linalg.norm(light)
    inten = 0.35 + 0.65 * np.clip(fn @ light, 0.0, 1.0)

    if mesh.get("tex") is not None and mesh.get("uv") is not None:
        tex = np.asarray(mesh["tex"], dtype=np.float64)
        h, w = tex.shape[:2]
        uvc = mesh["uv"][tris].mean(axis=1)
        tx = np.mod((uvc[:, 0] * w).astype(np.int64), w)
        ty = np.mod((uvc[:, 1] * h).astype(np.int64), h)
        base = tex[ty, tx]
    else:
        base = np.full((len(tris), 3), 190.0)
    colors = np.clip(base * inten[:, None], 0, 255).astype(np.uint8)

    depth = dp[tris].mean(axis=1)
    order = np.argsort(depth)  # far first; camera sits on the +axis side
    img = Image.new("RGB", panel, (28, 30, 34))
    draw = ImageDraw.Draw(img)
    for t in order:
        a, b, c = tris[t]
        draw.polygon([(float(px[a]), float(py[a])), (float(px[b]), float(py[b])),
                      (float(px[c]), float(py[c]))],
                     fill=(int(colors[t, 0]), int(colors[t, 1]), int(colors[t, 2])))

    if joints:
        jp = {}
        for name, p in joints.items():
            jx, jy = to_px(float(p[axes[0]]), float(p[axes[1]]))
            jp[name] = (jx, jy)
        for a, b in bones or []:
            if a in jp and b in jp:
                draw.line([jp[a], jp[b]], fill=(255, 40, 40), width=2)
        for name, (x, y) in jp.items():
            draw.ellipse([x - 3, y - 3, x + 3, y + 3], fill=(255, 230, 0))
    return img


def save_sheet(mesh, out_path, joints=None, bones=None, panel=(420, 640)):
    left = render_panel(mesh, "front", panel, joints, bones)
    right = render_panel(mesh, "side", panel, joints, bones)
    sheet = Image.new("RGB", (panel[0] * 2 + 8, panel[1]), (90, 90, 90))
    sheet.paste(left, (0, 0))
    sheet.paste(right, (panel[0] + 8, 0))
    sheet.save(out_path)

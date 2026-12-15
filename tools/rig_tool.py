#!/usr/bin/env python3
"""Rig the static Tripo models for 5 FLAGS.

The source GLB files contain no skeleton. This tool places joints by hand (values were
measured from the height-band statistics and checked on overlay renders), computes skin
weights from the distance to each bone's influence segment, and writes new GLB files with
a skin. Geometry, textures and materials are copied unchanged; only JOINTS_0 / WEIGHTS_0
and skin data are added.

Axis conventions of the source models (checked on renders):
  soldiers: forward = +X, up = +Y, lateral = Z (left side = -Z, right side = +Z), feet at y = -0.5
  player arms: hands point +Z, the two arms sit side by side on X (right arm = x < 0)

Usage: rig_tool.py OUT_ROOT WHITE_SRC.glb YELLOW_SRC.glb ARMS_SRC.glb
Standard library + numpy + Pillow only.
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402
from glbkit import load_glb, read_mesh, save_sheet  # noqa: E402

# Soldier finger layout: (name, forward offset, lateral offset; lateral + = outward)
SOLDIER_FINGERS = [
    ("Thumb", 0.018, -0.012),
    ("Index", 0.008, -0.004),
    ("Middle", 0.000, -0.002),
    ("Ring", -0.008, 0.000),
    ("Pinky", -0.018, 0.002),
]
# First-person arms: fingers point along +Z. (name, absolute x)
ARMS_RIGHT_FINGERS = [("Thumb", -0.100), ("Index", -0.114), ("Middle", -0.128), ("Ring", -0.142), ("Pinky", -0.156)]
ARMS_LEFT_FINGERS = [("Thumb", 0.088), ("Index", 0.080), ("Middle", 0.072), ("Ring", 0.064), ("Pinky", 0.056)]


def _joint(name, parent, pos, tip, sigma):
    return {"name": name, "parent": parent, "pos": np.array(pos, dtype=np.float64),
            "tip": None if tip is None else np.array(tip, dtype=np.float64), "sigma": sigma}


def soldier_joints():
    joints = [
        _joint("ROOT", None, (0, -0.5, 0), None, 0.02),
        _joint("Hips", "ROOT", (0, -0.02, 0), (0, 0.05, 0), 0.06),
        _joint("Spine", "Hips", (0, 0.05, 0), (0, 0.12, 0), 0.05),
        _joint("Spine_1", "Spine", (0, 0.12, 0), (0, 0.20, 0), 0.05),
        _joint("Chest", "Spine_1", (0, 0.20, 0), (0, 0.27, 0), 0.05),
        _joint("UpperChest", "Chest", (0, 0.27, 0), (0, 0.34, 0), 0.05),
        _joint("Neck", "UpperChest", (0, 0.34, 0), (0, 0.38, 0), 0.04),
        _joint("Head", "Neck", (0, 0.37, 0), (0, 0.50, 0), 0.07),
    ]
    for side, sz in (("Left", -1.0), ("Right", 1.0)):
        def P(fx, y, lat, sz=sz):
            return (fx, y, sz * lat)

        joints += [
            _joint(side + "Shoulder", "UpperChest", P(0.0, 0.30, 0.10), P(0.0, 0.31, 0.13), 0.04),
            _joint(side + "UpperArm", side + "Shoulder", P(0.0, 0.31, 0.13), P(0.02, 0.14, 0.16), 0.035),
            _joint(side + "LowerArm", side + "UpperArm", P(0.02, 0.14, 0.16), P(0.05, -0.02, 0.17), 0.03),
            _joint(side + "Hand", side + "LowerArm", P(0.05, -0.02, 0.17), P(0.05, -0.045, 0.17), 0.03),
        ]
        for fname, dfx, dlat in SOLDIER_FINGERS:
            knuckles = [(0.05 + dfx, -0.045, 0.17 + dlat), (0.05 + dfx, -0.058, 0.17 + dlat),
                        (0.05 + dfx, -0.068, 0.17 + dlat), (0.05 + dfx, -0.076, 0.17 + dlat)]
            parent = side + "Hand"
            for k in range(3):
                name = f"{side}{fname}_{k + 1}"
                joints.append(_joint(name, parent, P(*knuckles[k]), P(*knuckles[k + 1]), 0.02))
                parent = name
        joints += [
            _joint(side + "UpperLeg", "Hips", P(0.0, -0.06, 0.07), P(0.0, -0.245, 0.09), 0.05),
            _joint(side + "LowerLeg", side + "UpperLeg", P(0.0, -0.245, 0.09), P(0.0, -0.44, 0.12), 0.045),
            _joint(side + "Foot", side + "LowerLeg", P(0.0, -0.44, 0.12), P(0.05, -0.47, 0.12), 0.04),
            _joint(side + "Toes", side + "Foot", P(0.05, -0.49, 0.12), P(0.10, -0.50, 0.12), 0.03),
        ]
    return joints


def arms_joints():
    joints = [_joint("ROOT", None, (0, 0, 0), None, 0.02)]
    # Right arm (x < 0): wrist high, fingers spread along +Z
    joints += [
        _joint("RightUpperArm", "ROOT", (-0.130, 0.00, -0.37), (-0.134, 0.035, -0.17), 0.04),
        _joint("RightLowerArm", "RightUpperArm", (-0.134, 0.035, -0.17), (-0.136, 0.065, 0.04), 0.04),
        _joint("RightHand", "RightLowerArm", (-0.136, 0.065, 0.04), (-0.136, 0.080, 0.10), 0.03),
    ]
    for fname, x in ARMS_RIGHT_FINGERS:
        parent = "RightHand"
        pts = [(x, 0.075, 0.10), (x, 0.082, 0.17), (x, 0.088, 0.23), (x, 0.090, 0.28)]
        for k in range(3):
            name = f"Right{fname}_{k + 1}"
            joints.append(_joint(name, parent, pts[k], pts[k + 1], 0.012))
            parent = name
    # Left arm (x > 0): sleeve far behind, hand ahead at lower height
    joints += [
        _joint("LeftUpperArm", "ROOT", (0.060, -0.065, -0.40), (0.060, -0.065, -0.24), 0.03),
        _joint("LeftLowerArm", "LeftUpperArm", (0.062, -0.060, -0.24), (0.078, -0.045, 0.12), 0.03),
        _joint("LeftHand", "LeftLowerArm", (0.078, -0.045, 0.12), (0.080, -0.045, 0.20), 0.03),
    ]
    for fname, x in ARMS_LEFT_FINGERS:
        parent = "LeftHand"
        pts = [(x, -0.045, 0.20), (x, -0.045, 0.28), (x, -0.045, 0.36), (x, -0.045, 0.44)]
        for k in range(3):
            name = f"Left{fname}_{k + 1}"
            joints.append(_joint(name, parent, pts[k], pts[k + 1], 0.012))
            parent = name
    return joints


def seg_dist(points, a, b):
    ab = b - a
    denom = float(ab @ ab)
    if denom < 1e-12:
        return np.linalg.norm(points - a[None, :], axis=1)
    t = np.clip((points - a[None, :]) @ ab / denom, 0.0, 1.0)
    closest = a[None, :] + t[:, None] * ab[None, :]
    return np.linalg.norm(points - closest, axis=1)


def compute_skin(pos, joints):
    """Top-4 influences per vertex; weight = gaussian falloff from each bone's influence segment."""
    dists = []
    for j in joints:
        if j["tip"] is None:
            dists.append(np.full(len(pos), np.inf))
        else:
            dists.append(seg_dist(pos, j["pos"], j["tip"]))
    D = np.stack(dists, axis=1)
    sigma = np.array([j["sigma"] for j in joints])
    W = np.exp(-((D / sigma[None, :]) ** 2))
    W[:, 0] = 0.0  # ROOT never influences vertices directly
    idx = np.argsort(-W, axis=1)[:, :4]
    w = np.take_along_axis(W, idx, axis=1)
    s = w.sum(axis=1)
    empty = s < 1e-12
    if empty.any():
        nearest = np.argmin(D, axis=1)
        idx[empty, 0] = nearest[empty]
        w[empty, :] = 0.0
        w[empty, 0] = 1.0
        s = w.sum(axis=1)
    w = w / s[:, None]
    return idx.astype(np.uint16), w.astype(np.float32)


def write_skinned_glb(src, dst, joints, idx, w):
    gltf, binc = load_glb(src)
    prim = gltf["meshes"][0]["primitives"][0]
    mesh_node = next(i for i, n in enumerate(gltf["nodes"]) if n.get("mesh") == 0)
    n_verts = len(idx)
    n_joints = len(joints)
    name_to_idx = {j["name"]: i for i, j in enumerate(joints)}

    buf = bytearray(binc)

    def append(data):
        while len(buf) % 4:
            buf.append(0)
        offset = len(buf)
        buf.extend(data)
        return offset

    off_joints = append(idx.astype("<u2").tobytes())
    off_weights = append(w.astype("<f4").tobytes())
    ibm = np.zeros((n_joints, 16), dtype="<f4")
    for k, j in enumerate(joints):
        m = np.eye(4)
        m[:3, 3] = -j["pos"]
        ibm[k] = m.T.reshape(16)  # glTF matrices are column-major
    off_ibm = append(ibm.tobytes())
    while len(buf) % 4:
        buf.append(0)

    views, accessors = gltf["bufferViews"], gltf["accessors"]
    view_j = len(views)
    views.append({"buffer": 0, "byteOffset": off_joints, "byteLength": n_verts * 8})
    acc_j = len(accessors)
    accessors.append({"bufferView": view_j, "componentType": 5123, "count": n_verts, "type": "VEC4"})
    view_w = len(views)
    views.append({"buffer": 0, "byteOffset": off_weights, "byteLength": n_verts * 16})
    acc_w = len(accessors)
    accessors.append({"bufferView": view_w, "componentType": 5126, "count": n_verts, "type": "VEC4"})
    view_i = len(views)
    views.append({"buffer": 0, "byteOffset": off_ibm, "byteLength": n_joints * 64})
    acc_i = len(accessors)
    accessors.append({"bufferView": view_i, "componentType": 5126, "count": n_joints, "type": "MAT4"})
    prim["attributes"]["JOINTS_0"] = acc_j
    prim["attributes"]["WEIGHTS_0"] = acc_w

    nodes = gltf["nodes"]
    base = len(nodes)
    for j in joints:
        parent_pos = np.zeros(3) if j["parent"] is None else joints[name_to_idx[j["parent"]]]["pos"]
        local = j["pos"] - parent_pos
        nodes.append({"name": j["name"], "translation": [float(v) for v in local]})
    for k, j in enumerate(joints):
        if j["parent"] is None:
            continue
        nodes[base + name_to_idx[j["parent"]]].setdefault("children", []).append(base + k)
    gltf["skins"] = [{"joints": [base + k for k in range(n_joints)], "skeleton": base,
                      "inverseBindMatrices": acc_i}]
    nodes[mesh_node]["skin"] = 0
    gltf["scenes"][gltf.get("scene", 0)]["nodes"].append(base)
    gltf["buffers"][0]["byteLength"] = len(buf)

    json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    json_bytes += b" " * ((4 - len(json_bytes) % 4) % 4)
    total = 12 + 8 + len(json_bytes) + 8 + len(buf)
    with open(dst, "wb") as fh:
        fh.write(struct.pack("<4sII", b"glTF", 2, total))
        fh.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
        fh.write(json_bytes)
        fh.write(struct.pack("<II", len(buf), 0x004E4942))
        fh.write(bytes(buf))


def rot_x(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rot_y(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rot_z(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def forward_kinematics(joints, angles):
    """Skinning matrices and world joint positions for pose deltas (name -> (x, y, z) radians).

    Rotation order matches the Godot pose helper: Ry * Rx * Rz, applied at each joint origin.
    """
    index = {j["name"]: i for i, j in enumerate(joints)}
    world = [None] * len(joints)
    skin = [None] * len(joints)
    for i, j in enumerate(joints):
        parent = None if j["parent"] is None else index[j["parent"]]
        parent_pos = np.zeros(3) if parent is None else joints[parent]["pos"]
        local = np.eye(4)
        local[:3, 3] = j["pos"] - parent_pos
        ax, ay, az = angles.get(j["name"], (0.0, 0.0, 0.0))
        rot = np.eye(4)
        rot[:3, :3] = rot_y(ay) @ rot_x(ax) @ rot_z(az)
        local = local @ rot
        world[i] = local if parent is None else world[parent] @ local
        inv_bind = np.eye(4)
        inv_bind[:3, 3] = -j["pos"]
        skin[i] = world[i] @ inv_bind
    return skin, [m[:3, 3].copy() for m in world]


def skin_pose(pos, idx, w, skin_mats):
    mats = np.stack(skin_mats)
    homo = np.concatenate([pos, np.ones((len(pos), 1))], axis=1)
    out = np.zeros_like(pos)
    for k in range(4):
        mk = mats[idx[:, k].astype(np.int64)]
        out += w[:, k:k + 1] * np.einsum("nij,nj->ni", mk, homo)[:, :3]
    return out


def bone_pairs(joints):
    return [(j["parent"], j["name"]) for j in joints if j["parent"] is not None]


def verify_output(path, src_pos, joints):
    gltf, _binc = load_glb(path)
    out = read_mesh(path)
    assert np.allclose(out["pos"], src_pos), "geometry changed"
    prim = gltf["meshes"][0]["primitives"][0]
    assert gltf["accessors"][prim["attributes"]["JOINTS_0"]]["count"] == len(src_pos)
    assert gltf["accessors"][prim["attributes"]["WEIGHTS_0"]]["count"] == len(src_pos)
    assert len(gltf["skins"][0]["joints"]) == len(joints)


def build_one(label, src, out_glb, joints, angles_test, out_dir):
    mesh = read_mesh(src)
    pos = mesh["pos"]
    idx, w = compute_skin(pos, joints)
    assert np.allclose(w.sum(axis=1), 1.0, atol=1e-4), "weights not normalized"
    assert int(idx.max()) < len(joints)
    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    write_skinned_glb(src, out_glb, joints, idx, w)
    verify_output(out_glb, pos, joints)

    rest_pos = {j["name"]: j["pos"] for j in joints}
    save_sheet(mesh, os.path.join(out_dir, label + "_rest.png"), joints=rest_pos, bones=bone_pairs(joints))

    skin_mats, world_positions = forward_kinematics(joints, angles_test)
    posed = dict(mesh)
    posed["pos"] = skin_pose(pos, idx, w, skin_mats)
    posed_joints = {j["name"]: world_positions[i] for i, j in enumerate(joints)}
    save_sheet(posed, os.path.join(out_dir, label + "_test_pose.png"), joints=posed_joints,
               bones=bone_pairs(joints))
    shift = float(np.abs(posed["pos"] - pos).max())
    counts = np.bincount(idx.ravel(), minlength=len(joints))
    unused = [joints[i]["name"] for i in range(len(joints)) if counts[i] == 0 and joints[i]["parent"] is not None]
    print(f"[{label}] verts={len(pos)} joints={len(joints)} max_test_shift={shift:.3f} "
          f"joints_without_vertices={len(unused)}")
    print("   no vertex influence:", ", ".join(unused))


# Test poses (radians). Soldiers: forward swing = +Z, spine lean forward = -Z, finger curl = +X on right hand.
SOLDIER_TEST_POSE = {
    "Spine": (0.0, 0.0, -0.10),
    "Head": (0.0, 0.35, -0.12),
    "LeftUpperArm": (0.0, 0.0, 1.20), "LeftLowerArm": (0.0, 0.0, -0.50),
    "RightUpperArm": (0.0, 0.0, 1.20), "RightLowerArm": (0.0, 0.0, -0.50),
    "LeftUpperLeg": (0.0, 0.0, 0.45), "LeftLowerLeg": (0.0, 0.0, -0.85),
    "RightUpperLeg": (0.0, 0.0, -0.35), "RightLowerLeg": (0.0, 0.0, -0.05),
    "RightIndex_1": (0.9, 0.0, 0.0), "RightIndex_2": (0.8, 0.0, 0.0), "RightIndex_3": (0.6, 0.0, 0.0),
}
# Arms: fingers curl around +X
ARMS_TEST_POSE = {
    "RightHand": (0.0, 0.0, 0.25),
    "RightIndex_1": (0.9, 0.0, 0.0), "RightIndex_2": (0.9, 0.0, 0.0), "RightIndex_3": (0.9, 0.0, 0.0),
    "RightMiddle_1": (0.9, 0.0, 0.0), "RightMiddle_2": (0.9, 0.0, 0.0), "RightMiddle_3": (0.9, 0.0, 0.0),
    "LeftLowerArm": (0.0, 0.0, 0.2),
}


def main(argv):
    out_root, white_src, yellow_src, arms_src = argv[:4]
    out_dir = os.path.join(out_root, "docs", "rig_check")
    os.makedirs(out_dir, exist_ok=True)
    build_one("white_soldier", white_src,
              os.path.join(out_root, "assets", "characters", "white_soldier", "white_soldier_rigged.glb"),
              soldier_joints(), SOLDIER_TEST_POSE, out_dir)
    build_one("yellow_soldier", yellow_src,
              os.path.join(out_root, "assets", "characters", "yellow_soldier", "yellow_soldier_rigged.glb"),
              soldier_joints(), SOLDIER_TEST_POSE, out_dir)
    build_one("player_arms", arms_src,
              os.path.join(out_root, "assets", "player_arms", "player_arms_rigged.glb"),
              arms_joints(), ARMS_TEST_POSE, out_dir)


if __name__ == "__main__":
    main(sys.argv[1:])

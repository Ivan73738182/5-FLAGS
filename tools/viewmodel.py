#!/usr/bin/env python3
"""Align the first-person arms with the AK so the right hand holds the pistol grip.

Writes viewmodel.json (Godot units: 1 unit = 1 m) and a composite preview.
Arms: model is scaled 0.5 and turned 180 deg around Y so the hands point to -Z (forward).
AK: model is 1.0 long along Z (muzzle at -Z); scaled 0.87 so it is ~0.87 m long.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402
from glbkit import read_mesh, save_sheet  # noqa: E402

ARMS_SCALE = 0.5
AK_SCALE = 0.87
GRIP_TARGET = np.array([0.16, -0.24, -0.46])  # where the pistol grip sits in camera space


def centroid(points, mask, label):
    if not mask.any():
        raise SystemExit(f"{label}: empty region")
    c = points[mask].mean(axis=0)
    print(f"{label}: n={int(mask.sum())} centroid={np.round(c, 3).tolist()}")
    return c


def transform_arms(pos):
    # Ry(pi): (x, y, z) -> (-x, y, -z), then scale 0.5
    return pos * np.array([-ARMS_SCALE, ARMS_SCALE, -ARMS_SCALE])


def main(ak_path, arms_path, out_root):
    ak = read_mesh(ak_path)["pos"]
    arms = read_mesh(arms_path)["pos"]

    grip = centroid(ak, (ak[:, 1] < -0.04) & (ak[:, 2] > 0.05) & (ak[:, 2] < 0.25), "AK pistol grip")
    handguard = centroid(ak, (ak[:, 1] > 0.0) & (ak[:, 2] > -0.30) & (ak[:, 2] < -0.05), "AK handguard")
    hand_r = centroid(arms, (arms[:, 0] < -0.10) & (arms[:, 2] > 0.06), "arm model right hand")
    hand_l = centroid(arms, (arms[:, 0] > 0.05) & (arms[:, 2] > 0.15), "arm model left hand")

    ak_pos = GRIP_TARGET - AK_SCALE * grip
    # arm hand (model) -> camera space: scale, then turn 180 deg
    hand_r_cam = np.array([-hand_r[0], hand_r[1], -hand_r[2]]) * ARMS_SCALE
    arms_pos = GRIP_TARGET - hand_r_cam

    data = {
        "units": "meters (Godot units)",
        "ak": {"position": np.round(ak_pos, 4).tolist(), "rotation_y_deg": 0.0, "scale": AK_SCALE},
        "arms": {"position": np.round(arms_pos, 4).tolist(), "rotation_y_deg": 180.0, "scale": ARMS_SCALE},
        "grip_in_ak_model": np.round(grip, 4).tolist(),
        "handguard_in_ak_model": np.round(handguard, 4).tolist(),
        "right_hand_in_arms_model": np.round(hand_r, 4).tolist(),
        "left_hand_in_arms_model": np.round(hand_l, 4).tolist(),
    }
    out_json = os.path.join(out_root, "assets", "player_arms", "viewmodel.json")
    with open(out_json, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
    print("written", out_json)

    # composite front view in camera space (camera looks down -Z, nearer = larger z)
    ak_cam = ak * AK_SCALE + ak_pos
    arms_cam = transform_arms(arms) + arms_pos
    mesh_ak = read_mesh(ak_path)
    mesh_arms = read_mesh(arms_path)
    combined_pos = np.concatenate([ak_cam, arms_cam])
    combined_tris = np.concatenate([mesh_ak["tris"], mesh_arms["tris"] + len(ak_cam)])
    combined = {"pos": combined_pos, "uv": None, "tris": combined_tris, "tex": None}
    out_png = os.path.join(out_root, "docs", "rig_check", "viewmodel_front.png")
    save_sheet(combined, out_png, panel=(560, 640))
    print("preview", out_png)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])

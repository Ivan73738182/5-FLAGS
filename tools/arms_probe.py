#!/usr/bin/env python3
"""Probe the first-person arms model: split into two arms by x sign, fit an axis, print radius profile."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402
from glbkit import read_mesh  # noqa: E402


def probe(pos, label):
    c = pos.mean(axis=0)
    _u, _s, vt = np.linalg.svd(pos - c, full_matrices=False)
    axis = vt[0]
    if axis[2] < 0:
        axis = -axis
    t = (pos - c) @ axis
    perp = (pos - c) - np.outer(t, axis)
    r = np.linalg.norm(perp, axis=1)
    print(f"{label}: n={len(pos)} centroid={np.round(c, 3).tolist()} axis={np.round(axis, 3).tolist()}"
          f" t[{t.min():+.3f},{t.max():+.3f}]")
    lo = t.min()
    while lo < t.max():
        sel = (t >= lo) & (t < lo + 0.05)
        if sel.any():
            mid = c + (lo + 0.025) * axis
            print(f"   t[{lo:+.2f}] n={int(sel.sum()):5d} rmax={r[sel].max():.3f}"
                  f" rmean={r[sel].mean():.3f} centre={np.round(mid, 3).tolist()}")
        lo += 0.05


def main(path):
    mesh = read_mesh(path)
    pos = mesh["pos"]
    probe(pos[pos[:, 0] < 0], "arm x<0 (model RIGHT, appears on player's right after 180 deg yaw)")
    probe(pos[pos[:, 0] > 0], "arm x>0 (model LEFT)")


if __name__ == "__main__":
    main(sys.argv[1])

#!/usr/bin/env python3
"""Print height-band statistics and save front/side preview sheets for GLB models."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402
from glbkit import read_mesh, save_sheet  # noqa: E402


def band_rows(pos, step):
    rows = []
    lo, hi = float(pos[:, 1].min()), float(pos[:, 1].max())
    y = lo
    while y < hi - 1e-9:
        m = (pos[:, 1] >= y) & (pos[:, 1] < y + step)
        if m.any():
            p = pos[m]
            rows.append(
                f"y[{y:+.2f},{y + step:+.2f}) n={int(m.sum()):5d} "
                f"x[{p[:, 0].min():+.3f},{p[:, 0].max():+.3f}] "
                f"z[{p[:, 2].min():+.3f},{p[:, 2].max():+.3f}]"
            )
        y += step
    return rows


def main(paths):
    out_dir = os.path.join(HERE, "renders")
    os.makedirs(out_dir, exist_ok=True)
    for path in paths:
        mesh = read_mesh(path)
        pos = mesh["pos"]
        tag = os.path.basename(path)[:8]
        tex_size = None if mesh["tex"] is None else mesh["tex"].size
        print(f"= {tag} verts={len(pos)} tris={len(mesh['tris'])} tex={tex_size}")
        print("  mean", np.round(pos.mean(axis=0), 3).tolist(),
              "min", np.round(pos.min(axis=0), 3).tolist(),
              "max", np.round(pos.max(axis=0), 3).tolist())
        for row in band_rows(pos, 0.05):
            print("  ", row)
        save_sheet(mesh, os.path.join(out_dir, tag + ".png"))
    print("sheets in", out_dir)


if __name__ == "__main__":
    main(sys.argv[1:])

"""Checks the building heights, roofs and walls of a run's work dir.

  python audit_heights.py <work dir>

Reads footprints.bin, manifest.json and the roofs and walls mesh files, and
checks what the game's draw order relies on (style.py's module notes):
  - no gutted or collapsed building has a height;
  - every roof triangle is one building's, each building's roof is in one
    chunk, and a chunk's roof triangles are in order of level: the
    building's height plus the triangle's highest rise above the roof;
    no rise is over MAX_RISE_M, and no pitched roof face has one;
  - every building with a height has walls, in its roof's chunk, and no
    other building has any; every wall file is whole quads;
  - of two buildings whose roofs can overlap on screen (the higher one can
    lean over the lower: style.LEAN_VIEW_M, style.lean_of), the higher one
    is in the same chunk or a later one, in row then column order.
Prints the counts and ends with OK or FAILED (exit code 0 or 1).
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np
import shapely
from shapely.geometry import Polygon

import heights as hg
import style


def read_footprints(path):
    with open(path, "rb") as fh:
        n = struct.unpack("<i", fh.read(4))[0]
        outlines = []
        for _ in range(n):
            k = struct.unpack("<i", fh.read(4))[0]
            outlines.append(np.frombuffer(fh.read(k * 8), np.float32).reshape(k, 2))
        states = np.frombuffer(fh.read(n), np.uint8)
        fh.read(n)
        heights = np.frombuffer(fh.read(n * 4), np.float32)
        walls = np.frombuffer(fh.read(n), np.uint8)
    return outlines, states, heights, walls


## Nothing the roof kit stands on a roof is higher than this (m).
MAX_RISE_M = 6.0


def read_roof(path):
    """The building id and the highest rise above the roof (m) of each
    triangle of a roofs file, in draw order, whether every triangle is one
    building's, and whether its second channel is sound: on each triangle
    either stripe coordinates or rises."""
    with open(path, "rb") as fh:
        nv, ni, _ = struct.unpack("<iii", fh.read(12))
        fh.read(nv * 10)
        bid = np.frombuffer(fh.read(nv * 4), np.float32).astype(int)
        second = np.frombuffer(fh.read(nv * 4), np.float32)
        idx = np.frombuffer(fh.read(ni * 4), np.uint32).reshape(-1, 3)
    tid = bid[idx[:, 0]]
    s = second[idx]
    striped = s >= style.STRIPE_BASE / 2
    sound = bool(np.all(striped.all(1) | (s <= 0).all(1)) and np.all(s >= -MAX_RISE_M))
    rise = np.maximum(-s, 0.0).max(1)
    return tid, rise, bool(np.all(bid[idx[:, 1]] == tid) and np.all(bid[idx[:, 2]] == tid)), sound


def read_walls(path):
    """The building id per vertex of a walls file, and whether the file is
    whole quads with the bay coordinates of style.py's format."""
    with open(path, "rb") as fh:
        nv, ni, flag = struct.unpack("<iii", fh.read(12))
        fh.read(nv * 10)
        bid = np.frombuffer(fh.read(nv * 4), np.float32).astype(int)
        bay = np.frombuffer(fh.read(nv * 4), np.float32)
        fh.read(nv * 2)
        idx = np.frombuffer(fh.read(ni * 4), np.uint32)
        rest = fh.read()
    q = bay.reshape(-1, 4) if nv % 4 == 0 else np.zeros((1, 4))
    top = style.WALL_TOP_FLAG
    whole = (flag == 3 and nv % 4 == 0 and ni == nv // 4 * 6 and rest == b"" and int(idx.max()) == nv - 1
             and bool(np.all(q[:, 0] == 0) and np.all(q[:, 1] >= 1) and np.all(q[:, 2] == q[:, 1] + top)
                      and np.all(q[:, 3] == top)))
    return bid, whole


def audit(work):
    manifest = json.load(open(os.path.join(work, "manifest.json"), encoding="utf-8"))
    outlines, states, heights, walls = read_footprints(os.path.join(work, "footprints.bin"))
    n = len(outlines)
    problems = []
    up = heights > 0
    print(f"buildings {n}, with a height {int(up.sum())}, highest {float(heights.max()) if n else 0:.1f} m")
    print("wall styles:", {hg.STYLE_NAMES[k]: int(c) for k, c in enumerate(np.bincount(walls[up], minlength=7)) if c})
    if np.any(heights[states >= hg.GUTTED] > 0):
        problems.append("a gutted or collapsed building has a height")

    place = lambda name: tuple(int(v) for v in name.rsplit("_", 2)[1:])
    order = lambda name: place(name)[0] * 100000 + place(name)[1]
    roof_at = np.full(n, -1)
    out_of_order = triangles = raised = 0
    for name in manifest:
        if not name.startswith("roofs_"):
            continue
        tid, rise, whole, sound = read_roof(os.path.join(work, name + ".bin"))
        if not whole:
            problems.append(f"{name}: a triangle is shared by two buildings")
        if not sound:
            problems.append(f"{name}: a triangle mixes stripes and rises, or rises over {MAX_RISE_M} m")
        level = np.where(tid >= 0, heights[np.maximum(tid, 0)], 0.0)
        level = level + np.where(level > 0, rise, 0.0)
        out_of_order += int((np.diff(level) < 0).sum())
        triangles += len(tid)
        raised += int((rise > 0).sum())
        ids = np.unique(tid[tid >= 0])
        if np.any(roof_at[ids] >= 0):
            problems.append(f"{name}: a building's roof is in two chunks")
        roof_at[ids] = order(name)
    print(f"roof triangles {triangles} ({raised} above their roof), out of height order {out_of_order}")
    if out_of_order:
        problems.append("roof triangles out of height order")

    wall_at = np.full(n, -1)
    quads = 0
    for name in manifest:
        if not name.startswith("walls_"):
            continue
        bid, whole = read_walls(os.path.join(work, name + ".bin"))
        if not whole:
            problems.append(f"{name}: not whole quads")
        ids = np.unique(bid)
        if np.any(wall_at[ids] >= 0):
            problems.append(f"{name}: a building's walls are in two chunks")
        wall_at[ids] = order(name)
        quads += len(bid) // 4
    print(f"wall quads {quads}, buildings with walls {int((wall_at >= 0).sum())}")
    if not np.array_equal(wall_at >= 0, up):
        problems.append("the buildings with walls are not the buildings with a height")
    both = (roof_at >= 0) & (wall_at >= 0)
    if np.any(roof_at[both] != wall_at[both]):
        problems.append("a building's walls and roof are in different chunks")

    lean = style.lean_of(heights)
    geoms = np.array([Polygon(p / style.PX) for p in outlines], dtype=object)
    tall = np.nonzero(lean > 0)[0]
    wrong = pairs = 0
    if len(tall):
        hi, lo = shapely.STRtree(geoms).query(geoms[tall], predicate="dwithin", distance=style.LEAN_VIEW_M * lean[tall])
        hi = tall[hi]
        keep = lean[lo] < lean[hi]
        hi, lo = hi[keep], lo[keep]
        keep = shapely.distance(geoms[hi], geoms[lo]) <= style.LEAN_VIEW_M * (lean[hi] - lean[lo])
        hi, lo = hi[keep], lo[keep]
        at = np.where(roof_at >= 0, roof_at, wall_at)
        known = (at[hi] >= 0) & (at[lo] >= 0)
        pairs = int(known.sum())
        wrong = int((at[hi][known] < at[lo][known]).sum())
    print(f"pairs of buildings whose roofs can overlap {pairs}, drawn in the wrong order {wrong}")
    if wrong:
        problems.append("a higher roof is drawn before a lower one it can lean over")
    for p in problems:
        print("PROBLEM:", p)
    print("FAILED" if problems else "OK")
    return not problems


if __name__ == "__main__":
    sys.exit(0 if audit(sys.argv[1]) else 1)

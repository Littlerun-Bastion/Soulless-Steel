"""Picks starting places for the master map's gameplay markers, in map-frame
metres. Only used when helwan_master.tscn is first written; move them by
hand afterwards.

Every marker is inside the play area (the map less its border band, see
frame.PLAY_HALF_M), at least PLAY_INSET_M inside the play area's edge.

  exits   one per edge: an area across the widest main road that crosses
          that edge of the play area (the one nearest the edge's middle
          when several are as wide), EXIT_DEPTH_M deep with its outer side
          on the edge and wide enough for the road and EXIT_MARGIN_M on
          each side. An edge no main road crosses gets the main-road point
          nearest it, no closer than PLAY_INSET_M, with a square area.
          Returned as (x, y, width, height).
  starts  nine points on main roads, spread out (farthest-point sampling),
          the first nearest the map centre (the player spawn)
  spawns  eight points round the map at SPAWN_RING of the play area's
          half-width, moved to the nearest open ground
  cysts   four points on open ground at least CYST_FROM_NPC_M from every NPC
          start and CYST_FROM_PLAYER_M from the player start
"""
import numpy as np
from shapely.geometry import LineString, Point
from shapely.ops import unary_union

from frame import PLAY_HALF_M

PLAY_INSET_M = 150.0
SPAWN_RING = 0.75
CYST_FROM_NPC_M = 150.0
CYST_FROM_PLAYER_M = 325.0
EXIT_DEPTH_M = 22.0
EXIT_MARGIN_M = 8.0
EXIT_SQUARE_M = 20.0


def _road_points(roads, min_width):
    pts = []
    for _, _, w, _, kind, line in roads:
        if line is None or kind.startswith("rail:") or w < min_width:
            continue
        for d in np.arange(0, line.length, 10.0):
            p = line.interpolate(d)
            pts.append((p.x, p.y))
    return np.asarray(pts)


def _open_points(half_m, blocked, rng, n=6000):
    pts = rng.uniform(-half_m, half_m, (n, 2))
    keep = [not blocked.contains(Point(x, y)) for x, y in pts]
    return pts[np.asarray(keep)]


def _edge_exit(roads, axis, sign):
    """The exit area on one edge of the play area (axis 0: an east or west
    edge, 1: a north or south one; sign: which side), or None when no main
    road crosses it."""
    lim = PLAY_HALF_M
    at = sign * lim
    edge = LineString([(at, -lim), (at, lim)] if axis == 0 else [(-lim, at), (lim, at)])
    best = None
    for _, _, w, _, kind, line in roads:
        if line is None or kind.startswith("rail:") or w < 8.0:
            continue
        hit = line.intersection(edge)
        for p in getattr(hit, "geoms", [hit]):
            if p.is_empty or p.geom_type != "Point":
                continue
            d = line.project(p)
            a, b = line.interpolate(max(d - 10.0, 0.0)), line.interpolate(min(d + 10.0, line.length))
            run = np.hypot(b.x - a.x, b.y - a.y)
            # How squarely the road meets the edge: 1 straight across.
            across = abs((b.x - a.x) if axis == 0 else (b.y - a.y)) / max(run, 1e-6)
            along = p.y if axis == 0 else p.x
            key = (w, -abs(along))
            if best is None or key > best[0]:
                best = (key, along, w / max(across, 0.35) + 2 * EXIT_MARGIN_M)
    if best is None:
        return None
    _, along, span = best
    inner = sign * (lim - EXIT_DEPTH_M / 2)
    return (inner, along, EXIT_DEPTH_M, span) if axis == 0 else (along, inner, span, EXIT_DEPTH_M)


def pick(roads, buildings, water, seed=3):
    rng = np.random.default_rng(seed)
    lim = PLAY_HALF_M - PLAY_INSET_M
    main = _road_points(roads, 8.0)
    if len(main) < 20:
        main = _road_points(roads, 4.0)
    main = main[np.all(np.abs(main) <= lim, axis=1)]

    exits = []
    for axis, sign in ((1, -1), (0, 1), (1, 1), (0, -1)):
        area = _edge_exit(roads, axis, sign)
        if area is None:
            x, y = main[int(np.argmax(main[:, axis] * sign))]
            area = (float(x), float(y), EXIT_SQUARE_M, EXIT_SQUARE_M)
        exits.append(area)

    starts = [tuple(main[int(np.argmin(np.hypot(main[:, 0], main[:, 1])))])]
    dist = np.hypot(main[:, 0] - starts[0][0], main[:, 1] - starts[0][1])
    while len(starts) < 9:
        i = int(np.argmax(dist))
        starts.append(tuple(main[i]))
        dist = np.minimum(dist, np.hypot(main[:, 0] - main[i, 0], main[:, 1] - main[i, 1]))

    blocked = unary_union([b for b in buildings] + [water]).buffer(6.0)
    open_pts = _open_points(lim, blocked, rng)
    spawns = []
    for a in np.linspace(0, 2 * np.pi, 8, endpoint=False):
        target = np.array([np.cos(a), np.sin(a)]) * PLAY_HALF_M * SPAWN_RING
        i = int(np.argmin(np.hypot(*(open_pts - target).T)))
        spawns.append(tuple(open_pts[i]))

    s = np.asarray(starts)
    d_npc = np.min(np.hypot(open_pts[:, None, 0] - s[None, 1:, 0], open_pts[:, None, 1] - s[None, 1:, 1]), axis=1)
    d_player = np.hypot(open_pts[:, 0] - s[0, 0], open_pts[:, 1] - s[0, 1])
    ok = open_pts[(d_npc >= CYST_FROM_NPC_M) & (d_player >= CYST_FROM_PLAYER_M)]
    cysts = []
    if len(ok):
        cysts.append(tuple(ok[rng.integers(len(ok))]))
        dist = np.hypot(ok[:, 0] - cysts[0][0], ok[:, 1] - cysts[0][1])
        while len(cysts) < min(4, len(ok)):
            i = int(np.argmax(dist))
            cysts.append(tuple(ok[i]))
            dist = np.minimum(dist, np.hypot(ok[:, 0] - ok[i, 0], ok[:, 1] - ok[i, 1]))
    return exits, starts, spawns, cysts

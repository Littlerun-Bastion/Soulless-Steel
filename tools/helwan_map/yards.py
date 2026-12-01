"""Working yards for hand-laid lots (layout.json's "yards"): what stands in an
industrial yard between its buildings, from the kit the other modules use.

Each yard is an outline and a kind:
  works       a tower crane, a mobile crane, parked trucks and loose
              containers, yard equipment (generators, transformers, cable
              drums, drums, cabinets, pumps) and clutter along its edges,
              floodlight masts at its corners. With a "bay" ({"at": [x, y],
              "ang": degrees}) the crane stands over an improvised hangar
              bay there: a painted pad under its jib and hook, walled in on
              three sides by container stacks, with a scaffold along one
              side, a tarp workshop along the other, generators and their
              cables, lights on the pad, and a lane in from the open side
              ("ang" is the way the open side faces). The bay is a named
              place, "Hangar".
  containers  rows of container stacks, two by two with lanes between, a
              gantry crane astride one pair of rows, container trucks in a
              lane, floodlights
  tanks       a walled bund with storage tanks, a pump set and valves at its
              side and a pipe out to the yard's edge, a floodlight

Everything is placed on the yard's free ground: the outline less its
buildings and roads (grown by CLEAR_M) and less the "keep_clear" circles of
layout.json (doors, places a mecha arrives). Stacks, tanks and crane bases
are ground obstacles (ObstacleField: a mecha goes round them; shots and
sight pass over). Cranes, stacks, tanks and masts are drawn in the talls.
The props are set pieces: PropSpawner.kept_share never thins them.

Placement is seeded per yard, so a run gives the same yards every time.
"""
import numpy as np
from shapely import affinity
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union

import civickit as ck
import construction
import equipment
import obstacles
import props
import railkit as rk
import railyard
import sitekit as sk

CLEAR_M = 3.0
## Container rows: the gap between the two rows of a pair, the lane between
## pairs, the gap between stacks along a row, and the margin to the yard's
## edge.
ROW_GAP_M = 0.8
LANE_M = 13.0
STACK_GAP_M = 0.7
YARD_MARGIN_M = 5.0
CONTAINER_LENGTHS_M = (12.19, 6.06)
WORKS_CLUTTER = ("drums", "pallets", "reel", "cylinders", "cabinet", "skid", "crates", "sacks", "tarp", "genset",
                 "tyre_stack", "engine", "jerrycans", "sleepers")
WORKS_EQUIPMENT = ("diesel_generator", "transformer", "cable_drum", "oil_drums", "control_cabinet", "industrial_pump")
TRUCKS = (("truck", "dump_truck"), ("truck", "tanker"), ("truck", "container_truck"), ("container", "container_20ft_a"),
          ("container", "container_40ft"), ("container", "container_20ft_b"))
TANK_V = 0.3


def _sprite(kind, name):
    """Index and (length, width) of a vehicle sprite by name, or (-1, None)."""
    for v, e in enumerate(props.CATALOGUE.get(kind, [])):
        if e["file"] == f"vehicle_{name}.png":
            return v, (e["length_m"], e["width_m"])
    return -1, None


class Yard:
    """One yard being filled: its free ground, a frame along its long side,
    and what has been put down so far."""

    def __init__(self, site, poly, blocked, seed):
        self.site = site
        self.poly = poly
        self.free = poly.difference(blocked).buffer(0)
        self.rng = np.random.default_rng(seed)
        self.used = []
        self.draws = []
        # ((x, y), radians) of the yard's hangar bay, or None.
        self.bay = None
        rr = np.asarray(poly.minimum_rotated_rectangle.exterior.coords)
        e1, e2 = rr[1] - rr[0], rr[2] - rr[1]
        if np.hypot(*e2) > np.hypot(*e1):
            rr = np.roll(rr[:-1], -1, axis=0)
            e1, e2 = rr[1] - rr[0], rr[2] - rr[1]
        self.F = sk.LFrame(rr[0], e1, e2)
        self.length, self.width = float(np.hypot(*e1)), float(np.hypot(*e2))

    def fits(self, geom, gap=0.4):
        if not self.free.contains(geom):
            return False
        g = geom.buffer(gap)
        return not any(g.intersects(u) for u in self.used)

    def take(self, geom):
        self.used.append(geom)

    def edge_points(self, n, inset=(2.5, 7.0)):
        """Up to n free points a little way in from the yard's outline."""
        ring = self.free.exterior if self.free.geom_type == "Polygon" else self.poly.exterior
        out = []
        for _ in range(n * 6):
            if len(out) >= n:
                break
            p = ring.interpolate(self.rng.uniform(0, ring.length))
            c = self.poly.centroid
            d = np.array([c.x - p.x, c.y - p.y])
            d = d / max(np.hypot(*d), 1e-6)
            q = np.array([p.x, p.y]) + d * self.rng.uniform(*inset)
            if self.free.contains(Point(*q)):
                out.append((float(q[0]), float(q[1])))
        return out

    def corners(self, inset=4.0):
        """The yard's corner points, moved in towards its middle."""
        c = self.poly.centroid
        hull = self.poly.simplify(4.0)
        out = []
        for x, y in list(hull.exterior.coords)[:-1]:
            d = np.array([c.x - x, c.y - y])
            d = d / max(np.hypot(*d), 1e-6)
            q = (x + d[0] * inset, y + d[1] * inset)
            if self.free.contains(Point(*q)):
                out.append((q, float(np.arctan2(d[1], d[0]))))
        return out

    def floodlights(self, stats):
        for (x, y), a in self.corners():
            spot = Point(x, y).buffer(1.2)
            if not self.fits(spot):
                continue
            self.take(spot)
            self.draws.append(lambda L, x=x, y=y, a=a: railyard.floodlight(L, x, y, a))
            stats["floodlights"] += 1

    def clutter(self, names, n, stats):
        for x, y in self.edge_points(n):
            name = names[int(self.rng.integers(len(names)))]
            if not self.fits(Point(x, y).buffer(1.3), gap=0.1):
                continue
            if sk.clutter(self.site, name, x, y, float(self.rng.uniform(0, 2 * np.pi))):
                self.take(Point(x, y).buffer(1.0))
                stats["clutter"] += 1

    def vehicle(self, kind, name, x, y, ang, stats):
        v, size = _sprite(kind, name)
        if v < 0:
            return False
        rect = rk.rect_at(x, y, ang, size[0] + 0.6, size[1] + 0.6)
        if not self.fits(rect):
            return False
        if not self.site.props.add(kind, x, y, ang, size, v):
            return False
        self.take(rect)
        stats["vehicles"] += 1
        return True


def works(Y, stats):
    rng = Y.rng
    inner = Y.free.buffer(-9.0)
    if Y.bay is not None and bay(Y, stats):
        pass
    elif not inner.is_empty:
        p = inner.representative_point()
        base = box(p.x - 3.4, p.y - 3.4, p.x + 3.4, p.y + 3.4)
        if Y.fits(base):
            Y.take(base.buffer(2.5))
            Y.site.obstacles.add(obstacles.PIPE, box(p.x - 1.2, p.y - 1.2, p.x + 1.2, p.y + 1.2))
            crane = {"x": p.x, "y": p.y, "h": float(rng.uniform(30.0, 38.0)), "jib": float(rng.uniform(26.0, 34.0)),
                     "counter": float(rng.uniform(9.0, 12.0)), "ang": float(rng.uniform(0, 2 * np.pi)),
                     "hook": float(rng.uniform(0.4, 0.8)), "hook_h": float(rng.uniform(8.0, 16.0)),
                     "seed": int(rng.integers(1 << 30))}
            Y.draws.append(lambda L, c=crane: construction.draw_crane(L, c, Y.site.salvage))
            stats["tower_cranes"] += 1
    F = Y.F
    for _ in range(12):
        u, w = rng.uniform(8, max(Y.length - 8, 9)), rng.uniform(5, max(Y.width - 5, 6))
        x, y = F.pt(u, w)
        ang = F.ang + (np.pi if rng.random() < 0.5 else 0.0)
        pad = rk.rect_at(x, y, ang, 12.5, 6.5)
        if Y.fits(pad):
            Y.take(pad)
            Y.site.obstacles.add(obstacles.PIPE, rk.rect_at(x, y, ang, 11.0, 2.7))
            mobile = {"x": x, "y": y, "ang": float(np.degrees(ang)), "boom": float(rng.uniform(16.0, 24.0)),
                      "reach": float(rng.uniform(9.0, 14.0)), "turn": float(rng.uniform(-1.2, 1.2))}
            Y.draws.append(lambda L, m=mobile: construction.draw_mobile_crane(L, m))
            stats["mobile_cranes"] += 1
            break
    parked = 0
    for _ in range(40):
        if parked >= 6:
            break
        kind, name = TRUCKS[int(rng.integers(len(TRUCKS)))]
        u, w = rng.uniform(6, max(Y.length - 6, 7)), rng.uniform(4, max(Y.width - 4, 5))
        x, y = F.pt(u, w)
        ang = F.ang + rng.choice([0.0, np.pi / 2, np.pi, -np.pi / 2]) + rng.uniform(-0.08, 0.08)
        if Y.vehicle(kind, name, x, y, float(ang), stats):
            parked += 1
    for x, y in Y.edge_points(8, inset=(3.0, 6.0)):
        kind = WORKS_EQUIPMENT[int(rng.integers(len(WORKS_EQUIPMENT)))]
        ang = F.ang + rng.choice([0.0, np.pi / 2])
        foot = equipment.footprint(kind, x, y, ang)
        if Y.fits(foot):
            Y.take(foot)
            seed = int(rng.integers(1 << 30))
            Y.draws.append(lambda L, kind=kind, x=x, y=y, ang=ang, seed=seed:
                           equipment.place(L, kind, x, y, ang, np.random.default_rng(seed)))
            stats["equipment"] += 1
    Y.floodlights(stats)
    Y.clutter(WORKS_CLUTTER, 46, stats)


def containers(Y, stats):
    rng = Y.rng
    F = Y.F
    pair = 2 * rk.CONTAINER_W_M + ROW_GAP_M
    rows = []
    w = YARD_MARGIN_M
    while w + pair <= Y.width - YARD_MARGIN_M:
        rows.append(w)
        w += pair + LANE_M
    crane_row = rows[len(rows) // 2] if rows else None
    for w0 in rows:
        for k in range(2):
            wc = w0 + rk.CONTAINER_W_M / 2 + k * (rk.CONTAINER_W_M + ROW_GAP_M)
            u = YARD_MARGIN_M
            while u < Y.length - YARD_MARGIN_M:
                length = CONTAINER_LENGTHS_M[0 if rng.random() < 0.7 else 1]
                if rng.random() < 0.18:
                    u += length + STACK_GAP_M
                    continue
                x, y = F.pt(u + length / 2, wc)
                foot = rk.rect_at(x, y, F.ang, length, rk.CONTAINER_W_M)
                if Y.fits(foot, gap=0.2):
                    Y.take(foot)
                    levels = int(rng.choice([1, 2, 2, 3]))
                    seed = int(rng.integers(1 << 30))
                    Y.site.obstacles.add(obstacles.PIPE, foot)
                    Y.draws.append(lambda L, x=x, y=y, length=length, levels=levels, seed=seed:
                                   rk.container_stack(L, x, y, F.ang, length, levels, np.random.default_rng(seed)))
                    stats["stacks"] += 1
                u += length + STACK_GAP_M
    if crane_row is not None:
        u = Y.length * float(rng.uniform(0.35, 0.65))
        wc = crane_row + pair / 2
        seed = int(rng.integers(1 << 30))
        Y.draws.append(lambda L, u=u, wc=wc, seed=seed:
                       railyard.gantry_crane(L, F, u, wc, np.random.default_rng(seed), span=pair + 6.0))
        stats["gantry_cranes"] += 1
    for w0 in rows[:-1]:
        lane = w0 + pair + LANE_M / 2
        for _ in range(8):
            x, y = F.pt(rng.uniform(12, max(Y.length - 12, 13)), lane + rng.uniform(-2.0, 2.0))
            if Y.vehicle("truck", "container_truck", x, y, F.ang + (np.pi if rng.random() < 0.5 else 0.0), stats):
                break
    Y.floodlights(stats)
    Y.clutter(("pallets", "crates", "drums", "reel", "tyre_stack", "cabinet"), 14, stats)


def tanks(Y, stats):
    rng = Y.rng
    F = Y.F
    m = YARD_MARGIN_M
    bund = F.rect(m, m, Y.length - m, Y.width - m)
    if not Y.free.contains(bund):
        bund = Y.free.buffer(-m).intersection(bund)
        if bund.is_empty or bund.geom_type != "Polygon":
            return
    Y.take(bund.exterior.buffer(0.8))
    gate = bund.exterior.interpolate(0.5 * F.rect(m, m, Y.length - m, m + 1).length)
    Y.draws.append(lambda L: ck.compound_wall(L, bund.exterior, v=0.27, width=0.7, gates=[gate], gap=12.0))
    r0 = float(np.clip((Y.width - 2 * m) / 2 - 4.0, 4.5, 7.5))
    pitch = 2 * r0 + 5.0
    drawn = []
    u = m + r0 + 3.0
    while u + r0 + 3.0 <= Y.length - m:
        for wc in np.arange(m + r0 + 3.0, Y.width - m - r0 - 2.9, pitch):
            x, y = F.pt(u, float(wc))
            r = r0 * float(rng.uniform(0.75, 1.0))
            foot = Point(x, y).buffer(r, quad_segs=6)
            if not bund.contains(foot) or not Y.fits(foot):
                continue
            Y.take(foot)
            Y.site.obstacles.add(obstacles.PIPE, foot)
            drawn.append((x, y, r, float(rng.uniform(9.0, 14.0))))
            stats["tanks"] += 1
        u += pitch

    def draw(L):
        for x, y, r, h in drawn:
            foot = Point(x, y).buffer(r, quad_segs=6)
            L.fill("interiors", affinity.translate(foot, 0.8, 0.8), 0.0, 0.45)
            L.fill("interiors", foot, 0.1)
            L.tall_prism(foot, 0.0, h, TANK_V * 0.6, TANK_V)
            L.tall_span((x - r * 0.7, y), (x + r * 0.7, y), 0.12, h, h, TANK_V * 1.3)
            ring = Point(x, y).buffer(r * 0.96, quad_segs=6).exterior.coords
            for p, q in zip(ring[:-1], ring[1:]):
                L.tall_span(p, q, 0.1, h, h, min(TANK_V * 1.45, 0.5))
            L.tall_span((x + r, y), (x + r + 0.9, y + 2.2), 0.5, 0.0, h, TANK_V * 0.8)
        if drawn:
            xs = sorted(drawn)
            for (x0, y0, _, _), (x1, y1, _, _) in zip(xs[:-1], xs[1:]):
                L.line("groundlines", LineString([(x0, y0), (x1, y1)]), 0.35, 0.34)
            x0, y0 = xs[0][0], xs[0][1]
            out = F.pt(0.5, F.to_local(x0, y0)[1])
            L.line("groundlines", LineString([(x0, y0), out]), 0.35, 0.34)

    Y.draws.append(draw)
    for kind, (u, w) in (("industrial_pump", (m + 2.5, Y.width - m - 2.5)), ("valve_assembly", (m + 6.5, Y.width - m - 2.5)),
                         ("control_cabinet", (m + 10.5, Y.width - m - 2.2))):
        x, y = F.pt(u, w)
        foot = equipment.footprint(kind, x, y, F.ang)
        if Y.fits(foot):
            Y.take(foot)
            seed = int(rng.integers(1 << 30))
            Y.draws.append(lambda L, kind=kind, x=x, y=y, seed=seed:
                           equipment.place(L, kind, x, y, F.ang, np.random.default_rng(seed)))
            stats["equipment"] += 1
    Y.floodlights(stats)



# ------------------------------------------------------------- hangar bay

## The improvised hangar bay of a works yard (a yard's "bay": {"at", "ang"}):
## a pad a mecha stands on to be worked on, under the jib of the yard's tower
## crane. Distances are metres in the pad's frame: u along "ang" (the open
## side, where the mecha walks in), n across it.
BAY_PAD_M = 16.0
BAY_CRANE_U = -17.0
BAY_JIB_M = 30.0
BAY_CRANE_H = 34.0
## Container stacks walling the bay in: (u, n, turned a quarter, length, levels).
BAY_WALLS = ((-4.0, -15.0, False, 12.19, 2), (9.0, -15.0, False, 12.19, 2), (-13.6, -15.0, False, 6.06, 1),
             (-6.0, 16.0, False, 12.19, 2), (6.8, 16.0, False, 12.19, 1), (-24.5, -8.5, True, 6.06, 1),
             (-24.5, 7.5, True, 12.19, 2))
## The scaffold along the pad's far side: its box (u0, n0, u1, n1) and height.
BAY_SCAFFOLD = (-7.0, -12.0, 7.0, -9.6)
BAY_SCAFFOLD_H = 9.0
## The tarp workshop along its near side: the sheet's box, its height at the
## poles and at the container wall behind it.
BAY_TARP = (0.5, 9.6, 12.5, 14.4)
BAY_TARP_H = (3.6, 5.3)
BAY_LIGHTS = ((13.0, -10.5), (13.0, 10.8), (-10.5, -8.4), (-10.5, 8.6))
BAY_EQUIPMENT = (("diesel_generator", -15.0, 10.0, 0.0), ("diesel_generator", -15.0, 13.0, 0.0),
                 ("transformer", -20.0, 12.0, 0.0), ("cable_drum", -11.2, 12.4, 1.2), ("oil_drums", -19.5, 4.5, 0.0),
                 ("control_cabinet", -9.6, 0.0, np.pi / 2), ("industrial_pump", -12.5, -9.0, 0.4))
BAY_CLUTTER = (("cylinders", -9.6, -6.0), ("cylinders", -9.7, -4.3), ("cabinet", -9.7, 3.4), ("cabinet", -9.7, 5.2),
               ("jerrycans", -9.5, -2.0), ("genset", -12.6, -4.6), ("drums", -13.0, 5.6), ("reel", -11.0, -12.0),
               ("drums", 9.6, -8.9), ("pallets", 14.8, -7.4), ("tarp", 15.4, -10.4), ("tyre_stack", 13.6, 7.6),
               ("pallets", 2.2, 11.2), ("crates", 4.6, 12.4), ("engine", 7.2, 11.0), ("crates", 9.4, 12.2),
               ("skid", 11.4, 12.9), ("cylinders", 1.4, 13.2), ("sacks", 6.4, 13.4), ("sleepers", 17.0, 13.6),
               ("crates", -3.4, -8.9), ("engine", 3.6, -8.8), ("tyres", 16.0, 9.6), ("jerrycans", 11.6, 8.9))
BAY_PAD_V = 0.17
BAY_PAINT_V = 0.4
BAY_CABLE_V = 0.03
BAY_STEEL_V = 0.33
BAY_TARP_V = 0.2


def bay(Y, stats):
    """Builds the yard's hangar bay: reserves its ground, registers what
    blocks a mecha, places its props and queues its drawing."""
    (x0, y0), ang = Y.bay
    F = sk.LFrame((x0, y0), (np.cos(ang), np.sin(ang)))
    half = BAY_PAD_M / 2
    pad = F.rect(-half, -half, half, half)
    if not Y.poly.contains(pad):
        return False
    rng = Y.rng
    Y.take(F.rect(-31.0, -18.0, 18.0, 19.0))
    Y.take(F.rect(half, -6.5, 36.0, 6.5))
    Y.site.add_landmark("Hangar", "facility", pad.buffer(10.0))

    bx, by = F.pt(BAY_CRANE_U, 0.0)
    Y.site.obstacles.add(obstacles.PIPE, F.rect(BAY_CRANE_U - 1.3, -1.3, BAY_CRANE_U + 1.3, 1.3))
    crane = {"x": bx, "y": by, "h": BAY_CRANE_H, "jib": BAY_JIB_M, "counter": 10.0, "ang": ang,
             "hook": (-BAY_CRANE_U - 4.0) / (BAY_JIB_M - 6.0), "hook_h": 15.0, "seed": int(rng.integers(1 << 30))}
    stats["tower_cranes"] += 1

    walls = []
    for u, n, turned, length, levels in BAY_WALLS:
        x, y = F.pt(u, n)
        a = ang + (np.pi / 2 if turned else 0.0)
        Y.site.obstacles.add(obstacles.PIPE, rk.rect_at(x, y, a, length, rk.CONTAINER_W_M))
        walls.append((x, y, a, length, levels, int(rng.integers(1 << 30))))
        stats["stacks"] += 1
    s0, t0, s1, t1 = BAY_SCAFFOLD
    for u in (s0, (s0 + s1) / 2, s1):
        for n in (t0, t1):
            Y.site.obstacles.add(obstacles.PIPE, Point(*F.pt(u, n)).buffer(0.35, quad_segs=1))

    for name, u, n in BAY_CLUTTER:
        x, y = F.pt(u, n)
        if sk.clutter(Y.site, name, x, y, float(ang + rng.uniform(-0.5, 0.5)), clear=0.05):
            stats["clutter"] += 1
    v, size = _sprite("truck", "container_truck")
    if v >= 0:
        x, y = F.pt(24.0, 13.5)
        if Y.site.props.add("truck", x, y, ang + np.pi, size, v):
            stats["vehicles"] += 1
    equip = [(kind, *F.pt(u, n), ang + turn, int(rng.integers(1 << 30))) for kind, u, n, turn in BAY_EQUIPMENT]
    stats["equipment"] += len(equip)
    stats["floodlights"] += len(BAY_LIGHTS)
    stats["bays"] += 1

    def draw(L):
        # The pad: a slab with a painted border, hazard strokes along it, a
        # cross at its middle and a dashed lane in from the open side.
        L.fill("interiors", F.rect(-half - 0.7, -half - 0.7, half + 0.7, half + 0.7), 0.0, 0.4)
        L.fill("interiors", pad, BAY_PAD_V)
        L.line("interiors", pad.exterior, 0.25, BAY_PAINT_V)
        for t in np.arange(-half + 0.8, half - 0.2, 1.6):
            for side in (-1, 1):
                L.line("interiors", F.line([(t, side * (half - 0.3)), (t + 0.8, side * (half - 1.3))]), 0.22, BAY_PAINT_V, 0.8)
                L.line("interiors", F.line([(side * (half - 0.3), t), (side * (half - 1.3), t + 0.8)]), 0.22, BAY_PAINT_V, 0.8)
        L.line("interiors", F.line([(-1.8, 0.0), (1.8, 0.0)]), 0.2, BAY_PAINT_V, 0.7)
        L.line("interiors", F.line([(0.0, -1.8), (0.0, 1.8)]), 0.2, BAY_PAINT_V, 0.7)
        for n in (-5.0, 5.0):
            for u in np.arange(half + 1.0, 34.0, 4.0):
                L.line("interiors", F.line([(u, n), (u + 2.2, n)]), 0.2, BAY_PAINT_V, 0.6)

        # Cables on the ground, from the generators to the pad, the scaffold,
        # the workshop and each light.
        source = (-13.0, 10.0)
        for end in ((-half, 5.0), (s0, t1), (BAY_TARP[0], BAY_TARP[1])) + BAY_LIGHTS:
            mid = ((source[0] + end[0]) / 2 + 1.5, (source[1] + end[1]) / 2 + 1.0)
            L.line("groundlines", F.line([source, (source[0], mid[1]), mid, end]), 0.14, BAY_CABLE_V)

        for kind, x, y, a, seed in equip:
            equipment.place(L, kind, x, y, a, np.random.default_rng(seed))
        for x, y, a, length, levels, seed in walls:
            rk.container_stack(L, x, y, a, length, levels, np.random.default_rng(seed))

        # The scaffold: posts, two decks of planks, rails and braces.
        deck = F.rect(s0, t0, s1, t1)
        L.fill("interiors", F.rect(s0 - 0.3, t0 - 0.3, s1 + 0.6, t1 + 0.6), 0.0, 0.35)
        for h in (BAY_SCAFFOLD_H / 2, BAY_SCAFFOLD_H):
            L.fill("talls", deck, BAY_STEEL_V * 0.55, 0.9, h=h)
            for n in np.arange(t0 + 0.3, t1, 0.6):
                L.tall_span(F.pt(s0, n), F.pt(s1, n), 0.05, h, h, BAY_STEEL_V * 0.8)
            for n in (t0, t1):
                L.tall_span(F.pt(s0, n), F.pt(s1, n), 0.1, h + 1.0, h + 1.0, BAY_STEEL_V)
        for u in (s0, (s0 + s1) / 2, s1):
            for n in (t0, t1):
                L.tall_post(*F.pt(u, n), 0.16, 0.0, BAY_SCAFFOLD_H + 1.0, BAY_STEEL_V * 0.8, BAY_STEEL_V, ang=np.degrees(ang))
        for ua, ub in ((s0, (s0 + s1) / 2), ((s0 + s1) / 2, s1)):
            L.tall_span(F.pt(ua, t1), F.pt(ub, t1), 0.07, 0.0, BAY_SCAFFOLD_H / 2, BAY_STEEL_V * 0.85)
            L.tall_span(F.pt(ub, t1), F.pt(ua, t1), 0.07, BAY_SCAFFOLD_H / 2, BAY_SCAFFOLD_H, BAY_STEEL_V * 0.85)
        L.tall_span(F.pt(s0 - 1.4, t1 + 0.4), F.pt(s0, t1 - 0.4), 0.5, 0.0, BAY_SCAFFOLD_H / 2, BAY_STEEL_V * 0.7)

        # The workshop: a tarp from the container wall down to three poles.
        a0, b0, a1, b1 = BAY_TARP
        L.fill("interiors", F.rect(a0 + 0.6, b0 + 0.6, a1 + 0.9, b1 + 0.6), 0.0, 0.3)
        for u in (a0, (a0 + a1) / 2, a1):
            L.tall_post(*F.pt(u, b0), 0.14, 0.0, BAY_TARP_H[0], BAY_STEEL_V * 0.8, BAY_STEEL_V, ang=np.degrees(ang))
        L.fill("talls", F.rect(a0 - 0.4, b0 - 0.5, a1 + 0.4, b1), BAY_TARP_V, 0.92, h=sum(BAY_TARP_H) / 2)
        for u in np.arange(a0, a1 + 0.1, 2.0):
            L.tall_span(F.pt(u, b0 - 0.5), F.pt(u, b1), 0.06, BAY_TARP_H[0], BAY_TARP_H[1], BAY_TARP_V * 1.5)
        L.tall_span(F.pt(a0 - 0.4, b0 - 0.5), F.pt(a1 + 0.4, b0 - 0.5), 0.1, BAY_TARP_H[0], BAY_TARP_H[0], BAY_TARP_V * 1.6)

        for u, n in BAY_LIGHTS:
            x, y = F.pt(u, n)
            railyard.floodlight(L, x, y, float(np.arctan2(y0 - y, x0 - x)), h=14.0)
        construction.draw_crane(L, crane, Y.site.salvage)

    Y.draws.append(draw)
    return True


FILL = {"works": works, "containers": containers, "tanks": tanks}


def build(site, specs, keep_clear, to_poly, to_point):
    """Fills each yard of specs ({"points", "kind", "seed", "bay"});
    keep_clear is a list of (x, y, r) circles in map-frame metres, to_poly
    and to_point turn a spec's points and one point into map-frame metres.
    Returns the counts."""
    stats = {"yards": 0, "bays": 0, "tower_cranes": 0, "mobile_cranes": 0, "gantry_cranes": 0, "stacks": 0, "tanks": 0,
             "floodlights": 0, "equipment": 0, "vehicles": 0, "clutter": 0}
    if not specs:
        return stats
    roads_u = unary_union([r[0] for r in site.roads])
    solid = unary_union([b.poly for b in site.buildings] + [roads_u]).buffer(CLEAR_M)
    clear = unary_union([Point(x, y).buffer(r) for x, y, r in keep_clear]) if keep_clear else Polygon()
    blocked = unary_union([solid, clear])
    was = site.props.set_piece
    site.props.set_piece = True
    yards = []
    for i, spec in enumerate(specs):
        poly = to_poly(spec["points"])
        if poly.is_empty or spec.get("kind") not in FILL:
            continue
        Y = Yard(site, poly, blocked, int(spec.get("seed", 7919 + i)))
        if Y.free.is_empty or Y.free.geom_type != "Polygon":
            continue
        if "bay" in spec:
            Y.bay = (to_point(spec["bay"]["at"]), float(np.radians(spec["bay"].get("ang", 0.0))))
        FILL[spec["kind"]](Y, stats)
        yards.append(Y)
        stats["yards"] += 1
    site.props.set_piece = was

    def draw(L):
        for Y in yards:
            for fn in Y.draws:
                fn(L)

    site.drawers.append(draw)
    return stats

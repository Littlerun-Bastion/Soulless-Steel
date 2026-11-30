"""Working yards for hand-laid lots (layout.json's "yards"): what stands in an
industrial yard between its buildings, from the kit the other modules use.

Each yard is an outline and a kind:
  works       a tower crane, a mobile crane, parked trucks and loose
              containers, yard equipment (generators, transformers, cable
              drums, drums, cabinets, pumps) and clutter along its edges,
              floodlight masts at its corners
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
    if not inner.is_empty:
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


FILL = {"works": works, "containers": containers, "tanks": tanks}


def build(site, specs, keep_clear, to_poly):
    """Fills each yard of specs ({"points", "kind", "seed"}); keep_clear is
    a list of (x, y, r) circles in map-frame metres, to_poly turns a spec's
    points into a map-frame polygon. Returns the counts."""
    stats = {"yards": 0, "tower_cranes": 0, "mobile_cranes": 0, "gantry_cranes": 0, "stacks": 0, "tanks": 0,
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

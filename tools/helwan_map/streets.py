"""Street furniture: the small things that stand along a street. Runs after
the other site modules and builds only on ground none of them claimed.

Everything stands on the strip between a road's concrete and the buildings
(gen_city.ROAD_SETBACK_M wide at least), KERB_M in from the block edge, and
is found from the block edges that run along a road (sitekit.frontages) and
the block corners where roads meet (sitekit.street_corners). What a place
gets is decided by a number fixed for that place (sitekit.place_hash), so a
window run makes what a full run makes there.

Drawn into the meshes (talls, so they lean as tall things do; none of them
gives light):

- Street lights: a post and an arm out over the road with a lamp head. Tall
  ones every LIGHT_STEP_MAIN_M along main roads, shorter ones every
  LIGHT_STEP_SIDE_M along side streets. Where the damage map makes a ruin of
  the place (ruins.state_at, gutted or worse) the light is a stump or lies
  on the ground.
- Traffic signals: a mast with an arm over the road and two signal heads, at
  a share of the corners where two main roads meet.
- Bus stops along main roads, at least BUS_STOP_GAP_M apart: a shelter (two
  posts, a back panel and a roof) where the ground behind the kerb is free,
  else only the sign pole; both get a bench and a bin.

Placed as props of kind "clutter" (sprites, no body): junction boxes,
litter bins, dumpsters, benches, planters and hydrants. They go in after the
generic props (place_props, called from run_all's props step), so nothing
placed before them moves, and only where there is room among those. Each
keeps its own half depth clear of buildings, obstacles and the other
modules' ground (KERB_CLUTTER's room), so the deeper ones (planters,
dumpsters) stand only where the buildings are set back.

Nothing here is an obstacle, a building or a salvage source.
"""
import numpy as np
from shapely import STRtree
from shapely.geometry import LineString, Point, Polygon

import district_life
import ruins
import sitekit as sk
import style
from frame import CONFIG

MAIN = ("trunk", "secondary", "tertiary")
SIDE = ("unclassified", "residential", "tertiary_link", "secondary_link", "trunk_link")
## How far (m) in from the block edge the furniture stands.
KERB_M = 0.45
SEED = 61

LIGHT_STEP_MAIN_M = 34.0
LIGHT_STEP_SIDE_M = 46.0
## Share of the side street spots that have a light.
LIGHT_SIDE_SHARE = 0.75
## Height (m), arm length (m) and post width (m) of a main road light and a
## side street light.
LIGHT_MAIN = (9.5, 2.4, 0.26)
LIGHT_SIDE = (6.5, 1.3, 0.2)
POST_V, ARM_V, LAMP_V = 0.3, 0.36, 0.6

SIGNAL_SHARE = 0.7
SIGNAL_H_M, SIGNAL_ARM_M = 5.6, 4.5

BUS_STOP_GAP_M = 320.0
BUS_STOP_SHARE = 0.5
## A shelter's half length along the road and its depth from the kerb (m).
SHELTER_HALF_M, SHELTER_DEPTH_M, SHELTER_H_M = 2.3, 1.9, 2.5

## Clutter along the kerb: name: (road kinds, spacing m, share of the spots,
## how far in from the block edge m, room m it needs round its centre,
## turned along the road). In a market district the share is doubled.
KERB_CLUTTER = {
    "junction": (MAIN + SIDE, 38.0, 0.16, 0.5, 0.3, True),
    "bin": (MAIN + SIDE, 27.0, 0.14, 0.45, 0.3, False),
    "bench": (MAIN, 41.0, 0.12, 0.5, 0.3, True),
    "planter": (MAIN, 23.0, 0.1, 0.75, 0.65, False),
    "hydrant": (MAIN + SIDE, 63.0, 0.22, 0.45, 0.3, False),
    "dumpster": (SIDE, 33.0, 0.14, 0.85, 0.55, True),
}
MARKET = 2


class Ground:
    """What the furniture must keep off: buildings, obstacles, the other
    modules' solid ground and claims, water."""

    def __init__(self, site):
        self.site = site
        solid = [b.poly for b in site.buildings]
        solid += [g for g in site.solid_extra if g is not None and not g.is_empty]
        u = site.obstacles.union() if site.obstacles is not None else None
        if u is not None and not u.is_empty:
            solid.append(u)
        if site.water is not None and not site.water.is_empty:
            solid.append(site.water)
        self.solid = solid
        self.tree = STRtree(solid) if solid else None

    def free(self, geom, clear=0.0):
        if not self.site.is_free(geom, districts=False):
            return False
        if self.tree is None:
            return True
        return not len(self.tree.query(geom, predicate="dwithin", distance=clear + 0.01))

    def spot(self, x, y, r):
        return self.free(Point(x, y), r)


def _angle(u):
    return float(np.arctan2(u[1], u[0]))


def _rect(c, u, n, half_u, half_n):
    c, u, n = np.asarray(c, float), np.asarray(u, float), np.asarray(n, float)
    return Polygon([c - u * half_u - n * half_n, c + u * half_u - n * half_n,
                    c + u * half_u + n * half_n, c - u * half_u + n * half_n])


def build(site):
    """Finds the places and registers the drawing. Returns the module's
    stats; the props are added later by place_props."""
    R = sk.Roads(site.roads)
    G = Ground(site)
    D = site.districts
    lights, signals, shelters, poles, clutter = [], [], [], [], []

    # A map with "ruins": false in map.json has no ruins, so none here.
    with_ruins = CONFIG.get("ruins", True)

    def ruined(x, y):
        return with_ruins and ruins.state_at(x, y, int(D.at(x, y))) >= ruins.GUTTED

    for kinds, step, spec, share in ((MAIN, LIGHT_STEP_MAIN_M, LIGHT_MAIN, 1.0),
                                     (SIDE, LIGHT_STEP_SIDE_M, LIGHT_SIDE, LIGHT_SIDE_SHARE)):
        for fr in sk.frontages(site.blocks, R, kinds, step=step):
            x, y = fr.p + fr.n * KERB_M
            if not site.in_window(Point(x, y)) or not G.spot(x, y, 0.2):
                continue
            h = sk.place_hash(SEED, x, y)
            if h > share:
                continue
            state = "up"
            if ruined(x, y):
                state = "down" if sk.place_hash(SEED + 1, x, y) < 0.5 else "stump"
            lights.append((x, y, -fr.n, fr.u, spec, state))

    seen = []
    for c in sk.street_corners(site.blocks, R, MAIN, side_kinds=MAIN):
        inward = sk.unit(c.u + c.s)
        x, y = c.v + inward * 0.7
        if not site.in_window(Point(x, y)) or sk.place_hash(SEED + 2, x, y) > SIGNAL_SHARE:
            continue
        if not G.spot(x, y, 0.25) or any((x - a) ** 2 + (y - b) ** 2 < 36.0 for a, b in seen):
            continue
        seen.append((x, y))
        signals.append((x, y, -c.n, c.u, ruined(x, y)))

    stops = {}

    def stop_near(x, y):
        cx, cy = int(x // BUS_STOP_GAP_M), int(y // BUS_STOP_GAP_M)
        return any((x - a) ** 2 + (y - b) ** 2 < BUS_STOP_GAP_M ** 2
                   for i in (-1, 0, 1) for j in (-1, 0, 1) for a, b in stops.get((cx + i, cy + j), ()))

    for fr in sk.frontages(site.blocks, R, MAIN, step=9.0):
        x, y = fr.p
        if sk.place_hash(SEED + 3, x, y) > BUS_STOP_SHARE or stop_near(x, y) or ruined(x, y):
            continue
        if not site.in_window(Point(x, y)):
            continue
        F = sk.LFrame(fr.p, fr.u, fr.n)
        pad = F.rect(-SHELTER_HALF_M - 0.2, 0.2, SHELTER_HALF_M + 0.2, SHELTER_DEPTH_M + 0.3)
        sign = F.pt(SHELTER_HALF_M + 0.9, KERB_M)
        if not G.spot(sign[0], sign[1], 0.2):
            continue
        if G.free(pad, 0.1):
            shelters.append((F, fr.u, fr.n))
            site.solid_extra.append(pad)
            extras = (("bench", F.pt(0.0, SHELTER_DEPTH_M - 0.55), _angle(fr.u)),
                      ("bin", F.pt(-SHELTER_HALF_M - 0.8, KERB_M), 0.0))
        else:
            extras = (("bench", F.pt(-1.6, 0.5), _angle(fr.u)), ("bin", F.pt(-3.2, KERB_M), 0.0))
        for name, (ex, ey), rot in extras:
            if G.spot(ex, ey, KERB_CLUTTER[name][4]):
                clutter.append((name, ex, ey, rot))
        poles.append((sign[0], sign[1], fr.u))
        stops.setdefault((int(x // BUS_STOP_GAP_M), int(y // BUS_STOP_GAP_M)), []).append((x, y))

    for k, (name, (kinds, step, share, inset, room, along)) in enumerate(KERB_CLUTTER.items()):
        for fr in sk.frontages(site.blocks, R, kinds, step=step):
            x, y = fr.p + fr.n * inset
            if not site.in_window(Point(x, y)):
                continue
            s = share * (2.0 if int(D.at(x, y)) == MARKET else 1.0)
            if sk.place_hash(SEED + 10 + k, x, y) > s or not G.spot(x, y, room):
                continue
            rot = _angle(fr.u) if along else sk.place_hash(SEED + 30 + k, x, y) * 6.283
            clutter.append((name, float(x), float(y), rot))

    site.street_clutter = clutter

    def draw(L):
        for x, y, to_road, along, spec, state in lights:
            street_light(L, x, y, to_road, along, spec, state)
        for x, y, to_road, along, down in signals:
            traffic_signal(L, x, y, to_road, along, down)
        for F, u, n in shelters:
            bus_shelter(L, F)
        for x, y, u in poles:
            stop_sign(L, x, y, u)
    site.drawers.append(draw)
    return {"street_lights": len(lights), "lights_down": sum(1 for it in lights if it[5] != "up"),
            "traffic_signals": len(signals), "bus_shelters": len(shelters),
            "bus_stop_poles": len(poles) - len(shelters), "kerb_clutter_spots": len(clutter)}


def place_props(site, P):
    """Adds the kerb clutter that build() chose to the props, where there is
    room for it among the props already placed. Returns the count per
    name."""
    made = {}
    for name, x, y, rot in getattr(site, "street_clutter", ()):
        v, size = district_life.variant_of("clutter", name)
        if v < 0 or not P.clear_of(x, y, max(size) / 2 + 0.15):
            continue
        if P.add("clutter", x, y, rot, size, v):
            made[name] = made.get(name, 0) + 1
    return made


# ---------------------------------------------------------------- drawing

def street_light(L, x, y, to_road, along, spec, state="up"):
    """A street light at (x, y): the post, an arm toward the road (unit
    to_road) and the lamp head at its end. state "stump": the post alone,
    broken off; "down": the whole light lying on the ground along the
    street."""
    height, arm, width = spec
    key = style.chunk_key(Point(x, y))
    to_road, along = np.asarray(to_road, float), np.asarray(along, float)
    L.fill("interiors", Point(x + 0.12, y + 0.14).buffer(width * 1.3, quad_segs=2), 0.0, 0.4)
    L.fill("interiors", Point(x, y).buffer(width * 0.9, quad_segs=2), POST_V + 0.06)
    if state == "down":
        lean = sk.unit(along * (1.0 if sk.place_hash(SEED + 4, x, y) < 0.5 else -1.0) + to_road * 0.35)
        tip = np.array([x, y]) + lean * height
        L.line("interiors", LineString([(x, y), tuple(tip)]), width, POST_V)
        end = tip + sk.unit(to_road) * arm * 0.6
        L.line("interiors", LineString([tuple(tip), tuple(end)]), width * 0.7, ARM_V)
        return
    if state == "stump":
        L.tall_post(x, y, width, 0.0, height * 0.35, POST_V, POST_V * 0.6, chunk=key)
        return
    ang = float(np.degrees(_angle(to_road)))
    L.tall_post(x, y, width, 0.0, height, POST_V, POST_V + 0.1, ang=ang, chunk=key)
    tip = np.array([x, y]) + to_road * arm
    L.tall_span((x, y), tuple(tip), width * 0.6, height - 0.1, height + 0.25, ARM_V, chunk=key)
    head = _rect(tip, to_road, along, 0.5, 0.2)
    L.fill("talls", head, LAMP_V, chunk=key, h=height + 0.3)


def traffic_signal(L, x, y, to_road, along, down=False):
    """A signal mast at a junction: a post, an arm out over the road and a
    signal head on the post and at the arm's end."""
    key = style.chunk_key(Point(x, y))
    to_road, along = np.asarray(to_road, float), np.asarray(along, float)
    L.fill("interiors", Point(x, y).buffer(0.28, quad_segs=2), POST_V + 0.06)
    if down:
        L.tall_post(x, y, 0.28, 0.0, 1.6, POST_V, POST_V * 0.6, chunk=key)
        return
    ang = float(np.degrees(_angle(to_road)))
    L.tall_post(x, y, 0.28, 0.0, SIGNAL_H_M, POST_V, POST_V + 0.1, ang=ang, chunk=key)
    tip = np.array([x, y]) + to_road * SIGNAL_ARM_M
    L.tall_span((x, y), tuple(tip), 0.16, SIGNAL_H_M - 0.2, SIGNAL_H_M - 0.2, ARM_V, chunk=key)
    for c, h0 in ((tip, SIGNAL_H_M - 1.2), (np.array([x, y]) + to_road * 0.35, 2.6)):
        L.tall_prism(_rect(c, to_road, along, 0.18, 0.18), h0, h0 + 1.0, 0.1, 0.16, chunk=key)


def bus_shelter(L, F):
    """A bus shelter in the frame F (x along the road, y in from the kerb):
    two posts at the front, a back panel and a roof."""
    key = style.chunk_key(Point(*F.pt(0.0, 1.0)))
    hx, d, h = SHELTER_HALF_M, SHELTER_DEPTH_M, SHELTER_H_M
    L.fill("interiors", F.rect(-hx, 0.35, hx, d), 0.3, 0.9)
    for sx in (-hx + 0.1, hx - 0.1):
        L.tall_post(*F.pt(sx, 0.45), 0.12, 0.0, h, 0.34, 0.34, chunk=key)
    L.tall_prism(F.rect(-hx, d - 0.1, hx, d), 0.0, h, 0.2, 0.26, a=0.85, chunk=key)
    L.tall_prism(F.rect(-hx - 0.15, 0.3, hx + 0.15, d + 0.1), h, h + 0.15, 0.4, 0.22, a=0.9, chunk=key)


def stop_sign(L, x, y, along):
    """A bus stop's sign: a thin pole and a small board across the road's
    direction."""
    key = style.chunk_key(Point(x, y))
    along = np.asarray(along, float)
    n = np.array([-along[1], along[0]])
    L.tall_post(x, y, 0.1, 0.0, 2.6, 0.4, 0.4, chunk=key)
    L.tall_prism(_rect((x, y), n, along, 0.3, 0.05), 2.6, 3.2, 0.5, 0.5, chunk=key)

"""How high every building stands and how its walls are drawn.

assign(buildings) gives each Building a `height` (metres from the ground to
the top of its roof's parapet) and a `wall` (a style code, STYLE_NAMES; the
game's BuildingFootprints styles, drawn by BuildingWall.gdshader). The game
draws a building's roof at its height, leaning away from the centre of the
screen, and a wall between its footprint and that roof.

A building with height 0 is drawn flat on the ground, with no walls: every
gutted and collapsed building (a cemetery's walled plots among them: they
are gutted by design), and the kinds in FLAT_KINDS, whose volume is drawn as
talls by their own module.

What a building gets, first match:
  opts "height" (and "wall")   set by the module that made the building
  KIND_HEIGHTS[kind]           a range of metres and a style
  an estate block              its design's floors
  generic(...)                 from the district and the footprint's area:
                               the rule for the houses and the large roofs

The random part of a height comes from the building's place (block_rng), so
a building keeps its height when its id changes.
"""
import numpy as np

from gen_city import block_rng

STOREY_M = 3.2
PARAPET_M = 0.8
SEED = 67

PLAIN, WINDOWS, BALCONY, GLASS, SHOP, INDUSTRIAL, BLANK = range(7)
STYLE_NAMES = ["plain", "windows", "balcony", "glass", "shop", "industrial", "blank"]

GUTTED, COLLAPSED = 2, 3
RESIDENTIAL, INDUSTRIAL_DISTRICT, MARKET, FARMLAND = range(4)

## Kinds drawn flat: their module draws what stands on them as talls.
FLAT_KINDS = ("frame", "container_stack")

## kind -> (lowest m, highest m, wall style).
KIND_HEIGHTS = {
    "shelter": (3.2, 4.0, BLANK),
    "cooling": (4.0, 6.0, BLANK),
    "kiln": (5.0, 7.0, BLANK),
    "tower": (16.0, 24.0, INDUSTRIAL),
    "saw": (8.0, 11.0, INDUSTRIAL),
    "tank": (8.0, 12.0, BLANK),
    "silo": (14.0, 22.0, BLANK),
    "chimney": (30.0, 45.0, BLANK),
    "control": (3.4, 4.0, WINDOWS),
    "pumphouse": (2.8, 3.4, PLAIN),
    "workshop": (6.0, 9.0, INDUSTRIAL),
    "dovecote": (6.0, 9.0, BLANK),
    "barn": (5.0, 7.0, INDUSTRIAL),
    "farmhouse": (4.0, 7.2, WINDOWS),
    "hall": (7.0, 9.0, INDUSTRIAL),
    "mausoleum": (4.5, 6.5, PLAIN),
    "stand": (6.0, 8.0, BLANK),
    "school": (7.2, 10.4, WINDOWS),
    "fuel_kiosk": (3.2, 3.6, SHOP),
    "car_wash": (4.0, 4.5, PLAIN),
    "garage": (4.5, 5.5, INDUSTRIAL),
    "showroom": (5.0, 6.5, GLASS),
    "workshop_hall": (6.5, 8.5, INDUSTRIAL),
    "mosque": (9.0, 12.0, PLAIN),
    "riwaq": (4.5, 5.5, BLANK),
    "church": (9.0, 12.0, WINDOWS),
    "rail_shed": (8.0, 10.0, INDUSTRIAL),
    "lm_pavilion": (4.0, 5.0, BLANK),
    "lm_kiosk": (3.5, 4.5, BLANK),
    "lm_mosque": (9.0, 12.0, PLAIN),
    "lm_dome": (8.0, 11.0, BLANK),
    "lm_flat_domes": (7.2, 10.4, WINDOWS),
}

## Residential towers: the share of the footprints of 250 to 800 m2 and of
## 800 to 3000 m2 that are one, and their storeys.
TOWER_SHARE = (0.04, 0.06)
TOWER_STOREYS = (9, 13)
TOWER_GLASS_SHARE = 0.6


def storeys_m(storeys):
    return storeys * STOREY_M + PARAPET_M


def _between(r, lo, hi):
    """A whole number from lo to hi, both included, picked by r in [0, 1)."""
    return lo + min(int(r * (hi - lo + 1)), hi - lo)


def _weighted(r, weights):
    """The index picked by r in [0, 1) from a list of weights."""
    at = r * sum(weights)
    for k, w in enumerate(weights):
        at -= w
        if at < 0:
            return k
    return len(weights) - 1


def generic(district, area, r, r2, r3):
    """(height m, wall style) of a house or a large roof of `area` m2 in a
    district, from three numbers in [0, 1)."""
    if area < 45.0:
        return 2.8 + r * 0.8, PLAIN
    if district == INDUSTRIAL_DISTRICT:
        if area < 60.0:
            return 3.0 + r, PLAIN
        if area < 400.0:
            return 5.0 + r * 3.0, INDUSTRIAL
        return 8.0 + r * 6.0, INDUSTRIAL
    if district == MARKET:
        return storeys_m(_between(r, 1, 4)), SHOP
    if district == FARMLAND:
        return storeys_m(_between(r, 1, 2)), WINDOWS
    if area < 70.0:
        storeys = 1 + _weighted(r, (30, 45, 25))
    elif area < 250.0:
        storeys = 2 + _weighted(r, (10, 22, 30, 24, 14))
    elif area < 3000.0:
        small = area < 800.0
        if r2 < TOWER_SHARE[0 if small else 1]:
            return storeys_m(_between(r, *TOWER_STOREYS)), GLASS if r3 < TOWER_GLASS_SHARE else BALCONY
        storeys = _between(r, 3, 7 if small else 5)
    else:
        storeys = _between(r, 2, 4)
    if storeys == 1:
        return storeys_m(1), PLAIN if r2 < 0.5 else WINDOWS
    return storeys_m(storeys), BALCONY if r2 < 0.45 else WINDOWS


def pick(b):
    """(height m, wall style) of one building."""
    if b.state in (GUTTED, COLLAPSED) or b.kind in FLAT_KINDS:
        return 0.0, PLAIN
    o = b.opts
    if o.get("height") is not None:
        return float(o["height"]), int(o.get("wall", PLAIN))
    r, r2, r3 = block_rng(SEED, b.poly).random(3)
    if b.kind in KIND_HEIGHTS:
        lo, hi, wall = KIND_HEIGHTS[b.kind]
        return lo + r * (hi - lo), wall
    if b.kind == "estate":
        return storeys_m(int(o["design"]["floors"])), BALCONY
    return generic(b.district, b.poly.area, r, r2, r3)


def assign(buildings):
    """Sets every building's height and wall. Returns counts for the stats:
    buildings per style and per height band."""
    styles, bands = {}, {}
    for b in buildings:
        h, wall = pick(b)
        b.height, b.wall = float(np.round(h, 2)), int(wall)
        if b.height <= 0.0:
            bands["flat"] = bands.get("flat", 0) + 1
            continue
        styles[STYLE_NAMES[wall]] = styles.get(STYLE_NAMES[wall], 0) + 1
        band = "under 5 m" if h < 5 else "5 to 10 m" if h < 10 else "10 to 20 m" if h < 20 else "20 m and over"
        bands[band] = bands.get(band, 0) + 1
    return {"styles": styles, "heights": bands}

"""Hand-laid content of a map: buildings and walls at given places, and roofs
found in the reference image by their colour. For a small map made from a
few OSM streets, where the district modules have nothing to work from.

Runs only when the map's inputs folder has a layout.json. Coordinates in it
are real-world metres (x east, y south of map.json's geo_centre), the frame
the OSM data is in, so a place can be read off the OSM export or off the
reference image once it is fitted.

  "buildings"     [{"name", "points": [[x, y], ...], "landmark", "kind"}]
                  One building per entry, intact, with this footprint. With
                  "landmark" true its name is a named place (Landmarks).
                  "kind" is a buildings.KINDS name ("big" when left out).
  "walls"         [{"points": [[x, y], ...], "closed", "gates": [[x, y]]}]
                  Compound walls drawn on the ground (no collision, like
                  every compound wall). A wall is cut where it crosses a
                  road, and has a gap with two piers at each gate.
  "osm_walls"     true draws every OSM barrier=wall way the same way.
  "detect_roofs"  finds roofs in the reference image: pale, colourless
                  patches (sheet and concrete roofs against sand) that are
                  nearly rectangles. Settings, all optional:
                    max_saturation  colour saturation a roof stays under
                    min_value       brightness a roof is above
                    min_area_m2, max_area_m2, min_side_m, min_fill
                    road_clear_m    how far from a road a roof starts
                    skip            [[x0, y0, x1, y1], ...] boxes to leave out
  "yards"         [{"points": [[x, y], ...], "kind", "seed", "bay"}]
                  Working yards filled by yards.py: "works" (cranes, trucks,
                  equipment, clutter; with "bay" a hangar bay under its
                  crane), "containers" (stack rows and a gantry crane) or
                  "tanks" (a bund of storage tanks).
  "keep_clear"    [[x, y, radius], ...] circles the yards leave empty (a
                  door, a place a mecha arrives).

Every building made here replaces the generated buildings it overlaps.
"""
import json
import os

import cv2
import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union

import buildings as bl
import civickit as ck
import yards
from frame import FIT_SPAN_M, INPUTS, MAP_M, MOCK_N, SCALE, image_path
from gen_city import FRAME, HALF_M, to_frame_m

PATH = os.path.join(INPUTS, "layout.json")
WALL_V = 0.3
WALL_WIDTH_M = 0.6
GATE_GAP_M = 14.0
## A building made here stays this far from every road.
ROAD_SETBACK_M = 1.5
DETECT_DEFAULTS = {
    "max_saturation": 0.2, "min_value": 0.62, "min_area_m2": 120.0, "max_area_m2": 9000.0,
    "min_side_m": 7.0, "min_fill": 0.6, "road_clear_m": 6.0, "skip": [],
}


def exists():
    return os.path.exists(PATH)


def _poly(points):
    return Polygon(to_frame_m(np.asarray(points, float))).buffer(0)


def _colour_grid():
    """The reference image's saturation and value (0..1) on the map's image
    grid, sampled as features.image_grid samples its grey."""
    img = np.asarray(Image.open(image_path()).convert("RGB")).astype(np.float32) / 255
    h, w = img.shape[:2]
    n = MOCK_N
    c = (np.arange(n) + 0.5) / n * MAP_M - MAP_M / 2
    gx = c / SCALE * w / FIT_SPAN_M + w / 2 - 0.5
    gy = c / SCALE * h / FIT_SPAN_M + h / 2 - 0.5
    yy, xx = np.meshgrid(gy, gx, indexing="ij")
    rgb = np.stack([ndi.map_coordinates(img[..., k], [yy, xx], order=1, mode="nearest") for k in range(3)], -1)
    value = rgb.max(-1)
    saturation = (value - rgb.min(-1)) / np.maximum(value, 1e-6)
    return saturation, value


def detect_roofs(settings, blocked):
    """Rectangles (map-frame metres) of the roofs seen in the reference
    image, clear of `blocked` (roads and the buildings already placed)."""
    z = dict(DETECT_DEFAULTS)
    z.update(settings or {})
    saturation, value = _colour_grid()
    mask = (saturation < z["max_saturation"]) & (value > z["min_value"])
    mask = ndi.binary_opening(mask, iterations=1)
    k = 2 * HALF_M / MOCK_N
    skip = unary_union([Polygon(to_frame_m(np.array([[x0, y0], [x1, y0], [x1, y1], [x0, y1]], float)))
                        for x0, y0, x1, y1 in z["skip"]]) if z["skip"] else Polygon()
    lab, _ = ndi.label(mask)
    out = []
    for i, sl in enumerate(ndi.find_objects(lab), 1):
        comp = lab[sl] == i
        area = comp.sum() * k * k
        if area < z["min_area_m2"] or area > z["max_area_m2"]:
            continue
        ys, xs = np.nonzero(comp)
        pts = np.stack([xs + sl[1].start, ys + sl[0].start], 1).astype(np.float32)
        (cx, cy), (w, h), ang = cv2.minAreaRect(pts)
        w, h = w + 1, h + 1
        if min(w, h) * k < z["min_side_m"] or comp.sum() / (w * h) < z["min_fill"]:
            continue
        r = Polygon(cv2.boxPoints(((cx + 0.5, cy + 0.5), (w, h), ang)) * k - HALF_M)
        if not FRAME.contains(r) or r.intersects(blocked) or r.intersects(skip):
            continue
        out.append(r)
    return out


def _walls(site, spec, road_cut):
    """(line, gates) per wall, in map-frame metres, cut at the roads."""
    lines = []
    for w in spec.get("walls", []):
        pts = [tuple(p) for p in to_frame_m(np.asarray(w["points"], float))]
        if w.get("closed") and pts[0] != pts[-1]:
            pts.append(pts[0])
        gates = [Point(*to_frame_m(np.asarray([g], float))[0]) for g in w.get("gates", [])]
        lines.append((LineString(pts), gates))
    if spec.get("osm_walls"):
        for kind, rings, p in site.feats:
            if p.get("barrier") == "wall" and len(rings[0]) >= 2:
                lines.append((LineString(to_frame_m(rings[0])), []))
    out = []
    for line, gates in lines:
        kept = line.intersection(FRAME).difference(road_cut)
        for part in getattr(kept, "geoms", [kept]):
            if part.geom_type == "LineString" and part.length > 2.0:
                out.append((part, [g for g in gates if part.distance(g) < 1.0]))
    return out


def build(site):
    spec = json.load(open(PATH, encoding="utf-8"))
    roads_u = unary_union([r[0] for r in site.roads])
    no_build = roads_u.buffer(ROAD_SETBACK_M)
    stats = {"buildings": 0, "detected_roofs": 0, "walls_m": 0.0, "replaced": 0}

    placed = []
    for item in spec.get("buildings", []):
        poly = _poly(item["points"]).difference(no_build)
        # A road through a footprint leaves pieces: the largest is the building.
        if poly.geom_type == "MultiPolygon":
            poly = max(poly.geoms, key=lambda g: g.area)
        if poly.is_empty or poly.geom_type != "Polygon":
            continue
        placed.append((poly, item))
    hand_u = unary_union([p for p, _ in placed]) if placed else Polygon()

    found = []
    if "detect_roofs" in spec:
        z = dict(DETECT_DEFAULTS)
        z.update(spec["detect_roofs"] or {})
        blocked = unary_union([roads_u.buffer(z["road_clear_m"]), hand_u.buffer(4.0)])
        found = detect_roofs(spec["detect_roofs"], blocked)
        stats["detected_roofs"] = len(found)

    new_u = unary_union([hand_u] + found).buffer(1.0)
    before = len(site.buildings)
    site.buildings = [b for b in site.buildings if not b.poly.intersects(new_u)]
    stats["replaced"] = before - len(site.buildings)

    for poly, item in placed:
        c = poly.centroid
        b = bl.Building(poly, float(site.sampler.value(c.x, c.y)), item.get("kind", "big"), name=item.get("name", ""))
        b.opts["state"] = bl.INTACT
        site.buildings.append(b)
        site.claim(poly.buffer(2.0), "layout:" + item.get("name", "building"))
        if item.get("landmark") and item.get("name"):
            site.add_landmark(item["name"], "facility", poly)
        stats["buildings"] += 1
    for poly in found:
        c = poly.centroid
        b = bl.Building(poly, float(site.sampler.value(c.x, c.y)), "big")
        b.opts["state"] = bl.INTACT
        site.buildings.append(b)

    walls = _walls(site, spec, roads_u.buffer(1.0))
    stats["walls_m"] = round(sum(line.length for line, _ in walls), 1)

    def draw(L):
        for line, gates in walls:
            ck.compound_wall(L, line, v=WALL_V, width=WALL_WIDTH_M, gates=gates, gap=GATE_GAP_M)

    site.drawers.append(draw)
    keep_clear = [(*to_frame_m(np.asarray([[x, y]], float))[0], r) for x, y, r in spec.get("keep_clear", [])]
    stats["yards"] = yards.build(site, spec.get("yards", []), keep_clear, _poly,
                                 lambda xy: tuple(float(v) for v in to_frame_m(np.asarray([xy], float))[0]))
    return stats

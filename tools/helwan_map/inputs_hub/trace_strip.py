"""Writes layout.json for the hub: the buildings and lot walls of the strip
west of the roundabout, traced by hand on reference_strip.jpg (pixel
coordinates below), turned into real-world metres with that image's fit to
the OSM data, and the larger sheds of the rest of the map, traced on
satellite.jpg.

Usage: python trace_strip.py     (from this folder; rewrites layout.json)

To move or add a building, change its pixel outline here and run this again,
then run the generator.
"""
import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
## reference_strip.jpg on the OSM data: the image centre in real-world
## metres, the metres its 1008 px span, and its rotation.
CENTRE = (1281.25, -265.25)
SPAN_M = 615.5
ROT_DEG = 0.53
SIZE = (1008, 1633)


def m(px, py):
    res = SPAN_M / SIZE[0]
    u, v = (px - SIZE[0] / 2) * res, (py - SIZE[1] / 2) * res
    c, s = math.cos(math.radians(ROT_DEG)), math.sin(math.radians(ROT_DEG))
    return [round(CENTRE[0] + c * u - s * v, 1), round(CENTRE[1] + s * u + c * v, 1)]


def pts(*xy):
    return [m(x, y) for x, y in xy]


BUILDINGS = [
    ("Assembly Shed", True, [(141, 325), (362.5, 300), (367.5, 326), (322.5, 335), (326, 370), (181, 394), (176, 364),
                      (147.5, 367)]),
    ("Warehouse", True, [(356, 391), (384, 388), (411, 531), (392.5, 536)]),
    ("Dispatch", True, [(374.5, 604.5), (421, 601), (424, 621), (397.5, 624), (400, 651), (379, 652.5)]),
    ("Simulator", True, [(141, 141), (268, 118), (273, 143), (145, 167.5)]),
    ("Workshop", True, [(310, 1236), (347.5, 1235), (349, 1292.5), (312.5, 1295)]),
    ("Materials Yard", True, [(142.5, 1195), (222.5, 1195), (222.5, 1222.5), (142.5, 1222.5)]),
    ("Works Office", True, [(294, 1202), (361, 1200), (427, 1190), (429, 1223), (295, 1223)]),
    ("Comms Post", True, [(696, 1132), (711, 1132), (711, 1154), (696, 1154)]),
    ("", False, [(336, 277), (360, 277), (360, 299), (336, 299)]),
    ("", False, [(395, 662.5), (409, 662.5), (410, 682.5), (396, 682.5)]),
    ("", False, [(451, 1118), (461, 1118), (466, 1187), (455, 1187)]),
    ("", False, [(240, 1264), (272.5, 1264), (274, 1297.5), (241, 1297.5)]),
    ("", False, [(360, 1250), (400, 1250), (400, 1280), (360, 1280)]),
    ("", False, [(460, 1235), (471, 1235), (472.5, 1275), (462.5, 1275)]),
    ("", False, [(164, 1309), (250, 1309), (250, 1325), (164, 1325)]),
    ("", False, [(134, 1322.5), (151, 1322.5), (151, 1350), (134, 1350)]),
    ("", False, [(300, 1325), (322.5, 1325), (324, 1350), (301, 1350)]),
    ("", False, [(365, 1292), (410, 1292), (410, 1308), (365, 1308)]),
    ("", False, [(732, 1136), (748, 1136), (748, 1161), (732, 1161)]),
]

## The larger sheds elsewhere on the map, as boxes (x0, y0, x1, y1) in pixels
## of satellite.jpg: 1 px is 1 m there, and its top left corner is at
## SATELLITE_ORIGIN in real-world metres.
SATELLITE_ORIGIN = (200.0, -900.0)
SHEDS = [
    # Inside the walled square and north of it.
    (306, 172, 328, 218), (422, 187, 442, 220), (550, 218, 600, 258), (642, 220, 658, 300),
    (625, 157, 685, 172), (625, 182, 683, 200), (215, 0, 250, 48),
    # The factory row south of the east-west road.
    (765, 1315, 1020, 1375), (672, 1312, 742, 1378), (512, 1352, 645, 1380), (505, 1318, 540, 1340),
    (1055, 1345, 1075, 1385), (15, 1300, 48, 1470), (110, 1455, 195, 1540),
    (1010, 1485, 1040, 1530), (1085, 1485, 1105, 1530),
    # The yards north of that row.
    (968, 1183, 1080, 1205), (940, 1145, 975, 1185), (965, 1262, 1070, 1288), (590, 1125, 622, 1148),
    (672, 1158, 690, 1190), (625, 1233, 655, 1262),
    # The south.
    (10, 1762, 150, 1800), (975, 1750, 1065, 1775), (935, 1740, 957, 1785), (1010, 1878, 1115, 1895),
    (425, 1735, 470, 1760), (240, 1790, 385, 1897), (240, 1645, 400, 1705), (92, 1625, 150, 1660),
]


def shed(x0, y0, x1, y1):
    ox, oy = SATELLITE_ORIGIN
    return [[ox + x0, oy + y0], [ox + x1, oy + y0], [ox + x1, oy + y1], [ox + x0, oy + y1]]


WALLS = [
    {"points": [(126, 100), (279.5, 82.5), (302.5, 139), (131, 170)], "closed": True},
    {"points": [(131, 170), (135, 330), (136, 612)]},
    {"points": [(302.5, 139), (322, 195), (350, 275), (362, 300)], "gates": [(336, 235)]},
    {"points": [(136, 576), (401, 544)]},
    {"points": [(171, 634), (372.5, 607.5)]},
    {"points": [(135, 860), (421, 860), (437, 1040), (135, 1043)], "closed": True, "gates": [(429, 950)]},
    {"points": [(135, 1043), (438, 1042), (460, 1190), (133, 1190)], "closed": True, "gates": [(449, 1116)]},
    {"points": [(172, 1045), (172, 1190)]},
    {"points": [(133, 1415), (485, 1415)]},
]


## The working yards round the Hangar (yards.py fills them), in pixels of
## reference_strip.jpg: the yard north of the Hangar's shed, the walled lot
## south of it, and the open ground south of that.
YARDS = [
    ("works", 11, [(138, 176), (296, 146), (318, 198), (344, 272), (336, 296), (145, 320)], "bay"),
    ("containers", 12, [(140, 400), (350, 378), (390, 540), (139, 572)]),
    ("tanks", 13, [(150, 650), (330, 650), (330, 790), (150, 790)]),
]
## The Hangar: the bay in the works yard, in real-world metres, and the way
## its open side faces (degrees, 0 east, negative towards north; along the
## lot's walls, towards its gate on the road). The master scene's Hangar
## facility is at BAY_AT; its Pos1 and Hangar start positions are 22 m out of
## the open side.
BAY_AT = (1128.0, -623.0)
BAY_ANG = -10.7
## Ground the yards leave empty, in real-world metres with a radius: the
## doors of the facilities on the strip and the places the pilot arrives
## (the master scene's Facilities and StartPositions).
KEEP_CLEAR = [(1219, -430, 14), (1227, -374, 14), (1105, -659, 14), (1186, -628, 14)]


def main():
    layout = {
        "_note": "Written by trace_strip.py; change the outlines there.",
        "buildings": [{"name": name, "landmark": landmark, "points": pts(*outline)}
                      for name, landmark, outline in BUILDINGS]
                     + [{"name": "", "landmark": False, "points": shed(*box)} for box in SHEDS],
        "walls": [{"points": pts(*w["points"]), "closed": w.get("closed", False),
                   "gates": pts(*w.get("gates", []))} for w in WALLS],
        "osm_walls": True,
        "yards": [dict({"kind": y[0], "seed": y[1], "points": pts(*y[2])},
                       **({"bay": {"at": list(BAY_AT), "ang": BAY_ANG}} if len(y) > 3 else {})) for y in YARDS],
        "keep_clear": [list(c) for c in KEEP_CLEAR],
    }
    with open(os.path.join(HERE, "layout.json"), "w", encoding="utf-8") as fh:
        json.dump(layout, fh, indent=1)
    for b in layout["buildings"]:
        if b["name"]:
            print(b["name"], b["points"])


if __name__ == "__main__":
    main()

"""Converts an OpenStreetMap .osm export (the XML that openstreetmap.org's
Export button gives) to the GeoJSON the generator reads, in the shape of an
overpass-turbo export: one feature per tagged way, its tags as properties.

Usage: python osm_to_geojson.py <map.osm> <osm.geojson>

A closed way is a Polygon unless it is a road or a barrier (a roundabout or a
wall round a lot is a closed line). Multipolygon relations become Polygon
features with their inner rings; other relations and untagged ways are left
out. Tagged nodes are left out too: the generator reads lines and areas.
"""
import json
import sys
import xml.etree.ElementTree as ET

LINE_KEYS = ("highway", "barrier", "railway", "power", "waterway")
AREA_VALUES = {("power", "substation"), ("power", "plant"), ("railway", "platform"), ("waterway", "riverbank"),
               ("highway", "pedestrian")}


def is_area(tags, closed):
    if not closed:
        return False
    if tags.get("area") == "yes":
        return True
    if tags.get("area") == "no":
        return False
    for key in LINE_KEYS:
        if key in tags and (key, tags[key]) not in AREA_VALUES:
            return any(k in tags for k in ("building", "landuse", "natural", "leisure", "amenity"))
    return True


def convert(src, dst):
    root = ET.parse(src).getroot()
    nodes = {n.attrib["id"]: [float(n.attrib["lon"]), float(n.attrib["lat"])] for n in root.iter("node")}
    ways = {}
    features = []
    for w in root.iter("way"):
        refs = [nd.attrib["ref"] for nd in w.findall("nd")]
        coords = [nodes[r] for r in refs if r in nodes]
        ways[w.attrib["id"]] = coords
        tags = {t.attrib["k"]: t.attrib["v"] for t in w.findall("tag")}
        if not tags or len(coords) < 2:
            continue
        closed = len(coords) >= 4 and refs[0] == refs[-1] and len(coords) == len(refs)
        if is_area(tags, closed):
            geometry = {"type": "Polygon", "coordinates": [coords]}
        else:
            geometry = {"type": "LineString", "coordinates": coords}
        ident = "way/" + w.attrib["id"]
        features.append({"type": "Feature", "id": ident, "properties": {"@id": ident, **tags}, "geometry": geometry})
    for r in root.iter("relation"):
        tags = {t.attrib["k"]: t.attrib["v"] for t in r.findall("tag")}
        if tags.get("type") != "multipolygon":
            continue
        outers, inners = [], []
        for m in r.findall("member"):
            ring = ways.get(m.attrib["ref"])
            if m.attrib["type"] != "way" or not ring or len(ring) < 4 or ring[0] != ring[-1]:
                continue
            (inners if m.attrib.get("role") == "inner" else outers).append(ring)
        if not outers:
            continue
        ident = "relation/" + r.attrib["id"]
        if len(outers) == 1:
            geometry = {"type": "Polygon", "coordinates": [outers[0]] + inners}
        else:
            geometry = {"type": "MultiPolygon", "coordinates": [[o] for o in outers]}
        features.append({"type": "Feature", "id": ident, "properties": {"@id": ident, **tags}, "geometry": geometry})
    with open(dst, "w", encoding="utf-8") as fh:
        json.dump({"type": "FeatureCollection", "generator": "osm_to_geojson.py",
                   "copyright": "The data included in this document is from www.openstreetmap.org. "
                                "The data is made available under ODbL.",
                   "features": features}, fh, ensure_ascii=False, indent=1)
    return len(features)


if __name__ == "__main__":
    print("features:", convert(sys.argv[1], sys.argv[2]))

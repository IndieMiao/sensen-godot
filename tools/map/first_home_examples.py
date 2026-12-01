#!/usr/bin/env python3
"""C-286 (playtest G01): the houses the dynamic farm map lights up for a player without a home.

Writes `first_home.examples` in modules/dynamic_farm/map/config.json: up to --count claimable parcels of the starter
zone (assets/farm/data/dynamic_farm_starter_zone.json; in the zone, not too small) nearest the zone's landing point,
each as [parcel_id, lng, lat] with the point INSIDE the parcel's largest building, because a tap on a parcel without a
building selects nothing (q(336), tests/dynamic_farm/README.md). The map lights the first one the server still lists in
its zone and nobody has claimed. Re-run after the dataset or the starter zone changes:

  python3 -I tools/map/first_home_examples.py --buildings <dataset buildings.geojson> [--count 8] [--min-area 120]

`buildings.geojson` is the configured dataset's own file (config.json base_url + buildings.geojson); every feature
carries its parcel's block_id.
"""
import argparse
import json
import math
import pathlib
import re

REPO = pathlib.Path(__file__).resolve().parents[2]
ZONE = REPO / 'assets/farm/data/dynamic_farm_starter_zone.json'
CONFIG = REPO / 'modules/dynamic_farm/map/config.json'
EARTH_M = 6371008.8
# The map's landing zoom for a player without a home when config.json has none (dynamic_farm_map.gd FIRST_HOME_ZOOM).
DEFAULT_ZOOM = 18.0


def to_m(lng, lat, lat0):
    """Local metres east / north of (0, lat0): enough for areas and distances inside one neighbourhood."""
    k = math.pi / 180.0 * EARTH_M
    return lng * k * math.cos(math.radians(lat0)), lat * k


def area_m2(ring, lat0):
    pts = [to_m(x, y, lat0) for x, y in ring]
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:]))) / 2.0


def inside(point, ring):
    x, y = point
    hit = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if (yi > y) != (yj > y) and x < xi + (y - yi) * (xj - xi) / (yj - yi):
            hit = not hit
        j = i
    return hit


def interior_point(ring):
    """The ring's centroid when it lies inside, else the middle of the widest inside span on the centroid's row."""
    a = cx = cy = 0.0
    for (x0, y0), (x1, y1) in zip(ring, ring[1:]):
        c = x0 * y1 - x1 * y0
        a += c; cx += (x0 + x1) * c; cy += (y0 + y1) * c
    if abs(a) < 1e-18:
        return None
    centroid = (cx / (3.0 * a), cy / (3.0 * a))
    if inside(centroid, ring):
        return centroid
    y = centroid[1]
    xs = sorted(x0 + (y - y0) * (x1 - x0) / (y1 - y0) for (x0, y0), (x1, y1) in zip(ring, ring[1:]) if (y0 > y) != (y1 > y))
    spans = [(xs[i], xs[i + 1]) for i in range(0, len(xs) - 1, 2)]
    if not spans:
        return None
    left, right = max(spans, key=lambda s: s[1] - s[0])
    return ((left + right) / 2.0, y)


def outer_rings(geometry):
    if geometry.get('type') == 'Polygon':
        return [geometry['coordinates'][0]]
    if geometry.get('type') == 'MultiPolygon':
        return [poly[0] for poly in geometry['coordinates']]
    return []


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--buildings', required=True)
    ap.add_argument('--count', type=int, default=8)
    ap.add_argument('--min-area', type=float, default=120.0, help='smallest building footprint in m² worth lighting up')
    args = ap.parse_args()
    zones = json.loads(ZONE.read_text())['zones']
    config = json.loads(CONFIG.read_text())
    zone = zones[0]
    if zone['dataset_version'] != config['dataset_version']:
        raise SystemExit(f"starter zone is for {zone['dataset_version']}, the map shows {config['dataset_version']}")
    lng0, lat0 = zone['center']
    small = set(zone['too_small'])
    eligible = {pid for pid in zone['parcels'] if pid not in small}
    best = {}  # parcel -> (area, ring)
    for f in json.loads(pathlib.Path(args.buildings).read_text())['features']:
        pid = (f.get('properties') or {}).get('block_id')
        if pid not in eligible:
            continue
        for ring in outer_rings(f.get('geometry') or {}):
            area = area_m2(ring, lat0)
            if area >= args.min_area and area > best.get(pid, (0.0, None))[0]:
                best[pid] = (area, ring)
    c0 = to_m(lng0, lat0, lat0)
    rows = []
    for pid, (area, ring) in best.items():
        p = interior_point(ring)
        if p is None or not inside(p, ring):
            continue
        m = to_m(p[0], p[1], lat0)
        rows.append((math.hypot(m[0] - c0[0], m[1] - c0[1]), pid, p, area))
    rows.sort()
    examples = [[pid, round(p[0], 7), round(p[1], 7)] for _, pid, p, _ in rows[:args.count]]
    if not examples:
        raise SystemExit('no building in the starter zone is big enough')
    first_home = config.get('first_home', {})
    first_home.setdefault('zoom', DEFAULT_ZOOM)
    first_home['examples'] = examples
    config['first_home'] = first_home
    # One example per line keeps the file short and its diffs readable.
    text = json.dumps(config, indent=2)
    text = re.sub(r'\[\s+("p-[^"]+"),\s+(-?[\d.]+),\s+(-?[\d.]+)\s+\]', r'[\1, \2, \3]', text)
    CONFIG.write_text(text + '\n')
    for d, pid, _, area in rows[:args.count]:
        print(f'{pid}: {d:.0f} m from the landing point, building {area:.0f} m²')


if __name__ == '__main__':
    main()

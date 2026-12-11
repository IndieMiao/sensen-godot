// SEN-C-716: the whole city's prepared inputs for the scheme B generator (C-712's prepare712.mjs as a function): the
// dataset footprints with LiDAR heights, street trees, parks, street-side tree slots and lamps, with the same rules as
// C-512 fetch_block.mjs and C-550 fetch_extras.mjs, indexed on a grid so 167,145 footprints finish in seconds.
//
//   prepare(<raw dir from fetch.mjs>, <out dir>, bbox)
//     -> <out>/block.json      { bbox, buildings: [{id, block_id, height_m, height_from, geometry}], trees, parks }
//     -> <out>/slots.geojson   street-side tree slots (fetch_extras: 14 m after each placed lamp, 6 m off the centre line)
//     -> <out>/lamps.geojson   lamps (fetch_extras: every 28 m on both sides, 7 m off the centre line, plus mapped ones)
//     -> <out>/prepare.json    counts
//
// Rules kept from the prototype scripts:
//   heights   the ArcGIS record whose centre falls inside the footprint, else the one whose footprint holds the
//             footprint's centre (sfgis copy first, then sfenv); else the nearest matched neighbour within 30 m; else
//             none (the generator then uses 9 m). "Centre" is the mean of the outer ring's vertices, as fetch_block.
//   trees     DataSF rows with planttype Tree; size from mapdbh.
//   parks     OSM way[leisure=park] rings (fetch_block reads ways only).
//   lamps     fetch_extras places lamps only when fewer than 20 are mapped in its bbox; for one sample block that was
//             always true. Over the whole city OSM has more than 20 mapped lamps, which would switch placement off
//             everywhere; to keep the sample's look city-wide, placed lamps are written everywhere and the mapped ones
//             are added on top (C-712 §1.2).
import { readFileSync, readdirSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';

export function prepare(raw, out, [W, S, E, N]) {
  mkdirSync(out, { recursive: true });
  const lat0 = (S + N) / 2, lon0 = (W + E) / 2;
  const MX = 111320 * Math.cos((lat0 * Math.PI) / 180), MY = 111320;

  function rings(g) { return g.type === 'Polygon' ? [g.coordinates[0]] : g.type === 'MultiPolygon' ? g.coordinates.map((p) => p[0]) : []; }
  function centre(g) { const r = rings(g)[0]; return [r.reduce((a, p) => a + p[0], 0) / r.length, r.reduce((a, p) => a + p[1], 0) / r.length]; }
  function inside([x, y], ring) {
    let c = false;
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const [a, b] = [ring[i], ring[j]];
      if ((a[1] > y) !== (b[1] > y) && x < ((b[0] - a[0]) * (y - a[1])) / (b[1] - a[1]) + a[0]) c = !c;
    }
    return c;
  }
  /** A uniform grid over lon/lat (cell ~ `m` metres). */
  function grid(m) {
    const cx = m / MX, cy = m / MY, cells = new Map();
    const key = (i, j) => `${i},${j}`;
    return {
      add(bbox, item) {
        const [i0, j0, i1, j1] = [Math.floor(bbox[0] / cx), Math.floor(bbox[1] / cy), Math.floor(bbox[2] / cx), Math.floor(bbox[3] / cy)];
        for (let i = i0; i <= i1; i++) for (let j = j0; j <= j1; j++) { const k = key(i, j); if (!cells.has(k)) cells.set(k, []); cells.get(k).push(item); }
      },
      near([x, y], r = 0) {
        const res = new Set();
        const [i0, j0, i1, j1] = [Math.floor((x - r / MX) / cx), Math.floor((y - r / MY) / cy), Math.floor((x + r / MX) / cx), Math.floor((y + r / MY) / cy)];
        for (let i = i0; i <= i1; i++) for (let j = j0; j <= j1; j++) for (const it of cells.get(key(i, j)) ?? []) res.add(it);
        return [...res];
      },
    };
  }
  const bboxOf = (rs) => { const b = [Infinity, Infinity, -Infinity, -Infinity]; for (const r of rs) for (const [x, y] of r) { b[0] = Math.min(b[0], x); b[1] = Math.min(b[1], y); b[2] = Math.max(b[2], x); b[3] = Math.max(b[3], y); } return b; };
  const files = (prefix) => readdirSync(raw).filter((f) => f.startsWith(prefix) && f.endsWith('.json')).sort().map((f) => JSON.parse(readFileSync(join(raw, f), 'utf8')));

  // --- LiDAR records, sfgis first then sfenv (same area_id only once, as fetch_block) ---------------------------------
  const lidarById = new Map();
  for (const [copy, prefix, height] of [['sfgis', 'sfgis_', (p) => p.hgt_median_m], ['sfenv', 'sfenv_', (p) => p.hgt_medi_2]]) {
    for (const fc of files(prefix)) for (const f of fc.features ?? []) {
      const id = String(f.properties.area_id);
      if (lidarById.has(id) || !f.geometry) continue;
      const h = Number(height(f.properties));
      lidarById.set(id, { copy, height_m: Number.isFinite(h) && h > 0 ? h : null, geometry: f.geometry });
    }
  }
  const lidar = [...lidarById.values()].filter((b) => b.height_m);
  const byCentre = grid(50), byShape = grid(50);
  for (const [order, b] of lidar.entries()) {
    b.order = order; b.c = centre(b.geometry); b.rings = rings(b.geometry);
    byCentre.add([...b.c, ...b.c], b); byShape.add(bboxOf(b.rings), b);
  }

  // --- footprints (the r8 dataset, whole city) ------------------------------------------------------------------------
  const dataset = JSON.parse(readFileSync(join(raw, 'buildings.geojson'), 'utf8'));
  const footprints = dataset.features.map((f, i) => ({ f, i, c: centre(f.geometry), rs: rings(f.geometry), hit: null }));
  // first rule: a LiDAR centre inside the footprint (candidates from the footprint's bbox cells); fetch_block takes the
  // first such record in its list order (sfgis before sfenv), kept here with `order`
  let matched = 0;
  for (const fp of footprints) {
    const bb = bboxOf(fp.rs);
    const cand = byCentre.near([(bb[0] + bb[2]) / 2, (bb[1] + bb[3]) / 2], Math.max((bb[2] - bb[0]) * MX, (bb[3] - bb[1]) * MY) / 2 + 1)
      .filter((b) => fp.rs.some((r) => inside(b.c, r))).sort((a, b) => a.order - b.order);
    let hit = cand[0] ?? null;
    if (!hit) hit = byShape.near(fp.c, 0).filter((b) => b.rings.some((r) => inside(fp.c, r))).sort((a, b) => a.order - b.order)[0] ?? null;
    fp.hit = hit;
    if (hit) matched++;
  }
  const buildings = footprints.map((fp) => ({
    id: `${fp.f.properties.block_id}#${fp.i}`, block_id: fp.f.properties.block_id, copy: 'dataset-r8',
    height_m: fp.hit?.height_m ?? null, height_from: fp.hit ? fp.hit.copy : null, geometry: fp.f.geometry, c: fp.c,
  }));
  const near = grid(30);
  for (const b of buildings.filter((x) => x.height_m)) near.add([...b.c, ...b.c], b);
  let neighbour = 0;
  for (const b of buildings.filter((x) => !x.height_m)) {
    let best = null, bd = Infinity;
    for (const o of near.near(b.c, 30)) {
      if (!o.height_m || o.height_from === 'neighbour') continue;
      const d = Math.hypot((o.c[0] - b.c[0]) * MX, (o.c[1] - b.c[1]) * MY);
      if (d < bd) { bd = d; best = o; }
    }
    if (best && bd <= 30) { b.nb = best.height_m; neighbour++; }
  }
  for (const b of buildings) { if (b.nb) Object.assign(b, { height_m: b.nb, height_from: 'neighbour' }); delete b.nb; delete b.c; }

  // --- trees and parks -------------------------------------------------------------------------------------------------
  const trees = files('trees_').flatMap((j) => (j.features ?? []).map((f) => f.attributes))
    .filter((t) => t.planttype === 'Tree' && Number.isFinite(t.longitude) && Number.isFinite(t.latitude))
    .filter((t) => t.longitude >= W && t.longitude <= E && t.latitude >= S && t.latitude <= N)
    .map((t) => ({ lon: t.longitude, lat: t.latitude, dbh: t.mapdbh ?? null }));
  const parksOsm = JSON.parse(readFileSync(join(raw, 'osm_parks.json'), 'utf8'));
  const parks = parksOsm.elements.filter((e) => e.type === 'way' && e.geometry).map((e) => ({ name: e.tags?.name ?? '', ring: e.geometry.map((p) => [p.lon, p.lat]) }));

  writeFileSync(join(out, 'block.json'), JSON.stringify({ bbox: [W, S, E, N], buildings, trees, parks }));

  // --- lamps and tree slots (fetch_extras' placement) -----------------------------------------------------------------
  const osm = JSON.parse(readFileSync(join(raw, 'osm_roads.json'), 'utf8'));
  const R = 6378137, k = Math.PI / 180;
  const to = ([lon, lat]) => [(lon - lon0) * k * R * Math.cos(lat0 * k), (lat - lat0) * k * R];
  const from = ([x, y]) => [+(lon0 + x / (k * R * Math.cos(lat0 * k))).toFixed(7), +(lat0 + y / (k * R)).toFixed(7)];
  const mapped = osm.elements.filter((x) => x.type === 'node' && x.tags?.highway === 'street_lamp').map((x) => [x.lon, x.lat]);
  const lamps = [], slots = [];
  let roadM = 0;
  for (const way of osm.elements.filter((x) => x.type === 'way' && x.tags?.highway)) {
    const pts = way.geometry.map((p) => to([p.lon, p.lat]));
    let carry = 14;
    for (let i = 0; i + 1 < pts.length; i++) {
      const [a, b] = [pts[i], pts[i + 1]];
      const len = Math.hypot(b[0] - a[0], b[1] - a[1]);
      if (len < 1e-3) continue;
      roadM += len;
      const [ux, uy] = [(b[0] - a[0]) / len, (b[1] - a[1]) / len];
      for (let t = carry; t < len; t += 28) {
        for (const side of [1, -1]) {
          const off = side * 7;
          const ll = from([a[0] + ux * t - uy * off, a[1] + uy * t + ux * off]);
          if (ll[0] >= W && ll[0] <= E && ll[1] >= S && ll[1] <= N) lamps.push(ll);
          if (t + 14 < len) { const q = from([a[0] + ux * (t + 14) - uy * side * 6, a[1] + uy * (t + 14) + ux * side * 6]); if (q[0] >= W && q[0] <= E && q[1] >= S && q[1] <= N) slots.push(q); }
        }
      }
      carry = (carry - len) % 28; if (carry < 0) carry += 28;
    }
  }
  const pointFc = (cs) => JSON.stringify({ type: 'FeatureCollection', features: cs.map((c) => ({ type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: c } })) });
  writeFileSync(join(out, 'slots.geojson'), pointFc(slots));
  writeFileSync(join(out, 'lamps.geojson'), pointFc([...lamps, ...mapped]));
  const summary = {
    footprints: buildings.length, lidar_records: lidarById.size, lidar_with_height: lidar.length,
    height_from: { lidar: matched, neighbour, default_9m: buildings.length - matched - neighbour },
    trees: trees.length, parks: parks.length, road_km: +(roadM / 1000).toFixed(1),
    lamps_placed: lamps.length, lamps_mapped: mapped.length, slots: slots.length,
  };
  writeFileSync(join(out, 'prepare.json'), JSON.stringify(summary, null, 1));
  return summary;
}

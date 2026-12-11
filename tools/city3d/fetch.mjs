// SEN-C-716: the whole city's inputs for the scheme B generator, fetched once and kept byte-for-byte in <raw dir>
// (as C-712's fetch712.mjs; a file already there is not fetched again).
//
// - LiDAR heights: the City's two ArcGIS Online copies of DataSF Building Footprints (sfgis weekly copy, SF Environment
//   copy), every row, only area_id + height + footprint (as C-512 fetch_block.mjs, which read one bbox).
// - Street trees: DataSF Street Tree List, the City's ArcGIS daily copy (every row it has).
// - Parks and roads: OpenStreetMap via Overpass (ODbL), the dataset's whole-city bounds: way[leisure=park] (as
//   fetch_block.mjs) and the six road classes + street_lamp nodes (as C-550 fetch_extras.mjs).
// - The dataset's own footprints (buildings.geojson of the configured r8 release), which the game draws and the
//   chunks are cut from.
import { mkdirSync, writeFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const ARCGIS = 'https://services.arcgis.com/Zs2aNLFN00jrS4gG/arcgis/rest/services';

async function get(url, init, tries = 6) {
  try {
    const res = await fetch(url, init);
    if (res.ok) return Buffer.from(await res.arrayBuffer());
    if (tries <= 1) throw new Error(`${res.status} ${url}`);
  } catch (e) { if (tries <= 1) throw e; }
  await new Promise((r) => setTimeout(r, 5000));
  return get(url, init, tries - 1);
}

async function pages(raw, layer, params, name, log) {
  for (let offset = 0, page = 0; ; offset += 2000, page++) {
    const file = join(raw, `${name}_${String(page).padStart(3, '0')}.json`);
    if (existsSync(file)) continue;
    const q = new URLSearchParams({ where: '1=1', outSR: '4326', resultRecordCount: '2000', resultOffset: String(offset), orderByFields: 'OBJECTID ASC', ...params });
    const text = await get(`${ARCGIS}/${layer}/FeatureServer/0/query?${q}`);
    const j = JSON.parse(text.toString('utf8'));
    const n = (j.features ?? []).length;
    if (!n) break;
    writeFileSync(file, text);
    log(`${name} page ${page}: ${n}`);
    if (n < 2000 && !j.exceededTransferLimit && !j.properties?.exceededTransferLimit) break;
  }
}

/** Fetches what is missing in `raw`. `bbox` [W, S, E, N] bounds the Overpass queries; `buildingsUrl` is the dataset's. */
export async function fetchInputs(raw, { bbox, buildingsUrl, overpass = 'https://overpass-api.de/api/interpreter', log = console.log }) {
  mkdirSync(raw, { recursive: true });
  const [W, S, E, N] = bbox;
  const dataset = join(raw, 'buildings.geojson');
  if (!existsSync(dataset)) { writeFileSync(dataset, await get(buildingsUrl)); log('buildings.geojson written'); }
  await pages(raw, 'Building_Footprints_from_DataSF_pulled_weekly_', { outFields: 'area_id,hgt_median_m', f: 'geojson', geometryPrecision: '7' }, 'sfgis', log);
  await pages(raw, 'Buildings_filtered', { outFields: 'area_id,hgt_medi_2', f: 'geojson', geometryPrecision: '7', orderByFields: 'FID ASC' }, 'sfenv', log);
  await pages(raw, 'Street_Tree_List_from_DataSF_pulled_daily_', { outFields: 'planttype,longitude,latitude,mapdbh', f: 'json' }, 'trees', log);
  for (const [name, q] of [
    ['osm_parks', `[out:json][timeout:300];way[leisure=park](${S},${W},${N},${E});out geom;`],
    ['osm_roads', `[out:json][timeout:300];(way[highway~"^(primary|secondary|tertiary|residential|unclassified|living_street)$"](${S},${W},${N},${E});node[highway=street_lamp](${S},${W},${N},${E}););out geom;`],
  ]) {
    const file = join(raw, `${name}.json`);
    if (existsSync(file)) continue;
    // Overpass may answer 504 under load: get() retries, and a rerun keeps what was fetched.
    writeFileSync(file, await get(overpass, { method: 'POST', headers: { 'User-Agent': 'sensen-city3d/1.0' }, body: new URLSearchParams({ data: q }) }));
    log(`${name} written`);
  }
  if (!existsSync(join(raw, 'fetched_at.txt'))) writeFileSync(join(raw, 'fetched_at.txt'), `${new Date().toISOString()}\n`);
}

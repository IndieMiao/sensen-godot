// SEN-C-716: the scheme B models (C-584 §5 `tile563_nomarks_srcz16`), the C-563 ④ v3 generator (stylize3.mjs, run
// city-wide by C-712's stylize712.mjs) in palette 乙 (palette.mjs):
//
//   - a chunk's buildings: walls, parapet/coping, roofs and shop windows in ONE material on one texture atlas
//     (window bands with the wall colour baked in, flat colours as palette patches), walls cut into slices of at
//     most 4 storeys so V stays inside a band; the emissive atlas (lit windows, lit shops, the faint coping rim) at
//     half resolution;
//   - the chunk's roof gear in its own GLB (drawn from zoom 18 by the client);
//   - three tree variants, full and low detail, and the street lamp, shared by every chunk and drawn instanced on
//     points by the client.
//
// The geometry rules (footprint cleaning, heights, parapets, window grid, shop fronts, gear placement and its random
// sequence) are stylize3's. What palette 乙 changed: walls by height tier (1-3 / 4-6 / 7+ storeys or a big footprint),
// three roof tones by share, one lit-window share per band (35-45%), the sheet's window, coping, gear and tree colours.
import earcut from 'earcut';
import { MeshBuilder, png } from './glb.mjs';
import { BIG_FOOTPRINT_M2, GEAR, GLOW, LAMP, LEAVES, LIT_RATES, ROOFS, SHOP, TRIM, TRUNK, WALLS, WINDOW_DARK, WINDOW_LIT } from './palette.mjs';

export function hash(s) {
  let h = 2166136261;
  for (const ch of String(s)) h = Math.imul(h ^ ch.charCodeAt(0), 16777619);
  return ((h >>> 0) % 100000) / 100000;
}
export function rng(seed) {
  let x = Math.floor(hash(seed) * 2 ** 31) || 1;
  return () => ((x = Math.imul(x, 48271) % 2147483647) & 0x7fffffff) / 2147483647;
}
const rgb = (hex) => [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16));

// --- the atlas -----------------------------------------------------------------------------------------------------
const AW = 128, AH = 1024, BAND = 64, CELL = 16; // 8 bays x 4 storeys per window band, 16 px per bay and storey
const BAYS = AW / CELL, STOREYS = BAND / CELL;
const PAL_Y = 12 * BAND, PATCH = 16, PER_ROW = AW / PATCH;
const STYLES = [
  { id: 'pair', win: [[0.14, 0.40, 0.22, 0.78], [0.60, 0.86, 0.22, 0.78]] },
  { id: 'square', win: [[0.22, 0.78, 0.28, 0.74]] },
  { id: 'tall', win: [[0.32, 0.68, 0.12, 0.86]] },
  { id: 'ribbon', win: [[0.04, 0.96, 0.30, 0.72]] },
];
/** Every wall colour, low tier first. */
export const ALL_WALLS = [...WALLS.low, ...WALLS.mid, ...WALLS.high];
/**
 * The 12 window bands of the atlas: wall colour k with style k % 4 (k = 0..6), then walls 0..4 once more with style
 * (k + 2) % 4, so most walls come in two window styles; lit shares 35 / 40 / 45% in turn.
 */
export const BANDS = Array.from({ length: 12 }, (_, k) => {
  const wall = k < ALL_WALLS.length ? k : k - ALL_WALLS.length;
  const style = k < ALL_WALLS.length ? k % 4 : (wall + 2) % 4;
  return { wall, style, lit: LIT_RATES[k % LIT_RATES.length] };
});
/** Palette patch order: the wall colours (plain wall for low parapets), the roofs, then coping and shop glass. */
const PALETTE = [...ALL_WALLS.map((c, i) => [`wall${i}`, c]), ...ROOFS.map(([c], i) => [`roof${i}`, c]), ['trim', TRIM], ...Object.entries(SHOP)];
const PATCH_OF = new Map(PALETTE.map(([k], i) => [k, i]));

/** Base (AW x AH) and emissive (AW/2 x AH/2) atlases, 4 x 4 supersampled so the 16 px window frames stay soft. */
function atlases() {
  const base = new Uint8Array(AW * AH * 4), glow = new Uint8Array((AW / 2) * (AH / 2) * 4);
  const glowFull = new Float32Array(AW * AH * 3);
  const [frame, lit, dark, litGlow] = [rgb(TRIM), rgb(WINDOW_LIT), rgb(WINDOW_DARK), rgb(GLOW.window)];
  for (const [k, band] of BANDS.entries()) {
    const style = STYLES[band.style], wall = rgb(ALL_WALLS[band.wall]);
    const rand = rng(`${style.id}${band.lit}${k}`);
    const on = Array.from({ length: BAYS * STOREYS * style.win.length }, () => rand() < band.lit);
    for (let y = 0; y < BAND; y++) for (let x = 0; x < AW; x++) {
      const acc = [0, 0, 0], gacc = [0, 0, 0];
      for (let sy = 0; sy < 4; sy++) for (let sx = 0; sx < 4; sx++) {
        const px = x + (sx + 0.5) / 4, py = y + (sy + 0.5) / 4;
        const [cx, cy] = [(px % CELL) / CELL, (py % CELL) / CELL];
        let c = wall, g = [0, 0, 0];
        for (const [w, [x0, x1, y0, y1]] of style.win.entries()) {
          if (cx < x0 || cx > x1 || cy < y0 || cy > y1) continue;
          const edge = cx < x0 + 0.05 || cx > x1 - 0.05 || cy < y0 + 0.05 || cy > y1 - 0.05;
          const bay = Math.floor(py / CELL) * BAYS + Math.floor(px / CELL);
          if (edge) c = frame;
          else if (on[bay * style.win.length + w]) { c = lit; g = litGlow; }
          else c = dark;
          break;
        }
        for (let i = 0; i < 3; i++) { acc[i] += c[i]; gacc[i] += g[i]; }
      }
      const i = ((k * BAND + y) * AW + x) * 4;
      base.set([...acc.map((v) => Math.round(v / 16)), 255], i);
      glowFull.set(gacc.map((v) => v / 16), ((k * BAND + y) * AW + x) * 3);
    }
  }
  for (const [n, [key, hex]] of PALETTE.entries()) {
    const [x0, y0] = [(n % PER_ROW) * PATCH, PAL_Y + Math.floor(n / PER_ROW) * PATCH];
    const g = GLOW[key] ? rgb(GLOW[key]) : [0, 0, 0];
    for (let y = y0; y < y0 + PATCH; y++) for (let x = x0; x < x0 + PATCH; x++) {
      base.set([...rgb(hex), 255], (y * AW + x) * 4);
      glowFull.set(g, (y * AW + x) * 3);
    }
  }
  // Unused rows: the coping colour (never sampled, keeps the mips light).
  for (let y = PAL_Y + Math.ceil(PALETTE.length / PER_ROW) * PATCH; y < AH; y++) for (let x = 0; x < AW; x++) base.set([...rgb(TRIM), 255], (y * AW + x) * 4);
  for (let y = 0; y < AH / 2; y++) for (let x = 0; x < AW / 2; x++) {
    const s = [0, 0, 0];
    for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [1, 1]]) for (let i = 0; i < 3; i++) s[i] += glowFull[((2 * y + dy) * AW + 2 * x + dx) * 3 + i];
    glow.set([...s.map((v) => Math.round(v / 4)), 255], (y * (AW / 2) + x) * 4);
  }
  return { base: png(AW, AH, base), emissive: png(AW / 2, AH / 2, glow) };
}
let ATLAS = null;
export const atlas = () => (ATLAS ??= atlases());
/** UV of a palette patch's centre. */
function patchUv(key) {
  const n = PATCH_OF.get(key);
  return [((n % PER_ROW) * PATCH + PATCH / 2) / AW, (PAL_Y + Math.floor(n / PER_ROW) * PATCH + PATCH / 2) / AH];
}
const flatUv = (key, count) => Array.from({ length: count }, () => patchUv(key));

/** A tiny palette texture (16 px patches in a row) for the gear and tree GLBs. */
function palette(colours) {
  const w = 16 * colours.length, h = 16, px = new Uint8Array(w * h * 4);
  for (const [n, hex] of colours.entries()) for (let y = 0; y < h; y++) for (let x = n * 16; x < n * 16 + 16; x++) px.set([...rgb(hex), 255], (y * w + x) * 4);
  return { png: png(w, h, px), uv: (n) => [(n * 16 + 8) / w, 0.5] };
}

// --- geometry helpers (as in stylize2.mjs) -------------------------------------------------------------------------
function area(ring) {
  let a = 0;
  for (let i = 0; i < ring.length; i++) { const [p, q] = [ring[i], ring[(i + 1) % ring.length]]; a += p[0] * q[1] - q[0] * p[1]; }
  return a / 2;
}
export function inside([x, y], ring) {
  let c = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [a, b] = [ring[i], ring[j]];
    if ((a[1] > y) !== (b[1] > y) && x < ((b[0] - a[0]) * (y - a[1])) / (b[1] - a[1]) + a[0]) c = !c;
  }
  return c;
}
function simplify(pts, tol) {
  if (pts.length < 3) return pts;
  const [a, b] = [pts[0], pts.at(-1)];
  const len = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1e-9;
  let best = -1, far = 0;
  for (let i = 1; i < pts.length - 1; i++) {
    const d = Math.abs((b[0] - a[0]) * (a[1] - pts[i][1]) - (a[0] - pts[i][0]) * (b[1] - a[1])) / len;
    if (d > far) { far = d; best = i; }
  }
  return far <= tol ? [a, b] : [...simplify(pts.slice(0, best + 1), tol).slice(0, -1), ...simplify(pts.slice(best), tol)];
}
function clean(ring, outer) {
  let out = [];
  for (const p of ring) if (!out.length || Math.hypot(p[0] - out.at(-1)[0], p[1] - out.at(-1)[1]) > 0.05) out.push(p);
  while (out.length > 1 && Math.hypot(out[0][0] - out.at(-1)[0], out[0][1] - out.at(-1)[1]) <= 0.05) out.pop();
  if (out.length > 4) {
    const far = out.reduce((k, p, i) => (Math.hypot(p[0] - out[0][0], p[1] - out[0][1]) > Math.hypot(out[k][0] - out[0][0], out[k][1] - out[0][1]) ? i : k), 0);
    const simple = [...simplify(out.slice(0, far + 1), 0.3).slice(0, -1), ...simplify([...out.slice(far), out[0]], 0.3).slice(0, -1)];
    if (simple.length >= 3) out = simple;
  }
  if ((area(out) > 0) !== outer) out.reverse();
  return out;
}
function inset(ring, d) {
  const n = ring.length, out = [];
  for (let i = 0; i < n; i++) {
    const [p0, p1, p2] = [ring[(i - 1 + n) % n], ring[i], ring[(i + 1) % n]];
    const e1 = [p1[0] - p0[0], p1[1] - p0[1]], e2 = [p2[0] - p1[0], p2[1] - p1[1]];
    const l1 = Math.hypot(...e1) || 1, l2 = Math.hypot(...e2) || 1;
    const n1 = [-e1[1] / l1, e1[0] / l1], n2 = [-e2[1] / l2, e2[0] / l2];
    const m = [n1[0] + n2[0], n1[1] + n2[1]], ml = Math.hypot(...m) || 1;
    const cos = (m[0] * n1[0] + m[1] * n1[1]) / ml;
    const k = Math.min(d / Math.max(cos, 0.35), d * 2.5);
    out.push([p1[0] + (m[0] / ml) * k, p1[1] + (m[1] / ml) * k]);
  }
  return out;
}
/** A box with every face on one palette UV (gear GLB). */
function box(mesh, uv, cx, cn, u0, w, d, h, yaw = 0) {
  const c = Math.cos(yaw), s = Math.sin(yaw);
  const p = (x, y) => [cx + x * c - y * s, cn + x * s + y * c];
  const ring = [p(-w / 2, -d / 2), p(w / 2, -d / 2), p(w / 2, d / 2), p(-w / 2, d / 2)];
  for (let i = 0; i < 4; i++) {
    const [q, r] = [ring[i], ring[(i + 1) % 4]];
    mesh.face('m', [[q[0], q[1], u0], [r[0], r[1], u0], [r[0], r[1], u0 + h], [q[0], q[1], u0 + h]], null, undefined, [uv, uv, uv, uv]);
  }
  mesh.face('m', ring.map(([x, y]) => [x, y, u0 + h]), null, undefined, [uv, uv, uv, uv]);
}

const GEAR_PAL = palette([GEAR.gear, GEAR.gear_dark, GEAR.tank, GEAR.sky]);
const GU = { gear: GEAR_PAL.uv(0), gear_dark: GEAR_PAL.uv(1), tank: GEAR_PAL.uv(2), sky: GEAR_PAL.uv(3) };

/** The palette 乙 tier of a building: 1-3 storeys low, 4-6 mid, 7 or more (or a big footprint) high. */
export function tier(storeys, footprintM2) {
  if (storeys >= 7 || footprintM2 >= BIG_FOOTPRINT_M2) return 'high';
  return storeys >= 4 ? 'mid' : 'low';
}
/** The atlas band of a building: a wall colour of its tier, then one of that colour's window styles. */
export function bandOf(key, storeys, footprintM2) {
  const colours = WALLS[tier(storeys, footprintM2)];
  const wall = ALL_WALLS.indexOf(colours[Math.floor(hash(`${key}c`) * colours.length)]);
  const options = BANDS.flatMap((b, k) => (b.wall === wall ? [k] : []));
  return options[Math.floor(hash(`${key}s`) * options.length)];
}
/** One of the three roof tones by their shares. */
export function roofOf(key) {
  let t = hash(`${key}r`);
  for (const [i, [, share]] of ROOFS.entries()) { if (t < share) return i; t -= share; }
  return 0;
}

/**
 * One building into `mesh` (the atlas material 'm') and its roof gear into `gearMesh` (palette material 'm'), in
 * east/north metres around the chunk's centre. Returns the highest point it put up (parapet or gear), for the client's
 * coloured parcel boxes, which must cover it.
 */
export function building(mesh, gearMesh, rings, h, key) {
  rings = rings.map((r, i) => clean(r, i === 0)).filter((r) => r.length >= 3);
  if (!rings.length) return 0;
  const rand = rng(key);
  const bay = 2.6 + hash(`${key}b`) * 1.2, storey = 3.0 + hash(`${key}f`) * 0.6;
  const roofArea = Math.abs(area(rings[0]));
  const ci = bandOf(key, Math.max(1, Math.round(h / storey)), roofArea);
  const parapet = roofArea < 60 ? 0.25 : 0.6 + hash(`${key}p`) * 0.5;
  const top = h + parapet;
  let highest = top;
  const shopH = h > 7 && hash(`${key}g`) < 0.7 ? 3.4 : 0;
  const phase = Math.floor(hash(`${key}v`) * STOREYS); // which atlas storey row the first storey uses
  const vEdge = 0.5 / AH; // keep half a texel inside the band
  const bandTop = (ci * BAND) / AH + vEdge, bandH = BAND / AH - 2 * vEdge;
  const U = bay * BAYS;
  const wallPatch = patchUv(`wall${BANDS[ci].wall}`), trim = patchUv('trim');
  const z0 = shopH, zTop = Math.max(z0, h - 0.2); // windows up to just under the roof line, as stylize2 did
  // Slice boundaries: every 4 storeys of the atlas, starting `phase` storeys into a band.
  const cuts = [z0];
  for (let z = z0 + (STOREYS - phase) * storey; z < zTop - 0.01; z += STOREYS * storey) cuts.push(z);
  cuts.push(zTop);
  // v of height z inside its slice (slice bottom at zb, which sits at storey row r0 of the band).
  const vAt = (z, zb, r0) => bandTop + bandH * (1 - (r0 + (z - zb) / storey) / STOREYS);
  for (const [ri, ring] of rings.entries()) {
    let along = Math.floor(hash(`${key}u${ri}`) * BAYS) * bay;
    for (let i = 0; i < ring.length; i++) {
      const [a, b] = [ring[i], ring[(i + 1) % ring.length]];
      const [dx, dy] = [b[0] - a[0], b[1] - a[1]];
      const len = Math.hypot(dx, dy);
      if (len < 0.05) continue;
      const [nx, ny] = [dy / len, -dx / len];
      if (shopH && ri === 0) {
        mesh.face('m', [[a[0], a[1], 0], [b[0], b[1], 0], [b[0], b[1], shopH], [a[0], a[1], shopH]], null, undefined, flatUv('trim', 4));
        if (len > 3) {
          const p = (t, z) => [a[0] + (dx / len) * t + nx * 0.06, a[1] + (dy / len) * t + ny * 0.06, z];
          for (let t = 0.6; t + 2.2 < len - 0.4; t += 3.2) mesh.face('m', [p(t, 0.4), p(t + 2.4, 0.4), p(t + 2.4, 2.7), p(t, 2.7)], null, undefined, flatUv(rand() < 0.6 ? 'shop_lit' : 'shop', 4));
        }
      }
      const [u0, u1] = [along / U, (along + len) / U];
      for (let s = 0; s + 1 < cuts.length; s++) {
        const [zb, zt] = [cuts[s], cuts[s + 1]];
        if (zt - zb < 0.01) continue;
        const r0 = s === 0 ? phase : 0;
        const [vb, vt] = [vAt(zb, zb, r0), vAt(zt, zb, r0)];
        // The last slice runs up to the top of the parapet with the texture squeezed a little, as stylize2 did (no extra quad).
        const zq = s + 2 === cuts.length ? top : zt;
        mesh.face('m', [[a[0], a[1], zb], [b[0], b[1], zb], [b[0], b[1], zq], [a[0], a[1], zq]], null, undefined, [[u0, vb], [u1, vb], [u1, vt], [u0, vt]]);
      }
      if (cuts.length < 2 || zTop - z0 < 0.01) mesh.face('m', [[a[0], a[1], z0], [b[0], b[1], z0], [b[0], b[1], top], [a[0], a[1], top]], null, undefined, [wallPatch, wallPatch, wallPatch, wallPatch]);
      along += len;
    }
  }
  const outer = rings[0];
  const inner = inset(outer, Math.min(0.45, Math.sqrt(roofArea) * 0.05));
  for (let i = 0; i < outer.length; i++) {
    const j = (i + 1) % outer.length;
    const [a, b, c, d] = [outer[i], outer[j], inner[j], inner[i]];
    mesh.face('m', [[a[0], a[1], top], [b[0], b[1], top], [c[0], c[1], top], [d[0], d[1], top]], null, [0, 0, 1], [trim, trim, trim, trim]);
    if (parapet > 0.3) mesh.face('m', [[d[0], d[1], h], [c[0], c[1], h], [c[0], c[1], top], [d[0], d[1], top]].reverse(), null, undefined, [trim, trim, trim, trim]);
  }
  const roofRings = [inner, ...rings.slice(1)];
  const flat = roofRings.flat();
  const holes = [];
  let count = 0;
  for (const r of roofRings.slice(0, -1)) holes.push((count += r.length));
  const tris = earcut(flat.flat(), holes, 2);
  for (let t = 0; t < tris.length; t += 3) {
    const [p, q, r] = [flat[tris[t]], flat[tris[t + 1]], flat[tris[t + 2]]];
    if ((q[0] - p[0]) * (r[1] - p[1]) - (r[0] - p[0]) * (q[1] - p[1]) < 0) [tris[t + 1], tris[t + 2]] = [tris[t + 2], tris[t + 1]];
  }
  mesh.face('m', flat.map(([x, y]) => [x, y, h]), tris, [0, 0, 1], flatUv(`roof${roofOf(key)}`, flat.length));
  // roof gear: same placement and random sequence as stylize2.mjs, into the gear mesh
  const xs = inner.map((p) => p[0]), ys = inner.map((p) => p[1]);
  const fits = (c, s) => [[-s, -s], [s, -s], [s, s], [-s, s]].every(([u, v]) => inside([c[0] + u, c[1] + v], inner));
  const pick = () => [Math.min(...xs) + rand() * (Math.max(...xs) - Math.min(...xs)), Math.min(...ys) + rand() * (Math.max(...ys) - Math.min(...ys))];
  const gear = roofArea > 120 ? Math.min(6, 1 + Math.floor(roofArea / 300)) : 0;
  for (let k = 0, tries = 0; k < gear && tries < 60; tries++) {
    const c = pick(), kind = rand();
    if (kind < 0.5) { const s = 0.9 + rand() * 1.2; if (!fits(c, s * 1.1)) continue;
      const w = s * 1.6, d = s * 1.1, hh = 0.7 + rand() * 0.8, yaw = rand() * 0.2;
      box(gearMesh, GU.gear, c[0], c[1], h, w, d, hh, yaw); box(gearMesh, GU.gear_dark, c[0], c[1], h + hh, w * 0.5, d * 0.5, 0.25, yaw);
      highest = Math.max(highest, h + hh + 0.25);
    } else if (kind < 0.7 && h > 12) { if (!fits(c, 1.6)) continue;
      box(gearMesh, GU.gear_dark, c[0], c[1], h, 2.2, 2.2, 1.2);
      for (let s = 0; s < 8; s++) { const [a0, a1] = [(s / 8) * Math.PI * 2, ((s + 1) / 8) * Math.PI * 2];
        const p = (a, z) => [c[0] + Math.cos(a) * 1.3, c[1] + Math.sin(a) * 1.3, z];
        gearMesh.face('m', [p(a0, h + 1.2), p(a1, h + 1.2), p(a1, h + 3.4), p(a0, h + 3.4)], null, undefined, [GU.tank, GU.tank, GU.tank, GU.tank]); }
      gearMesh.face('m', Array.from({ length: 8 }, (_, s) => [c[0] + Math.cos((s / 8) * Math.PI * 2) * 1.3, c[1] + Math.sin((s / 8) * Math.PI * 2) * 1.3, h + 3.4]), null, undefined, Array(8).fill(GU.tank));
      highest = Math.max(highest, h + 3.4);
    } else if (kind < 0.85) { if (!fits(c, 1.8)) continue; box(gearMesh, GU.gear, c[0], c[1], h, 2.6, 3.2, 2.4); box(gearMesh, GU.gear, c[0], c[1], h + 2.4, 2.8, 3.4, 0.2); highest = Math.max(highest, h + 2.6); }
    else { if (!fits(c, 1.4)) continue; box(gearMesh, GU.sky, c[0], c[1], h, 2.4, 1.6, 0.35); highest = Math.max(highest, h + 0.35); }
    k++;
  }
  return highest;
}

/** A chunk's building and gear meshes, ready for buildings to be added. */
export function chunkMeshes() {
  const mesh = new MeshBuilder(), gear = new MeshBuilder();
  mesh.material('m', '#ffffff', null, atlas());
  gear.material('m', '#ffffff', null, { base: GEAR_PAL.png });
  return { mesh, gear };
}

// --- trees: three variants, full and low detail, drawn instanced on points ----------------------------------------
const TREE_PAL = palette([...LEAVES, TRUNK]);
const ICO = (() => {
  const t = (1 + Math.sqrt(5)) / 2;
  const v = [[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]]
    .map((p) => p.map((c) => c / Math.hypot(...p)));
  const f = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
    [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]];
  return { v, f };
})();
function blob(mesh, shape, uv, x, y, z, r, sq) {
  // shape vertices are (x, up, south) like ICO in stylize2: map to ENU (x, -south, up)
  for (const tri of shape.f) mesh.face('m', tri.map((i) => { const [vx, vy, vz] = shape.v[i]; return [x + vx * r, y - vz * r, z + vy * r * sq]; }), null, undefined, [uv, uv, uv]);
}
/** The reference tree: crown radius 4.8 m, trunk 3 m; the client scales it per tree by size. */
const TREE_R = 4.8, TREE_TRUNK = 3.0;
export function treeModel(variant, low) {
  const mesh = new MeshBuilder();
  mesh.material('m', '#ffffff', null, { base: TREE_PAL.png });
  const rand = rng(`tree${variant}`);
  const [r, trunk] = [TREE_R, TREE_TRUNK];
  const sides = low ? 3 : 4, tr = TREE_PAL.uv(3);
  for (let i = 0; i < sides; i++) {
    const [a0, a1] = [(i / sides) * Math.PI * 2, ((i + 1) / sides) * Math.PI * 2];
    const p = (a, z) => [Math.cos(a) * 0.28, Math.sin(a) * 0.28, z];
    mesh.face('m', [p(a0, 0), p(a1, 0), p(a1, trunk + r * 0.5), p(a0, trunk + r * 0.5)], null, undefined, [tr, tr, tr, tr]);
  }
  const l0 = TREE_PAL.uv(variant % 3), l1 = TREE_PAL.uv((variant + 1) % 3);
  if (low) { blob(mesh, ICO, l0, 0, 0, trunk + r * 0.8, r * 1.1, 0.85); return mesh; }
  blob(mesh, ICO, l0, 0, 0, trunk + r * 0.8, r, 0.85);
  const n = 1 + (variant % 2);
  for (let k = 0; k < n; k++) { const a = rand() * Math.PI * 2; blob(mesh, ICO, l1, Math.cos(a) * r * 0.55, Math.sin(a) * r * 0.55, trunk + r * (0.6 + rand() * 0.5), r * (0.55 + rand() * 0.2), 0.9); }
  return mesh;
}

/** The C-550 street lamp (stylize2.mjs lamp()): pole, arm and a glowing head. */
export function lampModel() {
  const mesh = new MeshBuilder();
  mesh.material('lamp_pole', LAMP.pole);
  mesh.material('lamp_head', LAMP.head, LAMP.head_glow);
  mesh.box('lamp_pole', 0, 0, 0, 0.18, 0.18, 4.2);
  mesh.box('lamp_pole', 0.35, 0, 4.1, 0.9, 0.14, 0.12);
  mesh.box('lamp_head', 0.7, 0, 3.75, 0.5, 0.5, 0.38);
  return mesh;
}

/** The shared models the client packages (tools/android/overlay/city_models), file name to GLB. */
export function sharedModels() {
  const out = new Map();
  for (const lvl of ['hi', 'lo']) for (const v of [0, 1, 2]) out.set(`gensen_city_tree_${lvl}_${v}.glb`, treeModel(v, lvl === 'lo').glb());
  out.set('gensen_city_lamp.glb', lampModel().glb());
  return out;
}

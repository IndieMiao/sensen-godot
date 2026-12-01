/**
 * C-312：地块范围查询给地图微缩模型的精简字段（map_mini.ts）。档位按已开垦格数分 3 档、分界可配置；
 * 只列地图显示类型名单里的建筑（主屋、鸡舍、牛棚、羊圈），位置是占地中心的格坐标，朝向是转了几个 90°；
 * 井、田块、作物、背包等不给；字段大小有上限。HTTP 场景（两套存储、旧客户端字段不变）在 parcels.test.ts。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { DEFAULT_MAP_MINI, mapMini, miniTier, type MiniSource } from '../../src/parcels/map_mini.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const raw = () => JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));
const DS = 'sf-dynamic-farm-20261118-r4';
const building = (type: string, x: number, y: number, rotation: number, extra: object = {}) => {
  const r = rules.buildings[type];
  return { id: 1, type, model: r.model, x, y, width: r.width, depth: r.depth, rotation, built_at: 0, ...(r.cutouts ? { cutouts: r.cutouts } : {}), ...extra };
};
const src = (buildings: unknown, tilled = 0, extra: Partial<MiniSource> = {}): MiniSource => ({ dataset_version: DS, tilled, buildings, house: null, ...extra });

describe('map_mini rules (C-312)', () => {
  it('ships the four main building types and the tier bounds 9 / 36 tilled cells, at most 5 buildings a parcel', () => {
    expect(rules.map_mini).toEqual({ types: ['cottage', 'coop', 'barn', 'sheep_pen'], tier_min_tilled: [9, 36], max_buildings: 5 });
    expect(rules.map_mini).toEqual(DEFAULT_MAP_MINI);
    expect(rules.map_mini!.types).not.toContain('well');
  });

  it('a rules file without map_mini gets the defaults', () => {
    const r = raw();
    delete r.map_mini;
    expect(parseParcelRules(r).map_mini).toEqual(DEFAULT_MAP_MINI);
  });

  it('rejects unknown or repeated types, bounds that do not rise, and a bad building cap', () => {
    const bad = (m: unknown) => () => parseParcelRules({ ...raw(), map_mini: m });
    const ok = { types: ['cottage'], tier_min_tilled: [1, 2], max_buildings: 1 };
    expect(() => parseParcelRules({ ...raw(), map_mini: ok })).not.toThrow();
    expect(bad({ ...ok, types: ['castle'] })).toThrow(/map_mini.types/);
    expect(bad({ ...ok, types: ['cottage', 'cottage'] })).toThrow(/map_mini.types/);
    expect(bad({ ...ok, tier_min_tilled: [5, 5] })).toThrow(/tier_min_tilled/);
    expect(bad({ ...ok, tier_min_tilled: [0, 5] })).toThrow(/tier_min_tilled/);
    expect(bad({ ...ok, tier_min_tilled: [5] })).toThrow(/tier_min_tilled/);
    expect(bad({ ...ok, max_buildings: 0 })).toThrow(/max_buildings/);
    expect(bad({ ...ok, max_buildings: 17 })).toThrow(/max_buildings/);
    expect(bad([])).toThrow(/map_mini/);
  });
});

describe('mapMini (C-312)', () => {
  it('tiers by tilled cells: under 9 is 1, 9–35 is 2, 36 and up is 3; the bounds come from the rules', () => {
    const m = rules.map_mini!;
    expect([0, 8, 9, 35, 36, 8192].map(n => miniTier(m, n))).toEqual([1, 1, 2, 2, 3, 3]);
    expect([0, 1, 2].map(n => miniTier({ ...m, tier_min_tilled: [1, 2] }, n))).toEqual([1, 2, 3]);
    expect(mapMini({ ...rules, map_mini: { ...m, tier_min_tilled: [1, 2] } }, src([], 1), DS).tier).toBe(2);
  });

  it('lists only the main buildings: footprint centre in save cells (width and depth swap when turned 1 or 3) and quarter turns', () => {
    const farm = [
      building('well', 20, 20, 0),
      building('cottage', 9, 9, 0),              // 3×3
      building('coop', 30, 2, 1),                // 7×5 turned → 5×7
      building('barn', 2, 40, 3),                // 11×6 turned → 6×11
      building('sheep_pen', 12, 30, 2),          // 6×6
    ];
    expect(mapMini(rules, src(farm, 12), DS)).toEqual({ tier: 2, buildings: [
      ['cottage', 10.5, 10.5, 0], ['coop', 32.5, 5.5, 1], ['barn', 5, 45.5, 3], ['sheep_pen', 15, 33, 2],
    ] });
  });

  it('an old save with only house shows its cottage; a claimed parcel with nothing built is an empty tier-1 base', () => {
    const house = { model: 'cottage', x: 4, y: 6, width: 3, depth: 3, rotation: 1, built_at: 0 };
    expect(mapMini(rules, src(undefined, 0, { house }), DS)).toEqual({ tier: 1, buildings: [['cottage', 5.5, 7.5, 1]] });
    expect(mapMini(rules, src([], 0), DS)).toEqual({ tier: 1, buildings: [] });
    expect(mapMini(rules, src(undefined, 0), DS)).toEqual({ tier: 1, buildings: [] });
  });

  it('skips a pre-C-202 barn (it is retired when the farm is read) and malformed entries', () => {
    const draft = { ...building('barn', 2, 2, 0), width: 8, depth: 6 };
    delete (draft as { cutouts?: unknown }).cutouts;
    expect(mapMini(rules, src([draft, null, 'x', { type: 'coop', x: -1, y: 0, width: 7, depth: 5, rotation: 0 },
      { ...building('coop', 1, 1, 0), rotation: 4 }, building('cottage', 1, 1, 0)]), DS).buildings).toEqual([['cottage', 2.5, 2.5, 0]]);
  });

  it('orders by the display list and caps the count at max_buildings', () => {
    const farm = [building('sheep_pen', 0, 0, 0), building('coop', 10, 0, 0), building('cottage', 20, 0, 0), building('barn', 30, 0, 0)];
    expect(mapMini(rules, src(farm), DS).buildings.map(b => b[0])).toEqual(['cottage', 'coop', 'barn', 'sheep_pen']);
    expect(mapMini({ ...rules, map_mini: { ...rules.map_mini!, max_buildings: 2 } }, src(farm), DS).buildings.map(b => b[0])).toEqual(['cottage', 'coop']);
    expect(mapMini({ ...rules, map_mini: { ...rules.map_mini!, types: ['coop'] } }, src(farm), DS).buildings.map(b => b[0])).toEqual(['coop']);
  });

  it('names the save’s dataset only when it differs from the one asked about (positions are on that dataset’s grid)', () => {
    expect(mapMini(rules, src([]), DS)).not.toHaveProperty('dataset_version');
    expect(mapMini(rules, src([]), 'sf-dynamic-farm-20261124-r6')).toEqual({ tier: 1, buildings: [], dataset_version: DS });
  });

  it('stays within 200 bytes even at the largest coordinates with the cap full', () => {
    const far = 1023;
    const farm = Array.from({ length: 8 }, (_, i) => ({ ...building('sheep_pen', far, far, 3), id: i + 1 }));
    const tight = { ...rules, buildings: { ...rules.buildings, sheep_pen: { ...rules.buildings.sheep_pen, max: 8 } } };
    const mini = mapMini(tight, src(farm, 8192), DS);
    expect(mini.buildings).toHaveLength(5);
    expect(Buffer.byteLength(JSON.stringify(mini))).toBeLessThanOrEqual(200);
  });
});

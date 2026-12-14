/**
 * SEN-C-816（设计 SEN-C-784 v5，所有者 SEN-Q-1283 选 A、SEN-Q-1254 选 A）：动物进出背包。买到的进 bag_animals（名额和价钱按棚里加背包里的
 * 只数算）；place_animal 把背包里最早进来的一只放进棚；stow_animal 把棚里最后住进来的一只收回背包（已下的产物跟着进背包，正在产的那份没了，
 * 排在后面的饲料留给其它动物）；拆棚时动物全部进背包；SEN-C-600 的 stored_animals 读档时并进背包。
 * tests/dynamic_farm/fixtures/animal_bag_cases.json 的每个用例在这里按服务端跑，在 tests/dynamic_farm/test_bag_animals_page.gd 里按客户端跑。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, bagAnimalsOf, emptyFarm, ownedAnimals, parseFarmCommands, rebaseFarm, withEconomy, type ParcelFarmState } from '../../src/parcels/farm.js';
import { PLOT_FIELDS, addPlot, farmFor, saveFor, type FarmSave } from '../../src/parcels/plots.js';
import { animalQuota, houseCapacity, loadParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = 1795406400000;

describe('SEN-C-816 the client runs the same bag cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'animal_bag_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(15));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
      expect(r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag,
        bag_animals: r.state.bag_animals ?? {}, coins: r.state.coins, skills: r.state.skills ?? {} }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});

describe('SEN-C-816 bag_animals in the save', () => {
  it('the commands parse with a building id, and nothing else', () => {
    expect(parseFarmCommands([{ type: 'place_animal', building: 3 }, { type: 'stow_animal', building: 1, extra: 1 }]))
      .toEqual([{ type: 'place_animal', building: 3 }, { type: 'stow_animal', building: 1 }]);
    expect(parseFarmCommands([{ type: 'place_animal' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'stow_animal', building: 0 }])).toBeNull();
  });

  it('reads well-formed kinds only; an empty one leaves the field out; a new farm has none', () => {
    expect(bagAnimalsOf({ coop: ['hen_white'], barn: [], sheep_pen: ['sheep', 3], x: 'cow' })).toEqual({ coop: ['hen_white'] });
    const s = withEconomy({ ...emptyFarm(), bag_animals: { barn: [] } } as unknown as ParcelFarmState);
    expect(s.bag_animals).toBeUndefined();
    expect(withEconomy(emptyFarm())).not.toHaveProperty('bag_animals');
    expect(withEconomy(emptyFarm())).not.toHaveProperty('stored_animals');
  });

  it('SEN-C-600 stored herds join the bag after its own and are dropped; malformed herds are left out', () => {
    const odd = { ...emptyFarm(), bag_animals: { sheep_pen: ['sheep'] },
      stored_animals: { sheep_pen: [[], ['sheep', 3], ['sheep', 'sheep']], coop: 'x', barn: [['cow']] } } as unknown as ParcelFarmState;
    const s = withEconomy(odd);
    expect(s.bag_animals).toEqual({ sheep_pen: ['sheep', 'sheep', 'sheep'], barn: ['cow'] });
    expect(s).not.toHaveProperty('stored_animals');
  });

  it('follows the player, not the plot (plots.ts keeps it at the top of the save)', () => {
    expect(PLOT_FIELDS as readonly string[]).not.toContain('bag_animals');
    const flat = { ...withEconomy(emptyFarm()), bag_animals: { coop: ['hen_brown'] } };
    const save = saveFor(null, 'p-1', flat);
    expect((save as unknown as Record<string, unknown>).bag_animals).toEqual({ coop: ['hen_brown'] });
    const two = (addPlot(save, 'p-1', 'p-2') as { save: FarmSave }).save;
    expect(farmFor(two, 'p-2').bag_animals).toEqual({ coop: ['hen_brown'] });
  });

  it('a dataset change takes the houses down, their animals into the bag', () => {
    const s = { ...withEconomy(emptyFarm()), level: 15,
      buildings: [{ id: 1, type: 'coop', model: 'chicken_yard', x: 20, y: 20, width: 7, depth: 5, rotation: 0, built_at: T0, animals: ['hen_white'] }] };
    const r = rebaseFarm(rules, s, T0);
    expect(r.buildings).toEqual([]);
    expect(r.bag_animals).toEqual({ coop: ['hen_white'] });
    expect(ownedAnimals(r, 'coop')).toBe(1);
  });

  it('demolishing a full coop and building it again, over and over, never gives a hen past the quota (V-2870)', () => {
    const hens = ['hen_white', 'hen_brown', 'hen_white', 'hen_brown', 'hen_white', 'hen_brown'];
    let s: ParcelFarmState = { ...withEconomy(emptyFarm()), level: 15, coins: 100_000, bag: { wood: 500, stone: 500 },
      blueprints_claimed: { coop: T0 }, buildings: [{ id: 1, type: 'coop', model: 'chicken_yard', x: 20, y: 20, width: 7, depth: 5,
        rotation: 0, built_at: T0, animals: hens }] };
    for (let i = 0; i < 4; i++) {
      const id = s.buildings.find(b => b.type === 'coop')!.id;
      const r = applyFarmCommands(rules, s, [{ type: 'save_layout', moves: [], demolish: [id] },
        { type: 'place_building', building: 'coop', x: 20, y: 20, rotation: 0 }], T0);
      if (!r.ok) throw new Error(`${r.code} @${r.index}`);
      s = r.state;
      expect(s.buildings.find(b => b.type === 'coop')!.animals).toEqual([]);
      expect(ownedAnimals(s, 'coop')).toBe(6);
    }
  });

  it('the kind\'s quota is buy.max (what a Lv3 house holds); a Lv1 house holds livestock.capacity (SEN-C-795)', () => {
    expect(['coop', 'barn', 'sheep_pen'].map(t => animalQuota(rules.buildings[t].livestock!))).toEqual([14, 8, 16]);
    expect(['coop', 'barn', 'sheep_pen'].map(t => houseCapacity(rules.buildings[t].livestock!, 1))).toEqual([6, 4, 8]);
  });

  it('the quota counts the animals on the player\'s other parcels (other_animals, filled by plots.ts farmFor, never saved)', () => {
    const s = withEconomy({ ...emptyFarm(), bag_animals: { coop: ['hen_brown'] }, other_animals: { coop: 5, barn: 0, sheep_pen: 1.5, Bad: 2 } } as unknown as ParcelFarmState);
    expect(s.other_animals).toEqual({ coop: 5 });
    expect(ownedAnimals(s, 'coop')).toBe(6);
    expect(withEconomy({ ...emptyFarm(), other_animals: { barn: -1 } } as unknown as ParcelFarmState)).not.toHaveProperty('other_animals');
  });
});

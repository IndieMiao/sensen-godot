/**
 * C-231: moves tests/dynamic_farm/fixtures/barn_cases.json from carrots to corn (the cows eat 5 corn since SEN-Q-342,
 * SEN-C-223 §3) and re-derives every `expect` from the server rules (assets/farm/data/dynamic_farm.json). The barn
 * cases had no generator; this rewrites the existing file in place. A case that feeds a barn has its carrots swapped
 * for corn (none stays none, one short becomes four, else 2.5 corn a carrot), so each still tests what its name says.
 * Review the diff after running it.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/barn_cases_corn.ts
 */
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const FILE = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'barn_cases.json');
type Case = { name: string; farm: ParcelFarmState; commands: FarmCommand[]; now: number; expect: unknown };
const doc = JSON.parse(readFileSync(FILE, 'utf8')) as { _note: string; cases: Case[] };

const NAMES: Record<string, string> = {
  'one carrot is not enough: nothing changes': 'four corn is not enough: nothing changes',
  'no carrot: nothing changes': 'no corn: nothing changes',
  'feeding takes two carrots and 1 Energy; the milk is due in 15 minutes': 'feeding takes five corn and 1 Energy; the milk is due in 15 minutes',
};
const corn = (carrots: number) => carrots <= 0 ? 0 : carrots === 1 ? 4 : Math.ceil(carrots * 2.5);
/** Whether the case feeds a barn: a feed command on a building that is (or, placed earlier in the batch, will be) a barn. */
function feedsBarn(c: Case): boolean {
  const barns = new Set(c.farm.buildings.filter(b => b.type === 'barn').map(b => b.id));
  let next = c.farm.buildings.reduce((m, b) => Math.max(m, b.id), 0) + 1;
  for (const cmd of c.commands) {
    if (cmd.type === 'place_building') { if (cmd.building === 'barn') barns.add(next); next += 1; }
    if (cmd.type === 'feed' && barns.has(cmd.building)) return true;
  }
  return false;
}

for (const c of doc.cases) {
  if (feedsBarn(c) && Object.hasOwn(c.farm.bag, 'crop_carrot')) {
    const n = c.farm.bag.crop_carrot;
    const bag: Record<string, number> = {};
    for (const [id, v] of Object.entries(c.farm.bag)) if (id === 'crop_carrot') bag.crop_corn = corn(n); else bag[id] = v;
    c.farm.bag = bag;
  }
  c.name = NAMES[c.name] ?? c.name;
}
// C-231: carrots alone no longer feed the cows.
const fed = doc.cases.find(c => c.name.startsWith('feeding takes five corn'))!;
doc.cases.splice(doc.cases.indexOf(fed) + 1, 0, { name: 'C-231: carrots no longer feed the cows: nothing changes',
  farm: { ...structuredClone(fed.farm), bag: { ...fed.farm.bag, crop_corn: 0, crop_carrot: 20 } }, commands: fed.commands, now: fed.now, expect: null });

for (const c of doc.cases) {
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
  c.expect = r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag, energy: r.state.energy,
    coins: r.state.coins, blueprints_claimed: r.state.blueprints_claimed }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
}
doc._note = doc._note.replace('(SEN-Q-282: 600 coins from farm level 2, 2 on the ground).',
  '(SEN-Q-282: 600 coins from farm level 2, 2 on the ground). C-231: the cows eat 5 corn, no carrots (SEN-Q-342); moved by tools/dev/dynamic_farm/barn_cases_corn.ts.');
writeFileSync(FILE, `${JSON.stringify(doc, null, 1)}\n`);
console.log(`${doc.cases.length} cases written`);

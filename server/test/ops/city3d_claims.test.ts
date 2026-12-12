/**
 * SEN-C-725：全城 3D 楼定时重生成用的认领表导出。只输出社区这一层已认领地块的编号（升序、不分数据集），一行 JSON 数组；
 * 不带玩家信息。ops.sh city3d-claims 在 app 容器里跑它，标准输出只有这一行。
 */
import { describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { runCity3dClaimsCli } from '../../src/ops/city3d_claims.js';
import { emptyFarm } from '../../src/parcels/farm.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const R6 = 'sf-dynamic-farm-20261124-r6', R8 = 'sf-dynamic-farm-20261125-r8';

async function storeWith(claims: [player: string, community: string, layer: number, parcel: string, dataset: string][]) {
  const store = new MemoryParcelStore();
  for (const [player, community_id, layer, parcel_id, dataset_version] of claims) {
    const out = await store.claim(player, { community_id, layer, parcel_id, dataset_version, center: { lng: -122.4, lat: 37.79 } }, emptyFarm(), 1);
    expect(out.kind).toBe('claimed');
  }
  return store;
}

async function run(argv: string[], store: MemoryParcelStore) {
  let out = '', err = '';
  const code = await runCity3dClaimsCli(argv, { store, communities: ['sf'], stdout: t => { out += t; }, stderr: t => { err += t; } });
  return { code, out, err };
}

describe('city3d claims export', () => {
  it('prints every claimed parcel of the community and layer 0, sorted, whatever dataset it was claimed on', async () => {
    const store = await storeWith([
      ['u1', 'sf', 0, 'p-0132028', R8], ['u2', 'sf', 0, 'p-0015001', R6], ['u3', 'sf', 0, 'p-0131009', R8],
      ['u4', 'sf', 1, 'p-0999001', R8], ['u5', 'la', 0, 'p-0888001', R8],
    ]);
    const { code, out, err } = await run([], store);
    expect(code).toBe(0);
    expect(out).toBe('["p-0015001","p-0131009","p-0132028"]\n');
    expect(err).toBe('3 块已认领（sf）\n');
    expect(await store.claimedIds('la', 0)).toEqual(['p-0888001']);
  });

  it('prints an empty array when nothing is claimed, and refuses unknown communities and options', async () => {
    const store = await storeWith([]);
    expect(await run([], store)).toMatchObject({ code: 0, out: '[]\n' });
    expect(await run(['--community', 'la'], store)).toMatchObject({ code: 2, out: '' });
    expect(await run(['--player', 'x'], store)).toMatchObject({ code: 2, out: '' });
  });

  it('is wired into ops.sh as a read-only command with no arguments', () => {
    const ops = readFileSync(path.join(ROOT, 'server/deploy/dynamicfarm/ops.sh'), 'utf8');
    expect(ops).toMatch(/^ {2}city3d-claims\) do_city3d_claims "\$@" ;;$/m);
    const body = /^do_city3d_claims\(\) \{\n([\s\S]*?)\n\}/m.exec(ops)?.[1] ?? '';
    expect(body).toContain('dc exec -T app ./node_modules/.bin/tsx tools/city3d_claims.ts');
    expect(body).not.toMatch(/\block\b/);
    // The usage text ops.sh prints is its header comment, up to the line before `set -euo pipefail`.
    const lines = ops.split('\n');
    const header = Number(/sed -n '2,(\d+)p' "\$0"/.exec(ops)?.[1]);
    expect(lines[header]).toBe('set -euo pipefail');
    expect(lines.slice(1, header).some(l => l.startsWith('#   ops.sh city3d-claims'))).toBe(true);
  });
});

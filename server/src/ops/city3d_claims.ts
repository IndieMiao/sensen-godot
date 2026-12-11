/**
 * 导出已认领地块的编号（SEN-C-725）：全城 3D 楼（SEN-C-716）生成时把这些地块剔除出楼块，客户端照旧画认领色或微缩小屋。
 * 入口 tools/city3d_claims.ts，正式服由 server/deploy/dynamicfarm/ops.sh city3d-claims 调用，生成楼块的主机定时取
 * （tools/city3d/sync.mjs，docs/plans/C-725.md）。只读，不改数据。
 *
 * 输出一行 JSON 数组：社区这一层所有已认领地块的编号（升序），不分数据集（客户端按编号认认领，不看数据集），
 * 不带认领者、昵称或存档。条数写到标准错误。
 */
import { parseArgs } from 'node:util';
import { DEFAULT_LAYER, type ParcelStore } from '../parcels/store.js';

export const CITY3D_CLAIMS_USAGE = `用法（只连 DATABASE_URL，只读）：
  city3d_claims.ts [--community <社区>]   已认领地块的编号，一行 JSON 数组；社区不写为 sf
`;

export interface City3dClaimsIo {
  store: Pick<ParcelStore, 'claimedIds'>;
  /** 登记过的社区（assets/farm/data/dynamic_farm.json 的 communities）。 */
  communities: string[];
  stdout: (text: string) => void;
  stderr: (text: string) => void;
}

export async function runCity3dClaimsCli(argv: string[], io: City3dClaimsIo): Promise<number> {
  let values: { community?: string };
  try {
    values = parseArgs({ args: argv, options: { community: { type: 'string' } }, strict: true }).values;
  } catch (error) {
    io.stderr(`${(error as Error).message}\n${CITY3D_CLAIMS_USAGE}`);
    return 2;
  }
  const community = values.community ?? 'sf';
  if (!io.communities.includes(community)) { io.stderr(`没有社区 ${community}\n${CITY3D_CLAIMS_USAGE}`); return 2; }
  const ids = await io.store.claimedIds(community, DEFAULT_LAYER);
  io.stdout(JSON.stringify(ids) + '\n');
  io.stderr(`${ids.length} 块已认领（${community}）\n`);
  return 0;
}

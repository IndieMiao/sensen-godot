/**
 * 清档后老玩家一次免费重选起步地（SEN-C-805，所有者 SEN-Q-1233 第 ① 条选 A；做法见 docs/plans/C-805.md）。
 *
 * 老存档清档（C-751，ops/farm_wipe.ts）留下认领行、把存档换成新档；老玩家的地是在“大小无所谓”时选的，清档后先来的人会先挑走大地块，
 * 所以清档那一版给老玩家一次机会，免费换一块起步地。起步区照旧先到先得、不抽签：换的只能是现在没人占的地，起步区开着时只能换到区内、
 * 不太小的地（和新玩家认领同一套判定）。之后主农场照旧不能放弃（SEN-Q-1245）。
 *
 * 谁有这次机会（repickOpen）：第一块地（主农场）的存档是清档换成的新档（换代号 generation ≥ 1）、清档后还没进过农场（welcomed_at 为 null，
 * 首次进入的赠品还没发）、还没用过也没放弃过（没有 repick 记录），而且没有买来的地。新玩家（清档后才认领、没有换代号）没有这次机会，照常选。
 * 用掉（搬到新地块）、放弃（留在原地）、或者直接进了农场，机会就没有了；用掉和放弃记在存档的 repick 里（跟人走）。
 * 搬过去的存档就是清档换成的那份新档（衣柜和换代号照旧），认领时间记搬的时间，版本号接着加一（拿着旧版本号的客户端重新读档）；
 * 原来那块地回到没人占。
 */
import { generationOf, type ParcelFarmState, type RepickState } from './farm.js';

/** 这份第一块地的存档还有没有重选机会（不看买来的地，那由存储层看归属行）。 */
export function repickOpen(farm: Pick<ParcelFarmState, 'generation' | 'welcomed_at' | 'repick'>): boolean {
  return generationOf(farm) >= 1 && farm.welcomed_at === null && farm.repick === undefined;
}

/** 记下这次机会的结果（moved / kept），返回新对象，不改入参。 */
export function closeRepick(farm: ParcelFarmState, kind: RepickState['kind'], at: number): ParcelFarmState {
  return { ...structuredClone(farm), repick: { kind, at } };
}

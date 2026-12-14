/**
 * 蓝图和建筑价钱（SEN-C-776，方案最终版 SEN-C-748 attachment-8902 第 9 节 R23–R28，所有者 SEN-Q-1201 选 A、SEN-Q-1231）。
 *
 * - 蓝图是“领过一直能建”的清单（R24）：economy.blueprints 里 start 的开局就有（小屋、井、鸡舍，R23、R25），其余到级在 Scott 处免费
 *   领一次，记进存档 blueprints_claimed。放建筑不再扣蓝图。
 * - 价钱（R27、R28）：第一座按 buildings.<类>.coins 和 materials；同一块地上同一种建筑已有 n 座时，再盖一座金币和材料都 × mult^n
 *   （economy.repeat，所有者 SEN-Q-1231“1.5x 改为1.25x”），四舍五入（.5 进一，SEN-C-771 价目表的取整）；井、小屋不涨（exempt）。
 *   数的是这块地上现在立着的（ParcelFarmState 是一块地的扁平农场，buildings 就是这块地的），换一块地从原价算。
 * - 拆掉（所有者 SEN-Q-1245 细则 8）：退“把它盖回来要的金币和材料”× economy.demolish.refund（1/5），四舍五入；拆掉以后这块地上少一座，
 *   所以就是这块地上同种第 n 座的价（n = 拆之前的座数）。拆哪座都退一样。“原价”的口径在 SEN-Q-1254 待批，这里按推荐 A。
 */
import { houseLevelOf, upgradesCost, type ParcelRules } from './rules.js';

/** 一座建筑的价钱：金币和材料（物品编号 → 个数，没有的不写）。 */
export interface BuildingPrice { coins: number; materials: Record<string, number> }

/** .5 进一的四舍五入（SEN-C-771 价目表；Math.round 对正数就是这样，浮点误差先收掉）。 */
const roundHalfUp = (v: number): number => Math.floor(v + 0.5 + 1e-9);

/** 存档里领过、或开局就有这种建筑的蓝图。 */
export function blueprintOwned(rules: ParcelRules, claimed: Record<string, number>, type: string): boolean {
  const rule = Object.hasOwn(rules.economy.blueprints, type) ? rules.economy.blueprints[type] : undefined;
  if (!rule) return false;
  return rule.start === true || Object.hasOwn(claimed, type);
}

/** 这种建筑的蓝图要农场几级才能领（开局就有的为 1）；规则里没有这张蓝图为 null。 */
export function blueprintLevel(rules: ParcelRules, type: string): number | null {
  const rule = Object.hasOwn(rules.economy.blueprints, type) ? rules.economy.blueprints[type] : undefined;
  return rule ? (rule.start ? 1 : rule.min_level ?? 1) : null;
}

/** 这块地上已有 standing 座同种建筑时，再盖一座 type 的价钱。 */
export function buildingPrice(rules: ParcelRules, type: string, standing: number): BuildingPrice {
  const b = rules.buildings[type];
  const rep = rules.economy.repeat;
  const k = rep && !rep.exempt.includes(type) ? rep.mult ** Math.max(0, standing) : 1;
  const materials: Record<string, number> = {};
  for (const [item, n] of Object.entries(b.materials ?? {})) {
    const v = roundHalfUp(n * k);
    if (v > 0) materials[item] = v;
  }
  return { coins: roundHalfUp((b.coins ?? 0) * k), materials };
}

/**
 * 拆掉一座 type（拆之前这块地上有 standing 座）退多少：再盖回来的价 × refund，四舍五入。没有 demolish 规则时什么都不退。
 * SEN-C-795（SEN-Q-1254 A 拍板 3 ②）：养殖建筑升过级的（level，没有按 1），升级花的也退：按这座的等级照 R17 表合计 × refund，四舍五入，
 * 加在建筑那份上（三级鸡舍：(2,400 + 9,000) / 5 = 2,280 金、木 18、石 12）。
 */
export function demolishRefund(rules: ParcelRules, type: string, standing: number, level = 1): BuildingPrice {
  const refund = rules.economy.demolish?.refund ?? 0;
  const back = buildingPrice(rules, type, Math.max(0, standing - 1));
  const out: BuildingPrice = { coins: roundHalfUp(back.coins * refund), materials: {} };
  const add = (p: BuildingPrice) => {
    for (const [item, n] of Object.entries(p.materials)) {
      const v = roundHalfUp(n * refund);
      if (v > 0) out.materials[item] = (out.materials[item] ?? 0) + v;
    }
  };
  add(back);
  const up = upgradeRefund(rules, type, level);
  out.coins += up.coins;
  for (const [item, v] of Object.entries(up.materials)) out.materials[item] = (out.materials[item] ?? 0) + v;
  return out;
}

/**
 * SEN-C-795（SEN-Q-1254 A ②）：拆掉（或放弃新地时按拆掉算）一座 level 级的养殖建筑，升级部分退多少：R17 表里这座升过的各级合计
 * × economy.demolish.refund，四舍五入；一级、不是养殖建筑或没有 demolish 规则时什么都不退。
 */
export function upgradeRefund(rules: ParcelRules, type: string, level: number): BuildingPrice {
  const refund = rules.economy.demolish?.refund ?? 0;
  const l = rules.buildings[type]?.livestock;
  const out: BuildingPrice = { coins: 0, materials: {} };
  if (!l || level <= 1) return out;
  const up = upgradesCost(l, houseLevelOf(l, { level }));
  out.coins = roundHalfUp(up.coins * refund);
  for (const [item, n] of Object.entries(up.materials)) {
    const v = roundHalfUp(n * refund);
    if (v > 0) out.materials[item] = v;
  }
  return out;
}

/** 这块地上 count 座 type 一共花了多少（第 1 到第 count 座的价钱合计）：换数据集时原样退回，重新盖正好够（farm.ts rebaseFarm）。 */
export function buildingsCost(rules: ParcelRules, type: string, count: number): BuildingPrice {
  const out: BuildingPrice = { coins: 0, materials: {} };
  for (let i = 0; i < count; i++) {
    const p = buildingPrice(rules, type, i);
    out.coins += p.coins;
    for (const [item, n] of Object.entries(p.materials)) out.materials[item] = (out.materials[item] ?? 0) + n;
  }
  return out;
}

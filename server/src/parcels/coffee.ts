/**
 * Jasmine 的 Coffee（SEN-C-628，所有者需求 SEN-C-625“把rest 改到npc, 类似之前的p0 由npc 给物品恢复, cd改为4小时重置”）：
 * 农舍门口的休息（rest）去掉，改成在驿站 Jasmine 那里免费领 Coffee、在背包里喝 Coffee 回体力。数值在 dynamic_farm.json 的 coffee，
 * 没有这一项等于不给、也不能喝。
 * - 领（claim_coffee）：离上次领取满 cooldown_seconds（默认 4 小时）且背包里的 Coffee 少于 max_held（默认 1）时送 1 杯，
 *   把领取时间记在存档 coffee_at。冷却没到报 COFFEE_COOLDOWN，背包已满报 COFFEE_HELD；两种都带 ready_at（冷却到点的服务端时间，
 *   没领过为 null）、ready_in（还要多少毫秒，到点了为 0）、have、max。先看冷却再看背包。
 * - 喝（drink_coffee）：背包里没有报 NO_COFFEE，体力满报 ENERGY_FULL（都不扣），否则扣 1 杯、回 energy（默认 60），不超过上限。
 * “人在 Jasmine 跟前”由客户端限定（打开她的问候卡时发），服务端不知道人站在哪；喝在哪里都行。都不花体力、不花金币。
 * coffee_at 是在 v1 上追加的可选字段：没领过的存档没有，按随时能领读。换数据集不动它。
 * 客户端 modules/dynamic_farm/parcel_farm.gd 的 coffee_refusal / drink_refusal 照同一套判断。
 */
import { maxEnergy } from './energy.js';
import type { ParcelFarmState } from './farm.js';
import type { ParcelRules } from './rules.js';

/** item：Coffee 在背包里的物品编号（drink_coffee，同 P0 驿站的 Coffee）；cooldown_seconds：两次领取至少隔多久；max_held：背包里最多几杯；energy：喝一杯回多少体力。 */
export interface CoffeeRules { item: string; cooldown_seconds: number; max_held: number; energy: number }

type Refusal = { code: string; detail?: Record<string, unknown> };

const ID_RE = /^[a-z0-9_-]{1,64}$/;

/** coffee 的边界：item 是物品编号、不是作物或种子；冷却 1 分钟到 7 天；最多存 1–99 杯；一杯回 1–10000。没有这一项等于不给。 */
export function parseCoffeeRules(r: ParcelRules, fail: (what: string) => never): void {
  const c = r.coffee;
  if (c === undefined) return;
  const count = (v: unknown, min: number, max: number): boolean => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
  if (!c || typeof c !== 'object' || Array.isArray(c) || typeof c.item !== 'string' || !ID_RE.test(c.item)
    || !count(c.cooldown_seconds, 60, 7 * 86_400) || !count(c.max_held, 1, 99) || !count(c.energy, 1, 10_000)) fail('coffee 不对');
  if (Object.hasOwn(r.crops, c.item) || Object.values(r.crops).some(crop => crop.seed === c.item)) fail(`coffee.item ${c.item} 是作物或种子`);
}

/** 存档里的上次领取时间（非负整数毫秒）；没领过（或不成形）为 null。 */
export function coffeeAt(s: ParcelFarmState): number | null {
  return isCoffeeAt(s.coffee_at) ? s.coffee_at : null;
}

/** coffee_at 成不成形：非负整数（服务端毫秒）。客户端 parcel_farm.gd normalize 同样只认整数。 */
export const isCoffeeAt = (v: unknown): v is number => Number.isSafeInteger(v) && (v as number) >= 0;

/** 现在能不能领：能领返回 null，不能返回拒绝码和细节（先看规则，再看冷却，再看背包）。 */
export function coffeeRefusal(rules: ParcelRules, s: ParcelFarmState, now: number): Refusal | null {
  const c = rules.coffee;
  if (!c) return { code: 'NO_COFFEE_RULES' };
  const last = coffeeAt(s);
  const readyAt = last === null ? null : last + c.cooldown_seconds * 1000;
  const have = s.bag[c.item] ?? 0;
  const detail = { ready_at: readyAt, ready_in: readyAt === null ? 0 : Math.max(0, readyAt - now), have, max: c.max_held };
  if (readyAt !== null && now < readyAt) return { code: 'COFFEE_COOLDOWN', detail };
  if (have >= c.max_held) return { code: 'COFFEE_HELD', detail };
  return null;
}

/** 领一杯（就地改 s）：先核 coffeeRefusal，能领就放进背包、记下领取时间。返回拒绝或 null（领到了）。 */
export function claimCoffee(rules: ParcelRules, s: ParcelFarmState, now: number): Refusal | null {
  const refusal = coffeeRefusal(rules, s, now);
  if (refusal) return refusal;
  const item = rules.coffee!.item;
  s.bag[item] = (s.bag[item] ?? 0) + 1;
  s.coffee_at = now;
  return null;
}

/** 能不能喝（体力已结算到 now）：能喝返回 null。没有规则、背包里没有、体力满时拒绝。 */
export function drinkRefusal(rules: ParcelRules, s: ParcelFarmState): Refusal | null {
  const c = rules.coffee;
  if (!c) return { code: 'NO_COFFEE_RULES' };
  if ((s.bag[c.item] ?? 0) < 1) return { code: 'NO_COFFEE', detail: { item: c.item } };
  const max = maxEnergy(rules, s);
  if (s.energy!.value >= max) return { code: 'ENERGY_FULL', detail: { value: s.energy!.value, max } };
  return null;
}

/** 喝一杯（就地改 s，体力已结算到 now）：扣 1 杯、回 energy，不超过上限；回满时恢复计时停在 now（同满条）。 */
export function drinkCoffee(rules: ParcelRules, s: ParcelFarmState, now: number): Refusal | null {
  const refusal = drinkRefusal(rules, s);
  if (refusal) return refusal;
  const c = rules.coffee!, e = s.energy!, max = maxEnergy(rules, s);
  s.bag[c.item] -= 1;
  if (s.bag[c.item] <= 0) delete s.bag[c.item];
  e.value += Math.min(c.energy, max - e.value);
  if (e.value >= max) e.at = now;
  return null;
}

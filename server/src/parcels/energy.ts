/**
 * 地块体力（C-148，所有者 C-137#15 第 3 题“照搬p0”）：照 P0 的 server/src/p0/rules.ts 结算。
 * 上限 max_base（农场每级 +per_level，等级见 C-152 的 farm.level）；每 regen_ms 回 1 点，按服务端时间算，下线也回，
 * 满了不再回、计时停在结算时刻，所以满条后花掉 1 点，下一个 +1 从花的时刻起算（§3.1.1）；新手期（首次进入自家地块后
 * blessing.days 天）恢复快 regen_mult 倍。农舍门口的休息（rest）SEN-C-628 起去掉，改成喝 Jasmine 给的 Coffee（coffee.ts）。
 * 玩家日按 day.utc_offset_hours 的当地时间、day.rollover_hour 点换日（P0 §3.1.1 的 04:00）。
 * 数值都在 dynamic_farm.json 的 energy；客户端 modules/dynamic_farm/parcel_farm.gd 照同一份规则再算一遍。
 *
 * 存档字段 farm.energy = { value, at, rested_on }：value 当前体力，at 上次结算的服务端时间（满条时就是结算时刻），
 * rested_on 最近一次休息的玩家日（YYYY-MM-DD），没休息过为 null；SEN-C-628 去掉休息后不再写它，老存档里的照原样读、留着。
 * C-148 以前的存档没有这个字段，按满体力补上（energyOf）。
 */
import type { FarmCommand, ParcelFarmState } from './farm.js';
import { clearDropOf, gatherSourceOf, type ParcelRules } from './rules.js';
import { parseObjectId } from './farm.js';

export interface EnergyState { value: number; at: number; rested_on: string | null }
export interface EnergyRules {
  max_base: number;
  /** 农场每升一级加的上限（C-152：1 级 200，每级 +10）。 */
  per_level: number;
  regen_ms: number;
  blessing: { days: number; regen_mult: number };
  day: { utc_offset_hours: number; rollover_hour: number };
  /** 不按作物计价的动作的体力价；播种按 crops.<作物>.energy。不在表里的动作不花体力（收获、出售、领蓝图、放房子、浇水、拾取掉落物、升级）。 */
  costs: Record<string, number>;
}

/** 有体力价的命令类型；播种的价在作物上。打水（C-151）照所有者 SEN-C-137#15 第 3 题“照搬p0”时列的“打一桶水 2”；喂动物（C-154）照 P0 喂动物 1。 */
export const PRICED_COMMANDS = ['clear_obstacle', 'till', 'gather', 'draw_water', 'feed', 'pick_fruit'] as const;
const DAY_RE = /^\d{4}-\d{2}-\d{2}$/;

/** 农场等级（C-152）；C-152 以前的存档没有 level，按 1 级。 */
export const farmLevel = (s: ParcelFarmState): number => Number.isInteger(s.level) && s.level >= 1 ? s.level : 1;

export function maxEnergy(rules: ParcelRules, s: ParcelFarmState): number {
  return rules.energy.max_base + rules.energy.per_level * (farmLevel(s) - 1);
}

/** 新手期：首次进入自家地块（welcomed_at）后的 blessing.days × 24 小时。 */
export function blessed(rules: ParcelRules, s: ParcelFarmState, now: number): boolean {
  return s.welcomed_at !== null && now - s.welcomed_at < rules.energy.blessing.days * 86_400_000;
}

/** 回 1 点要多少毫秒：4:00，新手期 2:40（×1.5）。 */
export function regenMs(rules: ParcelRules, s: ParcelFarmState, now: number): number {
  const e = rules.energy;
  return blessed(rules, s, now) ? Math.round(e.regen_ms / e.blessing.regen_mult) : e.regen_ms;
}

/** 新手期还剩多少毫秒；不在新手期为 0。 */
export function blessingLeft(rules: ParcelRules, s: ParcelFarmState, now: number): number {
  return blessed(rules, s, now) ? s.welcomed_at! + rules.energy.blessing.days * 86_400_000 - now : 0;
}

/** 存档里的体力；没有（C-148 以前的存档、刚认领的空农场）或不成形时按满体力、没休息过补上。返回新对象。 */
export function energyOf(rules: ParcelRules, s: ParcelFarmState, now: number): EnergyState {
  const e = s.energy as Partial<EnergyState> | undefined;
  if (e && typeof e === 'object' && Number.isInteger(e.value) && e.value! >= 0 && Number.isFinite(e.at)
    && (e.rested_on === null || (typeof e.rested_on === 'string' && DAY_RE.test(e.rested_on))))
    return { value: e.value!, at: e.at!, rested_on: e.rested_on };
  return { value: maxEnergy(rules, s), at: now, rested_on: null };
}

/**
 * 结算到 now：每 regen_ms 线性 +1，到上限停；满条时计时停在 now。s.energy 被改写（缺的先补满）。
 * 同 P0 settleEnergy。
 */
export function settleEnergy(rules: ParcelRules, s: ParcelFarmState, now: number): EnergyState {
  const e = energyOf(rules, s, now);
  s.energy = e;
  const max = maxEnergy(rules, s), period = regenMs(rules, s, now);
  if (e.value >= max) { e.at = now; return e; }
  const steps = Math.floor((now - e.at) / period);
  if (steps <= 0) return e;
  e.value = Math.min(max, e.value + steps);
  e.at = e.value >= max ? now : e.at + steps * period;
  return e;
}

/** 下一个 +1 还要多少毫秒；满了为 null。先 settleEnergy。 */
export function nextTickIn(rules: ParcelRules, s: ParcelFarmState, now: number): number | null {
  const e = energyOf(rules, s, now);
  if (e.value >= maxEnergy(rules, s)) return null;
  return Math.max(0, e.at + regenMs(rules, s, now) - now);
}

/** 花体力（调用方已核过够不够）：满条时花，计时从现在起算。 */
export function spendEnergy(rules: ParcelRules, s: ParcelFarmState, now: number, amount: number): void {
  const e = settleEnergy(rules, s, now);
  if (e.value >= maxEnergy(rules, s)) e.at = now;
  e.value -= amount;
}

/**
 * 一条命令的体力价：播种看作物，外围采集看这类物件的 energy（C-236：树 3、石 2、花 2，一个物件只结算一次；没写的类和
 * 认不出的编号用 costs.gather），清院子杂物看报上来的那一类的 energy（C-290；没报、没配的用 costs.clear_obstacle），
 * 清障碍、开垦、打水、喂动物看 costs，其余 0。bag 是这条命令执行前的背包（喂料桶看它，SEN-C-830）。
 */
export function energyCost(rules: ParcelRules, c: FarmCommand, bag: Record<string, number> = {}): number {
  if (c.type === 'sow') return rules.crops[c.crop]?.energy ?? 0;
  if (c.type === 'clear_obstacle') {
    const drop = clearDropOf(rules, c.role);
    if (drop) return drop.energy;
  }
  // C-307：刷出来的东西按它的清理类别（树苗、小树、树枝按灌木 2，大树按树 3，草丛按杂草 2）。
  if (c.type === 'clear_wild') {
    const role = rules.regrow?.kinds[c.kind]?.clear;
    const drop = role === undefined ? null : clearDropOf(rules, role);
    return drop ? drop.energy : rules.energy.costs.clear_obstacle ?? 0;
  }
  if (c.type === 'gather') {
    const o = parseObjectId(c.object);
    const own = o ? gatherSourceOf(rules, o.model)?.energy : undefined;
    if (own !== undefined) return own;
  }
  // SEN-C-775（R16）：往饲料槽里一次加几份，每份照 costs.feed。SEN-C-830：有喂料桶时见 feedEnergy。
  if (c.type === 'feed') return feedEnergy(rules, c.count ?? 1, bag);
  return Object.hasOwn(rules.energy.costs, c.type) ? rules.energy.costs[c.type] : 0;
}

/**
 * 往饲料槽里加 n 份的体力（SEN-C-775 R16 每份 costs.feed）。SEN-C-830（R20“喂料桶一次喂同一棚的 3 只”）：背包里有喂料桶
 * （processing.feeding.item）时每 portions 份只花一份的体力，向上取整（加 1 份照旧 1 份的价）。
 */
export function feedEnergy(rules: ParcelRules, n: number, bag: Record<string, number> = {}): number {
  const each = rules.energy.costs.feed ?? 0;
  const tool = rules.processing?.feeding;
  return tool && (bag[tool.item] ?? 0) > 0 ? each * Math.ceil(n / tool.portions) : each * n;
}

/** 玩家日：当地时间（utc_offset_hours）退回 rollover_hour 小时后的日期，YYYY-MM-DD。 */
export function dayKey(rules: ParcelRules, now: number): string {
  const d = rules.energy.day;
  return new Date(now + (d.utc_offset_hours - d.rollover_hour) * 3_600_000).toISOString().slice(0, 10);
}

/** SEN-C-775：玩家日的序号（从 1970-01-01 那个玩家日起第几天），果树按它数熟了几次。 */
export function dayIndex(rules: ParcelRules, now: number): number {
  const d = rules.energy.day;
  return Math.floor((now + (d.utc_offset_hours - d.rollover_hour) * 3_600_000) / 86_400_000);
}

/** 当前玩家日结束（下一次换日）的服务端时间。 */
export function nextRollover(rules: ParcelRules, now: number): number {
  const d = rules.energy.day;
  const shift = (d.utc_offset_hours - d.rollover_hour) * 3_600_000;
  return Date.parse(`${dayKey(rules, now)}T00:00:00Z`) + 86_400_000 - shift;
}

/** energy 规则的边界；不合法时调用 fail。 */
export function parseEnergyRules(e: EnergyRules | undefined, fail: (what: string) => never): void {
  const count = (v: unknown, min: number, max: number): boolean => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
  if (!e || typeof e !== 'object') fail('energy 缺失');
  if (!count(e!.max_base, 1, 10_000) || !count(e!.per_level, 0, 1000) || !count(e!.regen_ms, 1000, 86_400_000)) fail('energy 数值不对');
  const b = e!.blessing, d = e!.day;
  if (!b || !count(b.days, 0, 365) || typeof b.regen_mult !== 'number' || !(b.regen_mult >= 1 && b.regen_mult <= 10)) fail('energy.blessing 不对');
  if (!d || !count(d.utc_offset_hours, -12, 14) || !count(d.rollover_hour, 0, 23)) fail('energy.day 不对');
  if (!e!.costs || typeof e!.costs !== 'object' || Array.isArray(e!.costs)) fail('energy.costs 缺失');
  for (const [type, n] of Object.entries(e!.costs))
    if (!(PRICED_COMMANDS as readonly string[]).includes(type) || !count(n, 0, 1000)) fail(`energy.costs.${type} 不对`);
}

/**
 * 装扮部件的拥有和金币购买（SEN-C-507，规则按 SEN-C-497#4 所有者确认的默认）：
 *
 * - 内置部件（parts_manifest.json 里去掉 demo_denylist、npc_only 的 29 件）对所有玩家默认拥有，不存记录、不能上架。
 * - 在售清单和价格只在 dynamic_farm.json 的 wardrobe.prices（部件编号 → 金币）；只改配置、重启服务就生效，不用改代码。
 *   能上架的只有按需包里的部件（pack_parts.json），且不在 demo_denylist、npc_only 里；启动时核对，不对就不启动。
 * - 购买复用地块命令 buy（item 是部件编号，count 只能是 1）：不在售 NOT_FOR_SALE、已拥有 PART_OWNED、金币不够
 *   NOT_ENOUGH_COINS（带 coins / need），都整批拒绝，金币和拥有记录不变。买到的记在地块存档 parts_bought（部件 → 服务端时间），
 *   永久拥有：没有退款，也没有出售；以后下架的照样算拥有。
 * - 保存穿搭是地块命令 save_outfit（appearance 是联机同一种格式 {version:1, slots}）：每件都要认得、槽位对得上（UNKNOWN_PART），
 *   而且已拥有（PART_NOT_OWNED，带 parts）；通过就存进地块存档 outfit。可以和 buy 放在同一批里（先买再存，整批成败）。
 *
 * parts_bought、outfit 都是在 v1 上追加的可选字段：没买过、没存过的存档没有，版本号不变；换数据集（C-136）不动它们。
 * 记录跟着地块：游客闲置收回（C-100）、测试服放弃重选时和金币一起没了。接口与字段说明见 docs/plans/C-507.md。
 */
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_SLOTS, type Appearance } from '../p0/online/appearance.js';

export type Slot = keyof typeof DEFAULT_SLOTS;
export const SLOTS = Object.keys(DEFAULT_SLOTS) as Slot[];

/** dynamic_farm.json 的 wardrobe：在售的部件和单价（金币）。没有这一项等于什么都不卖。 */
export interface WardrobeRules { prices: Record<string, number> }

/** 部件单价上限，与其它买卖价格同一量级（C-497#2 第 1 题：特效件 500～1200）。 */
export const MAX_PART_PRICE = 100_000;
const PART_RE = /^[a-z0-9_-]{1,64}$/;

/** 规则的形状：编号格式、单价 1–100000、不和 Jasmine 柜台（economy.buy_prices）的物品重名。部件是否存在由 WardrobeCatalog.check 核。 */
export function parseWardrobeRules(r: { wardrobe?: WardrobeRules; economy: { buy_prices: Record<string, number> } }, fail: (what: string) => never): void {
  const w = r.wardrobe;
  if (w === undefined) return;
  if (!w || typeof w !== 'object' || Array.isArray(w) || !w.prices || typeof w.prices !== 'object' || Array.isArray(w.prices))
    fail('wardrobe.prices 不对');
  for (const [id, price] of Object.entries(w.prices)) {
    if (!PART_RE.test(id) || !Number.isInteger(price) || price < 1 || price > MAX_PART_PRICE) fail(`wardrobe.prices.${id} 不对`);
    if (Object.hasOwn(r.economy.buy_prices, id)) fail(`wardrobe.prices.${id} 和 economy.buy_prices 重名`);
  }
}

/** 部件 id 在售时的单价；不在售为 undefined。 */
export const partPrice = (w: WardrobeRules | undefined, id: string): number | undefined =>
  w && Object.hasOwn(w.prices, id) ? w.prices[id] : undefined;

/**
 * 玩家能穿的部件（assets/avatar）：内置的和按需包里的，都去掉 demo_denylist 和 npc_only（同联机房间的 AppearanceCatalog）。
 * 只认编号和槽位，不管模型路径。
 */
export class WardrobeCatalog {
  /** 内置部件（默认拥有）：编号 → 槽位。 */
  readonly builtin = new Map<string, Slot>();
  /** 按需包里的部件（要买）：编号 → 槽位。 */
  readonly packs = new Map<string, Slot>();

  constructor(files: { manifest: unknown; denylist: unknown; npcOnly?: unknown; packParts: unknown }) {
    const ids = (v: unknown, key: string): Set<string> => {
      const list = (v as Record<string, unknown> | undefined)?.[key];
      if (!Array.isArray(list)) throw new Error(`wardrobe: ${key} 不是列表`);
      return new Set(list.map(String));
    };
    const denied = ids(files.denylist, 'hidden');
    const npc = files.npcOnly === undefined ? new Set<string>() : ids(files.npcOnly, 'npc_only');
    const add = (to: Map<string, Slot>, raw: unknown, what: string) => {
      const parts = (raw as { parts?: unknown } | undefined)?.parts;
      if (!Array.isArray(parts)) throw new Error(`wardrobe: ${what} 没有 parts`);
      for (const p of parts as { id?: unknown; slot?: unknown }[]) {
        if (typeof p?.id !== 'string' || !PART_RE.test(p.id) || typeof p.slot !== 'string' || !Object.hasOwn(DEFAULT_SLOTS, p.slot))
          throw new Error(`wardrobe: ${what} 里的部件 ${String(p?.id)} 不对`);
        if (denied.has(p.id) || npc.has(p.id) || this.builtin.has(p.id) || this.packs.has(p.id)) continue;
        to.set(p.id, p.slot as Slot);
      }
    };
    add(this.builtin, files.manifest, 'parts_manifest.json');
    add(this.packs, files.packParts, 'pack_parts.json');
  }

  /** 从 assets/avatar 读：parts_manifest.json、demo_denylist.json、pack_parts.json 必须有，npc_only.json 可以没有。 */
  static load(root: string): WardrobeCatalog {
    const read = (name: string) => JSON.parse(readFileSync(path.join(root, name), 'utf8'));
    const npcFile = path.join(root, 'npc_only.json');
    return new WardrobeCatalog({ manifest: read('parts_manifest.json'), denylist: read('demo_denylist.json'),
      npcOnly: existsSync(npcFile) ? read('npc_only.json') : undefined, packParts: read('pack_parts.json') });
  }

  /** 部件的槽位；不认得的（含 denylist、npc_only）为 undefined。 */
  slotOf(id: string): Slot | undefined {
    return this.builtin.get(id) ?? this.packs.get(id);
  }

  /** 启动时核对在售清单：每件都要是按需包里能穿的部件；内置的免费，不能上架。不对就抛错，服务不启动。 */
  check(w: WardrobeRules | undefined): void {
    for (const id of Object.keys(w?.prices ?? {})) {
      if (this.builtin.has(id)) throw new Error(`dynamic_farm.json: wardrobe.prices.${id} 是内置部件，默认拥有，不能上架`);
      if (!this.packs.has(id)) throw new Error(`dynamic_farm.json: wardrobe.prices.${id} 不是能穿的按需包部件`);
    }
  }
}

/** 存档里买过的部件：只留编号成形、时间是非负整数的条目；不成形或没有为 {}。 */
export function partsBoughtOf(raw: unknown): Record<string, number> {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  return Object.fromEntries(Object.entries(raw as Record<string, unknown>)
    .filter(([id, at]) => PART_RE.test(id) && Number.isInteger(at) && (at as number) >= 0)) as Record<string, number>;
}

/** 玩家拥有这件吗：内置的都有；其余看存档里买过没有。 */
export const ownsPart = (catalog: WardrobeCatalog, bought: Record<string, number> | undefined, id: string): boolean =>
  catalog.builtin.has(id) || Boolean(bought && Object.hasOwn(bought, id));

/**
 * 命令里的穿搭只核形状（同联机 AppearanceCatalog.parse 的格式）：{version: 1, slots}，槽位只能是 DEFAULT_SLOTS 里的，
 * 每个值是 0–64 字的字符串，必穿的槽位（身体、眼睛、发型、衣服、鞋）不能空；没给的槽位按默认补上。
 * 部件认不认得、有没有在 outfitRefusal 里核。不成形为 null。
 */
export function parseOutfit(raw: unknown): Appearance | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const v = raw as Record<string, unknown>;
  if (v.version !== 1 || Object.keys(v).some(k => k !== 'version' && k !== 'slots')) return null;
  const slots = v.slots;
  if (!slots || typeof slots !== 'object' || Array.isArray(slots)) return null;
  if (Object.keys(slots).some(k => !Object.hasOwn(DEFAULT_SLOTS, k))) return null;
  const out: Appearance = { version: 1, slots: { ...DEFAULT_SLOTS } };
  for (const slot of SLOTS) {
    const id = (slots as Record<string, unknown>)[slot] ?? DEFAULT_SLOTS[slot];
    if (typeof id !== 'string' || id.length > 64 || (id === '' && DEFAULT_SLOTS[slot] !== '')) return null;
    out.slots[slot] = id;
  }
  return out;
}

/**
 * 能不能存这套穿搭（parseOutfit 之后）：空着的槽位不管；每件要认得、在它的槽位上
 * （UNKNOWN_PART，带 parts），而且已拥有（PART_NOT_OWNED，带 parts）。能存返回 null。
 */
export function outfitRefusal(catalog: WardrobeCatalog, bought: Record<string, number> | undefined, outfit: Appearance):
  { code: string; detail: Record<string, unknown> } | null {
  const unknown: string[] = [], unowned: string[] = [];
  for (const slot of SLOTS) {
    const id = outfit.slots[slot];
    if (id === '') continue;
    if (catalog.slotOf(id) !== slot) unknown.push(id);
    else if (!ownsPart(catalog, bought, id)) unowned.push(id);
  }
  if (unknown.length) return { code: 'UNKNOWN_PART', detail: { parts: unknown } };
  if (unowned.length) return { code: 'PART_NOT_OWNED', detail: { parts: unowned } };
  return null;
}

/**
 * 查询用的视图（GET /v1/parcels/mine/wardrobe）：内置的、买过的、合起来拥有的、在售清单（单价和是否已拥有）。
 * 没有地块的玩家只拥有内置部件。
 */
export function wardrobeView(catalog: WardrobeCatalog, rules: WardrobeRules | undefined, bought: Record<string, number>) {
  const builtin = [...catalog.builtin.keys()];
  return {
    builtin,
    bought,
    owned: [...builtin, ...Object.keys(bought).filter(id => !catalog.builtin.has(id))],
    shop: Object.entries(rules?.prices ?? {}).map(([part, price]) => ({ part, slot: catalog.slotOf(part) ?? null, price,
      owned: ownsPart(catalog, bought, part) })),
  };
}

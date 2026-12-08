/**
 * A player's look on the wire (P0 online rooms): slot → part id, checked against the avatar parts a player may wear.
 * The Journey realtime rooms read the same catalog (realtime/appearance.ts) until the Journey server is retired
 * (SGODOT-304); P0 owns it so that retirement leaves P0 whole.
 */
import { existsSync, readFileSync } from 'node:fs';
import path from 'node:path';

export const DEFAULT_SLOTS = {
  body: 'body00', eyes: 'eyes00', hairHat: 'hairhat0', cloth: 'cloth0', shoes: 'shoes0',
  shoulderBag: '', messengerBag: '', pocketBag: '', backpack: '', headset: '',
  handleft: '', handright: '', mask: '', glass: '',
} as const;
export type Appearance = { version: 1; slots: Record<keyof typeof DEFAULT_SLOTS, string> };
export const defaultAppearance = (): Appearance => ({ version: 1, slots: { ...DEFAULT_SLOTS } });

/** APPEARANCE_PACK_PARTS=1: the on-demand pack parts (SEN-C-427) may be worn on the wire; unset or 0, not. Anything else
 * stops the process (null). */
export function packPartsFromEnv(env: Record<string, string | undefined>): boolean | null {
  const raw = env.APPEARANCE_PACK_PARTS ?? '';
  return raw === '' || raw === '0' ? false : raw === '1' ? true : null;
}

/** Cosmetic IDs only: no paths, transforms, ownership grants or combat attributes. `root`: assets/avatar (its parts
 * manifest, the demo denylist and the NPC-only list). `packParts` (SEN-C-427): also the parts of the on-demand packs
 * (pack_parts.json, the index the game ships; the client downloads a pack when someone in the room wears its part).
 * Off unless APPEARANCE_PACK_PARTS=1: no player picks them yet (C-417#4), only QA servers and their test players do.
 * The demo denylist and the NPC-only list hold for them as for the builtin parts (SEN-C-430#6).
 * `owned` (SEN-C-509, the dynamic farm's rooms): with it off, the pack parts are known all the same but taken only from a
 * player who owns them (parse's `owns`: the parts they bought in the wardrobe shop, SEN-C-507), never from anyone else. */
export class AppearanceCatalog {
  private parts = new Map<string, string>();
  /** Pack parts taken only from their owners (`owned` on, `packParts` off): id → slot. */
  private bought = new Map<string, string>();
  /** How many parts the NPC-only list holds (0 with no npc_only.json): the start-up log shows it (SEN-C-469). */
  readonly npcOnly: number;
  constructor(root: string, packParts = packPartsFromEnv(process.env), owned = false) {
    if (packParts === null) throw new Error('APPEARANCE_PACK_PARTS must be 0 or 1');
    const manifest = JSON.parse(readFileSync(path.join(root, 'parts_manifest.json'), 'utf8'));
    const denied = new Set(JSON.parse(readFileSync(path.join(root, 'demo_denylist.json'), 'utf8')).hidden);
    // NPC-only parts (SGODOT-229) dress the outpost NPCs on the client; no player may send them.
    const npcFile = path.join(root, 'npc_only.json');
    const npcOnly = new Set<string>(existsSync(npcFile) ? JSON.parse(readFileSync(npcFile, 'utf8')).npc_only ?? [] : []);
    this.npcOnly = npcOnly.size;
    const wearable = (id: string) => !denied.has(id) && !npcOnly.has(id);
    for (const part of manifest.parts) if (wearable(part.id)) this.parts.set(part.id, part.slot);
    if (packParts || owned) for (const part of JSON.parse(readFileSync(path.join(root, 'pack_parts.json'), 'utf8')).parts)
      if (!this.parts.has(part.id) && wearable(part.id)) (packParts ? this.parts : this.bought).set(part.id, part.slot);
  }
  /** `owns`: whether the sender owns a pack part (SEN-C-509); without it only the parts anyone may wear are taken. */
  parse(raw: unknown, owns?: (id: string) => boolean): Appearance {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('APPEARANCE_INVALID');
    const value = raw as Record<string, unknown>;
    if (value.version !== 1 || Object.keys(value).some(k => k !== 'version' && k !== 'slots') ||
      !value.slots || typeof value.slots !== 'object' || Array.isArray(value.slots)) throw new Error('APPEARANCE_INVALID');
    const slots = value.slots as Record<string, unknown>, result = defaultAppearance();
    if (Object.keys(slots).some(k => !Object.hasOwn(DEFAULT_SLOTS, k))) throw new Error('APPEARANCE_INVALID');
    for (const slot of Object.keys(DEFAULT_SLOTS) as (keyof typeof DEFAULT_SLOTS)[]) {
      const id = slots[slot] ?? DEFAULT_SLOTS[slot];
      if (typeof id !== 'string' || id.length > 64 || (id === '' ? DEFAULT_SLOTS[slot] !== '' : this.parts.get(id) !== slot
        && !(this.bought.get(id) === slot && owns?.(id) === true))) throw new Error('APPEARANCE_INVALID');
      result.slots[slot] = id;
    }
    return result;
  }
}

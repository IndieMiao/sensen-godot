import { copyFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import { AppearanceCatalog, defaultAppearance } from '../../src/realtime/appearance.js';
import { AppearanceCatalog as AvatarCatalog, packPartsFromEnv } from '../../src/p0/online/appearance.js';

// SEN-C-427: the on-demand packs' parts (assets/avatar/pack_parts.json, the index the game ships) may be worn on the
// wire only where the server is told so (APPEARANCE_PACK_PARTS=1, QA servers); no player picks them yet (C-417#4).
const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const regions = path.join(repo, 'assets/farm/data/regions.json');
const index = JSON.parse(readFileSync(path.join(repo, 'assets/avatar/pack_parts.json'), 'utf8')).parts as { id: string; slot: string }[];
const cloth = index.find(p => p.slot === 'cloth')!.id;
const look = (slots: Record<string, string>) => ({ version: 1, slots: { ...defaultAppearance().slots, ...slots } });

describe('on-demand pack parts on the wire (SEN-C-427)', () => {
  it('are refused unless switched on', () => {
    expect(() => new AppearanceCatalog(regions, false).parse(look({ cloth }))).toThrow('APPEARANCE_INVALID');
    expect(() => new AvatarCatalog(path.join(repo, 'assets/avatar'), false).parse(look({ cloth }))).toThrow('APPEARANCE_INVALID');
  });
  it('are taken in their own slot when switched on, and nowhere else', () => {
    const catalog = new AppearanceCatalog(regions, true);
    expect(catalog.parse(look({ cloth }))).toEqual(look({ cloth }));
    expect(() => catalog.parse(look({ hairHat: cloth }))).toThrow('APPEARANCE_INVALID');
    expect(catalog.parse(look({ cloth: 'cloth1' }))).toEqual(look({ cloth: 'cloth1' }));   // the builtin parts as before
    for (const part of index) expect(catalog.parse(look({ [part.slot]: part.id })).slots).toMatchObject({ [part.slot]: part.id });
  });
  it('keep to the demo denylist and the NPC-only list when switched on (SEN-C-430#6)', () => {
    const root = mkdtempSync(path.join(tmpdir(), 'appearance-'));
    try {
      const [hidden, npc, kept] = [index.find(p => p.slot === 'cloth')!, index.find(p => p.slot === 'hairHat')!, index.find(p => p.slot === 'shoes')!];
      for (const name of ['parts_manifest.json', 'pack_parts.json']) copyFileSync(path.join(repo, 'assets/avatar', name), path.join(root, name));
      writeFileSync(path.join(root, 'demo_denylist.json'), JSON.stringify({ version: 1, hidden: [hidden.id] }));
      writeFileSync(path.join(root, 'npc_only.json'), JSON.stringify({ version: 1, npc_only: [npc.id] }));
      const catalog = new AvatarCatalog(root, true);
      expect(() => catalog.parse(look({ cloth: hidden.id }))).toThrow('APPEARANCE_INVALID');
      expect(() => catalog.parse(look({ hairHat: npc.id }))).toThrow('APPEARANCE_INVALID');
      expect(catalog.parse(look({ shoes: kept.id })).slots.shoes).toBe(kept.id);
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });
  it('with `owned` (the dynamic farm rooms, SEN-C-509) are taken only from a player who owns them, in their own slot', () => {
    const catalog = new AppearanceCatalog(regions, false, true);
    const mine = new Set([cloth]);
    const owns = (id: string) => mine.has(id);
    expect(catalog.parse(look({ cloth }), owns)).toEqual(look({ cloth }));
    expect(() => catalog.parse(look({ cloth }))).toThrow('APPEARANCE_INVALID');                  // no owner check: refused
    expect(() => catalog.parse(look({ cloth }), () => false)).toThrow('APPEARANCE_INVALID');     // not owned: refused
    expect(() => catalog.parse(look({ hairHat: cloth }), owns)).toThrow('APPEARANCE_INVALID');  // owned, wrong slot
    expect(catalog.parse(look({ cloth: 'cloth1' }), () => false)).toEqual(look({ cloth: 'cloth1' }));   // builtin parts as before
    // an owner check cannot let in what is no part at all, nor a pack part on a catalog without `owned` (Journey, P0)
    expect(() => catalog.parse(look({ cloth: 'nosuchpart' }), () => true)).toThrow('APPEARANCE_INVALID');
    expect(() => new AppearanceCatalog(regions, false).parse(look({ cloth }), () => true)).toThrow('APPEARANCE_INVALID');
    // APPEARANCE_PACK_PARTS=1 (QA servers) still takes every pack part from anyone
    expect(new AppearanceCatalog(regions, true, true).parse(look({ cloth }), () => false)).toEqual(look({ cloth }));
  });
  it('with `owned` keep to the demo denylist and the NPC-only list (SEN-C-509)', () => {
    const root = mkdtempSync(path.join(tmpdir(), 'appearance-'));
    try {
      const [hidden, npc] = [index.find(p => p.slot === 'cloth')!, index.find(p => p.slot === 'hairHat')!];
      for (const name of ['parts_manifest.json', 'pack_parts.json']) copyFileSync(path.join(repo, 'assets/avatar', name), path.join(root, name));
      writeFileSync(path.join(root, 'demo_denylist.json'), JSON.stringify({ version: 1, hidden: [hidden.id] }));
      writeFileSync(path.join(root, 'npc_only.json'), JSON.stringify({ version: 1, npc_only: [npc.id] }));
      const catalog = new AvatarCatalog(root, false, true);
      expect(() => catalog.parse(look({ cloth: hidden.id }), () => true)).toThrow('APPEARANCE_INVALID');
      expect(() => catalog.parse(look({ hairHat: npc.id }), () => true)).toThrow('APPEARANCE_INVALID');
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });
  it('APPEARANCE_PACK_PARTS is 0, 1 or unset', () => {
    expect(packPartsFromEnv({})).toBe(false);
    expect(packPartsFromEnv({ APPEARANCE_PACK_PARTS: '0' })).toBe(false);
    expect(packPartsFromEnv({ APPEARANCE_PACK_PARTS: '1' })).toBe(true);
    expect(packPartsFromEnv({ APPEARANCE_PACK_PARTS: 'yes' })).toBeNull();
    expect(() => new AppearanceCatalog(regions, null)).toThrow('APPEARANCE_PACK_PARTS');
  });
});

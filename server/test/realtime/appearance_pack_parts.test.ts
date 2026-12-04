import { readFileSync } from 'node:fs';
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
  it('APPEARANCE_PACK_PARTS is 0, 1 or unset', () => {
    expect(packPartsFromEnv({})).toBe(false);
    expect(packPartsFromEnv({ APPEARANCE_PACK_PARTS: '0' })).toBe(false);
    expect(packPartsFromEnv({ APPEARANCE_PACK_PARTS: '1' })).toBe(true);
    expect(packPartsFromEnv({ APPEARANCE_PACK_PARTS: 'yes' })).toBeNull();
    expect(() => new AppearanceCatalog(regions, null)).toThrow('APPEARANCE_PACK_PARTS');
  });
});

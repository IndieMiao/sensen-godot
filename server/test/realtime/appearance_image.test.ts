import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it } from 'vitest';
import { AppearanceCatalog, DEFAULT_SLOTS, defaultAppearance } from '../../src/realtime/appearance.js';

// SEN-C-469: the farm image left assets/avatar/npc_only.json out, so production let players wear the NPC-only parts.
// Every avatar list the catalogue reads must be in each server image: copied by the Dockerfile to the path the server
// reads it from and let through by that image's ignore file. No docker here: the Dockerfile and the ignore file are
// read the way docker reads them (the ignore file's last matching pattern wins, a pattern on a directory covers its files).
const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const AVATAR = 'assets/avatar';
const images = [
  { dockerfile: 'server/Dockerfile', ignore: '.dockerignore',
    reads: ['parts_manifest.json', 'demo_denylist.json', 'npc_only.json', 'pack_parts.json'] },
  // P0 never sets APPEARANCE_PACK_PARTS, so it does not read pack_parts.json.
  { dockerfile: 'server/deploy/p0/Dockerfile', ignore: 'server/deploy/p0/Dockerfile.dockerignore',
    reads: ['parts_manifest.json', 'demo_denylist.json', 'npc_only.json'] },
];
const dirs: string[] = [];
afterEach(() => { for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true }); });

/** Where a context file lands under the image's /repo (both stages work there), or undefined when no COPY of the build
 * context (not --from another stage) takes it. */
function imagePath(dockerfile: string, file: string): string | undefined {
  const lines = readFileSync(path.join(repo, dockerfile), 'utf8').replace(/\\\n/g, ' ').split('\n').map(l => l.trim().split(/\s+/));
  for (const words of lines) {
    if (words[0] !== 'COPY' || words.some(w => w.startsWith('--from='))) continue;
    const args = words.slice(1).filter(w => !w.startsWith('--')), dest = args.pop()!;
    const sources = args.map(s => s.replace(/^\.\//, '').replace(/\/$/, ''));
    for (const src of sources) {
      if (file === src) return path.posix.join(dest, sources.length > 1 || dest.endsWith('/') ? path.posix.basename(src) : '');
      if (file.startsWith(`${src}/`)) return path.posix.join(dest, file.slice(src.length + 1));
    }
  }
  return undefined;
}

/** Whether the ignore file lets this context path through. */
function inContext(ignore: string, file: string): boolean {
  const rules = readFileSync(path.join(repo, ignore), 'utf8').split('\n').map(l => l.trim()).filter(l => l && !l.startsWith('#'))
    .map(l => {
      const keep = l.startsWith('!'), glob = (keep ? l.slice(1) : l).replace(/^\/+/, '');
      const body = glob.split(/(\*\*\/|\*\*|\*|\?)/).map(t => t === '**/' ? '(?:.*/)?' : t === '**' ? '.*' : t === '*' ? '[^/]*'
        : t === '?' ? '[^/]' : t.replace(/[.+^${}()|[\]\\]/g, '\\$&')).join('');
      return { keep, re: new RegExp(`^${body}$`) };
    });
  const parts = file.split('/'), paths = parts.map((_, i) => parts.slice(0, i + 1).join('/'));
  let included = true;
  for (const rule of rules) if (paths.some(p => rule.re.test(p))) included = rule.keep;
  return included;
}

describe('avatar lists in the server images (SEN-C-469)', () => {
  it('the ignore-file reading matches docker on known cases', () => {
    expect(inContext('.dockerignore', 'server/src/index.ts')).toBe(true);
    expect(inContext('.dockerignore', 'server/node_modules/x/index.js')).toBe(false);
    expect(inContext('.dockerignore', 'assets/avatar/parts_manifest.json')).toBe(true);
    expect(inContext('.dockerignore', 'assets/avatar/tex/body00.png')).toBe(false);
    expect(imagePath('server/deploy/p0/Dockerfile', 'assets/avatar/demo_denylist.json')).toBe('assets/avatar/demo_denylist.json');
    expect(imagePath('server/Dockerfile', 'server/src/index.ts')).toBe('server/src/index.ts');
  });

  for (const image of images)
    it(`${image.dockerfile} ships every list the catalogue reads`, () => {
      const missing = image.reads.map(f => `${AVATAR}/${f}`)
        .filter(f => !inContext(image.ignore, f) || imagePath(image.dockerfile, f) !== f);
      expect(missing).toEqual([]);
    });

  it('a catalogue built from what the farm image ships refuses the NPC-only parts and keeps the others', () => {
    const root = mkdtempSync(path.join(tmpdir(), 'avatar-image-')); dirs.push(root);
    mkdirSync(path.join(root, 'farm/data'), { recursive: true });
    writeFileSync(path.join(root, 'farm/data/regions.json'), '{}');
    mkdirSync(path.join(root, 'avatar'));
    const shipped = readdirSync(path.join(repo, AVATAR)).map(f => `${AVATAR}/${f}`)
      .filter(f => inContext('.dockerignore', f) && imagePath('server/Dockerfile', f) === f);
    for (const f of shipped) copyFileSync(path.join(repo, f), path.join(root, 'avatar', path.basename(f)));
    const catalog = new AppearanceCatalog(path.join(root, 'farm/data/regions.json'), false);

    const manifest = new Map<string, string>(JSON.parse(readFileSync(path.join(repo, AVATAR, 'parts_manifest.json'), 'utf8')).parts
      .map((p: { id: string; slot: string }) => [p.id, p.slot]));
    const npcOnly: string[] = JSON.parse(readFileSync(path.join(repo, AVATAR, 'npc_only.json'), 'utf8')).npc_only;
    const worn = npcOnly.filter(id => manifest.has(id));
    expect(worn.length).toBeGreaterThan(0);
    expect(catalog.npcOnly).toBe(npcOnly.length);
    const look = (slot: string, id: string) => ({ version: 1, slots: { ...defaultAppearance().slots, [slot]: id } });
    for (const id of worn) expect(() => catalog.parse(look(manifest.get(id)!, id)), id).toThrow('APPEARANCE_INVALID');
    // the pizzaiolo's hat (0.4.10) is refused; an ordinary hat is not
    expect(() => catalog.parse(look('hairHat', 'hairhat_npc_pizzaiolo'))).toThrow('APPEARANCE_INVALID');
    expect(catalog.parse(look('hairHat', 'hairhat51'))).toEqual(look('hairHat', 'hairhat51'));
    expect(catalog.parse(defaultAppearance())).toEqual({ version: 1, slots: DEFAULT_SLOTS });
  });
});

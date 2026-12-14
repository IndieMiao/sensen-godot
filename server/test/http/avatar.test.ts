/**
 * 账号头像图（SEN-C-322）：上传、换设备取回、只读自己的、大小与格式限制、一个账号只留最新一张、删号一起删。
 * 同一组场景跑内存与 PostgreSQL 两套 Store。
 */
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import { createHash, randomBytes } from 'node:crypto';
import { crc32, deflateSync } from 'node:zlib';
import pg from 'pg';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { PgStore } from '../../src/db/pg_store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import type { Store } from '../../src/http/store.js';
import { newInstallKey } from '../../src/http/auth.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import type { Mailer } from '../../src/accounts/mailer.js';
import { DEFAULT_AVATAR_LIMITS, parseAvatarUpload, pngSize } from '../../src/accounts/avatar.js';

const DSN = process.env.TEST_DATABASE_URL;
const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const REGIONS = path.join(DEFAULT_CONTENT_DIR, 'regions.json');

function chunk(type: string, data: Buffer): Buffer {
  const head = Buffer.alloc(8);
  head.writeUInt32BE(data.length, 0);
  head.write(type, 4, 'latin1');
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([head.subarray(4), data])), 0);
  return Buffer.concat([head, data, crc]);
}

/** A real RGBA PNG of `w`×`h` filled with one colour, plus any extra chunks before IDAT. */
export function makePng(w: number, h: number, rgba = [200, 120, 80, 255], extra: Buffer[] = [], noise = false): Buffer {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8; ihdr[9] = 6; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
  const raw = Buffer.alloc(h * (1 + w * 4));
  const random = noise ? randomBytes(raw.length) : null;
  for (let y = 0; y < h; y++) {
    const row = y * (1 + w * 4);
    for (let x = 0; x < w; x++) for (let c = 0; c < 4; c++) raw[row + 1 + x * 4 + c] = random ? random[row + 1 + x * 4 + c] : rgba[c];
  }
  return Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), chunk('IHDR', ihdr), ...extra,
    chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

describe('avatar PNG validation', () => {
  it('accepts a square PNG and reports its size and hash', () => {
    const png = makePng(256, 256);
    expect(pngSize(png)).toEqual({ width: 256, height: 256 });
    const parsed = parseAvatarUpload({ png_base64: png.toString('base64') });
    expect(parsed).toMatchObject({ ok: true, width: 256, height: 256, sha256: createHash('sha256').update(png).digest('hex') });
  });

  it('refuses what is not a clean PNG within the limits', () => {
    const b64 = (b: Buffer) => ({ png_base64: b.toString('base64') });
    expect(parseAvatarUpload({})).toEqual({ ok: false, code: 'SCHEMA' });
    expect(parseAvatarUpload({ png_base64: 'not base64!' })).toEqual({ ok: false, code: 'SCHEMA' });
    expect(parseAvatarUpload(b64(Buffer.from('GIF89a this is not a png at all, really not')))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    // JPEG magic.
    expect(parseAvatarUpload(b64(Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(64)])))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    // Too small, too large a side.
    expect(parseAvatarUpload(b64(makePng(16, 16)))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    expect(parseAvatarUpload(b64(makePng(1024, 64)))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    // Metadata chunks (text, EXIF) are refused, not stored.
    expect(parseAvatarUpload(b64(makePng(64, 64, undefined, [chunk('tEXt', Buffer.from('Author\0someone'))])))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    expect(parseAvatarUpload(b64(makePng(64, 64, undefined, [chunk('eXIf', Buffer.alloc(8))])))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    // Truncated, and trailing bytes after IEND.
    const png = makePng(64, 64);
    expect(parseAvatarUpload(b64(png.subarray(0, png.length - 6)))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    expect(parseAvatarUpload(b64(Buffer.concat([png, Buffer.from('junk')])))).toEqual({ ok: false, code: 'INVALID_IMAGE' });
    // Over the byte limit (noise does not compress).
    const big = makePng(300, 300, undefined, [], true);
    expect(big.length).toBeGreaterThan(DEFAULT_AVATAR_LIMITS.maxBytes);
    expect(parseAvatarUpload(b64(big))).toEqual({ ok: false, code: 'IMAGE_TOO_LARGE' });
    expect(parseAvatarUpload(b64(png), { ...DEFAULT_AVATAR_LIMITS, maxBytes: 64 })).toEqual({ ok: false, code: 'IMAGE_TOO_LARGE' });
  });
});

let pool: pg.Pool | undefined;
beforeAll(async () => { if (DSN) { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); } });
afterAll(async () => { await pool?.end(); });

/** [name, enabled, isPg, make]: only the PgStore group touches the PostgreSQL tables. */
const makers: [string, boolean, boolean, (now: () => number) => Store][] = [
  ['MemoryStore', true, false, now => new MemoryStore({ content, timezone: 'Asia/Shanghai', plot: plotFor(content), now, contentVersion: CV })],
  ['PgStore', Boolean(DSN), true, now => new PgStore({ pool: pool!, content, contentVersion: CV, timezone: () => 'Asia/Shanghai', plot: plotFor(content), now })],
];

for (const [name, enabled, isPg, makeStore] of makers) {
  describe.skipIf(!enabled)(`${name}: account avatar`, () => {
    let app: FastifyInstance;
    let store: Store;
    let clock = Date.UTC(2026, 11, 1, 2);
    let mail: { email: string; code: string; purpose: string }[] = [];
    const mailer: Mailer = { async sendCode(email, code, purpose) { mail.push({ email, code, purpose }); } };

    beforeEach(async () => {
      if (isPg) await truncateAll(pool!);
      mail = [];
      clock = Date.UTC(2026, 11, 1, 2);
      store = makeStore(() => clock);
      app = await buildApp({ store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
        regionsFile: REGIONS, pepper: 'test-pepper', now: () => clock, mailer });
    });
    afterEach(async () => { await app.close(); });

    const bearer = (token: string) => ({ authorization: `Bearer ${token}` });
    const register = async (email: string) =>
      (await app.inject({ method: 'POST', url: '/v1/auth/email/register', payload: { email, password: 'correct horse' } })).json();
    const login = async (email: string) =>
      (await app.inject({ method: 'POST', url: '/v1/auth/email/login', payload: { email, password: 'correct horse' } })).json();
    const put = (token: string, png: Buffer | string) => app.inject({ method: 'PUT', url: '/v1/users/me/avatar', headers: bearer(token),
      payload: { png_base64: typeof png === 'string' ? png : png.toString('base64') } });
    const get = (token: string) => app.inject({ method: 'GET', url: '/v1/users/me/avatar', headers: bearer(token) });
    const rows = async () => Number((await pool!.query('SELECT count(*) AS n FROM user_avatars')).rows[0].n);

    it('stores the uploaded avatar and returns it on another device of the same account', async () => {
      const ada = await register('ada@example.com');
      expect((await get(ada.token)).statusCode).toBe(404);
      expect((await get(ada.token)).json().code).toBe('NO_AVATAR');
      const png = makePng(256, 256);
      const saved = await put(ada.token, png);
      expect(saved.statusCode).toBe(200);
      expect(saved.json()).toMatchObject({ sha256: createHash('sha256').update(png).digest('hex'), bytes: png.length,
        width: 256, height: 256, updated_at: clock });
      // A second device signs in to the same account and gets the same bytes.
      const phone = await login('ada@example.com');
      expect(phone.token).not.toBe(ada.token);
      const fetched = await get(phone.token);
      expect(fetched.statusCode).toBe(200);
      expect(fetched.headers['cache-control']).toBe('no-store');
      expect(Buffer.from(fetched.json().png_base64, 'base64').equals(png)).toBe(true);
      expect(fetched.json()).toMatchObject({ sha256: saved.json().sha256, updated_at: clock });
      // The data export includes it.
      const exported = (await app.inject({ method: 'GET', url: '/v1/users/me/export', headers: bearer(phone.token) })).json();
      expect(exported.avatar).toMatchObject({ png_base64: png.toString('base64'), sha256: saved.json().sha256 });
    });

    it('keeps only the latest avatar per account', async () => {
      const ada = await register('ada@example.com');
      await put(ada.token, makePng(128, 128, [10, 20, 30, 255]));
      clock += 60_000;
      const second = makePng(256, 256, [40, 50, 60, 255]);
      expect((await put(ada.token, second)).statusCode).toBe(200);
      const fetched = (await get(ada.token)).json();
      expect(Buffer.from(fetched.png_base64, 'base64').equals(second)).toBe(true);
      expect(fetched.updated_at).toBe(clock);
      if (isPg) expect(await rows()).toBe(1);
    });

    it('reads only one\'s own avatar: another account sees its own, guests and strangers are refused', async () => {
      const ada = await register('ada@example.com');
      const bob = await register('bob@example.com');
      await put(ada.token, makePng(64, 64));
      expect((await get(bob.token)).statusCode).toBe(404);
      const guest = (await app.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json().token as string;
      expect((await get(guest)).statusCode).toBe(401);
      expect((await get(guest)).json().code).toBe('LOGIN_REQUIRED');
      expect((await put(guest, makePng(64, 64))).statusCode).toBe(401);
      expect((await app.inject({ method: 'GET', url: '/v1/users/me/avatar' })).statusCode).toBe(401);
      expect((await app.inject({ method: 'PUT', url: '/v1/users/me/avatar', payload: { png_base64: makePng(64, 64).toString('base64') } })).statusCode).toBe(401);
      // There is no route to read someone else's by id.
      expect((await app.inject({ method: 'GET', url: `/v1/users/${ada.user_id}/avatar`, headers: bearer(bob.token) })).statusCode).toBe(404);
    });

    it('SEN-C-824: looks up an account player\'s avatar by player id (voice team faces); guests and accounts without one have none', async () => {
      const ada = await register('ada@example.com');
      const bob = await register('bob@example.com');
      const guest = (await app.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json();
      const png = makePng(64, 64);
      await put(ada.token, png);
      const sha = createHash('sha256').update(png).digest('hex');
      const shas = await store.playerAvatarShas([ada.player_id, bob.player_id, guest.player_id]);
      expect([...shas]).toEqual([[ada.player_id, sha]]);
      expect((await store.playerAvatarShas([])).size).toBe(0);
      const got = await store.playerAvatar(ada.player_id);
      expect(got?.sha256).toBe(sha);
      expect(got?.png.equals(png)).toBe(true);
      expect(await store.playerAvatar(bob.player_id)).toBeNull();
      expect(await store.playerAvatar(guest.player_id)).toBeNull();
      // A newer picture replaces the fingerprint.
      const next = makePng(64, 64, [10, 20, 30, 255]);
      await put(ada.token, next);
      expect((await store.playerAvatarShas([ada.player_id])).get(ada.player_id)).toBe(createHash('sha256').update(next).digest('hex'));
    });

    it('refuses other formats and oversized uploads and keeps the previous avatar', async () => {
      const ada = await register('ada@example.com');
      const first = makePng(64, 64);
      await put(ada.token, first);
      const jpeg = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(200)]);
      expect((await put(ada.token, jpeg)).json().code).toBe('INVALID_IMAGE');
      expect((await put(ada.token, 'definitely not base64')).json().code).toBe('SCHEMA');
      // Over the byte limit: 413 (the body limit or the image check, whichever comes first).
      expect((await put(ada.token, makePng(300, 300, undefined, [], true))).statusCode).toBe(413);
      const tight = await buildApp({ store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
        regionsFile: REGIONS, pepper: 'test-pepper', now: () => clock, mailer, avatarLimits: { maxBytes: 100 } });
      try {
        const over = await tight.inject({ method: 'PUT', url: '/v1/users/me/avatar', headers: bearer(ada.token),
          payload: { png_base64: makePng(64, 64).toString('base64') } });
        expect(over.statusCode).toBe(413);
        expect(over.json().code).toBe('IMAGE_TOO_LARGE');
      } finally { await tight.close(); }
      // Far over the limit: the body limit stops it before parsing.
      const huge = await app.inject({ method: 'PUT', url: '/v1/users/me/avatar', headers: bearer(ada.token),
        payload: { png_base64: 'A'.repeat(2 * 1024 * 1024) } });
      expect(huge.statusCode).toBe(413);
      expect(Buffer.from((await get(ada.token)).json().png_base64, 'base64').equals(first)).toBe(true);
    });

    it('deletes the avatar with the account (in the app and on the web page)', async () => {
      const ada = await register('ada@example.com');
      await put(ada.token, makePng(64, 64));
      const bob = await register('bob@example.com');
      await put(bob.token, makePng(64, 64));
      if (isPg) expect(await rows()).toBe(2);
      const gone = await app.inject({ method: 'DELETE', url: '/v1/users/me', headers: bearer(ada.token), payload: { password: 'correct horse' } });
      expect(gone.json()).toMatchObject({ ok: true, deleted: true });
      expect(await store.userAvatar(ada.user_id)).toBeNull();
      expect(await store.userAvatar(bob.user_id)).not.toBeNull();
      if (isPg) expect(await rows()).toBe(1);
      // Off-app deletion (email + password) takes it too.
      const web = await app.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'bob@example.com', password: 'correct horse' } });
      expect(web.json()).toMatchObject({ ok: true, deleted: true });
      expect(await store.userAvatar(bob.user_id)).toBeNull();
      if (isPg) expect(await rows()).toBe(0);
      // A new account with the same address starts without one.
      const fresh = await register('ada@example.com');
      expect((await get(fresh.token)).statusCode).toBe(404);
      // Writing for an account that is gone fails as NO_ACCOUNT (PostgreSQL: the foreign key), never storing a row.
      await expect(store.putUserAvatar(ada.user_id, { png: makePng(64, 64), sha256: 'x', updated_at: clock })).rejects.toThrow('NO_ACCOUNT');
      expect(await store.userAvatar(ada.user_id)).toBeNull();
    });

    it('answers 401 when the account is deleted while its upload is on the way', async () => {
      const ada = await register('ada@example.com');
      const put0 = store.putUserAvatar.bind(store);
      store.putUserAvatar = async () => { throw new Error('NO_ACCOUNT'); };
      try {
        const raced = await put(ada.token, makePng(64, 64));
        expect(raced.statusCode).toBe(401);
        expect(raced.json().code).toBe('LOGIN_REQUIRED');
      } finally { store.putUserAvatar = put0; }
    });
  });
}

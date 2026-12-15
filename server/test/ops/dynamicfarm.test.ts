/**
 * 动态农场正式服部署材料（C-96）：冒烟脚本在正式配置（C-101 起开放邮箱注册和 Google 登录）的服务上全部通过，
 * 在关着注册、关着 Google 或开着重选的服务上报错；冒烟不建号。compose 写死正式配置，只在回环地址发布端口，
 * 模板和 ops.sh 的禁写清单与 compose 一致；开放注册后发信必填。
 * C-146：正式配置关掉游客入口，冒烟核对它关着；ops.sh guests 删游客号前先整库备份、再备份游客数据并核对、加密，才删。
 * C-259：Google 登录按实际配置核对。正式服按所有者 Q-243 把 GOOGLE_CLIENT_IDS 置空，冒烟确认 503 GOOGLE_UNAVAILABLE 即通过；开着时照旧。
 * SEN-C-536：Journey 的邀请码组队语音在正式服关着：compose 把 LIVEKIT_* 和 VOICE_NAMESPACE 六项钉成空值，.env 里写了也不生效，ops.sh check 拒绝。
 */
import { afterEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { execFile, spawnSync } from 'node:child_process';
import { promisify } from 'node:util';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { hashPassword } from '../../src/accounts/password.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { firstInvite, runSmoke } from '../../src/ops/dynamicfarm_smoke.js';
import { ParcelVersionGate } from '../../src/parcels/version_gate.js';
import { makeKeys, signToken } from '../fixtures/firebase_tokens.js';
import { sha256Hex } from '../../src/accounts/apple_token.js';
import { DEFAULT_GOOGLE_CLIENT_IDS, googleClientIdsFromEnv, verifyGoogleIdToken } from '../../src/accounts/google_token.js';
import { voiceConfig } from '../../src/realtime/voice.js';
import { memory, seed } from '../realtime/helpers.js';

const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const DEPLOY = path.join(ROOT, 'server', 'deploy', 'dynamicfarm');
const WRITE = { dataset_version: 'sf-dynamic-farm-20261118-r4', parcel_id: 'p-3512001', center: [-122.4194, 37.7749] as [number, number] };

describe('dynamic farm smoke', () => {
  let app: FastifyInstance | undefined;
  afterEach(async () => { await app?.close(); app = undefined; });

  async function serve(opts: { signupClosed: boolean; reselect: boolean; google?: boolean; guestsOpen?: boolean; minVersion?: number }) {
    const now = () => Date.UTC(2026, 10, 24, 4);
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now, contentVersion: CV });
    const created = await store.createEmailUser('df-abcdefgh@invite.example.org', await hashPassword('k3mq-7hxa-pt2d-wz9e'), now());
    if (created.kind !== 'created') throw new Error('seed');
    app = await buildApp({ store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now, realtimeEnabled: false,
      gitSha: 'a'.repeat(40), signupClosed: opts.signupClosed, guestAccountsClosed: !opts.guestsOpen,
      google: opts.google === false ? undefined : { audiences: ['web-client.apps.googleusercontent.com'], keys: makeKeys('smoke').keys },
      parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules: loadParcelRules(DEFAULT_CONTENT_DIR), reselect: opts.reselect },
      ...(opts.minVersion === undefined ? {} : {
        parcelGate: new ParcelVersionGate(undefined, { DF_MIN_VERSION: String(opts.minVersion), DF_UPDATE_URL: 'https://example.org/app.apk' }) }) });
    const address = await app.listen({ port: 0, host: '127.0.0.1' });
    return { base: `${address}/v1`, store };
  }
  const invite = firstInvite('email,password,batch\ndf-abcdefgh@invite.example.org,k3mq-7hxa-pt2d-wz9e,wave-1\n');

  it('passes on the production configuration, including the isolated write path', async () => {
    const { base, store } = await serve({ signupClosed: false, reselect: false });
    const lines: string[] = [];
    const probes: string[] = [];
    const watched: typeof fetch = async (url, init) => {
      if (String(url).endsWith('/auth/email/register')) probes.push(JSON.parse(String(init?.body)).email);
      return fetch(url, init);
    };
    const result = await runSmoke({ base, gitSha: 'a'.repeat(40), invite, write: WRITE, log: l => { lines.push(l); }, fetch: watched });
    expect(result.failures).toEqual([]);
    expect(result.ok).toBe(true);
    expect(result.farm).toMatchObject({ parcel_id: 'p-3512001', farm: { tilled: ['1,1'], house: expect.any(Object) } });
    expect(lines.join('\n')).not.toContain('k3mq-7hxa-pt2d-wz9e');
    expect(lines).toEqual(expect.arrayContaining(['✓ 邮箱注册已开放', '✓ Google 登录已开启', '✓ 游客入口已关', '✓ 不登录不能认领']));
    // The guest probe never makes a player (C-146).
    expect(await store.installationKnown('0'.repeat(64))).toBe(false);
    // The sign-up probe never makes an account.
    expect(probes).toHaveLength(1);
    expect(await store.userByEmail(probes[0])).toBeNull();
    // A second run on the same account reads the saved parcel back instead of saving again.
    expect((await runSmoke({ base, invite, write: WRITE })).ok).toBe(true);
  });

  it('fails when sign-up is closed, Google is off, guests can sign in, reselect is on or another build is running', async () => {
    const { base } = await serve({ signupClosed: true, reselect: true, google: false, guestsOpen: true });
    const result = await runSmoke({ base, gitSha: 'b'.repeat(40), invite });
    expect(result.ok).toBe(false);
    expect(result.failures).toEqual([`运行的是 ${'b'.repeat(40)}`, '邮箱注册已开放', 'Google 登录已开启', '游客入口已关', '“放弃并重选”关闭']);
  });

  // C-259：正式服按 Q-243 只开邮箱注册，Google 登录关着；按配置判断时这一项通过，其余各项照旧核对。
  it('passes with Google sign-in off when the configuration has it off, and still checks everything else', async () => {
    const { base } = await serve({ signupClosed: false, reselect: false, google: false });
    const lines: string[] = [];
    const result = await runSmoke({ base, gitSha: 'a'.repeat(40), invite, google: false, log: l => { lines.push(l); } });
    expect(result.failures).toEqual([]);
    expect(lines).toEqual(['✓ 健康检查', `✓ 运行的是 ${'a'.repeat(40)}`, '✓ 邮箱注册已开放', '✓ Google 登录已关闭（按配置）',
      '✓ 游客入口已关', '✓ 不登录不能认领', '✓ 不登录不能存档', '✓ 邀请账号登录', '✓ “放弃并重选”关闭']);
    // Without the configuration the default still expects Google on, as before (C-101).
    expect((await runSmoke({ base })).failures).toEqual(['Google 登录已开启']);
  });

  // SEN-C-863：0.4.14 起正式服的最低版本门一直开着；冒烟先核对门挡住不带版本号的请求，再带上最低版本照旧核对各项。
  it('with the minimum version gate on, checks the gate refuses a request with no version and passes the rest with one', async () => {
    const { base } = await serve({ signupClosed: false, reselect: false, google: false, minVersion: 2026112908 });
    const lines: string[] = [];
    const sent: (string | null)[] = [];
    const watched: typeof fetch = async (url, init) => {
      if (String(url).includes('/parcels/')) sent.push(new Headers(init?.headers).get('x-df-version'));
      return fetch(url, init);
    };
    const result = await runSmoke({ base, gitSha: 'a'.repeat(40), invite, google: false, log: l => { lines.push(l); }, fetch: watched });
    expect(result.failures).toEqual([]);
    expect(lines).toEqual(['✓ 健康检查', `✓ 运行的是 ${'a'.repeat(40)}`, '✓ 邮箱注册已开放', '✓ Google 登录已关闭（按配置）',
      '✓ 游客入口已关', '✓ 最低版本门开着（2026112908）：不带版本号的地块请求回 426', '✓ 不登录不能认领', '✓ 不登录不能存档',
      '✓ 邀请账号登录', '✓ “放弃并重选”关闭']);
    expect(sent).toEqual([null, '2026112908', '2026112908', '2026112908']);
    // The gate off (as before 0.4.14): no version sent, no gate line.
    const { base: open } = await (async () => { await app?.close(); return serve({ signupClosed: false, reselect: false, google: false, minVersion: 0 }); })();
    sent.length = 0;
    const plain = await runSmoke({ base: open, google: false, fetch: watched });
    expect(plain.failures).toEqual([]);
    expect(sent).toEqual([null, null]);
  });

  it('fails when the configuration says Google is off but the server still accepts Google sign-in', async () => {
    const { base } = await serve({ signupClosed: false, reselect: false });
    const lines: string[] = [];
    const result = await runSmoke({ base, google: false, log: l => { lines.push(l); } });
    expect(result.failures).toEqual(['Google 登录已关闭（按配置）']);
    expect(lines).toContain('✗ Google 登录已关闭（按配置）（HTTP 401 GOOGLE_TOKEN_MALFORMED）');
  });

  it('reads Google on or off from GOOGLE_CLIENT_IDS the same way the server does', () => {
    expect(googleClientIdsFromEnv({})).toEqual([DEFAULT_GOOGLE_CLIENT_IDS]);
    expect(googleClientIdsFromEnv({ GOOGLE_CLIENT_IDS: '' })).toEqual([]);
    expect(googleClientIdsFromEnv({ GOOGLE_CLIENT_IDS: ' , ' })).toEqual([]);
    expect(googleClientIdsFromEnv({ GOOGLE_CLIENT_IDS: ' a.apps.googleusercontent.com , b ' })).toEqual(['a.apps.googleusercontent.com', 'b']);
  });

  // ops.sh runs the tool inside the app container; by default it judges Google by that container's GOOGLE_CLIENT_IDS.
  it('the smoke tool judges Google by GOOGLE_CLIENT_IDS unless told otherwise', async () => {
    const { base } = await serve({ signupClosed: false, reselect: false, google: false });
    const run = async (env: Record<string, string>, ...extra: string[]) => {
      try {
        const { stderr } = await promisify(execFile)(path.join(ROOT, 'server', 'node_modules', '.bin', 'tsx'),
          ['tools/dynamicfarm_smoke.ts', '--base', base, ...extra], { cwd: path.join(ROOT, 'server'), env: { PATH: process.env.PATH ?? '', ...env } });
        return { code: 0, stderr };
      } catch (error) { const e = error as { code: number; stderr: string }; return { code: e.code, stderr: e.stderr }; }
    };
    const off = await run({ GOOGLE_CLIENT_IDS: '' });
    expect(off.stderr).toContain('Google 登录按配置判断：关着（GOOGLE_CLIENT_IDS 为空）');
    expect(off.stderr).toContain('✓ Google 登录已关闭（按配置）');
    expect(off.stderr).toContain('冒烟通过');
    expect(off.code).toBe(0);
    const on = await run({ GOOGLE_CLIENT_IDS: 'web-client.apps.googleusercontent.com' });
    expect(on.stderr).toContain('Google 登录按配置判断：开着');
    expect(on.stderr).toContain('✗ Google 登录已开启（HTTP 503 GOOGLE_UNAVAILABLE）');
    expect(on.code).toBe(1);
    // Unset means the server's default client, so Google is expected on, as the rehearsal runs it from the host.
    expect((await run({})).stderr).toContain('✗ Google 登录已开启（HTTP 503 GOOGLE_UNAVAILABLE）');
    const forced = await run({ GOOGLE_CLIENT_IDS: 'web-client.apps.googleusercontent.com' }, '--google', 'off');
    expect(forced.stderr).not.toContain('按配置判断');
    expect(forced.code).toBe(0);
    const bad = await run({}, '--google', 'maybe');
    expect(bad.stderr).toContain('--google 只能是 on、off 或 env');
    expect(bad.code).toBe(2);
  }, 30_000);

  it('reads the first account from a CSV and ignores an empty input', () => {
    expect(invite).toEqual({ email: 'df-abcdefgh@invite.example.org', password: 'k3mq-7hxa-pt2d-wz9e' });
    expect(firstInvite('')).toBeUndefined();
    expect(firstInvite('email,password,batch\n')).toBeUndefined();
  });
});

describe('dynamic farm deploy files', () => {
  let app: FastifyInstance | undefined;
  afterEach(async () => { await app?.close(); app = undefined; });
  const compose = readFileSync(path.join(DEPLOY, 'compose.yml'), 'utf8');
  const envExample = readFileSync(path.join(DEPLOY, 'env.example'), 'utf8');
  const ops = readFileSync(path.join(DEPLOY, 'ops.sh'), 'utf8');
  const FORCED: Record<string, string> = {
    ACCOUNT_SIGNUP: 'open', GUEST_ACCOUNTS: 'closed', GUEST_WRITES: '"0"', PARCEL_GUEST_WRITES: '"0"', DYNAMIC_FARM_RESELECT: '"0"',
    DYNAMIC_FARM_DEBUG_COINS: '"0"',
    GOOGLE_CLIENT_IDS: '870347303349-bkbtvblhsj7epud9cm2ma2ia9r0blj5i\\.apps\\.googleusercontent\\.com', APPLE_BUNDLE_IDS: '""',
    QA_EMAIL_DOMAIN: '""', QA_EMAIL_CODE: '""', QA_PLAYER_IDS: '""', EMAIL_LOG_CODES: '"0"',
  };

  it('braces every variable that is directly followed by a non-ASCII character in the deploy scripts (SEN-C-760)', () => {
    // macOS 自带 bash 3.2 在 UTF-8 下把全角字符的首字节算进变量名，set -u 时报 unbound variable；${变量} 写法不受影响。
    for (const script of ['dynamicfarm/ops.sh', 'deploy.sh', 'voice/voice.sh']) {
      const text = readFileSync(path.join(ROOT, 'server', 'deploy', script), 'utf8');
      const unbraced = text.split('\n').flatMap((line, i) =>
        /\$(?:[A-Za-z_][A-Za-z0-9_]*|[0-9#?@*!$-])(?=[^\x00-\x7f])/.test(line) ? [`${i + 1}: ${line.trim()}`] : []);
      expect(unbraced, script).toEqual([]);
    }
  });

  it('pins the production switches in compose and keeps them out of the .env template', () => {
    for (const [key, value] of Object.entries(FORCED)) {
      expect(compose).toMatch(new RegExp(`^ {6}${key}: ${value.replace(/"/g, '"')}$`, 'm'));
      expect(envExample).not.toMatch(new RegExp(`^${key}=`, 'm'));
    }
    const forbidden = /for k in (ACCOUNT_SIGNUP[^;]*); do/.exec(ops)?.[1].split(' ') ?? [];
    expect(forbidden.sort()).toEqual(Object.keys(FORCED).filter(k => k !== 'EMAIL_LOG_CODES').sort());
  });

  it('accepts the Google web client id the release package asks tokens for (V-315)', async () => {
    // The package requests ID tokens for sensen/auth/google_web_client_id, so that is the token's aud.
    const project = readFileSync(path.join(ROOT, 'project.godot'), 'utf8');
    const sensen = /^\[sensen\]$([\s\S]*?)(?=^\[|(?![\s\S]))/m.exec(project)?.[1] ?? '';
    expect(sensen).not.toMatch(/^auth\/google_web_client_id\./m);
    const webClient = /^auth\/google_web_client_id="([^"]+)"$/m.exec(sensen)?.[1];
    expect(webClient).toMatch(/\.apps\.googleusercontent\.com$/);
    const audiences = /^ {6}GOOGLE_CLIENT_IDS: (.+)$/m.exec(compose)?.[1].split(',').map(s => s.trim()) ?? [];
    expect(audiences).toContain(webClient);
    // A token issued to the package's web client verifies under the production audiences.
    const keys = makeKeys('v315'), nonce = 'n'.repeat(32), now = Date.UTC(2026, 10, 25, 2), s = Math.floor(now / 1000);
    const token = signToken(keys, { iss: 'https://accounts.google.com', aud: webClient, sub: '1', iat: s - 5, exp: s + 3600,
      nonce: sha256Hex(nonce), email: 'ada@gmail.com', email_verified: true });
    await expect(verifyGoogleIdToken(token, nonce, { audiences, keys: keys.keys, now: () => now })).resolves.toMatchObject({ aud: webClient });
  });

  it('publishes only the app, only on loopback, with its own database volume and no other project network', () => {
    expect(compose.match(/ports:/g)).toHaveLength(1);
    expect(compose).toContain('ports: ["127.0.0.1:${DF_HOST_PORT:-3160}:3000"]');
    expect(compose).toContain('POSTGRES_DB: sensen_dynamicfarm');
    expect(compose).toMatch(/^name: dynamicfarm$/m);
    expect(compose).not.toMatch(/external:|farm_default|p0data|pgdata_farm/);
  });

  // SEN-C-586：正式服主机按所有者 Q-243 关 Google 登录，主机上的 compose.yml 是 compose.production.yml：
  // 和本目录的 compose.yml 只差 GOOGLE_CLIENT_IDS 为空这一行。改 compose.yml 时要同步改它。
  it('keeps the production host compose identical to compose.yml except for an empty GOOGLE_CLIENT_IDS', () => {
    const production = readFileSync(path.join(DEPLOY, 'compose.production.yml'), 'utf8');
    const googleLine = /^ {6}GOOGLE_CLIENT_IDS: .+$/m;
    expect(compose.match(new RegExp(googleLine.source, 'gm'))).toHaveLength(1);
    expect(production).toBe(compose.replace(googleLine, '      GOOGLE_CLIENT_IDS: ""'));
    expect(production).not.toBe(compose);
  });

  // SEN-C-536：Journey 的邀请码组队语音不经过好友、年龄门和禁语音，动态农场正式服关着。
  const VOICE_KEYS = ['LIVEKIT_URL', 'LIVEKIT_API_KEY', 'LIVEKIT_API_SECRET', 'LIVEKIT_ADMIN_URL', 'LIVEKIT_MODE', 'VOICE_NAMESPACE'];
  /** compose 里 app 的 environment 块（只认本文件用到的 `KEY: value` 单行写法），值去掉外层引号。 */
  function appEnvironment() {
    const block = /^ {4}environment:\n((?: {6}.*\n| *#.*\n)+)/m.exec(compose.slice(compose.indexOf('  app:')))?.[1] ?? '';
    const env: Record<string, string> = {};
    for (const m of block.matchAll(/^ {6}([A-Z0-9_]+): (.*)$/gm)) env[m[1]] = m[2].replace(/^"(.*)"$/, '$1');
    return env;
  }

  it('pins Journey party voice off in compose, keeps it out of the template, and check refuses it in .env', () => {
    for (const key of VOICE_KEYS) {
      expect(compose).toMatch(new RegExp(`^ {6}${key}: ""$`, 'm'));
      // 模板里只有带 DF_ 前缀的动态农场语音项（SEN-C-556），没有这几项本身。
      expect(envExample).not.toMatch(new RegExp(`^\\s*(export\\s+)?${key}\\s*=`, 'm'));
    }
    expect(/for k in (LIVEKIT_URL[^;]*); do/.exec(ops)?.[1].split(' ').sort()).toEqual([...VOICE_KEYS].sort());
    expect(appEnvironment()).toMatchObject({ ...Object.fromEntries(VOICE_KEYS.map(k => [k, ''])), GUEST_ACCOUNTS: 'closed' });
  });

  it('leaves Journey party voice off even when .env carries a complete LiveKit configuration', async () => {
    // compose 的 environment 优先于 env_file：容器里的环境 = .env 的值被 environment 同名项覆盖。
    const dotEnv = { LIVEKIT_URL: 'wss://voice.example.org', LIVEKIT_API_KEY: 'api-key', LIVEKIT_API_SECRET: 's'.repeat(32),
      LIVEKIT_ADMIN_URL: 'https://voice.example.org', LIVEKIT_MODE: 'cloud', VOICE_NAMESPACE: 'voice-prod' };
    // 对照：只有 .env 时语音会开，说明下面关着是 compose 的空值起的作用。
    expect(voiceConfig(dotEnv)).toBeDefined();
    const container = { ...dotEnv, ...appEnvironment() };
    for (const key of VOICE_KEYS) expect(container[key as keyof typeof container], key).toBe('');
    const voice = voiceConfig(container);
    expect(voice).toBeUndefined();
    // 服务按这份环境起来后，组队语音接口回 503，在线状态也说语音不可用；组队本身照常。
    const store = memory(), player = await seed(store);
    app = await buildApp({ store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: Date.now, guestWrites: true, voice });
    const headers = { authorization: 'Bearer ' + player.token };
    const party = await app.inject({ method: 'POST', url: '/v1/online/party', headers, payload: { action: 'create' } });
    expect(party.statusCode, party.body).toBe(200);
    for (const action of ['join', 'heartbeat', 'leave']) {
      const payload = action === 'join' ? { request_id: 'request_0' } : { lease_id: 'lease_000' };
      const res = await app.inject({ method: 'POST', url: '/v1/online/voice/' + action, headers, payload });
      expect(res.statusCode).toBe(503);
      expect(res.json()).toEqual({ code: 'VOICE_UNAVAILABLE' });
    }
    const status = await app.inject({ method: 'GET', url: '/v1/online/status', headers });
    expect(status.json().voice.available).toBe(false);
  });

  it('lists every required setting in the .env template', () => {
    const required = /for k in (POSTGRES_PASSWORD[^;]*); do/.exec(ops)?.[1].split(' ') ?? [];
    expect(required.length).toBeGreaterThan(0);
    for (const key of [...required, 'APP_IMAGE', 'APP_IMAGE_ID', 'GIT_SHA']) expect(envExample).toMatch(new RegExp(`^${key}=$`, 'm'));
  });
});

/**
 * C-104：cron 的 PATH 只有 /usr/bin:/bin，docker 和 age 在 /usr/local/bin 时 ops.sh 要自己找得到。
 * 测试不能往系统目录放替身，所以把 ops.sh 补的每个目录挪到临时根目录下（只改这一行），替身放进 <根>/usr/local/bin。
 */
describe('dynamic farm ops.sh under a cron PATH', () => {
  const ops = readFileSync(path.join(DEPLOY, 'ops.sh'), 'utf8');
  const PATH_LINE = /^PATH="\$\{PATH:\+\$PATH:\}([^"]+)"; export PATH$/m;
  // 系统目录里有真的 docker 或 age 时，会先于替身被找到，不能在这台机器上跑。
  const realTools = ['/usr/bin/docker', '/bin/docker', '/usr/bin/age', '/bin/age'].some(p => existsSync(p));
  let tmp: string | undefined;
  afterEach(() => { if (tmp) rmSync(tmp, { recursive: true, force: true }); tmp = undefined; });

  it('appends the usual tool directories after the caller PATH', () => {
    const dirs = PATH_LINE.exec(ops)?.[1].split(':') ?? [];
    expect(dirs).toEqual(expect.arrayContaining(['/usr/local/bin', '/usr/local/sbin', '/usr/sbin', '/sbin', '/snap/bin']));
    // 放在 set -euo pipefail 之后、第一次调用外部命令之前。
    expect(ops.indexOf('set -euo pipefail')).toBeLessThan(ops.search(PATH_LINE));
    expect(ops.search(PATH_LINE)).toBeLessThan(ops.indexOf('DIR="$(cd'));
  });

  /** 在临时目录摆好部署目录和替身，用 env -i PATH=/usr/bin:/bin 跑 ops.sh（默认 backup）；script 拿到临时根目录，返回要运行的脚本。 */
  function stage(script: (root: string) => string, cmd: string | string[] = 'backup', extraEnv: string[] = [], runEnv: string[] = []) {
    tmp = mkdtempSync(path.join(os.tmpdir(), 'df-cron-'));
    const root = path.join(tmp, 'root');
    const deploy = path.join(tmp, 'opt', 'dynamicfarm');
    const bin = path.join(root, 'usr', 'local', 'bin');
    mkdirSync(deploy, { recursive: true }); mkdirSync(bin, { recursive: true });
    writeFileSync(path.join(deploy, 'ops.sh'), script(root), { mode: 0o755 });
    writeFileSync(path.join(deploy, '.env'), [
      `POSTGRES_PASSWORD=${'a'.repeat(24)}`, `TOKEN_PEPPER=${'p'.repeat(32)}`, 'TRUSTED_PROXIES=172.30.96.1',
      'INVITE_EMAIL_DOMAIN=invite.example.org', `PG_IMAGE=postgres:16@sha256:${'0'.repeat(64)}`, 'AGE_RECIPIENT=age1stub', ...extraEnv, '',
    ].join('\n'), { mode: 0o600 });
    // docker 替身只认 ops.sh backup 用到的 compose 调用，每次调用记进 calls.log。
    writeFileSync(path.join(bin, 'docker'), `#!/bin/bash
echo "docker $*" >> "$(dirname "$0")/calls.log"
[ "$1" = compose ] || exit 2; shift
while [ $# -gt 0 ]; do case "$1" in -f|--env-file) shift 2 ;; *) break ;; esac; done
sub=$1; shift
case "$sub" in
  up) ;;
  run) [ -z "\${FAIL_RUN:-}" ] || exit 1 ;;
  exec) [ "$1" = -T ] && shift
    while [ "$1" = -e ]; do echo "env $2" >> "$(dirname "$0")/calls.log"; shift 2; done
    shift
    case "$1" in
      pg_isready) ;;
      pg_dump) printf 'PGDMP-stub' ;;
      pg_restore) cat > /dev/null ;;
      psql) case "$*" in *parcel_claims_md5*) printf 'users 0\\nplayers 0\\n' ;; esac ;;
      ./node_modules/.bin/tsx) shift
        [ "$1" != tools/dynamicfarm_smoke.ts ] || exit 0
        if [ "$1" = tools/farm_wipe.ts ]; then shift
          case "$1" in
            plan|runs) echo "farm wipe $1" ;;
            backup) [ -z "\${FAIL_WIPE_BACKUP:-}" ] || exit 1; printf 'WIPE-BACKUP\nparcel_claims\t[]\n' ;;
            verify|wipe|restore) cat > "$(dirname "$0")/stdin.wipe-$1" ;;
            *) exit 2 ;;
          esac
          exit 0
        fi
        [ "$1" = tools/guest_purge.ts ] || exit 2; shift
        case "$1" in
          plan) echo 'plan players=2' ;;
          backup) [ -z "\${FAIL_GUEST_BACKUP:-}" ] || exit 1; printf 'GUEST-BACKUP\\nplayers\\t[]\\n' ;;
          verify|purge|restore) cat > "$(dirname "$0")/stdin.$1" ;;
          *) exit 2 ;;
        esac ;;
      *) exit 2 ;;
    esac ;;
  *) exit 2 ;;
esac
`, { mode: 0o755 });
    writeFileSync(path.join(bin, 'age'), `#!/bin/bash
echo "age $*" >> "$(dirname "$0")/calls.log"
while [ $# -gt 1 ]; do case "$1" in -o) out=$2; shift 2 ;; *) shift ;; esac; done
cp "$1" "$out"
`, { mode: 0o755 });
    const run = spawnSync('/usr/bin/env', ['-i', 'PATH=/usr/bin:/bin', ...runEnv, path.join(deploy, 'ops.sh'), ...[cmd].flat()], { encoding: 'utf8' });
    const calls = existsSync(path.join(bin, 'calls.log')) ? readFileSync(path.join(bin, 'calls.log'), 'utf8') : '';
    return { run, calls, deploy, bin };
  }

  it.skipIf(realTools)('backs up with only /usr/bin:/bin when docker and age live in /usr/local/bin', () => {
    const m = PATH_LINE.exec(ops);
    if (!m) throw new Error('ops.sh has no PATH line');
    const { run, calls, deploy } = stage(root =>
      ops.replace(m[0], () => `PATH="\${PATH:+$PATH:}${m[1].split(':').map(d => root + d).join(':')}"; export PATH`));
    expect(run.stderr).not.toContain('not found');
    expect(run.status, run.stderr).toBe(0);
    expect(run.stdout.trim()).toMatch(/\/backups\/dynamicfarm-\d{8}T\d{6}Z\.dump\.age$/);
    expect(existsSync(run.stdout.trim())).toBe(true);
    expect(readdirSync(path.join(deploy, 'backups')).sort()).toHaveLength(2);
    expect(calls).toMatch(/^docker compose .* exec -T postgres pg_dump /m);
    expect(calls).toMatch(/^age -r age1stub -o /m);
  });

  // C-101：开放注册后 check 和 deploy 要求发信配置；上面的备份用例的 .env 没有发信配置，仍然通过（cron 备份不受影响）。
  it.skipIf(realTools)('check refuses a deployment without mail settings, before touching docker', () => {
    const plain = (root: string) => { const m = PATH_LINE.exec(ops)!; return ops.replace(m[0], () => `PATH="\${PATH:+$PATH:}${m[1].split(':').map(d => root + d).join(':')}"; export PATH`); };
    const none = stage(plain, 'check');
    expect(none.run.status).not.toBe(0);
    expect(none.run.stderr).toContain('.env 缺少 SMTP_URL');
    expect(none.calls).toBe('');
    rmSync(tmp!, { recursive: true, force: true });
    const http = stage(plain, 'check', ['SMTP_URL=http://mail.example.org', 'MAIL_FROM=Sensen <no-reply@example.org>']);
    expect(http.run.status).not.toBe(0);
    expect(http.run.stderr).toContain('SMTP_URL 要以 smtp:// 或 smtps:// 开头');
    expect(http.run.stderr).not.toContain('mail.example.org');
    expect(http.calls).toBe('');
    rmSync(tmp!, { recursive: true, force: true });
    const good = stage(plain, 'check', ['SMTP_URL=smtps://user:secret-pass@mail.example.org:465', 'MAIL_FROM=Sensen <no-reply@example.org>']);
    // Mail passes; the docker stand-in then refuses `compose config`, which proves check got past the mail step.
    expect(good.calls).toMatch(/^docker compose .* config -q$/m);
    expect(good.run.stderr + good.run.stdout).not.toContain('secret-pass');
  });

  // SEN-C-536：.env 里出现 LIVEKIT_* 或 VOICE_NAMESPACE 任一项（含值为空、带 export、等号前有空格）时 check 拒绝，不碰 docker，也不回显值。
  it.skipIf(realTools)('check refuses LiveKit settings in .env, before touching docker', () => {
    const plain = (root: string) => { const m = PATH_LINE.exec(ops)!; return ops.replace(m[0], () => `PATH="\${PATH:+$PATH:}${m[1].split(':').map(d => root + d).join(':')}"; export PATH`); };
    const mail = ['SMTP_URL=smtps://user:secret-pass@mail.example.org:465', 'MAIL_FROM=Sensen <no-reply@example.org>'];
    const cases: [string, string][] = [
      ['LIVEKIT_URL=wss://voice-secret.example.org', 'LIVEKIT_URL'],
      ['LIVEKIT_API_KEY=key-secret-value', 'LIVEKIT_API_KEY'],
      ['LIVEKIT_API_SECRET=', 'LIVEKIT_API_SECRET'],
      ['export LIVEKIT_API_SECRET=secret-value', 'LIVEKIT_API_SECRET'],
      ['  LIVEKIT_URL = wss://voice-secret.example.org', 'LIVEKIT_URL'],
      ['LIVEKIT_ADMIN_URL=https://admin-secret.example.org', 'LIVEKIT_ADMIN_URL'],
      ['LIVEKIT_MODE=self-hosted', 'LIVEKIT_MODE'],
      ['VOICE_NAMESPACE=voice-prod', 'VOICE_NAMESPACE'],
    ];
    for (const [line, key] of cases) {
      const r = stage(plain, 'check', [...mail, line]);
      expect(r.run.status, line).not.toBe(0);
      expect(r.run.stderr).toContain(`.env 里不要写 ${key}：动态农场正式服不开 Journey 的组队语音`);
      expect(r.run.stderr + r.run.stdout).not.toMatch(/secret/);
      expect(r.calls).toBe('');
      rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
    }
    // 名字只是相似的其它项不受影响：check 走到了 compose config。
    const other = stage(plain, 'check', [...mail, 'LIVEKIT_URLS_NOTE=x', 'MY_LIVEKIT_URL=x', 'P0_VOICE_NAMESPACE=x', 'VOICE_MAX_PARTICIPANTS=8']);
    expect(other.calls).toMatch(/^docker compose .* config -q$/m);
  });

  // SEN-C-556：动态农场自己的语音（US-voice）五项要么都不填，要么都填对。不回显值，不碰 docker。
  // SEN-C-739：语音开关只认一行 DF_VOICE=1，开着时五项、PARCEL_FRIENDS=1、房间、条款第 2 版和 https 条款地址都要齐；不写开关时照旧。
  const DF_SECRET = 'f00d'.repeat(16);
  const DF_VOICE: Record<string, string> = {
    DF_LIVEKIT_URL: 'wss://df-voice.prismoworks.com', DF_LIVEKIT_ADMIN_URL: 'http://10.94.1.6:7880',
    DF_LIVEKIT_API_KEY: 'APIdfprod0a1b2c3d4e5f', DF_LIVEKIT_API_SECRET: DF_SECRET, DF_VOICE_NAMESPACE: 'df-prod',
  };
  const dfLines = (over: Record<string, string | undefined> = {}) =>
    Object.entries({ ...DF_VOICE, ...over }).filter(([, v]) => v !== undefined).map(([k, v]) => `${k}=${v}`);
  // 正式服开语音那一份（docs/plans/C-735.md 第 2.5 节）；over 里 undefined 为不写那一项。
  const VOICE_ON: Record<string, string> = {
    DF_VOICE: '1', PARCEL_FRIENDS: '1', CHAT_TERMS_VERSION: '2', CHAT_TERMS_URL: 'https://gensen.app/terms-dynamic-farm',
  };
  const voiceOn = (over: Record<string, string | undefined> = {}) => [...dfLines(),
    ...Object.entries({ ...VOICE_ON, ...over }).filter(([, v]) => v !== undefined).map(([k, v]) => `${k}=${v}`)];
  const MAIL = ['SMTP_URL=smtps://user:secret-pass@mail.example.org:465', 'MAIL_FROM=Sensen <no-reply@example.org>'];
  const RELEASE = [`GIT_SHA=${'c'.repeat(40)}`, `APP_IMAGE=dynamicfarm-server:${'c'.repeat(40)}`, `APP_IMAGE_ID=sha256:${'d'.repeat(64)}`];
  const plainOps = (root: string) => { const m = PATH_LINE.exec(ops)!; return ops.replace(m[0], () => `PATH="\${PATH:+$PATH:}${m[1].split(':').map(d => root + d).join(':')}"; export PATH`); };
  const withInspect = (root: string) => plainOps(root).replace('docker image inspect --format \'{{.Id}}\' "$(envget APP_IMAGE)"', `echo sha256:${'d'.repeat(64)}`);

  it.skipIf(realTools)('check takes the DF voice settings only all together and well-formed', () => {
    const refused: [string[], string][] = [
      [dfLines({ DF_LIVEKIT_API_SECRET: undefined }), '要么都填，要么都不填（缺 DF_LIVEKIT_API_SECRET）'],
      [dfLines({ DF_LIVEKIT_API_SECRET: '' }), '要么都填，要么都不填（缺 DF_LIVEKIT_API_SECRET）'],
      [dfLines({ DF_LIVEKIT_URL: 'wss://df-voice-dev.prismoworks.com' }), 'DF_LIVEKIT_URL 要是正式语音'],
      [dfLines({ DF_LIVEKIT_URL: 'https://df-voice.prismoworks.com' }), 'DF_LIVEKIT_URL 要是正式语音'],
      [dfLines({ DF_LIVEKIT_ADMIN_URL: 'https://df-voice.prismoworks.com' }), 'DF_LIVEKIT_ADMIN_URL 要走 US-voice 的内网地址'],
      [dfLines({ DF_LIVEKIT_ADMIN_URL: 'http://43.110.161.102:7880' }), 'DF_LIVEKIT_ADMIN_URL 要走 US-voice 的内网地址'],
      [dfLines({ DF_VOICE_NAMESPACE: 'df-dev' }), 'DF_VOICE_NAMESPACE 要是 df-prod'],
      [dfLines({ DF_LIVEKIT_API_SECRET: 'f00d'.repeat(4) }), 'DF_LIVEKIT_API_SECRET 要 32 位以上字母数字'],
      [dfLines({ DF_LIVEKIT_API_KEY: 'key with space' }), 'DF_LIVEKIT_API_KEY 只能是字母数字'],
      [[...dfLines({ DF_LIVEKIT_API_KEY: undefined }), `export DF_LIVEKIT_API_KEY=${DF_VOICE.DF_LIVEKIT_API_KEY}`], '要写成 DF_LIVEKIT_API_KEY=值'],
      [['DF_VOICE_NAMESPACE=', ...dfLines()], 'DF_VOICE_NAMESPACE 写了不止一行'],
    ];
    for (const [lines, message] of refused) {
      const r = stage(plainOps, 'check', [...MAIL, ...lines]);
      expect(r.run.status, lines.join(' ')).not.toBe(0);
      expect(r.run.stderr, lines.join(' ')).toContain(message);
      expect(r.run.stderr + r.run.stdout).not.toContain('f00df00d');
      expect(r.calls).toBe('');
      rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
    }
    // 不写开关时：都填对，或照 env.example 都留空，check 走到了 compose config；好友、房间和条款几项不核对，和放行开关之前一样。
    for (const lines of [dfLines(), Object.keys(DF_VOICE).map(k => `${k}=`),
      [...dfLines(), 'PARCEL_FRIENDS=0', 'PARCEL_ONLINE=0', 'CHAT_TERMS_VERSION=1', 'CHAT_TERMS_URL=http://example.org/terms']]) {
      const r = stage(plainOps, 'check', [...MAIL, ...lines]);
      expect(r.calls, lines.join(' ')).toMatch(/^docker compose .* config -q$/m);
      expect(r.run.stderr + r.run.stdout).not.toContain('f00df00d');
      rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
    }
    // 同发信配置：定时备份不因为语音配置不对而停。
    const backup = stage(plainOps, 'backup', ['DF_VOICE=on', ...dfLines({ DF_VOICE_NAMESPACE: 'df-dev' })]);
    expect(backup.run.status, backup.run.stderr).toBe(0);
    expect(backup.calls).toMatch(/pg_dump/);
  }, 60_000);

  it.skipIf(realTools)('check and deploy take DF_VOICE=1 only with the voice lines, friends, rooms, terms v2 and an https terms page', () => {
    const SWITCH = '.env 的 DF_VOICE 只能写一行 DF_VOICE=1';
    const LACK = '开语音（DF_VOICE=1）还缺：';
    const refused: [string[], string[]][] = [
      // 开关别的写法：不论其它几项齐不齐都拒绝。
      [voiceOn({ DF_VOICE: 'on' }), [SWITCH]],
      [voiceOn({ DF_VOICE: '' }), [SWITCH]],
      [voiceOn({ DF_VOICE: '0' }), [SWITCH]],
      [voiceOn({ DF_VOICE: 'true' }), [SWITCH]],
      [voiceOn({ DF_VOICE: '1 ' }), [SWITCH]],
      [[...voiceOn({ DF_VOICE: undefined }), 'export DF_VOICE=1'], [SWITCH]],
      [[...voiceOn({ DF_VOICE: undefined }), '  DF_VOICE=1'], [SWITCH]],
      [[...voiceOn({ DF_VOICE: undefined }), 'DF_VOICE = 1'], [SWITCH]],
      [[...voiceOn(), 'DF_VOICE=1'], [SWITCH]],
      [['DF_VOICE='], [SWITCH]],
      // 开着时缺一项：说明缺的是哪项。
      [voiceOn().filter(l => !l.startsWith('DF_LIVEKIT_') && !l.startsWith('DF_VOICE_NAMESPACE')),
        [`${LACK}语音配置 DF_LIVEKIT_URL DF_LIVEKIT_ADMIN_URL DF_LIVEKIT_API_KEY DF_LIVEKIT_API_SECRET DF_VOICE_NAMESPACE`]],
      [voiceOn().filter(l => !l.startsWith('DF_LIVEKIT_API_SECRET=')), ['要么都填，要么都不填（缺 DF_LIVEKIT_API_SECRET）']],
      [voiceOn().map(l => l.replace(/^DF_VOICE_NAMESPACE=.*/, 'DF_VOICE_NAMESPACE=df-dev')), ['DF_VOICE_NAMESPACE 要是 df-prod']],
      [voiceOn({ PARCEL_FRIENDS: undefined }), [`${LACK}PARCEL_FRIENDS=1`]],
      [voiceOn({ PARCEL_FRIENDS: '0' }), [`${LACK}PARCEL_FRIENDS=1`]],
      [[...voiceOn({ PARCEL_FRIENDS: undefined }), 'export PARCEL_FRIENDS=1'], ['.env 的 PARCEL_FRIENDS 要写成 PARCEL_FRIENDS=值']],
      [[...voiceOn(), 'PARCEL_FRIENDS=1'], ['.env 的 PARCEL_FRIENDS 写了不止一行']],
      [voiceOn({ PARCEL_ONLINE: '0' }), [`${LACK}房间：PARCEL_ONLINE 不写或写 1`]],
      [voiceOn({ REALTIME_ENABLED: '0' }), [`${LACK}房间：REALTIME_ENABLED 不写或写 1`]],
      [voiceOn({ CHAT_TERMS_VERSION: '1' }), [`${LACK}聊天条款第 2 版：CHAT_TERMS_VERSION 写 2 或不写`]],
      [voiceOn({ CHAT_TERMS_VERSION: '3' }), [`${LACK}聊天条款第 2 版：CHAT_TERMS_VERSION 写 2 或不写`]],
      [voiceOn({ CHAT_TERMS_URL: undefined }), [`${LACK}CHAT_TERMS_URL 要是 https:// 条款页面地址`]],
      [voiceOn({ CHAT_TERMS_URL: '' }), [`${LACK}CHAT_TERMS_URL 要是 https:// 条款页面地址`]],
      [voiceOn({ CHAT_TERMS_URL: 'http://gensen.app/terms-dynamic-farm' }), [`${LACK}CHAT_TERMS_URL 要是 https:// 条款页面地址`]],
      [voiceOn({ CHAT_TERMS_URL: 'https://gensen.app/terms dynamic farm' }), [`${LACK}CHAT_TERMS_URL 要是 https:// 条款页面地址`]],
      // 缺好几项时一次列全。
      [['DF_VOICE=1', 'PARCEL_ONLINE=0', 'CHAT_TERMS_VERSION=1'], [LACK, '语音配置 DF_LIVEKIT_URL', 'PARCEL_FRIENDS=1', 'PARCEL_ONLINE 不写或写 1',
        'CHAT_TERMS_VERSION 写 2 或不写', 'CHAT_TERMS_URL 要是 https://']],
    ];
    for (const [lines, messages] of refused) {
      for (const cmd of [['check'], ['deploy', 'c'.repeat(40), `sha256:${'d'.repeat(64)}`]]) {
        const r = stage(plainOps, cmd, [...MAIL, ...lines]);
        expect(r.run.status, `${cmd[0]} ${lines.join(' ')}`).not.toBe(0);
        for (const m of messages) expect(r.run.stderr, `${cmd[0]} ${lines.join(' ')}`).toContain(m);
        expect(r.run.stderr + r.run.stdout).not.toContain('f00df00d');
        expect(r.run.stderr + r.run.stdout).not.toContain('gensen.app');
        expect(r.calls).toBe('');
        rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
      }
    }
    // 都齐：check 走到了 compose config；条款版本不写（app 开语音时默认第 2 版）、房间两项写 1 也一样。
    for (const lines of [voiceOn(), voiceOn({ CHAT_TERMS_VERSION: undefined }), voiceOn({ PARCEL_ONLINE: '1', REALTIME_ENABLED: '1' }),
      voiceOn({ CHAT_TERMS_URL: 'https://gensen.app:443/terms-dynamic-farm?v=2' })]) {
      const r = stage(plainOps, 'check', [...MAIL, ...lines]);
      expect(r.calls, lines.join(' ')).toMatch(/^docker compose .* config -q$/m);
      expect(r.run.stderr + r.run.stdout).not.toContain('f00df00d');
      rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
    }
    // deploy 也放行：走过 .env 核对，到了核对镜像那一步（替身 docker 不认 image inspect，停在“主机上没有”）。
    const deploy = stage(plainOps, ['deploy', 'c'.repeat(40), `sha256:${'d'.repeat(64)}`], [...MAIL, ...voiceOn()]);
    expect(deploy.run.stderr).toContain(`主机上没有 dynamicfarm-server:${'c'.repeat(40)}`);
    expect(deploy.calls).toMatch(new RegExp(`^docker image inspect --format \\{\\{\\.Id\\}\\} dynamicfarm-server:${'c'.repeat(40)}$`, 'm'));
    expect(deploy.run.stderr + deploy.run.stdout).not.toContain('f00df00d');
    rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
    // voice-check 同样认开着的 .env。
    const voiceCheck = stage(withInspect, 'voice-check', [...MAIL, ...RELEASE, ...voiceOn()]);
    expect(voiceCheck.run.status, voiceCheck.run.stderr).toBe(0);
    expect(voiceCheck.calls).toMatch(/ run --rm --no-deps -T app node --input-type=module -e /);
  }, 120_000);

  // SEN-C-760：macOS 自带 bash 3.2 在 UTF-8 下把“$lack；”的全角分号首字节算进变量名，set -u 报 unbound variable；改成 ${lack} 后照常列出缺项。
  it.skipIf(realTools)('lists every missing DF_VOICE item under a UTF-8 locale without an unbound variable', () => {
    const r = stage(plainOps, 'check', [...MAIL, 'DF_VOICE=1', 'PARCEL_ONLINE=0', 'CHAT_TERMS_VERSION=1'], ['LANG=en_US.UTF-8', 'LC_ALL=en_US.UTF-8']);
    expect(r.run.stderr).not.toContain('unbound variable');
    expect(r.run.status).not.toBe(0);
    for (const m of ['开语音（DF_VOICE=1）还缺：语音配置 DF_LIVEKIT_URL', '；PARCEL_FRIENDS=1（组队只在好友之间）', '；房间：PARCEL_ONLINE 不写或写 1',
      '；聊天条款第 2 版：CHAT_TERMS_VERSION 写 2 或不写', '；CHAT_TERMS_URL 要是 https:// 条款页面地址']) expect(r.run.stderr).toContain(m);
    expect(r.calls).toBe('');
  });

  // 复现依据：只在 macOS 的 /bin/bash 3.2 上跑，未加花括号的写法确实出错，${…} 写法正常。
  const bash32 = process.platform === 'darwin' && /version 3\.2\./.test(spawnSync('/bin/bash', ['--version'], { encoding: 'utf8' }).stdout ?? '');
  it.runIf(bash32)('macOS /bin/bash 3.2 reads a full-width character after $name as part of the name, but not after ${name}', () => {
    const env = { PATH: '/usr/bin:/bin', LANG: 'en_US.UTF-8', LC_ALL: 'en_US.UTF-8' };
    const bare = spawnSync('/bin/bash', ['-c', 'set -u; lack=a; echo "$lack；b"'], { encoding: 'utf8', env });
    expect(bare.status).not.toBe(0);
    expect(bare.stderr).toContain('unbound variable');
    const braced = spawnSync('/bin/bash', ['-c', 'set -u; lack=a; echo "${lack}；b"'], { encoding: 'utf8', env });
    expect(braced.status, braced.stderr).toBe(0);
    expect(braced.stdout).toBe('a；b\n');
  });

  it.skipIf(realTools)('takes the five lines voice.sh keys writes for production as they are, and refuses the test ones', () => {
    const voiceDir = mkdtempSync(path.join(os.tmpdir(), 'df-voice-keys-'));
    try {
      for (const f of ['voice.sh', 'prod.yaml.template', 'dev.yaml.template'])
        writeFileSync(path.join(voiceDir, f), readFileSync(path.join(ROOT, 'server', 'deploy', 'voice', f)), { mode: 0o700 });
      const keys = spawnSync('/usr/bin/env', ['-i', 'PATH=/usr/bin:/bin', path.join(voiceDir, 'voice.sh'), 'keys'], { encoding: 'utf8' });
      expect(keys.status, keys.stderr).toBe(0);
      const lines = (env: string) => readFileSync(path.join(voiceDir, 'private', `df-${env}.env`), 'utf8').trim().split('\n');
      const prod = stage(plainOps, 'check', [...MAIL, ...lines('prod')]);
      expect(prod.calls).toMatch(/^docker compose .* config -q$/m);
      rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
      const dev = stage(plainOps, 'check', [...MAIL, ...lines('dev')]);
      expect(dev.run.status).not.toBe(0);
      expect(dev.run.stderr).toContain('DF_LIVEKIT_URL 要是正式语音');
      expect(dev.calls).toBe('');
    } finally { rmSync(voiceDir, { recursive: true, force: true }); }
  }, 30_000);

  it.skipIf(realTools)('voice-check calls the admin API from a one-off app container with the .env, and needs the DF voice settings', () => {
    const none = stage(withInspect, 'voice-check', [...MAIL, ...RELEASE]);
    expect(none.run.status).not.toBe(0);
    expect(none.run.stderr).toContain('.env 里还没有 DF_LIVEKIT_*');
    expect(none.calls).toBe('');
    rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
    const ok = stage(withInspect, 'voice-check', [...MAIL, ...RELEASE, ...dfLines()]);
    expect(ok.run.status, ok.run.stderr).toBe(0);
    expect(ok.calls).toMatch(/^docker compose .* run --rm --no-deps -T app node --input-type=module -e import \{ RoomServiceClient \} from 'livekit-server-sdk';$/m);
    expect(ok.calls).not.toContain('f00df00d');
    expect(ok.calls).not.toMatch(/ up | restart /);
    rmSync(tmp!, { recursive: true, force: true }); tmp = undefined;
    const failed = stage(withInspect, 'voice-check', [...MAIL, ...RELEASE, ...dfLines()], ['FAIL_RUN=1']);
    expect(failed.run.status).not.toBe(0);
  }, 30_000);

  // C-146：删游客号之前先整库备份，再在主机上落盘、核对、加密游客备份，最后把同一份备份交给工具删；任何一步失败都不删。
  it.skipIf(realTools)('guests purge backs up the database and the guests, verifies and encrypts, then deletes with that backup', () => {
    const plain = (root: string) => { const m = PATH_LINE.exec(ops)!; return ops.replace(m[0], () => `PATH="\${PATH:+$PATH:}${m[1].split(':').map(d => root + d).join(':')}"; export PATH`); };
    const release = [`GIT_SHA=${'c'.repeat(40)}`, `APP_IMAGE=dynamicfarm-server:${'c'.repeat(40)}`, `APP_IMAGE_ID=sha256:${'d'.repeat(64)}`];
    // docker image inspect is the release check; the stand-in answers it with the recorded image ID.
    const withInspect = (root: string) => plain(root).replace('docker image inspect --format \'{{.Id}}\' "$(envget APP_IMAGE)"', `echo sha256:${'d'.repeat(64)}`);
    const unconfirmed = stage(withInspect, ['guests', 'purge'], release);
    expect(unconfirmed.run.status).not.toBe(0);
    expect(unconfirmed.run.stderr).toContain('--confirm-delete');
    expect(unconfirmed.calls).toBe('');
    rmSync(tmp!, { recursive: true, force: true });
    const done = stage(withInspect, ['guests', 'purge', '--confirm-delete'], release);
    expect(done.run.status, done.run.stderr).toBe(0);
    const steps = done.calls.split('\n').filter(Boolean);
    const at = (re: RegExp) => steps.findIndex(s => re.test(s));
    expect(at(/pg_dump/)).toBeGreaterThanOrEqual(0);
    expect(at(/pg_dump/)).toBeLessThan(at(/guest_purge\.ts backup --out -/));
    expect(at(/guest_purge\.ts backup/)).toBeLessThan(at(/guest_purge\.ts verify --backup -/));
    expect(at(/guest_purge\.ts verify/)).toBeLessThan(at(/^age -r age1stub -o \S+dynamicfarm-guests-\S+\.txt\.age/));
    expect(at(/dynamicfarm-guests-\S+\.txt\.age/)).toBeLessThan(at(/guest_purge\.ts purge --backup - --confirm-database sensen_dynamicfarm/));
    // The tool deleted with exactly the backup that was encrypted; the plaintext is gone, the .age stays.
    expect(readFileSync(path.join(done.bin, 'stdin.purge'), 'utf8')).toBe('GUEST-BACKUP\nplayers\t[]\n');
    const kept = readdirSync(path.join(done.deploy, 'backups'));
    expect(kept.filter(f => /^dynamicfarm-guests-\d{8}T\d{6}Z\.txt\.age$/.test(f))).toHaveLength(1);
    expect(kept.filter(f => f.includes('.part'))).toEqual([]);
    expect(kept.some(f => /pre-guest-purge\.dump\.age$/.test(f))).toBe(true);
    rmSync(tmp!, { recursive: true, force: true });
    const failed = stage(withInspect, ['guests', 'purge', '--confirm-delete'], release, ['FAIL_GUEST_BACKUP=1']);
    expect(failed.run.status).not.toBe(0);
    expect(failed.run.stderr).toContain('什么都没删');
    expect(failed.calls).not.toMatch(/guest_purge\.ts purge/);
    expect(readdirSync(path.join(failed.deploy, 'backups')).filter(f => f.includes('guests'))).toEqual([]);
  });

  // C-751：清档前先整库备份，再在主机上落盘、核对、加密地块存档备份，把同一份交给工具清；开关从 .env 交给工具；过期的清档备份按文件名里的天数删。
  it.skipIf(realTools)('farm-wipe run backs up the database and the farms, verifies and encrypts, then wipes with that backup', () => {
    const plain = (root: string) => { const m = PATH_LINE.exec(ops)!; return ops.replace(m[0], () => `PATH="\${PATH:+$PATH:}${m[1].split(':').map(d => root + d).join(':')}"; export PATH`); };
    const release = [`GIT_SHA=${'c'.repeat(40)}`, `APP_IMAGE=dynamicfarm-server:${'c'.repeat(40)}`, `APP_IMAGE_ID=sha256:${'d'.repeat(64)}`];
    const withInspect = (root: string) => plain(root).replace('docker image inspect --format \'{{.Id}}\' "$(envget APP_IMAGE)"', `echo sha256:${'d'.repeat(64)}`);
    for (const args of [['farm-wipe', 'run', '--operator', 'zl'], ['farm-wipe', 'run', '--confirm-wipe']]) {
      const refused = stage(withInspect, args, release);
      expect(refused.run.status).not.toBe(0);
      expect(refused.run.stderr).toMatch(/--confirm-wipe|--operator/);
      expect(refused.calls).toBe('');
      rmSync(tmp!, { recursive: true, force: true });
    }
    const plan = stage(withInspect, ['farm-wipe', 'plan'], [...release, 'PARCEL_WIPE_WARDROBE=coins']);
    expect(plan.run.status, plan.run.stderr).toBe(0);
    expect(plan.calls).toMatch(/^docker compose .* exec -T -e PARCEL_WIPE_WARDROBE=coins app \.\/node_modules\/\.bin\/tsx tools\/farm_wipe\.ts plan$/m);
    rmSync(tmp!, { recursive: true, force: true });
    const done = stage(withInspect, ['farm-wipe', 'run', '--operator', 'zl', '--confirm-wipe'], [...release, 'PARCEL_WIPE_BACKUP_DAYS=7']);
    expect(done.run.status, done.run.stderr).toBe(0);
    const steps = done.calls.split('\n').filter(Boolean);
    const at = (re: RegExp) => steps.findIndex(s => re.test(s));
    expect(at(/pg_dump/)).toBeGreaterThanOrEqual(0);
    expect(at(/pg_dump/)).toBeLessThan(at(/farm_wipe\.ts backup --out -/));
    expect(at(/farm_wipe\.ts backup/)).toBeLessThan(at(/farm_wipe\.ts verify --backup -/));
    expect(at(/farm_wipe\.ts verify/)).toBeLessThan(at(/^age -r age1stub -o \S+dynamicfarm-farm-wipe-\d{8}T\d{6}Z-keep7d\.txt\.age/));
    expect(at(/dynamicfarm-farm-wipe-\S+\.txt\.age/)).toBeLessThan(at(/farm_wipe\.ts wipe --backup - --confirm-database sensen_dynamicfarm --operator zl$/));
    expect(steps).toContain('env PARCEL_WIPE_BACKUP_DAYS=7');
    expect(readFileSync(path.join(done.bin, 'stdin.wipe-wipe'), 'utf8')).toBe('WIPE-BACKUP\nparcel_claims\t[]\n');
    const kept = readdirSync(path.join(done.deploy, 'backups'));
    expect(kept.filter(f => /^dynamicfarm-farm-wipe-\d{8}T\d{6}Z-keep7d\.txt\.age$/.test(f))).toHaveLength(1);
    expect(kept.filter(f => f.includes('.part'))).toEqual([]);
    expect(kept.some(f => /pre-farm-wipe\.dump\.age$/.test(f))).toBe(true);
    // prune: a wipe backup past its days goes; one still within them, and any other file, stays.
    const dir = path.join(done.deploy, 'backups');
    writeFileSync(path.join(dir, 'dynamicfarm-farm-wipe-20200101T000000Z-keep30d.txt.age'), 'old');
    writeFileSync(path.join(dir, 'dynamicfarm-farm-wipe-20991231T000000Z-keep30d.txt.age'), 'future');
    writeFileSync(path.join(dir, 'dynamicfarm-guests-20200101T000000Z.txt.age'), 'guests');
    const pruned = spawnSync('/usr/bin/env', ['-i', 'PATH=/usr/bin:/bin', path.join(done.deploy, 'ops.sh'), 'farm-wipe', 'prune'], { encoding: 'utf8' });
    expect(pruned.status, pruned.stderr).toBe(0);
    const left = readdirSync(dir);
    expect(left).not.toContain('dynamicfarm-farm-wipe-20200101T000000Z-keep30d.txt.age');
    expect(left).toEqual(expect.arrayContaining(['dynamicfarm-farm-wipe-20991231T000000Z-keep30d.txt.age', 'dynamicfarm-guests-20200101T000000Z.txt.age']));
    rmSync(tmp!, { recursive: true, force: true });
    const failed = stage(withInspect, ['farm-wipe', 'run', '--operator', 'zl', '--confirm-wipe'], release, ['FAIL_WIPE_BACKUP=1']);
    expect(failed.run.status).not.toBe(0);
    expect(failed.run.stderr).toContain('什么都没清');
    expect(failed.calls).not.toMatch(/farm_wipe\.ts wipe/);
    rmSync(tmp!, { recursive: true, force: true });
    // PARCEL_WIPE_BACKUP=0: no backups at all, the tool is told --no-backup.
    const off = stage(withInspect, ['farm-wipe', 'run', '--operator', 'zl', '--confirm-wipe'], [...release, 'PARCEL_WIPE_BACKUP=0']);
    expect(off.run.status, off.run.stderr).toBe(0);
    expect(off.calls).not.toMatch(/pg_dump|farm_wipe\.ts backup|^age /m);
    expect(off.calls).toMatch(/exec -T -e PARCEL_WIPE_BACKUP=0 app \.\/node_modules\/\.bin\/tsx tools\/farm_wipe\.ts wipe --no-backup --confirm-database sensen_dynamicfarm --operator zl$/m);
  });

  // C-259：smoke 在 app 容器里跑冒烟工具，工具按容器的 GOOGLE_CLIENT_IDS 判断 Google 登录；命令行不加新参数，回滚到旧镜像也能跑；--invite 和入口地址照旧。
  it.skipIf(realTools)('smoke runs the tool in the app container with the same arguments as before', () => {
    const plain = (root: string) => { const m = PATH_LINE.exec(ops)!; return ops.replace(m[0], () => `PATH="\${PATH:+$PATH:}${m[1].split(':').map(d => root + d).join(':')}"; export PATH`); };
    const release = [`GIT_SHA=${'c'.repeat(40)}`, `APP_IMAGE=dynamicfarm-server:${'c'.repeat(40)}`, `APP_IMAGE_ID=sha256:${'d'.repeat(64)}`];
    const withInspect = (root: string) => plain(root).replace('docker image inspect --format \'{{.Id}}\' "$(envget APP_IMAGE)"', `echo sha256:${'d'.repeat(64)}`);
    const local = stage(withInspect, 'smoke', release);
    expect(local.run.status, local.run.stderr).toBe(0);
    expect(local.calls).toMatch(new RegExp(`^docker compose .* exec -T app \\./node_modules/\\.bin/tsx tools/dynamicfarm_smoke\\.ts --base http://127\\.0\\.0\\.1:3000/v1 --git-sha ${'c'.repeat(40)}$`, 'm'));
    rmSync(tmp!, { recursive: true, force: true });
    const entry = stage(withInspect, ['smoke', '--invite', 'https://farm.example.org/dynamicfarm/v1'], release);
    expect(entry.run.status, entry.run.stderr).toBe(0);
    expect(entry.calls).toMatch(new RegExp(`tools/dynamicfarm_smoke\\.ts --base https://farm\\.example\\.org/dynamicfarm/v1 --git-sha ${'c'.repeat(40)} --invite-stdin$`, 'm'));
  });

  it.skipIf(realTools)('fails to find docker without the PATH line (the cron failure this guards against)', () => {
    const { run, calls } = stage(() => ops.replace(PATH_LINE, ''));
    expect(run.status).not.toBe(0);
    expect(run.stderr).toMatch(/docker: (command )?not found/);
    expect(calls).toBe('');
  });
});

/** SEN-C-556：ops.sh voice-check 在 app 容器里跑的那段脚本，对着一个假的 LiveKit 管理接口真跑一遍。 */
describe('dynamic farm voice-check script', () => {
  const js = /^VOICE_CHECK_JS="([\s\S]*?)"$/m.exec(readFileSync(path.join(DEPLOY, 'ops.sh'), 'utf8'))?.[1] ?? '';
  const run = promisify(execFile);
  let server: import('node:http').Server | undefined;
  afterEach(() => { server?.close(); server = undefined; });

  async function admin(handler: (req: import('node:http').IncomingMessage, res: import('node:http').ServerResponse) => void) {
    const http = await import('node:http');
    server = http.createServer(handler);
    await new Promise<void>(resolve => server!.listen(0, '127.0.0.1', resolve));
    return `http://127.0.0.1:${(server.address() as import('node:net').AddressInfo).port}`;
  }
  const env = (url: string) => ({ PATH: process.env.PATH, DF_LIVEKIT_ADMIN_URL: url, DF_LIVEKIT_API_KEY: 'APIdfprodtest',
    DF_LIVEKIT_API_SECRET: 'f00d'.repeat(16), DF_VOICE_NAMESPACE: 'df-prod' });

  it('lists rooms with the key and counts only its own namespace, without printing the secret', async () => {
    let auth = '', url = '';
    const base = await admin((req, res) => {
      auth = req.headers.authorization ?? ''; url = req.url ?? '';
      res.setHeader('content-type', 'application/json');
      res.end(JSON.stringify({ rooms: [{ name: 'df-prod-p1-a' }, { name: 'df-prod-p2-b' }, { name: 'df-dev-p3-c' }] }));
    });
    const { stdout, stderr } = await run(process.execPath, ['--input-type=module', '-e', js], { cwd: path.join(ROOT, 'server'), env: env(base) });
    expect(url).toBe('/twirp/livekit.RoomService/ListRooms');
    expect(auth).toMatch(/^Bearer /);
    expect(stdout).toContain(`语音管理接口和密钥可用：${base}，df-prod 下 2 个房间`);
    expect(stdout + stderr).not.toContain('f00df00d');
  });

  it('fails when the admin API refuses the key', async () => {
    const base = await admin((_req, res) => { res.statusCode = 401; res.setHeader('content-type', 'application/json'); res.end('{"code":"unauthenticated","msg":"invalid token"}'); });
    const err = await run(process.execPath, ['--input-type=module', '-e', js], { cwd: path.join(ROOT, 'server'), env: env(base) }).catch(e => e);
    expect(err.code).toBe(1);
    expect(err.stderr).toContain('语音管理接口不可用');
    expect(err.stdout + err.stderr).not.toContain('f00df00d');
  });
});

/**
 * SEN-C-556：美西语音专用机 US-voice 的部署包（server/deploy/voice）。只描述 US-voice 和 df-voice / df-voice-dev 两个域名；
 * LiveKit 监听的端口和安全组一一对应，管理接口只听回环和内网；资源上限放得进 2 核 2G；Caddy 不记访问日志、不占 UDP 443、
 * 公网域名上不转发管理接口；voice.sh 生成密钥不打印、不覆盖，核对和健康检查按这些约定判断。
 * SEN-C-558：上海隔离测试服和 US-voice 没有内网，测试域名只对它的公网出口经 HTTPS 转发测试实例的管理接口，正式域名不变。
 */
import { afterEach, describe, expect, it } from 'vitest';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const VOICE = path.join(ROOT, 'server', 'deploy', 'voice');
const read = (f: string) => readFileSync(path.join(VOICE, f), 'utf8');

// US-voice 的安全组（SEN-C-539#54）。
const SG = { publicTcp: [80, 443, 7881, 17881], publicUdp: [7882, 17882, 443, 3478], relay: [30000, 30399], privateTcp: [7880, 17880] };
// 上海隔离测试服（SEN-C-38）的公网出口，SEN-C-556#9。
const TEST_SERVER_IP = '106.15.155.120';
const ENVS = {
  prod: { domain: 'df-voice.prismoworks.com', namespace: 'df-prod', admin: 'http://10.94.1.6:7880' },
  dev: { domain: 'df-voice-dev.prismoworks.com', namespace: 'df-dev', admin: 'https://df-voice-dev.prismoworks.com' },
} as const;
type Env = keyof typeof ENVS;

/** 模板里本包用到的几项（只认模板里的写法：两级缩进、每项一行）。 */
function template(env: Env) {
  const text = read(`${env}.yaml.template`);
  const section = (name: string) => new RegExp(`^${name}:\\n((?: {2}.*\\n)+)`, 'm').exec(text)?.[1] ?? '';
  const field = (block: string, key: string) => new RegExp(`^ {2}${key}: (.+)$`, 'm').exec(block)?.[1];
  const rtc = section('rtc'), turn = section('turn');
  return {
    text,
    port: Number(/^port: (\d+)$/m.exec(text)?.[1]),
    bind: [...section('bind_addresses').matchAll(/^ {2}- (.+)$/gm)].map(m => m[1]),
    tcp: Number(field(rtc, 'tcp_port')), udp: Number(field(rtc, 'udp_port')),
    nodeIp: field(rtc, 'node_ip'), externalIp: field(rtc, 'use_external_ip'),
    turnEnabled: field(turn, 'enabled'), turnDomain: field(turn, 'domain'), turnUdp: Number(field(turn, 'udp_port')), turnTls: field(turn, 'tls_port'),
    relay: [Number(field(turn, 'relay_range_start')), Number(field(turn, 'relay_range_end'))],
    keys: section('keys').trim(),
  };
}

/** compose 里每个服务的几项（只认本文件的写法）。 */
function services() {
  const text = read('compose.yml');
  const body = text.slice(text.indexOf('\nservices:\n'));
  const out: Record<string, { image: string; network: string; mem: string; cpus: number; block: string }> = {};
  for (const m of body.matchAll(/^ {2}([a-z-]+):\n((?: {4}.*\n| *\n)+)/gm)) {
    const block = m[2];
    out[m[1]] = { block, image: /^ {4}image: (.+)$/m.exec(block)?.[1] ?? '', network: /^ {4}network_mode: (.+)$/m.exec(block)?.[1] ?? '',
      mem: /^ {4}mem_limit: (.+)$/m.exec(block)?.[1] ?? '', cpus: Number(/^ {4}cpus: (.+)$/m.exec(block)?.[1]) };
  }
  return out;
}
const mib = (v: string) => { const m = /^(\d+)([mg])$/.exec(v); if (!m) throw new Error(v); return Number(m[1]) * (m[2] === 'g' ? 1024 : 1); };

describe('US-voice deploy package', () => {
  it('describes only US-voice and its two domains, not the released Hong Kong host', () => {
    for (const f of readdirSync(VOICE)) {
      const text = read(f);
      expect(text, f).not.toMatch(/sensenjoy\.cn|47\.76\.226\.41|i-j6ce29842p9wiwecoue6|172\.18\.0\.1/);
    }
    const readme = read('README.md');
    for (const s of ['i-rj99qn4lsfos29vdo2av', '43.110.161.102', '10.94.1.6', '10.94.1.5', 'sg-rj984xaq1vtlfdyj1ijt',
      'wss://df-voice.prismoworks.com', 'wss://df-voice-dev.prismoworks.com']) expect(readme).toContain(s);
  });

  it('runs a pinned LiveKit for production and test plus Caddy, on the host network, within 2 cores and 2 GiB', () => {
    const s = services();
    expect(Object.keys(s).sort()).toEqual(['caddy', 'livekit-dev', 'livekit-prod']);
    expect(s['livekit-prod'].image).toBe('livekit/livekit-server:v1.13.7');
    expect(s['livekit-dev'].image).toBe(s['livekit-prod'].image);
    expect(s.caddy.image).toMatch(/^caddy:\d+\.\d+\.\d+(-alpine)?$/);
    for (const [name, svc] of Object.entries(s)) {
      expect(svc.network, name).toBe('host');
      expect(svc.block, name).toMatch(/^ {4}restart: unless-stopped$/m);
      expect(svc.block, name).toMatch(/max-size/);
    }
    expect(s['livekit-prod'].block).toContain('./prod.yaml:/etc/livekit.yaml:ro');
    expect(s['livekit-dev'].block).toContain('./dev.yaml:/etc/livekit.yaml:ro');
    // 2 核 2G：CPU 上限合计不超过 2 核，内存上限合计不超过 1.25 GiB（给系统、dockerd 和云助手留 0.6 GiB 以上）。
    expect(Object.values(s).reduce((n, v) => n + v.cpus, 0)).toBeLessThanOrEqual(2);
    expect(Object.values(s).reduce((n, v) => n + mib(v.mem), 0)).toBeLessThanOrEqual(1280);
    expect(s['livekit-prod'].cpus).toBeGreaterThan(s['livekit-dev'].cpus);
  });

  it('listens only on ports the security group opens, with the admin port on loopback and the private address only', () => {
    const tcp = new Set<number>(), udp = new Set<number>(), admin = new Set<number>(), relays: number[][] = [];
    for (const env of Object.keys(ENVS) as Env[]) {
      const t = template(env);
      expect(t.bind).toEqual(['127.0.0.1', '10.94.1.6']);
      expect(t.nodeIp).toBe('43.110.161.102');
      expect(t.externalIp).toBe('false');
      expect(t.turnEnabled).toBe('true');
      expect(t.turnDomain).toBe(ENVS[env].domain);
      expect(t.turnTls).toBe('0');
      expect(t.keys).toBe('__API_KEY__: __API_SECRET__');
      admin.add(t.port); tcp.add(t.tcp); udp.add(t.udp); udp.add(t.turnUdp); relays.push(t.relay);
    }
    expect([...admin].sort()).toEqual([...SG.privateTcp].sort());
    expect([...tcp, 80, 443].sort()).toEqual([...SG.publicTcp].sort());
    expect([...udp].sort()).toEqual([...SG.publicUdp].sort());
    // 中继段都在安全组放行的 30000–30399 里，正式、测试不重叠。
    relays.sort((a, b) => a[0] - b[0]);
    expect(relays[0][0]).toBe(SG.relay[0]);
    expect(relays[1][1]).toBe(SG.relay[1]);
    expect(relays[0][1]).toBeLessThan(relays[1][0]);
    // 管理端口不在公网放行的端口里。
    for (const p of SG.privateTcp) expect(SG.publicTcp).not.toContain(p);
  });

  it('proxies each domain to its own LiveKit without access logs, HTTP/3 or the admin API, except test admin for the test server', () => {
    const caddy = read('Caddyfile');
    expect(caddy).not.toMatch(/^\s*log\b/m);
    expect(caddy).toMatch(/^\s*protocols h1 h2$/m);
    const site = (env: Env) => new RegExp(`^${ENVS[env].domain.replace(/\./g, '\\.')} \\{\\n([\\s\\S]*?)^\\}`, 'm').exec(caddy)?.[1] ?? '';
    for (const env of Object.keys(ENVS) as Env[]) {
      const s = site(env);
      expect(s.match(/reverse_proxy (.+)/)?.[1]).toBe(`127.0.0.1:${template(env).port}`);
      expect(s, env).toMatch(/^\s*respond @admin 404$/m);
      expect(s.indexOf('respond @admin')).toBeLessThan(s.indexOf('reverse_proxy'));
      expect(s.match(/^\s*@admin\b/gm), env).toHaveLength(1);
    }
    // 正式：管理路径对所有来源回 404。
    expect(site('prod')).toMatch(/^\s*@admin path \/twirp\/\*$/m);
    // 测试：管理路径只对测试服的公网出口不回 404，按连接来源判断（remote_ip，不是看请求头的 client_ip）。
    expect(site('dev')).toMatch(new RegExp(`^\\s*@admin \\{\\n\\s*path /twirp/\\*\\n\\s*not remote_ip ${TEST_SERVER_IP.replace(/\./g, '\\.')}\\n\\s*\\}$`, 'm'));
    expect(caddy.match(/remote_ip|client_ip|trusted_proxies/g)).toEqual(['remote_ip']);
    expect(caddy.match(/reverse_proxy/g)).toHaveLength(2);
  });

  it('keeps voice.sh, the README tables and the templates on the same domains, ports and namespaces', () => {
    const sh = read('voice.sh');
    const readme = read('README.md');
    for (const env of Object.keys(ENVS) as Env[]) {
      const t = template(env);
      expect(sh).toContain(`${env}) echo "${ENVS[env].domain} ${t.port} ${t.tcp} ${t.udp} ${t.turnUdp} ${ENVS[env].namespace}" ;;`);
      expect(readme).toContain(`\`${ENVS[env].admin}\``);
      expect(readme).toContain(`\`${ENVS[env].namespace}\``);
    }
    expect(readme).toMatch(/\| 信令和管理接口（TCP，只听回环和内网） \| 7880 \| 17880 \|/);
    expect(readme).toMatch(/\| ICE TCP \/ UDP \| 7881 \/ 7882 \| 17881 \/ 17882 \|/);
    expect(readme).toMatch(/\| TURN UDP \| 443 \| 3478 \|/);
    expect(readme).toMatch(/\| 中继 UDP \| 30000–30299 \| 30300–30399 \|/);
    for (const key of ['DF_LIVEKIT_URL', 'DF_LIVEKIT_ADMIN_URL', 'DF_LIVEKIT_API_KEY', 'DF_LIVEKIT_API_SECRET', 'DF_VOICE_NAMESPACE'])
      expect(readme).toContain(`\`${key}\``);
    // 语音开关保持关：README 不教人写开关。
    expect(readme).not.toMatch(/DF_VOICE=on/);
    expect(sh).toMatch(/PRIVATE_IP=10\.94\.1\.6$/m);
  });

  it('documents the test server hookup with the same address, check script and rollback', () => {
    const readme = read('README.md');
    const section = readme.slice(readme.indexOf('## 测试服接语音'), readme.indexOf('## 日常检查'));
    for (const s of [TEST_SERVER_IP, '/opt/sensen-journey-test', 'i-uf64jim5ggag71liivo2', '安全组不用改', `DF_LIVEKIT_ADMIN_URL=${ENVS.dev.admin}`,
      'docker compose up -d --force-recreate caddy', './voice.sh health', '.env.bak-', 'Caddyfile.bak-', '回 401', '回 404', '回 308'])
      expect(section).toContain(s);
    // 测试服核对密钥用的是正式服 ops.sh voice-check 的同一段脚本（列表里的代码块缩进 3 格）。
    const js = /^VOICE_CHECK_JS="([\s\S]*?)"$/m.exec(readFileSync(path.join(ROOT, 'server', 'deploy', 'dynamicfarm', 'ops.sh'), 'utf8'))?.[1] ?? '';
    expect(js).toContain('RoomServiceClient');
    expect(section).toContain(`js="${js.split('\n').join('\n   ')}"`);
    // 升级和回滚时改的那一行，前后正好是 voice.sh 新旧两版写的测试管理地址。
    expect(section).toContain("sed -i 's#^DF_LIVEKIT_ADMIN_URL=http://10\\.94\\.1\\.6:17880$#DF_LIVEKIT_ADMIN_URL=https://df-voice-dev.prismoworks.com#' private/df-dev.env");
    expect(section).toContain("sed -i 's#^DF_LIVEKIT_ADMIN_URL=https://df-voice-dev\\.prismoworks\\.com$#DF_LIVEKIT_ADMIN_URL=http://10.94.1.6:17880#' private/df-dev.env");
    // 不教人写语音开关。
    expect(section).not.toMatch(/DF_VOICE=/);
  });
});

/** voice.sh 在临时部署目录里跑；docker、curl、ss 用替身（放在 PATH 最前），每次调用记进 calls.log。 */
describe('voice.sh', () => {
  let tmp: string | undefined;
  afterEach(() => { if (tmp) rmSync(tmp, { recursive: true, force: true }); tmp = undefined; });

  function deploy() {
    tmp = mkdtempSync(path.join(os.tmpdir(), 'us-voice-'));
    const dir = path.join(tmp, 'opt', 'sensen-voice'), bin = path.join(tmp, 'bin');
    mkdirSync(dir, { recursive: true }); mkdirSync(bin);
    for (const f of ['compose.yml', 'Caddyfile', 'prod.yaml.template', 'dev.yaml.template', 'voice.sh'])
      writeFileSync(path.join(dir, f), read(f), { mode: f === 'voice.sh' ? 0o700 : 0o644 });
    writeFileSync(path.join(bin, 'docker'), `#!/bin/bash
echo "docker $*" >> "$(dirname "$0")/calls.log"
[ "$1" = compose ] || exit 2; shift
while [ $# -gt 0 ]; do case "$1" in -f) shift 2 ;; *) break ;; esac; done
case "$1" in
  config|run) ;;
  ps) [ "$2" = --status ] && printf '%s\\n' livekit-prod caddy \${DEV_DOWN:-livekit-dev} ;;
  *) exit 2 ;;
esac
`, { mode: 0o755 });
    // curl 替身：带 -w 的只打印状态码（内网管理接口 401，经 Caddy 的管理接口按 PUBLIC_TWIRP，默认 404），其它回 OK。
    writeFileSync(path.join(bin, 'curl'), `#!/bin/bash
echo "curl $*" >> "$(dirname "$0")/calls.log"
case "$*" in
  *--resolve*/twirp/*) printf '%s' "\${PUBLIC_TWIRP:-404}" ;;
  */twirp/*) printf 401 ;;
  *) printf OK ;;
esac
`, { mode: 0o755 });
    writeFileSync(path.join(bin, 'ss'), `#!/bin/bash
echo "ss $*" >> "$(dirname "$0")/calls.log"
[ -n "\${SS_DOWN:-}" ] && [[ "$*" == *":\${SS_DOWN}"* ]] && exit 0
echo "LISTEN 0 4096 0.0.0.0:x 0.0.0.0:*"
`, { mode: 0o755 });
    const run = (cmd: string, env: string[] = []) => {
      rmSync(path.join(bin, 'calls.log'), { force: true });
      const r = spawnSync('/usr/bin/env', ['-i', `PATH=${bin}:/usr/bin:/bin`, ...env, path.join(dir, 'voice.sh'), cmd], { encoding: 'utf8' });
      let calls = ''; try { calls = readFileSync(path.join(bin, 'calls.log'), 'utf8'); } catch { /* no calls */ }
      return { ...r, calls };
    };
    return { dir, run };
  }
  const mode = (f: string) => (statSync(f).mode & 0o777).toString(8);

  it('keys writes a fresh key pair per environment into 0600 files, prints no secret and never overwrites', () => {
    const { dir, run } = deploy();
    const first = run('keys');
    expect(first.status, first.stderr).toBe(0);
    const env = (e: Env) => Object.fromEntries(readFileSync(path.join(dir, 'private', `df-${e}.env`), 'utf8').trim().split('\n').map(l => l.split('=') as [string, string]));
    const prod = env('prod'), dev = env('dev');
    expect(prod).toEqual({ DF_LIVEKIT_URL: 'wss://df-voice.prismoworks.com', DF_LIVEKIT_ADMIN_URL: 'http://10.94.1.6:7880',
      DF_LIVEKIT_API_KEY: expect.stringMatching(/^APIdfprod[0-9a-f]{12}$/), DF_LIVEKIT_API_SECRET: expect.stringMatching(/^[0-9a-f]{64}$/), DF_VOICE_NAMESPACE: 'df-prod' });
    expect(dev).toEqual({ DF_LIVEKIT_URL: 'wss://df-voice-dev.prismoworks.com', DF_LIVEKIT_ADMIN_URL: 'https://df-voice-dev.prismoworks.com',
      DF_LIVEKIT_API_KEY: expect.stringMatching(/^APIdfdev[0-9a-f]{12}$/), DF_LIVEKIT_API_SECRET: expect.stringMatching(/^[0-9a-f]{64}$/), DF_VOICE_NAMESPACE: 'df-dev' });
    expect(prod.DF_LIVEKIT_API_SECRET).not.toBe(dev.DF_LIVEKIT_API_SECRET);
    for (const [e, v] of [['prod', prod], ['dev', dev]] as const) {
      const yaml = readFileSync(path.join(dir, `${e}.yaml`), 'utf8');
      expect(yaml).toContain(`\nkeys:\n  ${v.DF_LIVEKIT_API_KEY}: ${v.DF_LIVEKIT_API_SECRET}\n`);
      expect(yaml).not.toContain('__API_');
      // 除了密钥那一行，和模板一样。
      expect(yaml.replace(`${v.DF_LIVEKIT_API_KEY}: ${v.DF_LIVEKIT_API_SECRET}`, '__API_KEY__: __API_SECRET__')).toBe(read(`${e}.yaml.template`));
      expect(mode(path.join(dir, `${e}.yaml`))).toBe('600');
      expect(mode(path.join(dir, 'private', `df-${e}.env`))).toBe('600');
      expect(first.stdout + first.stderr).not.toContain(v.DF_LIVEKIT_API_SECRET);
      expect(first.stderr).toContain(v.DF_LIVEKIT_API_KEY);
    }
    expect(mode(path.join(dir, 'private'))).toBe('700');
    expect(readdirSync(dir).filter(f => f.startsWith('.'))).toEqual([]);
    // 再跑一次：已有的不覆盖。
    const before = readFileSync(path.join(dir, 'prod.yaml'), 'utf8');
    const again = run('keys');
    expect(again.status).toBe(0);
    expect(again.stderr).toContain('不覆盖');
    expect(readFileSync(path.join(dir, 'prod.yaml'), 'utf8')).toBe(before);
    // 只删掉测试那一套时，只补测试。
    rmSync(path.join(dir, 'dev.yaml')); rmSync(path.join(dir, 'private', 'df-dev.env'));
    expect(run('keys').status).toBe(0);
    expect(readFileSync(path.join(dir, 'prod.yaml'), 'utf8')).toBe(before);
    expect(env('dev').DF_LIVEKIT_API_SECRET).not.toBe(dev.DF_LIVEKIT_API_SECRET);
  });

  it('check passes generated keys through compose and Caddy validation, and refuses missing keys, loose permissions or a shared key', () => {
    const { dir, run } = deploy();
    const missing = run('check');
    expect(missing.status).not.toBe(0);
    expect(missing.stderr).toContain('先 ./voice.sh keys');
    expect(run('keys').status).toBe(0);
    const ok = run('check');
    expect(ok.status, ok.stderr).toBe(0);
    expect(ok.calls).toMatch(/^docker compose -f \S+\/compose\.yml config -q$/m);
    expect(ok.calls).toMatch(/^docker compose -f \S+\/compose\.yml run --rm --no-deps -T caddy caddy validate --config \/etc\/caddy\/Caddyfile --adapter caddyfile$/m);

    // C-556 那版 voice.sh 写的测试管理地址（内网）：check 要求改成 HTTPS。
    const devEnv = path.join(dir, 'private', 'df-dev.env'), devEnvText = readFileSync(devEnv, 'utf8');
    writeFileSync(devEnv, devEnvText.replace('DF_LIVEKIT_ADMIN_URL=https://df-voice-dev.prismoworks.com', 'DF_LIVEKIT_ADMIN_URL=http://10.94.1.6:17880'));
    const oldAdmin = run('check');
    expect(oldAdmin.status).not.toBe(0);
    expect(oldAdmin.stderr).toContain('private/df-dev.env 的 DF_LIVEKIT_ADMIN_URL 要是 https://df-voice-dev.prismoworks.com');
    expect(oldAdmin.calls).toBe('');
    writeFileSync(devEnv, devEnvText);
    expect(run('check').status).toBe(0);

    const prod = path.join(dir, 'prod.yaml'), dev = path.join(dir, 'dev.yaml');
    const original = readFileSync(prod, 'utf8');
    writeFileSync(prod, original, { mode: 0o644 }); spawnSync('chmod', ['644', prod]);
    expect(run('check').stderr).toContain('prod.yaml 的权限必须是 600');
    spawnSync('chmod', ['600', prod]);
    writeFileSync(prod, read('prod.yaml.template'));
    expect(run('check').stderr).toContain('prod.yaml 里还有占位符');
    // 正式和测试用同一对密钥。
    const devYaml = readFileSync(dev, 'utf8');
    const devKey = /^keys:\n {2}(.+)$/m.exec(devYaml)![1];
    writeFileSync(prod, original.replace(/^keys:\n {2}.+$/m, `keys:\n  ${devKey}`));
    const prodEnv = path.join(dir, 'private', 'df-prod.env');
    writeFileSync(prodEnv, readFileSync(prodEnv, 'utf8').replace(/^DF_LIVEKIT_API_KEY=.*$/m, `DF_LIVEKIT_API_KEY=${devKey.split(':')[0]}`));
    const shared = run('check');
    expect(shared.status).not.toBe(0);
    expect(shared.stderr).toContain('正式和测试用了同一对密钥');
    expect(shared.calls).toBe('');
  });

  it('health checks containers, loopback and private LiveKit, admin 401 inside, listening ports, HTTPS via Caddy and 404 for the admin API outside', () => {
    const { run } = deploy();
    const ok = run('health');
    expect(ok.status, ok.stderr).toBe(0);
    expect(ok.stderr).toContain('prod 通过：df-voice.prismoworks.com');
    expect(ok.stderr).toContain('dev 通过：df-voice-dev.prismoworks.com');
    for (const url of ['http://127.0.0.1:7880/', 'http://10.94.1.6:7880/', 'http://127.0.0.1:17880/', 'http://10.94.1.6:17880/',
      'http://10.94.1.6:7880/twirp/livekit.RoomService/ListRooms', '--resolve df-voice.prismoworks.com:443:127.0.0.1 https://df-voice.prismoworks.com/',
      '--resolve df-voice-dev.prismoworks.com:443:127.0.0.1 -o /dev/null -w %{http_code} -X POST -H Content-Type: application/json -d {} https://df-voice-dev.prismoworks.com/twirp/livekit.RoomService/ListRooms'])
      expect(ok.calls).toContain(url);
    for (const [flag, port] of [['-Hltn', 7881], ['-Hlun', 7882], ['-Hlun', 443], ['-Hltn', 17881], ['-Hlun', 17882], ['-Hlun', 3478]])
      expect(ok.calls).toContain(`ss ${flag} sport = :${port}`);

    const exposed = run('health', ['PUBLIC_TWIRP=200']);
    expect(exposed.status).not.toBe(0);
    expect(exposed.stderr).toContain('公网域名上的管理接口应回 404，实际 200');
    const turn = run('health', ['SS_DOWN=3478']);
    expect(turn.status).not.toBe(0);
    expect(turn.stderr).toContain('dev：UDP 3478（TURN）没在听');
    const down = run('health', ['DEV_DOWN=1']);
    expect(down.status).not.toBe(0);
    expect(down.stderr).toContain('livekit-dev 没在运行');
  }, 30_000);
});

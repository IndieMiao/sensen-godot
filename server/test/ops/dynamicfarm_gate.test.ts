/**
 * ops.sh gate（SEN-C-749）：运维不重启服务就能改动态农场的最低版本和下载地址，改动有记录。
 * 在临时部署目录里真跑 ops.sh，旁边起一个用真的 ParcelVersionGate 读同一个 gate/gate.json 的健康检查：
 * 命令写的文件服务端读得懂、几秒内生效，gate.log 每次记一行（时间、谁、改前、改后）；不合格的参数不写文件。
 */
import Fastify, { type FastifyInstance } from 'fastify';
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { DF_VERSION_HEADER, dfGateHealth, ParcelVersionGate } from '../../src/parcels/version_gate.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const OPS = path.join(ROOT, 'server', 'deploy', 'dynamicfarm', 'ops.sh');
const URL_A = 'https://download-us.example.test:8443/dynamicfarm/0.5.0/dynamic-farm-0.5.0-2026121201.apk';
const URL_B = 'https://download-us.example.test/dynamicfarm/0.5.1.apk';

let tmp: string | undefined;
let server: FastifyInstance | undefined;
afterEach(async () => {
  await server?.close();
  server = undefined;
  if (tmp) rmSync(tmp, { recursive: true, force: true });
  tmp = undefined;
});

/** A deployment directory with ops.sh and a .env, and the app's health check reading gate/gate.json as the server does. */
async function deployment(env: Record<string, string> = {}) {
  tmp = mkdtempSync(path.join(os.tmpdir(), 'df-gate-ops-'));
  const deploy = path.join(tmp, 'dynamicfarm');
  mkdirSync(deploy);
  writeFileSync(path.join(deploy, 'ops.sh'), readFileSync(OPS, 'utf8'), { mode: 0o755 });
  const gate = new ParcelVersionGate(path.join(deploy, 'gate', 'gate.json'), env, Date.now, () => {});
  server = Fastify();
  server.get('/v1/healthz', async () => ({ ok: true, ...dfGateHealth(gate) }));
  const port = Number(new URL(await server.listen({ port: 0, host: '127.0.0.1' })).port);
  writeFileSync(path.join(deploy, '.env'), [`DF_HOST_PORT=${port}`, ...Object.entries(env).map(([k, v]) => `${k}=${v}`), ''].join('\n'),
    { mode: 0o600 });
  /** ops.sh with these arguments, asynchronously (the health check answers from this process meanwhile). */
  const ops = (...args: string[]) => opsIn([], ...args);
  /** The same, with extra environment entries (e.g. a UTF-8 locale). */
  const opsIn = (envs: string[], ...args: string[]) => new Promise<{ status: number | null; stdout: string; stderr: string }>(resolve => {
    const child = spawn('/usr/bin/env', ['-i', 'PATH=/usr/bin:/bin', ...envs, path.join(deploy, 'ops.sh'), ...args]);
    let stdout = '', stderr = '';
    child.stdout.on('data', d => { stdout += d; });
    child.stderr.on('data', d => { stderr += d; });
    child.on('close', status => resolve({ status, stdout, stderr }));
  });
  const file = () => JSON.parse(readFileSync(path.join(deploy, 'gate', 'gate.json'), 'utf8'));
  const log = () => existsSync(path.join(deploy, 'gate.log')) ? readFileSync(path.join(deploy, 'gate.log'), 'utf8').trim().split('\n') : [];
  return { deploy, gate, ops, opsIn, file, log };
}

describe('ops.sh gate', () => {
  it('turns the minimum on, changes it and turns it off without a restart, and logs each change', async () => {
    const d = await deployment();
    expect(d.gate.check({})).toBeNull();
    let run = await d.ops('gate', 'min-version', '2026121201', URL_A, '--by', 'lb');
    expect(run.status, run.stderr).toBe(0);
    expect(run.stderr).toContain('服务端已生效：最低版本 2026121201');
    expect(d.file()).toEqual({ min_version: 2026121201, update_url: URL_A });
    expect(statSync(path.join(d.deploy, 'gate')).mode & 0o777).toBe(0o755);
    expect(statSync(path.join(d.deploy, 'gate', 'gate.json')).mode & 0o777).toBe(0o644);
    expect(d.gate.check({ [DF_VERSION_HEADER]: '2026121200' })).toEqual({ status: 426, body: { ok: false, code: 'update_required', url: URL_A } });
    expect(d.gate.check({ [DF_VERSION_HEADER]: '2026121201' })).toBeNull();

    // a later minimum keeps the url
    run = await d.ops('gate', 'min-version', '2026121300', '--by', 'zl');
    expect(run.status, run.stderr).toBe(0);
    expect(d.file()).toEqual({ min_version: 2026121300, update_url: URL_A });
    // a new url
    run = await d.ops('gate', 'min-version', '2026121300', URL_B, '--by', 'zl');
    expect(run.status, run.stderr).toBe(0);
    expect(d.gate.state()).toEqual({ min_version: 2026121300, update_url: URL_B, update_on: true });
    // off
    run = await d.ops('gate', 'min-version', '0', '--by', 'lb');
    expect(run.status, run.stderr).toBe(0);
    expect(d.gate.check({})).toBeNull();

    const lines = d.log();
    expect(lines).toHaveLength(4);
    expect(lines[0]).toMatch(new RegExp(`^\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\dZ\\tby=lb\\tfrom: min_version= update_url=\\tto: min_version=2026121201 update_url=${URL_A}$`));
    expect(lines[1]).toContain(`\tby=zl\tfrom: min_version=2026121201 update_url=${URL_A}\tto: min_version=2026121300 update_url=${URL_A}`);
    expect(lines[3]).toContain(`\tby=lb\tfrom: min_version=2026121300 update_url=${URL_B}\tto: min_version=0 update_url=${URL_B}`);

    const show = await d.ops('gate', 'show');
    expect(show.status, show.stderr).toBe(0);
    expect(show.stdout).toContain(`生效中：0 ${URL_B}`);
    expect(show.stdout).toContain(`运行时文件：min_version=0 update_url=${URL_B}`);
    expect(show.stdout).toContain('by=lb');
  }, 60_000);

  it('uses the .env download url and its floor', async () => {
    const d = await deployment({ DF_MIN_VERSION: '50', DF_UPDATE_URL: URL_A });
    // under the floor: the floor stays in force, and the command says so
    let run = await d.ops('gate', 'min-version', '40', '--by', 'lb');
    expect(run.status, run.stderr).toBe(0);
    expect(run.stderr).toContain('生效的仍是 50');
    expect(d.file()).toEqual({ min_version: 40 });
    expect(d.gate.state()).toEqual({ min_version: 50, update_url: URL_A, update_on: true });
    run = await d.ops('gate', 'min-version', '60', '--by', 'lb');
    expect(run.status, run.stderr).toBe(0);
    expect(d.gate.state()).toEqual({ min_version: 60, update_url: URL_A, update_on: true });
  }, 60_000);

  // SEN-C-760：macOS 自带 bash 3.2 在 UTF-8 下把“$floor（”“$GATE_FILE：”等全角标点的首字节算进变量名，set -u 报 unbound variable；
  // 改成 ${…} 后这几句照常输出。Linux 的 bash 不会复现，macOS 上（/bin/bash 3.2）才真正验证。
  it('prints the floor, written-file, in-force and not-in-force messages under a UTF-8 locale without an unbound variable', async () => {
    const UTF8 = ['LANG=en_US.UTF-8', 'LC_ALL=en_US.UTF-8'];
    const d = await deployment({ DF_MIN_VERSION: '50', DF_UPDATE_URL: URL_A });
    let run = await d.opsIn(UTF8, 'gate', 'min-version', '40', '--by', 'lb');
    expect(run.stderr).not.toContain('unbound variable');
    expect(run.status, run.stderr).toBe(0);
    expect(run.stderr).toContain('注意：.env 的 DF_MIN_VERSION=50 比 40 高，生效的仍是 50（文件只能调高）');
    expect(run.stderr).toMatch(/已写 \S+gate\.json：\{"min_version": 40\}/);
    run = await d.opsIn(UTF8, 'gate', 'min-version', '60', '--by', 'lb');
    expect(run.stderr).not.toContain('unbound variable');
    expect(run.status, run.stderr).toBe(0);
    expect(run.stderr).toContain(`服务端已生效：最低版本 60（0 为关），下载地址 ${URL_A}`);
    // 服务端不在了：等满 10 秒后报没生效
    await server?.close();
    server = undefined;
    run = await d.opsIn(UTF8, 'gate', 'min-version', '70', '--by', 'lb');
    expect(run.stderr).not.toContain('unbound variable');
    expect(run.status).not.toBe(0);
    expect(run.stderr).toContain(`服务端 10 秒内没报出“70 ${URL_A}”（健康检查报的是 连不上）`);
  }, 60_000);

  it('refuses bad arguments and a minimum with nowhere to download, writing nothing', async () => {
    const d = await deployment();
    for (const args of [
      ['min-version', '5', URL_A], // no --by
      ['min-version', '5', URL_A, '--by', ''],
      ['min-version', '5', URL_A, '--by', 'a b'],
      ['min-version', 'abc', URL_A, '--by', 'lb'],
      ['min-version', '-1', URL_A, '--by', 'lb'],
      ['min-version', '05', URL_A, '--by', 'lb'],
      ['min-version', '--by', 'lb'],
      ['min-version', '5', 'http://example.test/a.apk', '--by', 'lb'],
      ['min-version', '5', 'https://example.test/a.apk?x=1', '--by', 'lb'],
      ['min-version', '5', 'https://example.test/a"b.apk', '--by', 'lb'],
      ['min-version', '5', URL_A, URL_B, '--by', 'lb'],
      ['min-version', '5', '--by', 'lb'], // nowhere to download
      ['nope'],
    ]) {
      const run = await d.ops('gate', ...args);
      expect(run.status, args.join(' ')).not.toBe(0);
      expect(existsSync(path.join(d.deploy, 'gate', 'gate.json')), args.join(' ')).toBe(false);
    }
    expect(d.log()).toEqual([]);
  }, 60_000);
});

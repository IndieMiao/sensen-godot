/**
 * 导出动态农场房间里的举报（C-330；C-299#9 第 2 题：存库保留 1 年，用运维命令导出来看，不发邮件）。
 * 入口 tools/parcel_reports.ts，正式服由 server/deploy/dynamicfarm/ops.sh reports export 调用。只读，不改数据。
 *
 * 每行一条 JSON（按举报时间先后）：编号、举报时间（ISO）、理由、房间和层号、举报人和被举报人的玩家编号与账号编号、
 * 举报时对方的昵称和现在的昵称，以及服务端记下的原文 context（C-521：Offensive message、Harassment 才有，
 * [{from: target|reporter, text, at}]，没有为 null）。处理（重置昵称、停用账号）由所有者另外执行；禁言用 chat_mutes.ts。
 * 保留期到了的举报由服务端定时删除（PARCEL_REPORT_RETENTION_DAYS，默认 365 天），这里导不出来。
 */
import { parseArgs } from 'node:util';
import { DAY_MS, type SafetyStore } from '../parcels/safety.js';

export const PARCEL_REPORTS_USAGE = `用法（只连 DATABASE_URL，只读）：
  parcel_reports.ts export [--days <天数>] [--since <YYYY-MM-DD>]   导出举报，每行一条 JSON；默认最近 365 天
  parcel_reports.ts count  [--days <天数>] [--since <YYYY-MM-DD>]   只数条数（按理由）
`;

export interface ParcelReportsIo { store: SafetyStore; now: () => number; stdout: (text: string) => void; stderr: (text: string) => void }

export async function runParcelReportsCli(argv: string[], io: ParcelReportsIo): Promise<number> {
  const [cmd, ...rest] = argv;
  let values: { days?: string; since?: string };
  try {
    values = parseArgs({ args: rest, options: { days: { type: 'string' }, since: { type: 'string' } }, strict: true }).values;
  } catch (error) {
    io.stderr(`${(error as Error).message}\n${PARCEL_REPORTS_USAGE}`);
    return 2;
  }
  if (cmd !== 'export' && cmd !== 'count') { io.stderr(PARCEL_REPORTS_USAGE); return 2; }
  if (values.days !== undefined && values.since !== undefined) { io.stderr(`--days 和 --since 只能给一个\n${PARCEL_REPORTS_USAGE}`); return 2; }
  let since = io.now() - 365 * DAY_MS;
  if (values.days !== undefined) {
    if (!/^\d{1,4}$/.test(values.days)) { io.stderr(`--days 要是天数\n${PARCEL_REPORTS_USAGE}`); return 2; }
    since = io.now() - Number(values.days) * DAY_MS;
  }
  if (values.since !== undefined) {
    const at = /^\d{4}-\d{2}-\d{2}$/.test(values.since) ? Date.parse(values.since + 'T00:00:00Z') : NaN;
    if (!Number.isFinite(at)) { io.stderr(`--since 要是 YYYY-MM-DD（UTC）\n${PARCEL_REPORTS_USAGE}`); return 2; }
    since = at;
  }
  const rows = await io.store.exportReports(since);
  if (cmd === 'count') {
    const by: Record<string, number> = {};
    for (const r of rows) by[r.reason] = (by[r.reason] ?? 0) + 1;
    io.stdout(JSON.stringify({ since: new Date(since).toISOString(), total: rows.length, by_reason: by }) + '\n');
    return 0;
  }
  for (const r of rows) io.stdout(JSON.stringify({
    id: r.id, at: new Date(r.created_at).toISOString(), reason: r.reason, place: r.place, layer: r.layer,
    reporter_player: r.reporter_id, reporter_user: r.reporter_user_id,
    target_player: r.target_id, target_user: r.target_user_id, target_name_then: r.target_name, target_name_now: r.target_name_now,
    context: r.context?.map(l => ({ from: l.from, at: new Date(l.at).toISOString(), text: l.text })) ?? null,
  }) + '\n');
  io.stderr(`${rows.length} 条（${new Date(since).toISOString()} 起）\n`);
  return 0;
}

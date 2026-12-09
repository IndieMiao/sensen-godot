/**
 * 聊天禁言的运维命令（C-521；方案 docs/plans/C-514.md 第 2.4 节）。入口 tools/chat_mutes.ts，正式服由
 * server/deploy/dynamicfarm/ops.sh chat 调用。直接写 parcel_chat_mutes：服务端每条发言都查这张表，禁言和解除马上生效，
 * 不用重启。被禁言的人私聊和频道都发不了（回 MUTED 和解除时间）；好友申请、表情、走动不受影响。
 *
 * 编号写玩家编号或账号编号（举报导出里的 target_player / target_user）。操作人 --by 写人名缩写，不写凭据。
 * 多人举报的自动禁言（created_by = auto）也在 list 里，可以用 unmute 提前解除。
 *
 * 禁语音（SEN-C-541）用同一套写法，入口 tools/voice_bans.ts，正式服由 ops.sh voice 调用：ban / unban / list，写 parcel_voice_bans。
 * 服务端发证、邀请、进队都查这张表，语音证每 5 秒心跳一次时也查，所以禁语音在 5 秒内收回语音证，不用重启。文字禁言不挡语音，
 * 禁语音不挡文字。
 */
import { parseArgs } from 'node:util';
import type { ChatMuteStore } from '../parcels/chat_safety.js';

export const VOICE_BANS_USAGE = `用法（只连 DATABASE_URL）：
  voice_bans.ts ban <玩家或账号编号> <小时数> <原因…> --by <操作人缩写>   禁语音（已在禁语音中的改成这次的时长和原因）；1–8760 小时
  voice_bans.ts unban <玩家或账号编号>                                     解除
  voice_bans.ts list [--all]                                               还在禁语音中的（--all 含已到期、还没删的），每行一条 JSON
`;

export const CHAT_MUTES_USAGE = `用法（只连 DATABASE_URL）：
  chat_mutes.ts mute <玩家或账号编号> <小时数> <原因…> --by <操作人缩写>   禁言（已在禁言中的改成这次的时长和原因）；1–8760 小时
  chat_mutes.ts unmute <玩家或账号编号>                                    解除
  chat_mutes.ts list [--all]                                               还在禁言中的（--all 含已到期、还没删的），每行一条 JSON
`;

const HOUR_MS = 60 * 60 * 1000;
export const MUTE_MAX_HOURS = 8760;

export interface ChatMutesIo { store: ChatMuteStore; now: () => number; stdout: (text: string) => void; stderr: (text: string) => void }

/** kind voice：禁语音（SEN-C-541），命令是 ban / unban / list，输出同禁言（解除那一行的 unmuted 换成 unbanned）。 */
export async function runChatMutesCli(argv: string[], io: ChatMutesIo, kind: 'chat' | 'voice' = 'chat'): Promise<number> {
  const [given, ...rest] = argv;
  const voice = kind === 'voice';
  const usage = voice ? VOICE_BANS_USAGE : CHAT_MUTES_USAGE;
  const cmd = voice ? ({ ban: 'mute', unban: 'unmute', list: 'list' } as Record<string, string>)[given ?? ''] : given;
  const [MUTE, UNMUTE] = voice ? ['ban', 'unban'] : ['mute', 'unmute'];
  let parsed: { values: { by?: string; all?: boolean }; positionals: string[] };
  try {
    parsed = parseArgs({ args: rest, options: { by: { type: 'string' }, all: { type: 'boolean' } }, allowPositionals: true, strict: true });
  } catch (error) {
    io.stderr(`${(error as Error).message}\n${usage}`);
    return 2;
  }
  const { values, positionals } = parsed;
  const bad = (why: string) => { io.stderr(`${why}\n${usage}`); return 2; };
  const now = io.now();
  if (cmd === 'list') {
    if (positionals.length || values.by !== undefined) return bad('list 只收 --all');
    for (const r of await io.store.list(now, values.all ?? false)) io.stdout(JSON.stringify({
      player: r.player_id, user: r.user_id, name: r.name, until: new Date(r.muted_until).toISOString(), active: r.muted_until > now,
      reason: r.reason, by: r.created_by, at: new Date(r.created_at).toISOString(),
    }) + '\n');
    return 0;
  }
  if (cmd !== 'mute' && cmd !== 'unmute') return bad(`要写 ${MUTE}、${UNMUTE} 或 list`);
  if (values.all) return bad('--all 只给 list 用');
  const [id, ...more] = positionals;
  if (!id) return bad('要写玩家或账号编号');
  if (cmd === 'unmute') {
    if (more.length || values.by !== undefined) return bad(`${UNMUTE} 只收编号`);
    const player = await io.store.resolve(id);
    if (!player) { io.stderr(`找不到玩家或账号 ${id}\n`); return 1; }
    const was = await io.store.unmute(player, now);
    io.stdout(JSON.stringify({ player, [voice ? 'unbanned' : 'unmuted']: was }) + '\n');
    if (!was) io.stderr(voice ? '这个人本来就没有在禁语音中\n' : '这个人本来就没有在禁言中\n');
    return 0;
  }
  const [hours, ...words] = more;
  if (!hours || !/^\d{1,4}$/.test(hours) || Number(hours) < 1 || Number(hours) > MUTE_MAX_HOURS) return bad(`小时数要是 1–${MUTE_MAX_HOURS} 的整数`);
  const reason = words.join(' ').trim();
  if (!reason || [...reason].length > 200) return bad('要写原因（最多 200 字）');
  const by = values.by ?? '';
  if (!/^[\p{L}\p{N}._-]{1,32}$/u.test(by) || by === 'auto') return bad('--by 写操作人的缩写（字母数字，最多 32 个字，不能是 auto）');
  const player = await io.store.resolve(id);
  if (!player) { io.stderr(`找不到玩家或账号 ${id}\n`); return 1; }
  const row = await io.store.mute({ player_id: player, muted_until: now + Number(hours) * HOUR_MS, reason, created_at: now, created_by: by });
  io.stdout(JSON.stringify({ player, until: new Date(row.muted_until).toISOString(), reason: row.reason, by: row.created_by }) + '\n');
  return 0;
}

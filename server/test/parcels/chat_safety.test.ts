/**
 * 聊天安全底座（C-521）。
 * - 过滤：词表词（含变形写法）、链接、邮箱、长串数字整句不发；平常的话照常发。
 * - 限流：超过的回 TOO_FAST 和还要等几秒；30 秒内重复的不发。
 * - 禁言：运维命令能禁言、解除，被禁言的人发言回 MUTED 和解除时间；多人举报自动禁言。
 * - 举报带原文：原文从服务端记下的发言里取，只有两个人的话，不收客户端传来的文字。
 * 最后一段在 PostgreSQL 上核对禁言表、举报原文列、新理由和级联删除（没有 TEST_DATABASE_URL 时跳过）。
 */
import Fastify from 'fastify';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import pg from 'pg';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { parseNameBlocklist } from '../../src/accounts/name_filter.js';
import { CHAT_FILTER_DEFAULTS, ChatFilter, chatContactsFromEnv, chatProbe, contactIn, defaultChatBlocklist, loadChatBlocklist, tidyChat }
  from '../../src/parcels/chat_filter.js';
import { CHAT_DEFAULTS, ChatGuard, ChatRateLimiter, MemoryChatMuteStore, MuteWatch, PgChatMuteStore, RecentChat, autoMuteReportersFromEnv, roomChatKey,
  type ChatMuteStore } from '../../src/parcels/chat_safety.js';
import { DAY_MS, MemorySafetyStore, ParcelSafety, PgSafetyStore, SAFETY_PATHS, registerParcelSafety } from '../../src/parcels/safety.js';
import { runChatMutesCli } from '../../src/ops/chat_mutes.js';
import { runParcelReportsCli } from '../../src/ops/parcel_reports.js';
import type { P0OnlineHub } from '../../src/p0/online/hub.js';
import type { OutpostRooms } from '../../src/p0/online/rooms.js';
import type { PlayerRow } from '../../src/http/store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';

const filter = new ChatFilter(defaultChatBlocklist());
const reasonOf = (text: string) => { const r = filter.check(text); return r.ok ? null : r.code === 'FILTERED' ? r.reason : r.code; };

describe('过滤：词表、链接、邮箱、长串数字整句不发', () => {
  it('词表词和它的变形写法都拦（大小写、拆开拼写、字母重复、数字替写、同形字母、零宽字符、全角）', () => {
    for (const text of ['fuck you', 'FUUUCK', 'f u c k off', 'f.u.c.k', 'you are a b1tch', 'sh1t happens', 'ѕhit', 'what an a.s.s',
      'you piece of shit', 'f\u200Buck', 'ｆｕｃｋ', 'kill yourself', 'KillYourself now', 'k y s', 'go die', 'send nudes',
      'add me on discord', 'add me on d1sc0rd', 'my WhatsApp', 'w h a t s a p p', 'snap me on snapchat', 'pay me with paypal',
      'are you alone right now', 'dont tell your parents', "don't tell your parents", 'where do you live',
      'a55', 'a$$', '1488', 'you cocksucker', '傻逼', '傻 逼', '加我微信', '微 信', '我的qq', '去死吧', '约炮吗', '转账给我'])
      expect(reasonOf(text), text).toBe('word');
  });

  it('平常的话照常发', () => {
    for (const text of ['Nice farm!', 'want to go fishing at the pier?', 'the rooster is loud today', 'the cock-a-doodle-doo wakes me up', 'I need to weed the garden',
      'see you tomorrow :)', 'lol', 'Hello. Me too', 'ok.so what now', 'I have 1,000,000 coins', 'level 25 already',
      'meet at the pier at 5pm', 'my classic class assignment', 'Scunthorpe', 'Cassandra and Dickens', 'cucumbers and grapes',
      'skill yourself up', 'the method works', 'a therapist', 'e.g. carrots, i.e. veggies', 'see you at 3.5 stars',
      'I live at the farm', 'add me as a friend', '加我好友吧', '我们一起钓鱼吧', '你的农场好漂亮', '一起去码头', '我有三个鸡蛋',
      'Ольга', 'Μαρία', '👨\u200D👩\u200D👧 family farm', 'thank you 🙏',
      // C-535：句点后不加空格、后面是和英文词同形的后缀（me、app、gg、info……）不算链接；单词 at 后面不像域名也不算邮箱
      'hello.me too', 'Hello.Me too', 'see you at the pier.me too', 'the.app crashed again', 'nice game.gg well played',
      'more.info please', 'ok.ai is cool', 'on.top of that', 'look at this.so cool', 'meet at noon.so tired', 'me at hello.me too'])
      expect(filter.check(text), text).toMatchObject({ ok: true });
  });

  it('链接：http、www、常见域名后缀，含 dot、[.]、(.)、全角和句号写法', () => {
    for (const text of ['go to http://x.y', 'https : // example', 'www.example.net', 'visit example.com', 'server.gg/abcd', 't.me/someone',
      'bit.ly/xyz', 'example[.]com', 'example(dot)com', 'example (.) com', 'example dot com', 'example . com', 'ｅｘａｍｐｌｅ．ｃｏｍ',
      'example。com', 'EXAMPLE.COM', 'site.xyz is cool', 'my-shop.online', '网址 abc点com',
      // 和英文词同形的后缀：跟 /、:端口、在句末，或用括起来的点写时照样拦；t.me、wa.me 后面跟什么都拦
      'hello.me', 'visit my-shop.online!', 'farm.gg/abc', 'site.live:8080', 'example [.] me', 'example (dot) shop now',
      't.me someone', 'wa.me 123', 'go to t.me'])
      expect(reasonOf(text), text).toBe('link');
  });

  it('邮箱：@、(at)、at 加域名都拦', () => {
    for (const text of ['me@example.com', 'mail me: A.B+c@Example.Org', 'me (at) example (dot) com', 'me [at] example.com',
      'me at example dot com', 'me＠example．net', 'me at mail.example.com', 'me at hello.me', 'me@hello.me too'])
      expect(reasonOf(text), text).toBe('email');
  });

  it('连续 7 位以上数字：中间夹空格、横线、括号也算；全角、圈号、keycap、中文数字一样算', () => {
    for (const text of ['call 1234567', '555-123-4567', '(555) 123 4567', '1 3 8 0 0 1 3 8 0 0 0', '１３８００１３８０００',
      '①②③④⑤⑥⑦', '1\uFE0F\u20E32\uFE0F\u20E33\uFE0F\u20E34\uFE0F\u20E35\uFE0F\u20E36\uFE0F\u20E37\uFE0F\u20E3', '一三八零零一三八零零零',
      '壹贰叁肆伍陆柒', '我的号是 138 0013 8000'])
      expect(reasonOf(text), text).toBe('digits');
    for (const text of ['123456', '12 34 56', 'room 3 and 4', '1,000,000', 'I sold 455 eggs', '80085 coins', 'level 5318'])
      expect(filter.check(text), text).toMatchObject({ ok: true });
  });

  it('SEN-C-732：发出去的保留全角，查的时候仍按 NFKC 比：全角、圈号、全角点号的写法和改动前一样拦，拦的原因也一样', () => {
    const variants = ['ｆｕｃｋ', 'ｆｕｃｋ，你', 'Ｆ．Ｕ．Ｃ．Ｋ', 'ｓｈ１ｔ', '傻逼！', '加我微信：ａｂｃ', 'ｋｉｌｌ ｙｏｕｒｓｅｌｆ',
      'ｅｘａｍｐｌｅ．ｃｏｍ', '网址：ｅｘａｍｐｌｅ。ｃｏｍ！', 'ｗｗｗ．ｅｘａｍｐｌｅ', 'ｔ．ｍｅ／ｓｏｍｅｏｎｅ', 'ｈｔｔｐｓ：／／ｘ',
      'ｍｅ＠ｅｘａｍｐｌｅ．ｎｅｔ', 'ｍｅ（ａｔ）ｅｘａｍｐｌｅ（ｄｏｔ）ｃｏｍ', '加我：１３８００１３８０００！', '①②③④⑤⑥⑦',
      '⑴⑵⑶⑷⑸⑹⑺', '⒈⒉⒊⒋⒌⒍⒎', '电话：１３８－００１３－８０００', '我的号是１３８\u3000００１３\u3000８０００'];
    for (const text of variants) {
      const before = filter.screen(tidyChat(text.normalize('NFKC')));   // 改动前：整句先 NFKC 再查
      expect(before, text).not.toBeNull();
      expect(reasonOf(text), text).toBe(before);
    }
    // 平常的话：带全角标点也照常发，原样发出去
    for (const text of ['你好，测试！中文：OK？', '今天钓到三条鱼！', '（笑）好的～', '１，０００，０００ 金币', '第１２３层', 'ｏｋ。ｓｏ ｗｈａｔ'])
      expect(filter.check(text), text).toEqual({ ok: true, text });
  });

  it('联系方式可以关；数字位数可以改', () => {
    const open = new ChatFilter(defaultChatBlocklist(), { contacts: false });
    for (const text of ['visit example.com', 'me@example.com', '1234567']) expect(open.check(text), text).toMatchObject({ ok: true });
    expect(open.check('fuck').ok).toBe(false);
    const ten = new ChatFilter(defaultChatBlocklist(), { digit_run: 10 });
    expect(ten.check('call 123456789').ok).toBe(true);
    expect(ten.check('call 1234567890').ok).toBe(false);
    expect(new ChatFilter(defaultChatBlocklist(), { digit_run: 0 }).check('1234567890').ok).toBe(true);
    expect(contactIn('nothing here')).toBeNull();
    expect(chatContactsFromEnv({})).toBe(true);
    expect(chatContactsFromEnv({ CHAT_BLOCK_CONTACTS: '1' })).toBe(true);
    expect(chatContactsFromEnv({ CHAT_BLOCK_CONTACTS: '0' })).toBe(false);
    expect(chatContactsFromEnv({ CHAT_BLOCK_CONTACTS: 'off' })).toBeNull();
  });

  it('整理：全角字符原样留着、换行变空格、去掉零宽字符、连续空白并一个；空的回 EMPTY；超过 200 字或 800 字节回 TOO_LONG', () => {
    expect(CHAT_FILTER_DEFAULTS).toEqual({ max_chars: 200, max_bytes: 800, contacts: true, digit_run: 7 });
    expect(filter.check('  Ｈｅｌｌｏ\n\n there\u200B\u202E  ')).toEqual({ ok: true, text: 'Ｈｅｌｌｏ there' });
    // SEN-C-732：全角标点不再变半角；全角空格照常算空白并成一个
    expect(filter.check('你好，测试！中文：OK？')).toEqual({ ok: true, text: '你好，测试！中文：OK？' });
    expect(filter.check('\t你好\u3000\u3000（钓鱼）。\r\n１２３\u200B ')).toEqual({ ok: true, text: '你好 （钓鱼）。 １２３' });
    expect(chatProbe(' 你好，ＯＫ！\u3000①② ')).toBe('你好,OK! 12');
    expect(tidyChat('a\u200Db')).toBe('a\u200Db');
    for (const empty of ['', '   ', '\u200B\u200B', '\n\t', 42, null, undefined, { text: 'hi' }]) expect(filter.check(empty)).toEqual({ ok: false, code: 'EMPTY' });
    expect(filter.check('a'.repeat(200)).ok).toBe(true);
    expect(filter.check('a'.repeat(201))).toEqual({ ok: false, code: 'TOO_LONG' });
    expect(filter.check('农'.repeat(200)).ok).toBe(true);   // 600 字节
    expect(Buffer.byteLength('农'.repeat(200))).toBe(600);
    expect(new ChatFilter(defaultChatBlocklist(), { max_bytes: 500 }).check('农'.repeat(200))).toEqual({ ok: false, code: 'TOO_LONG' });
    expect(filter.check('😀'.repeat(200)).ok).toBe(true);   // 200 个码点、800 字节
    expect(filter.check('😀'.repeat(201))).toEqual({ ok: false, code: 'TOO_LONG' });
    expect(filter.check('x'.repeat(100_000))).toEqual({ ok: false, code: 'TOO_LONG' });
  });

  it('刁钻的长输入也很快（正则不会回溯爆掉）', () => {
    const inputs = ['a.'.repeat(100), 'a dot '.repeat(33), '1 '.repeat(100), 'a@'.repeat(100), 'a@b.'.repeat(50), '(.)'.repeat(66),
      'a [at] '.repeat(28), 'x'.repeat(199) + '!', 'a-'.repeat(100), 'f u '.repeat(50), '傻 '.repeat(100)];
    for (const text of inputs) {
      const t = performance.now();
      filter.check(text);
      expect(performance.now() - t, text.slice(0, 20)).toBeLessThan(200);
    }
  });

  it('词表可以换成别的文件；空词的行拒绝，报错写聊天词表', () => {
    const dir = mkdtempSync(path.join(tmpdir(), 'chat-blocklist-'));
    const file = path.join(dir, 'chat.txt');
    writeFileSync(file, '# comment\nturnip\n=beet\n');
    const own = new ChatFilter(loadChatBlocklist(file));
    expect(own.check('big turnips here').ok).toBe(false);
    expect(own.check('beetle').ok).toBe(true);
    expect(own.check('fuck').ok).toBe(true);
    expect(() => parseNameBlocklist('ok\n=...\n', { label: 'chat blocklist' })).toThrow(/chat blocklist line 2/);
    expect(defaultChatBlocklist().size).toBeGreaterThan(150);
  });
});

/** 一个可以拨的钟和一个空的禁言表上的 ChatGuard。 */
function guardAt(t0 = Date.UTC(2026, 11, 8), limits?: ConstructorParameters<typeof ChatGuard>[0]['limits']) {
  const clock = { now: t0 };
  const mutes = new MemoryChatMuteStore();
  const guard = new ChatGuard({ filter, mutes, now: () => clock.now, limits });
  return { clock, mutes, guard };
}

describe('限流：超过的回 TOO_FAST 和还要等几秒', () => {
  it('默认值', () => {
    expect(CHAT_DEFAULTS.limits).toEqual({
      channel: { every_ms: 2000, burst: 3, windows: [{ ms: 60_000, max: 15 }] },
      direct: { every_ms: 1000, burst: 5, windows: [{ ms: DAY_MS, max: 500 }] },
      repeat_ms: 30_000,
    });
    expect(CHAT_DEFAULTS.autoMute).toEqual({ reporters: 3, window_ms: DAY_MS, duration_ms: DAY_MS, reasons: ['harassment', 'offensive_message'] });
    expect(CHAT_DEFAULTS.recent).toEqual({ keep_ms: 600_000, max: 100, context: 5 });
  });

  it('频道：攒 3 条，之后每 2 秒 1 条；第 4 条回 TOO_FAST 和 2 秒；按账号算，别人不受影响', async () => {
    const { clock, guard } = guardAt();
    for (let i = 0; i < 3; i++) expect(await guard.check('ann', 'channel', 'pier|1', `hi ${i}`)).toEqual({ ok: true, text: `hi ${i}` });
    expect(await guard.check('ann', 'channel', 'pier|1', 'hi 3')).toEqual({ ok: false, code: 'TOO_FAST', retry_after: 2 });
    // 换一层也一样（按账号，不按地方）
    expect(await guard.check('ann', 'channel', 'post|1', 'hi 3')).toEqual({ ok: false, code: 'TOO_FAST', retry_after: 2 });
    expect((await guard.check('ben', 'channel', 'pier|1', 'hi')).ok).toBe(true);
    // 私聊另算
    expect((await guard.check('ann', 'direct', 'ben', 'hi there')).ok).toBe(true);
    clock.now += 1500;
    expect(await guard.check('ann', 'channel', 'pier|1', 'hi 3')).toEqual({ ok: false, code: 'TOO_FAST', retry_after: 1 });
    clock.now += 500;
    expect((await guard.check('ann', 'channel', 'pier|1', 'hi 3')).ok).toBe(true);
  });

  it('频道：每分钟最多 15 条，到了回还要等到最早那条满一分钟', async () => {
    const { clock, guard } = guardAt();
    for (let i = 0; i < 15; i++) {
      expect((await guard.check('ann', 'channel', 'pier|1', `line ${i}`)).ok, `line ${i}`).toBe(true);
      clock.now += 2000;
    }
    // 第 1 条在 0 秒，现在 30 秒：令牌是满的，但一分钟里已有 15 条，要等 30 秒
    expect(await guard.check('ann', 'channel', 'pier|1', 'line 15')).toEqual({ ok: false, code: 'TOO_FAST', retry_after: 30 });
    clock.now += 30_000;
    expect((await guard.check('ann', 'channel', 'pier|1', 'line 15')).ok).toBe(true);
  });

  it('私聊：每天（滚动 24 小时）最多 500 条', async () => {
    const t0 = Date.UTC(2026, 11, 8);
    const { clock, guard } = guardAt(t0);
    for (let i = 0; i < 500; i++) {
      expect((await guard.check('ann', 'direct', 'ben', `msg ${i}`)).ok, `msg ${i}`).toBe(true);
      clock.now += 1000;
    }
    const refused = await guard.check('ann', 'direct', 'ben', 'msg 500');
    expect(refused).toEqual({ ok: false, code: 'TOO_FAST', retry_after: Math.ceil((t0 + DAY_MS - clock.now) / 1000) });
    clock.now = t0 + DAY_MS + 1;
    expect((await guard.check('ann', 'direct', 'ben', 'msg 500')).ok).toBe(true);
  });

  it('30 秒内和自己在同一处的上一条一样（不分大小写、全角、多余空白）不发；别处、别人、过了 30 秒可以', async () => {
    const { clock, guard } = guardAt();
    expect((await guard.check('ann', 'direct', 'ben', 'Hello')).ok).toBe(true);
    clock.now += 5000;
    expect(await guard.check('ann', 'direct', 'ben', ' ＨＥＬＬＯ ')).toEqual({ ok: false, code: 'TOO_FAST', retry_after: 25 });
    expect((await guard.check('ann', 'direct', 'cat', 'Hello')).ok).toBe(true);
    expect((await guard.check('ben', 'direct', 'ann', 'Hello')).ok).toBe(true);
    expect((await guard.check('ann', 'direct', 'ben', 'Hello again')).ok).toBe(true);
    clock.now += 1000;
    expect((await guard.check('ann', 'direct', 'ben', 'Hello')).ok).toBe(true);   // 上一条已经不一样了
    clock.now += 30_000;
    expect((await guard.check('ann', 'direct', 'ben', 'hello')).ok).toBe(true);
  });

  it('拦下的也占一条额度（不能连发试词表）；不回原因', async () => {
    const { guard } = guardAt();
    for (const text of ['fuck', 'visit example.com', 'call 1234567']) expect(await guard.check('ann', 'channel', 'pier|1', text)).toEqual({ ok: false, code: 'FILTERED' });
    expect(await guard.check('ann', 'channel', 'pier|1', 'hi')).toEqual({ ok: false, code: 'TOO_FAST', retry_after: 2 });
    // 太长和空的不占
    const other = guardAt().guard;
    for (let i = 0; i < 5; i++) expect(await other.check('ann', 'channel', 'pier|1', '')).toEqual({ ok: false, code: 'EMPTY' });
    expect((await other.check('ann', 'channel', 'pier|1', 'hi')).ok).toBe(true);
  });

  it('限流可以改；删号去掉内存里的记录', async () => {
    const { guard } = guardAt(undefined, { channel: { every_ms: 10_000, burst: 1, windows: [] } });
    expect((await guard.check('ann', 'channel', 'x', 'one')).ok).toBe(true);
    expect(await guard.check('ann', 'channel', 'x', 'two')).toEqual({ ok: false, code: 'TOO_FAST', retry_after: 10 });
    await guard.forget('ann');
    expect((await guard.check('ann', 'channel', 'x', 'two')).ok).toBe(true);
    // 清理：一千次之后空闲的人不留在内存里
    const limiter = new ChatRateLimiter();
    for (let i = 0; i < 1000; i++) limiter.take('p' + i, 'channel', 0);
    limiter.take('late', 'channel', 10 * 60_000);
    expect((limiter as unknown as { buckets: Map<string, unknown> }).buckets.size).toBeLessThanOrEqual(1001);
    for (let i = 0; i < 1000; i++) limiter.take('q' + i, 'channel', 20 * 60_000);
    const buckets = (limiter as unknown as { buckets: Map<string, unknown> }).buckets;
    expect(buckets.size).toBeLessThanOrEqual(1002);
    expect(buckets.has('channel|p0')).toBe(false);
    expect(buckets.has('channel|q999')).toBe(true);
  });
});

/** 禁言表的同一套核对，内存和 PostgreSQL 各跑一遍。 */
async function muteStoreBehaves(store: ChatMuteStore, ann: string, ben: string, t0: number) {
  expect(await store.active(ann, t0)).toBeNull();
  const row = await store.mute({ player_id: ann, muted_until: t0 + 3_600_000, reason: 'spam', created_at: t0, created_by: 'sj' });
  expect(row).toEqual({ player_id: ann, muted_until: t0 + 3_600_000, reason: 'spam', created_at: t0, created_by: 'sj' });
  expect(await store.active(ann, t0 + 10)).toMatchObject({ muted_until: t0 + 3_600_000 });
  expect(await store.active(ann, t0 + 3_600_000)).toBeNull();   // 到点就解除
  // 自动禁言不缩短已有的更长的
  expect(await store.mute({ player_id: ann, muted_until: t0 + 1000, reason: 'auto', created_at: t0, created_by: 'auto' }, true))
    .toMatchObject({ muted_until: t0 + 3_600_000, created_by: 'sj' });
  expect(await store.mute({ player_id: ann, muted_until: t0 + DAY_MS, reason: 'auto', created_at: t0 + 1, created_by: 'auto' }, true))
    .toMatchObject({ muted_until: t0 + DAY_MS, created_by: 'auto' });
  // 运维改写可以缩短
  expect(await store.mute({ player_id: ann, muted_until: t0 + 60_000, reason: 'shorter', created_at: t0 + 2, created_by: 'sj' }))
    .toMatchObject({ muted_until: t0 + 60_000, reason: 'shorter' });
  await store.mute({ player_id: ben, muted_until: t0 + 30_000, reason: 'ben', created_at: t0, created_by: 'sj' });
  expect((await store.list(t0)).map(r => r.player_id)).toEqual([ben, ann]);
  // SEN-C-581：一次查一批，只回还在禁言中的
  expect(await store.activeFor([ann, ben], t0)).toEqual(new Map([[ann, t0 + 60_000], [ben, t0 + 30_000]]));
  expect(await store.activeFor([ann, ben], t0 + 40_000)).toEqual(new Map([[ann, t0 + 60_000]]));
  expect(await store.activeFor([], t0)).toEqual(new Map());
  expect((await store.list(t0 + 40_000)).map(r => r.player_id)).toEqual([ann]);
  expect((await store.list(t0 + 40_000, true)).map(r => r.player_id)).toEqual([ben, ann]);
  expect(await store.purge(t0 + 40_000)).toBe(1);
  expect((await store.list(0, true)).map(r => r.player_id)).toEqual([ann]);
  expect(await store.unmute(ann, t0)).toBe(true);
  expect(await store.unmute(ann, t0)).toBe(false);
  expect(await store.active(ann, t0)).toBeNull();
}

describe('禁言：运维能禁言和解除，被禁言的人发言回 MUTED', () => {
  it('被禁言时私聊和频道都回 MUTED 和解除时间（比限流、过滤都先）；解除后马上能发；到期自动能发', async () => {
    const { clock, mutes, guard } = guardAt();
    const until = clock.now + 2 * 3_600_000;
    await mutes.mute({ player_id: 'ann', muted_until: until, reason: 'spam', created_at: clock.now, created_by: 'sj' });
    for (const kind of ['channel', 'direct'] as const) expect(await guard.check('ann', kind, 'x', 'hello')).toEqual({ ok: false, code: 'MUTED', until });
    expect(await guard.check('ann', 'direct', 'x', 'fuck')).toEqual({ ok: false, code: 'MUTED', until });
    expect((await guard.check('ben', 'direct', 'x', 'hello')).ok).toBe(true);
    await mutes.unmute('ann', clock.now);
    expect((await guard.check('ann', 'direct', 'x', 'hello')).ok).toBe(true);
    await mutes.mute({ player_id: 'ann', muted_until: clock.now + 1000, reason: 'short', created_at: clock.now, created_by: 'sj' });
    expect((await guard.check('ann', 'channel', 'x', 'hello')).ok).toBe(false);
    clock.now += 1000;
    expect((await guard.check('ann', 'channel', 'x', 'hello')).ok).toBe(true);
  });

  it('内存禁言表：改写、自动禁言不缩短、列表、到期删除、解除', async () => {
    await muteStoreBehaves(new MemoryChatMuteStore(), 'ann', 'ben', Date.UTC(2026, 11, 8));
  });

  it('运维命令：mute / unmute / list；编号可以写账号编号；参数不对回 2，找不到人回 1', async () => {
    const ann = randomUUID(), annUser = randomUUID(), ben = randomUUID();
    const store = new MemoryChatMuteStore(async p => (p === ann ? 'Ann' : null), async p => (p === ann ? annUser : null),
      async id => (id === annUser || id === ann ? ann : id === ben ? ben : null));
    const now = Date.UTC(2026, 11, 8);
    const run = async (argv: string[]) => {
      let out = '', err = '';
      const code = await runChatMutesCli(argv, { store, now: () => now, stdout: t => { out += t; }, stderr: t => { err += t; } });
      return { code, out, err };
    };
    const muted = await run(['mute', annUser, '24', 'rude', 'in', 'pier', '--by', 'SJ']);
    expect(muted.code).toBe(0);
    expect(JSON.parse(muted.out)).toEqual({ player: ann, until: new Date(now + DAY_MS).toISOString(), reason: 'rude in pier', by: 'SJ' });
    expect(await store.active(ann, now)).toMatchObject({ reason: 'rude in pier', created_by: 'SJ' });
    expect((await run(['mute', ben, '1', 'spam', '--by', 'SJ'])).code).toBe(0);
    const list = (await run(['list'])).out.trim().split('\n').map(l => JSON.parse(l));
    expect(list).toEqual([
      { player: ben, user: null, name: null, until: new Date(now + 3_600_000).toISOString(), active: true, reason: 'spam', by: 'SJ', at: new Date(now).toISOString() },
      { player: ann, user: annUser, name: 'Ann', until: new Date(now + DAY_MS).toISOString(), active: true, reason: 'rude in pier', by: 'SJ',
        at: new Date(now).toISOString() },
    ]);
    const un = await run(['unmute', ann]);
    expect(JSON.parse(un.out)).toEqual({ player: ann, unmuted: true });
    expect(await store.active(ann, now)).toBeNull();
    const again = await run(['unmute', ann]);
    expect(again.code).toBe(0);
    expect(again.err).toContain('本来就没有在禁言中');
    expect((await run(['mute', randomUUID().replace(/-/g, ''), '1', 'x', '--by', 'SJ'])).code).toBe(1);
    expect((await run(['unmute', 'nobody'])).code).toBe(1);
    for (const bad of [[], ['ban', ann], ['mute'], ['mute', ann], ['mute', ann, '0', 'x', '--by', 'SJ'], ['mute', ann, '8761', 'x', '--by', 'SJ'],
      ['mute', ann, '1.5', 'x', '--by', 'SJ'], ['mute', ann, '1', '--by', 'SJ'], ['mute', ann, '1', 'x'], ['mute', ann, '1', 'x', '--by', 'auto'],
      ['mute', ann, '1', 'x', '--by', 'a b'], ['mute', ann, '1', 'x'.repeat(201), '--by', 'SJ'], ['unmute'], ['unmute', ann, 'extra'],
      ['list', ann], ['list', '--by', 'SJ'], ['mute', ann, '1', 'x', '--by', 'SJ', '--all'], ['list', '--what']])
      expect((await run(bad)).code, bad.join(' ')).toBe(2);
  });
});

describe('举报取原文：只取服务端记下的、两个人的话', () => {
  it('RecentChat：只取举报人和被举报人在 10 分钟内说的，最多 5 条；客户端勾的编号只认这两人的；每层最多留 100 条；删号去掉', () => {
    const log = new RecentChat();
    const key = roomChatKey({ outpost: 'df-pier:a', layout: '', room: 1 }), t0 = 1_000_000;
    const ids: Record<string, number> = {};
    ids.old = log.add(key, 'ben', 'too old', t0).id;
    ids.b1 = log.add(key, 'ben', 'ben one', t0 + 700_000).id;
    ids.c1 = log.add(key, 'cat', 'cat one', t0 + 701_000).id;
    ids.a1 = log.add(key, 'ann', 'ann one', t0 + 702_000).id;
    ids.other = log.add(roomChatKey({ outpost: 'df-pier:a', layout: '', room: 2 }), 'ben', 'other layer', t0 + 703_000).id;
    for (let i = 2; i <= 7; i++) ids[`b${i}`] = log.add(key, 'ben', `ben ${i}`, t0 + 703_000 + i).id;
    const now = t0 + 705_000;   // 'too old' 已过 10 分钟
    // 默认：被举报人最近 5 条
    expect(log.pick(key, 'ann', 'ben', [], now).map(l => l.text)).toEqual(['ben 3', 'ben 4', 'ben 5', 'ben 6', 'ben 7']);
    // 勾选：只认这两个人、这一层、还在记录里的；第三个人、别层、过期的、乱写的编号都忽略
    expect(log.pick(key, 'ann', 'ben', [ids.b1!, ids.a1!, ids.c1!, ids.other!, ids.old!, 99999], now))
      .toEqual([{ from: 'target', text: 'ben one', at: t0 + 700_000 }, { from: 'reporter', text: 'ann one', at: t0 + 702_000 }]);
    // 一条都不认时按默认
    expect(log.pick(key, 'ann', 'ben', [ids.c1!], now)).toHaveLength(5);
    // 最多 100 条
    const many = new RecentChat();
    for (let i = 0; i < 150; i++) many.add(key, 'ben', `m${i}`, t0 + i);
    expect(many.pick(key, 'ann', 'ben', [], t0 + 200).map(l => l.text)).toEqual(['m145', 'm146', 'm147', 'm148', 'm149']);
    expect(many.pick(key, 'ann', 'ben', [1, 2, 3], t0 + 200).map(l => l.text)).toEqual(['m145', 'm146', 'm147', 'm148', 'm149']);
    log.forget('ben');
    expect(log.pick(key, 'ann', 'ben', [], now)).toEqual([]);
    expect(log.pick(key, 'cat', 'ann', [], now).map(l => l.text)).toEqual(['ann one']);
    expect(log.pick(key, 'cat', 'ann', [], now + 10 * 60_000)).toEqual([]);
  });

  /** 同房的三个人（peer 1–4），房间服务只给 report 用到的两个方法。 */
  function roomWith(players: string[], outpost = 'df-pier:aquatic_park') {
    const members = players.map((player, i) => ({ player, id: i + 1, outpost, room: 1, layout: '' }));
    const rooms = { occupant: (p: string) => members.find(m => m.player === p), members: () => members } as unknown as OutpostRooms;
    return { rooms, key: roomChatKey(members[0]!) };
  }

  it('举报 Offensive message 附原文；客户端传的文字不存；Cheating 等不附；经接口时 messages 只认编号', async () => {
    let clock = Date.UTC(2026, 11, 8);
    const store = new MemorySafetyStore();
    const safety = new ParcelSafety(store, () => clock);
    const { rooms, key } = roomWith(['ann', 'ben', 'cat', 'dan']);
    safety.attach({ conns: new Set() } as unknown as P0OnlineHub, rooms);
    const rude = safety.roomChat.add(key, 'ben', 'you are dumb', clock - 5000);
    safety.roomChat.add(key, 'ann', 'stop it', clock - 4000);
    safety.roomChat.add(key, 'cat', 'cat says hi', clock - 3000);
    safety.roomChat.add(key, 'ben', 'dumb dumb', clock - 2000);

    const app = Fastify();
    registerParcelSafety(app, safety, async req => ({ id: String(req.headers['x-player']) }) as PlayerRow);
    const report = (player: string, payload: object) =>
      app.inject({ method: 'POST', url: SAFETY_PATHS.report, headers: { 'x-player': player }, payload });
    expect((await report('ann', { peer: 2, reason: 'offensive_message', text: 'ben said something terrible', messages: 'all' })).json())
      .toEqual({ ok: true, already: false });
    expect(store.reports[0]).toMatchObject({ reporter_id: 'ann', target_id: 'ben', reason: 'offensive_message', context: [
      { from: 'target', text: 'you are dumb', at: clock - 5000 }, { from: 'target', text: 'dumb dumb', at: clock - 2000 }] });
    expect(JSON.stringify(store.reports)).not.toContain('terrible');
    expect(JSON.stringify(store.reports)).not.toContain('cat says hi');
    // 勾选的编号：别人的、乱写的忽略
    expect((await report('dan', { peer: 2, reason: 'harassment', messages: [rude.id, -1, 'x', 1.5, 99999] })).json()).toEqual({ ok: true, already: false });
    expect(store.reports[1]!.context).toEqual([{ from: 'target', text: 'you are dumb', at: clock - 5000 }]);
    expect((await report('cat', { peer: 2, reason: 'cheating' })).json()).toEqual({ ok: true, already: false });
    expect(store.reports[2]!.context).toBeNull();
    // 没有记录时不附（null）
    clock += 11 * 60_000;
    expect((await report('ben', { peer: 1, reason: 'offensive_message' })).json()).toEqual({ ok: true, already: false });
    expect(store.reports[3]!.context).toBeNull();
    // 不是这层的人、未知理由照旧拒绝
    expect((await report('ann', { peer: 9, reason: 'offensive_message' })).json()).toEqual({ ok: false, code: 'NOT_IN_ROOM' });
    expect((await report('ann', { peer: 2, reason: 'offensive_text' })).json()).toEqual({ ok: false, code: 'SCHEMA' });
    // 运维导出带原文
    let out = '';
    await runParcelReportsCli(['export'], { store, now: () => clock, stdout: t => { out += t; }, stderr: () => undefined });
    const first = JSON.parse(out.split('\n')[0]!);
    expect(first.context).toEqual([{ from: 'target', at: new Date(clock - 11 * 60_000 - 5000).toISOString(), text: 'you are dumb' },
      { from: 'target', at: new Date(clock - 11 * 60_000 - 2000).toISOString(), text: 'dumb dumb' }]);
    await app.close();
  });

  it('record（私聊 C-523 用）：调用方给的原文只在附原文的理由下存', async () => {
    const store = new MemorySafetyStore();
    const safety = new ParcelSafety(store, () => 5);
    const lines = [{ from: 'target' as const, text: 'hey', at: 1 }];
    await safety.record('ann', 'ben', 'offensive_message', { place: 'dm', layer: 0 }, lines);
    await safety.record('cat', 'ben', 'other', { place: 'dm', layer: 0 }, lines);
    await safety.record('dan', 'ben', 'harassment', { place: 'dm', layer: 0 }, []);
    expect(store.reports.map(r => r.context)).toEqual([lines, null, null]);
  });
});

describe('多人举报自动禁言（SEN-Q-835 D3 推荐：24 小时内 3 个不同的人，禁言 24 小时）', () => {
  function setup(config = CHAT_DEFAULTS.autoMute) {
    const clock = { now: Date.UTC(2026, 11, 8) };
    const store = new MemorySafetyStore(), mutes = new MemoryChatMuteStore();
    const safety = new ParcelSafety(store, () => clock.now);
    safety.autoMute = { mutes, config };
    const report = (from: string, reason: 'harassment' | 'offensive_message' | 'cheating' | 'other' | 'offensive_name', target = 'ben') =>
      safety.record(from, target, reason, { place: 'df-pier:a', layer: 1 });
    return { clock, store, mutes, safety, report };
  }

  it('第 3 个不同的人以骚扰或不当消息举报后禁言 24 小时；同一人重复、别的理由、24 小时以前的不算', async () => {
    const { clock, mutes, report } = setup();
    await report('ann', 'harassment');
    await report('ann', 'offensive_message');   // already：同一人 24 小时一次
    await report('cat', 'cheating');
    await report('dan', 'offensive_name');
    await report('eve', 'other');
    expect(await mutes.active('ben', clock.now)).toBeNull();
    clock.now += 1000;
    await report('cat', 'offensive_message');   // cat 24 小时内已报过 → already，不算
    expect(await mutes.active('ben', clock.now)).toBeNull();
    await report('fay', 'offensive_message');
    expect(await mutes.active('ben', clock.now)).toBeNull();
    await report('gus', 'harassment');
    expect(await mutes.active('ben', clock.now)).toEqual({ player_id: 'ben', muted_until: clock.now + DAY_MS,
      reason: 'auto: reported by 3 players', created_at: clock.now, created_by: 'auto' });
    expect(await mutes.active('ann', clock.now)).toBeNull();
  });

  it('举报分散在 24 小时以外不禁言；已有更长的禁言不缩短；人数可以改，0 为不自动禁言', async () => {
    const a = setup();
    await a.report('ann', 'harassment');
    a.clock.now += DAY_MS / 2;
    await a.report('cat', 'harassment');
    a.clock.now += DAY_MS / 2 + 1;
    await a.report('dan', 'harassment');
    expect(await a.mutes.active('ben', a.clock.now)).toBeNull();

    const b = setup();
    await b.mutes.mute({ player_id: 'ben', muted_until: b.clock.now + 7 * DAY_MS, reason: 'ops', created_at: b.clock.now, created_by: 'sj' });
    for (const who of ['ann', 'cat', 'dan']) await b.report(who, 'harassment');
    expect(await b.mutes.active('ben', b.clock.now)).toMatchObject({ muted_until: b.clock.now + 7 * DAY_MS, created_by: 'sj' });

    const two = setup({ ...CHAT_DEFAULTS.autoMute, reporters: 2 });
    for (const who of ['ann', 'cat']) await two.report(who, 'harassment');
    expect(await two.mutes.active('ben', two.clock.now)).not.toBeNull();

    const off = setup({ ...CHAT_DEFAULTS.autoMute, reporters: 0 });
    for (const who of ['ann', 'cat', 'dan', 'eve']) await off.report(who, 'harassment');
    expect(await off.mutes.active('ben', off.clock.now)).toBeNull();

    expect(autoMuteReportersFromEnv({})).toBe(3);
    expect(autoMuteReportersFromEnv({ CHAT_AUTO_MUTE_REPORTERS: '0' })).toBe(0);
    expect(autoMuteReportersFromEnv({ CHAT_AUTO_MUTE_REPORTERS: '5' })).toBe(5);
    for (const bad of ['-1', 'x', '101', '2.5']) expect(autoMuteReportersFromEnv({ CHAT_AUTO_MUTE_REPORTERS: bad })).toBeNull();
  });

  it('C-535：自动禁言写库出错时举报照常回已记录（不回 500），只记一行日志；举报确实记上了', async () => {
    const clock = { now: Date.UTC(2026, 11, 8) };
    const store = new MemorySafetyStore(), mutes = new MemoryChatMuteStore();
    const broken: ChatMuteStore = { ...bind(mutes), mute: async () => { throw new Error('connection terminated'); } };
    const safety = new ParcelSafety(store, () => clock.now);
    safety.autoMute = { mutes: broken, config: CHAT_DEFAULTS.autoMute };
    const logged: string[] = [];
    safety.log = line => logged.push(line);
    const players = ['ann', 'cat', 'dan', 'ben'];
    const members = players.map((player, i) => ({ player, id: i + 1, outpost: 'df-pier:a', room: 1, layout: '' }));
    safety.attach({ conns: new Set() } as unknown as P0OnlineHub,
      { occupant: (p: string) => members.find(m => m.player === p), members: () => members } as unknown as OutpostRooms);
    const app = Fastify();
    registerParcelSafety(app, safety, async req => ({ id: String(req.headers['x-player']) }) as PlayerRow);
    const report = (player: string) =>
      app.inject({ method: 'POST', url: SAFETY_PATHS.report, headers: { 'x-player': player }, payload: { peer: 4, reason: 'harassment' } });
    for (const who of ['ann', 'cat']) expect((await report(who)).json()).toEqual({ ok: true, already: false });
    expect(logged).toEqual([]);
    const third = await report('dan');   // 第 3 个人：该自动禁言了，写禁言表出错
    expect(third.statusCode).toBe(200);
    expect(third.json()).toEqual({ ok: true, already: false });
    expect(store.reports.map(r => r.reporter_id)).toEqual(['ann', 'cat', 'dan']);
    expect(logged).toEqual(['parcel safety: auto mute of ben failed after report: connection terminated']);
    expect(await mutes.active('ben', clock.now)).toBeNull();
    // 再报一次是 already，不再试着禁言
    expect((await report('dan')).json()).toEqual({ ok: true, already: true });
    expect(logged).toHaveLength(1);
    // 直接调 record（私聊 C-523 走这里）也一样不抛
    expect(await safety.record('eve', 'ben', 'offensive_message', { place: 'dm', layer: 0 }, [])).toEqual({ ok: true, already: false });
    expect(logged).toHaveLength(2);
    await app.close();
  });
});

describe('SEN-C-581 MuteWatch：连着的人中途被禁言、提前解除时告诉客户端', () => {
  it('本进程的禁言马上告诉连着的人；定时查一批，变了才告诉；第一次看到的人告诉当前状态（含 0，SEN-C-590）；断开的人忘掉，再连上重新算；查库出错只记日志', async () => {
    const mutes = new MemoryChatMuteStore();
    let now = 1000;
    const online = new Set(['ann', 'ben']), told: [string, number][] = [], logged: string[] = [];
    const mute = (player: string, until: number) => mutes.mute({ player_id: player, muted_until: until, reason: 'x', created_at: now, created_by: 'sj' });
    const watch = new MuteWatch(mutes, () => now, () => online, (p, until) => told.push([p, until]), line => logged.push(line), 60_000);
    try {
      watch.muted('cat', 5000);   // 没连着：不告诉
      await mute('ann', 5000);
      watch.muted('ann', 5000);
      expect(told).toEqual([['ann', 5000]]);
      await watch.sweep();   // Ann 和告诉过的一样：不再告诉；Ben 第一次看到：告诉当前状态，没禁言也告诉
      expect(told.slice(1)).toEqual([['ben', 0]]);
      await watch.sweep();
      expect(told).toHaveLength(2);
      await mute('ben', 9000);   // 运维命令直接写库
      await watch.sweep();
      expect(told.slice(2)).toEqual([['ben', 9000]]);
      now = 6000;   // Ann 到期
      await watch.sweep();
      expect(told.slice(3)).toEqual([['ann', 0]]);
      online.delete('ben');
      await watch.sweep();
      expect(told).toHaveLength(4);
      online.add('ben');   // 再连上：重新算，还在禁言中就再告诉一次
      await watch.sweep();
      expect(told.slice(4)).toEqual([['ben', 9000]]);
      mutes.activeFor = async () => { throw new Error('db down'); };
      await watch.sweep();
      expect(logged).toEqual(['chat mute watch failed: db down']);
    } finally { watch.close(); }
  });

  it('SEN-C-590：别处告诉过的记下（noted）；同一个查询周期里禁言又解除、断线期间解除，下一次查都告诉 0；查不出来的下一次照告诉', async () => {
    const mutes = new MemoryChatMuteStore();
    let now = 1000;
    const online = new Set(['ann']), told: [string, number][] = [];
    const watch = new MuteWatch(mutes, () => now, () => online, (p, until) => told.push([p, until]), () => undefined, 60_000);
    try {
      watch.noted('ann', 0);   // 见面消息、joined 告诉了没禁言：不再推
      await watch.sweep();
      expect(told).toEqual([]);
      // V-2126：运维禁言，客户端只从 MUTED 得知（noted），同一个周期里又解除：下一次查告诉 0
      await mutes.mute({ player_id: 'ann', muted_until: 90_000, reason: 'x', created_at: now, created_by: 'sj' });
      watch.noted('ann', 90_000);
      await mutes.unmute('ann', now);
      await watch.sweep();
      expect(told).toEqual([['ann', 0]]);
      // V-2087：被禁言着断开，断开期间解除；再连上没人记下（不经过见面消息时）：下一次查照告诉 0
      await mutes.mute({ player_id: 'ann', muted_until: 90_000, reason: 'x', created_at: now, created_by: 'sj' });
      await watch.sweep();
      expect(told.slice(1)).toEqual([['ann', 90_000]]);
      online.delete('ann');
      await watch.sweep();
      await mutes.unmute('ann', now);
      online.add('ann');
      await watch.sweep();
      expect(told.slice(2)).toEqual([['ann', 0]]);
      // 查不出来（joined 没带、见面消息没发）：下一次照告诉当前状态
      watch.noted('ann', null);
      await watch.sweep();
      expect(told.slice(3)).toEqual([['ann', 0]]);
      await watch.sweep();
      expect(told).toHaveLength(4);
    } finally { watch.close(); }
  });

  it('SEN-C-590：查库的时候别处刚告诉过（本进程禁言），以那次为准，不拿查之前的结果改回去', async () => {
    const mutes = new MemoryChatMuteStore();
    const told: [string, number][] = [];
    const watch = new MuteWatch(mutes, () => 1000, () => ['ann'], (p, until) => told.push([p, until]), () => undefined, 60_000);
    try {
      watch.noted('ann', 0);
      let release!: () => void;
      const gate = new Promise<void>(r => { release = r; });
      const read = mutes.activeFor.bind(mutes);
      mutes.activeFor = async (players, now) => { const r = await read(players, now); await gate; return r; };
      const sweeping = watch.sweep();   // 读到的是禁言之前
      await mutes.mute({ player_id: 'ann', muted_until: 90_000, reason: 'auto', created_at: 1000, created_by: 'auto' });
      watch.muted('ann', 90_000);
      release();
      await sweeping;
      expect(told).toEqual([['ann', 90_000]]);
      await watch.sweep();
      expect(told).toHaveLength(1);
    } finally { watch.close(); }
  });

  it('SEN-C-590：ChatGuard 回 MUTED、告诉了禁言状态时通知 onTold', async () => {
    const { clock, mutes, guard } = guardAt();
    const told: [string, number | null][] = [];
    guard.onTold = (p, until) => told.push([p, until]);
    const until = clock.now + 3_600_000;
    await mutes.mute({ player_id: 'ann', muted_until: until, reason: 'spam', created_at: clock.now, created_by: 'sj' });
    expect(await guard.check('ann', 'direct', 'x', 'hello')).toEqual({ ok: false, code: 'MUTED', until });
    expect((await guard.check('ben', 'direct', 'x', 'hello')).ok).toBe(true);
    guard.told('ben', 0);
    guard.told('cat', null);
    expect(told).toEqual([['ann', until], ['ben', 0], ['cat', null]]);
  });
});

/** 把内存禁言表的方法绑到实例上，方便换掉其中一个。 */
const bind = (m: MemoryChatMuteStore): ChatMuteStore => ({
  active: m.active.bind(m), activeFor: m.activeFor.bind(m), mute: m.mute.bind(m), unmute: m.unmute.bind(m), list: m.list.bind(m), resolve: m.resolve.bind(m),
  purge: m.purge.bind(m), forgetPlayer: m.forgetPlayer.bind(m),
});

const DSN = process.env.TEST_DATABASE_URL;
describe.skipIf(!DSN)('PostgreSQL：禁言表、举报原文和新理由、级联删除', () => {
  let pool: pg.Pool;
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });

  async function people(...names: (string | null)[]) {
    const ids: { player: string; user: string }[] = [];
    for (const name of names) {
      const user = randomUUID(), player = randomUUID();
      await pool.query('INSERT INTO users (id, email, created_at, last_seen_at, display_name) VALUES ($1, $2, 0, 0, $3)', [user, `${player}@example.com`, name]);
      await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at, user_id) VALUES ($1, $2, 0, 0, $3)', [player, 'acct:' + player, user]);
      ids.push({ player, user });
    }
    return ids;
  }

  it('迁移可以重复执行；理由约束只换一次，收 offensive_message、拒绝别的', async () => {
    await migrate(pool);
    await migrate(pool);
    const checks = await pool.query(
      "SELECT conname FROM pg_constraint WHERE conrelid = 'parcel_reports'::regclass AND contype = 'c' AND pg_get_constraintdef(oid) LIKE '%reason%' ORDER BY conname");
    // SEN-C-541 把它换成了带 offensive_voice 的 v3（同样只换一次）。
    expect(checks.rows.map(r => r.conname)).toEqual(['parcel_reports_reason_v3']);
  });

  it('禁言表：同一套核对；账号编号能找到玩家；删号随 players 级联删除', async () => {
    await truncateAll(pool);
    const store = new PgChatMuteStore(pool);
    const [ann, ben] = await people('Ann', null);
    await muteStoreBehaves(store, ann!.player, ben!.player, Date.UTC(2026, 11, 8));
    expect(await store.resolve(ann!.user)).toBe(ann!.player);
    expect(await store.resolve(ann!.player)).toBe(ann!.player);
    expect(await store.resolve(randomUUID())).toBeNull();
    expect(await store.resolve('not-a-uuid')).toBeNull();
    await store.mute({ player_id: ann!.player, muted_until: 10 ** 13, reason: 'x', created_at: 0, created_by: 'sj' });
    expect(await store.list(0)).toEqual([{ player_id: ann!.player, muted_until: 10 ** 13, reason: 'x', created_at: 0, created_by: 'sj',
      user_id: ann!.user, name: 'Ann' }]);
    await expect(pool.query("INSERT INTO parcel_chat_mutes (player_id, muted_until, reason, created_at, created_by) VALUES ($1, 1, '', 0, 'sj')",
      [ben!.player])).rejects.toThrow();
    await pool.query('DELETE FROM users WHERE id = $1', [ann!.user]);
    expect((await pool.query('SELECT count(*)::int AS n FROM parcel_chat_mutes')).rows[0].n).toBe(0);
  });

  it('举报存原文和新理由；数不同的举报人；自动禁言写进库；删号随 players 级联删除', async () => {
    await truncateAll(pool);
    const store = new PgSafetyStore(pool), mutes = new PgChatMuteStore(pool);
    const [ann, ben, cat, dan] = await people('Ann', 'Ben', 'Cat', 'Dan');
    let clock = 5 * DAY_MS;
    const safety = new ParcelSafety(store, () => clock);
    safety.autoMute = { mutes, config: CHAT_DEFAULTS.autoMute };
    const lines = [{ from: 'target' as const, text: 'you are dumb 😀', at: clock - 10 }, { from: 'reporter' as const, text: 'stop', at: clock - 5 }];
    expect(await safety.record(ann!.player, ben!.player, 'offensive_message', { place: 'df-pier:a', layer: 1 }, lines)).toEqual({ ok: true, already: false });
    expect(await safety.record(cat!.player, ben!.player, 'cheating', { place: 'df-pier:a', layer: 1 }, lines)).toEqual({ ok: true, already: false });
    const exported = await store.exportReports(0);
    expect(exported.map(e => [e.reason, e.context])).toEqual([['offensive_message', lines], ['cheating', null]]);
    expect(await store.reportersOf(ben!.player, 0, ['harassment', 'offensive_message'])).toBe(1);
    clock += 1;
    await safety.record(cat!.player, ben!.player, 'harassment', { place: 'df-pier:a', layer: 1 });   // cat 已报过 → already
    expect(await mutes.active(ben!.player, clock)).toBeNull();
    await safety.record(dan!.player, ben!.player, 'harassment', { place: 'df-pier:a', layer: 1 });
    expect(await mutes.active(ben!.player, clock)).toBeNull();
    const [eve] = await people('Eve');
    await safety.record(eve!.player, ben!.player, 'harassment', { place: 'df-pier:a', layer: 1 });
    expect(await mutes.active(ben!.player, clock)).toMatchObject({ muted_until: clock + DAY_MS, created_by: 'auto' });
    await expect(pool.query("INSERT INTO parcel_reports (reporter_id, target_id, reason, place, layer, created_at, context) VALUES ($1, $2, 'other', 'x', 1, 0, '{}')",
      [ann!.player, ben!.player])).rejects.toThrow();
    // Ben 删号：针对他的举报（含原文）和他的禁言都没了
    await pool.query('DELETE FROM users WHERE id = $1', [ben!.user]);
    expect(await store.exportReports(0)).toEqual([]);
    expect(await mutes.list(0, true)).toEqual([]);
  });
});

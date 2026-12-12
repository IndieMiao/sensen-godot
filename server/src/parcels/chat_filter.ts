/**
 * 聊天内容过滤（C-521；方案 docs/plans/C-514.md 第 2.4 节）：私聊（C-523）和房间频道（C-529）发言前都过一遍。
 *
 * - 先整理：换行和控制字符换成空格、去掉零宽和方向控制字符、连续空白并成一个、去掉首尾空白。
 *   整理后 1–max_chars 个字（按码点数），UTF-8 不超过 max_bytes 字节；发出去的就是整理后的文字。
 *   整理不做 NFKC：玩家打的全角标点、全角字符原样发出去（SEN-C-732：以前整句 NFKC，“，：！？”变成了 “, : ! ?”）。
 * - 比对用另一个样子（chatProbe）：整理后的文字再做 NFKC（全角字母数字、圈号数字、全角点号变半角）并再整理一遍，
 *   词表、联系方式和重复判断都按它比，所以拦截结果和以前整句 NFKC 时一样。
 * - 词表：和昵称词表同一格式、同一套折叠和比对（accounts/name_filter.ts：大小写、重音、同形字母、数字替写、拆开拼写、
 *   字母重复；只有整个是数字的词不按替写读，455 不算 ass），另配一份文件，默认 server/data/chat_blocklist.txt，环境变量 CHAT_BLOCKLIST_FILE 可换；启动时读一次。
 *   中文这类不用空格的文字整句算一个词，只能按“包含”拦，`=` 开头的整词规则对它不起作用。
 * - 联系方式（contacts，可关）：链接（http://、www.、常见域名后缀，含 “dot com”“[.]com” 这类写法；me、shop 这类和英文词同形的后缀
 *   只在后面跟 / 或在句末时算，见 WORD_TLDS）、邮箱（含 (at)）、
 *   连续 digit_run 位以上的数字（中间夹空格、横线、点、括号也算；全角、圈号、中文数字一样算），防诈骗和把人拉到游戏外面。
 * - 命中就整句不发（FILTERED），不打星号。拦下的原因（reason）只给服务端日志和测试，不发给客户端，免得有人照着试。
 * 词表拦不住所有说法：举报（带原文）和禁言是兜底。
 */
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { parseNameBlocklist, type NameBlocklist } from '../accounts/name_filter.js';

export const DEFAULT_CHAT_BLOCKLIST = fileURLToPath(new URL('../../data/chat_blocklist.txt', import.meta.url));

export interface ChatFilterConfig {
  /** 每条最多几个字（码点）。 */
  max_chars: number;
  /** 每条 UTF-8 最多几个字节（房间服务单条消息上限 1 KB，留出外层 JSON 的余量）。 */
  max_bytes: number;
  /** 拦链接、邮箱、长串数字；false 只按词表拦。 */
  contacts: boolean;
  /** 连续这么多位数字算长串（电话、别的社交账号）；0 不按数字拦。 */
  digit_run: number;
}
export const CHAT_FILTER_DEFAULTS: ChatFilterConfig = { max_chars: 200, max_bytes: 800, contacts: true, digit_run: 7 };

export type ChatFilterReason = 'word' | 'link' | 'email' | 'digits';
export type ChatShape = { ok: true; text: string } | { ok: false; code: 'EMPTY' | 'TOO_LONG' };
export type ChatCheck = ChatShape | { ok: false; code: 'FILTERED'; reason: ChatFilterReason };

// 换行、制表这类控制字符当空格；零宽、方向控制这类格式字符直接去掉（ZWJ U+200D 留着，emoji 组合要用，比对时再去掉）。
const CONTROL = /[\p{Cc}\u2028\u2029]/gu;
const FORMAT = /\p{Cf}/gu;
const ZWJ = /\u200D/g;

/** 发出去的文字：整理后的样子（见文件头）；不做 NFKC，全角标点和全角字符原样保留。 */
export function tidyChat(raw: string): string {
  return raw.replace(CONTROL, ' ').replace(FORMAT, c => (c === '\u200D' ? c : '')).replace(/\s+/gu, ' ').trim();
}

/** 比对用的样子：NFKC 后再整理（NFKC 会把全角空格这类变成普通空白，再并一次）。只拿来查，不发出去。 */
export function chatProbe(text: string): string {
  return tidyChat(tidyChat(text).normalize('NFKC'));
}

// 中文数字（含大写）当阿拉伯数字数；全角、圈号数字 NFKC 已经变成 0–9。
const CJK_DIGITS: Record<string, string> = {
  〇: '0', 零: '0', 一: '1', 二: '2', 三: '3', 四: '4', 五: '5', 六: '6', 七: '7', 八: '8', 九: '9',
  壹: '1', 贰: '2', 叁: '3', 肆: '4', 伍: '5', 陆: '6', 柒: '7', 捌: '8', 玖: '9', 两: '2', 幺: '1',
};
// 数字之间夹着这些也算连着（138-0013-8000、(555) 123 4567、1 3 8 0 0）。逗号不算：1,000,000 是金币数。
const DIGIT_GAP = String.raw`[\s\-_.·・/\\()\[\]+~*#|]*`;
const digitRun = (n: number) => new RegExp(String.raw`\d(?:${DIGIT_GAP}\d){${n - 1},}`, 'u');

// 域名后缀：常见的通用后缀和国家后缀。去掉了和英文短词同形、打字时容易连着句点写出来的（so、to、in、it、is、at、am、us、do、be、no、my）。
const TLDS = ['com', 'net', 'org', 'io', 'co', 'xyz', 'cn', 'ru', 'tk', 'ly', 'biz', 'cc', 'tv',
  'icu', 'uk', 'de', 'jp', 'kr', 'dev', 'gl', 'gd', 'ws', 'fm', 'su', 'hk', 'tw'];
// 和常用英文词同形的后缀（C-535：“hello.me too” 这类句点后不加空格的普通英文不算链接）：只有后面跟着 / 或 :端口、
// 或者在整句末尾（后面只剩空白和标点）时才算；用 [.] (dot) 这类括起来的点写的照样算。
const WORD_TLDS = ['me', 'gg', 'app', 'top', 'link', 'info', 'club', 'site', 'online', 'shop', 'vip', 'live', 'ai'];
// 点的写法：. 。 ｡（NFKC 后是 . 和 。）、两边都有空格的 .、[.] (.) {.}、(dot) [dot]、两边有空格的 dot、点。
// 只有一边有空格的句点不算（Hello. Me too）。
const BRACKET_DOT = String.raw`\s*[\[({]\s*(?:\.|dot)\s*[\])}]\s*`;
const DOT = String.raw`(?:\.|。|\s+\.\s+|${BRACKET_DOT}|\s+dot\s+|\s*点\s*)`;
const HOST = String.raw`[a-z0-9](?:[a-z0-9-]{0,62})`;
const URL_TAIL = String.raw`(?=\/|:\d|[\s.,!?。，！？~)]*$)`;
// 点加域名后缀：普通后缀哪里都算；和英文词同形的后缀要么跟 / 或在句末，要么用括起来的点写。
const DOMAIN_END = String.raw`(?:${DOT}(?:${TLDS.join('|')})(?![a-z0-9])|${DOT}(?:${WORD_TLDS.join('|')})(?![a-z0-9])${URL_TAIL}`
  + String.raw`|${BRACKET_DOT}(?:${WORD_TLDS.join('|')})(?![a-z0-9]))`;
const LINK = [
  /(?:https?|ftp)\s*:\s*\/\//u,
  /(?:^|[^a-z0-9])www\s*(?:\.|。|[\[({]\s*\.\s*[\])}])/u,
  new RegExp(HOST + DOMAIN_END, 'u'),
  // Telegram、WhatsApp 的短链接，后面跟什么都算
  new RegExp(String.raw`(?:^|[^a-z0-9])(?:t|wa)${DOT}me(?![a-z0-9])`, 'u'),
];
// 邮箱：@ 和 (at) [at] 后面接任何两个字母以上的后缀都算；
// 写成单词 at 的（me at example dot com）后缀要像链接一样认得出，免得 “look at this.so cool” 被当成邮箱。
const AT = String.raw`(?:@|\s*[\[({]\s*at\s*[\])}]\s*)`;
const EMAIL = [
  new RegExp(String.raw`[a-z0-9._%+-]+\s*${AT}\s*[a-z0-9-]+(?:${DOT}[a-z0-9-]+)*${DOT}[a-z]{2,}(?![a-z])`, 'u'),
  new RegExp(String.raw`[a-z0-9._%+-]+\s+at\s+(?:${HOST}${DOT})*${HOST}${DOMAIN_END}`, 'u'),
];

/** 这句话里有没有联系方式；有就回是哪一类。 */
export function contactIn(text: string, digitRunLength = CHAT_FILTER_DEFAULTS.digit_run): Exclude<ChatFilterReason, 'word'> | null {
  const lower = chatProbe(text).replace(ZWJ, '').toLowerCase();
  if (EMAIL.some(re => re.test(lower))) return 'email';
  if (LINK.some(re => re.test(lower))) return 'link';
  if (digitRunLength > 0) {
    const digits = [...lower.normalize('NFD').replace(/\p{M}/gu, '')].map(c => CJK_DIGITS[c] ?? c).join('');
    if (digitRun(digitRunLength).test(digits)) return 'digits';
  }
  return null;
}

export class ChatFilter {
  readonly config: ChatFilterConfig;
  constructor(readonly blocklist: NameBlocklist, config: Partial<ChatFilterConfig> = {}) {
    this.config = { ...CHAT_FILTER_DEFAULTS, ...config };
  }

  /** 整理并核对长短：不是文字或整理后是空的回 EMPTY，超长回 TOO_LONG。 */
  shape(raw: unknown): ChatShape {
    if (typeof raw !== 'string') return { ok: false, code: 'EMPTY' };
    // 先按原文粗挡一道：几十 KB 的文字不用整理就知道太长
    if (raw.length > this.config.max_bytes * 4) return { ok: false, code: 'TOO_LONG' };
    const text = tidyChat(raw);
    if (!text) return { ok: false, code: 'EMPTY' };
    if ([...text].length > this.config.max_chars || Buffer.byteLength(text, 'utf8') > this.config.max_bytes) return { ok: false, code: 'TOO_LONG' };
    return { ok: true, text };
  }

  /** 整理过的文字要不要拦：按比对用的样子（chatProbe）查词表和联系方式，命中回原因，不拦回 null。 */
  screen(text: string): ChatFilterReason | null {
    if (this.blocklist.blocks(chatProbe(text).replace(ZWJ, ''))) return 'word';
    return this.config.contacts ? contactIn(text, this.config.digit_run) : null;
  }

  check(raw: unknown): ChatCheck {
    const shaped = this.shape(raw);
    if (!shaped.ok) return shaped;
    const reason = this.screen(shaped.text);
    return reason ? { ok: false, code: 'FILTERED', reason } : shaped;
  }
}

/** 读不到文件或有空词时抛错，由进程入口拒绝启动，免得词表悄悄失效。 */
export function loadChatBlocklist(file = DEFAULT_CHAT_BLOCKLIST): NameBlocklist {
  return parseNameBlocklist(readFileSync(file, 'utf8'), { label: 'chat blocklist', keepNumbers: true });
}

let defaultList: NameBlocklist | undefined;
/** 没有另外配置时用仓库自带的聊天词表。 */
export const defaultChatBlocklist = (): NameBlocklist => (defaultList ??= loadChatBlocklist());

/** CHAT_BLOCK_CONTACTS：不设或 1 为拦联系方式，0 为不拦；其它值返回 null，进程拒绝启动。 */
export function chatContactsFromEnv(env: Record<string, string | undefined>): boolean | null {
  const raw = env.CHAT_BLOCK_CONTACTS ?? '';
  return raw === '' || raw === '1' ? true : raw === '0' ? false : null;
}

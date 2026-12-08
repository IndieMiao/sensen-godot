/**
 * 昵称词表过滤（C-332，方案见 docs/plans/C-305.md 4.3）：取名和改名时拦住明显不良的昵称。
 *
 * 词表是纯文本文件，默认 server/data/name_blocklist.txt，环境变量 NAME_BLOCKLIST_FILE 可换成别的文件；
 * 服务启动时读一次，改了要重启。每行一个词，# 开头是注释：
 * - 普通行：昵称里的某个词含有它就拦（适合不会出现在正常单词里的词）。
 * - `=` 开头：只在单独成词时拦，免得 Scunthorpe、Cassandra、Dickens 这类正常名字被误伤。
 * - 中间有空格的是词组（kill yourself）：昵称里这几个词连着出现，或者连写成一个词（KillYourself）就拦。
 *
 * 比对前两边都做同样的折叠：小写、去掉重音符号、把常见的西里尔或希腊同形字母换成拉丁字母，再按空格和标点拆成词；
 * 逐字母拼开的一段（f u c k、a.s.s）连起来算一个词。两个正常词不拼在一起比，免得 Chris Lutz 跨词凑出词表里的词。
 * 数字和 $ ! | 再按常见替写（0→o、1→i 或 l、3→e、4→a、5→s……）各试一遍；同一字母连写多次也算（fuuuck）。
 * 只管新取的名字，不改已有玩家的昵称。
 */
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const DEFAULT_NAME_BLOCKLIST = fileURLToPath(new URL('../../data/name_blocklist.txt', import.meta.url));

export interface NameBlocklist {
  /** 词表里的词数。 */
  readonly size: number;
  blocks(name: string): boolean;
}

// Lowercase look-alikes from Cyrillic and Greek that spell Latin words.
const CONFUSABLES: Record<string, string> = {
  а: 'a', в: 'b', е: 'e', ё: 'e', к: 'k', м: 'm', н: 'h', о: 'o', р: 'p', с: 'c', т: 't', у: 'y', х: 'x',
  і: 'i', ј: 'j', ѕ: 's', α: 'a', β: 'b', ε: 'e', ι: 'i', κ: 'k', ν: 'v', ο: 'o', ρ: 'p', τ: 't', υ: 'u', χ: 'x',
};
const LEET: Record<string, string> = { '0': 'o', '3': 'e', '4': 'a', '5': 's', '7': 't', '8': 'b', '9': 'g', $: 's', '+': 't', '€': 'e' };
// 1, ! and | read as either i or l, so both spellings are tried.
const LEET_I: Record<string, string> = { ...LEET, '1': 'i', '!': 'i', '|': 'i' };
const LEET_L: Record<string, string> = { ...LEET, '1': 'l', '!': 'i', '|': 'l' };
const SEPARATOR = /[^\p{L}\p{N}]+/u;

const fold = (text: string, swap: Record<string, string> | null): string => {
  const base = text.normalize('NFKC').toLowerCase().normalize('NFD').replace(/\p{M}/gu, '');
  return [...base].map(c => CONFUSABLES[c] ?? swap?.[c] ?? c).join('');
};

// 整个词都是数字（455、2026）：keepNumbers 时替写的两遍把它换成这个占位词，不读成字母（455 不是 ass）；
// 它是两个字母，不和前后的单个字母连成一个词，也不会和词表里的词对上。不替写的那一遍照常按数字比（=1488）。
const NUMBER_WORD = /(?<![\p{L}\p{N}])\p{N}+(?![\p{L}\p{N}])/gu;
const NUMBER_STAND_IN = 'ǂǂ';

/** 一个名字折叠后拆出的词，按原来的顺序；数字替写的每种读法各一组。 */
function spellings(name: string, keepNumbers = false): string[][] {
  return [null, LEET_I, LEET_L].map(swap => {
    const out: string[] = [];
    let letters = '';
    const text = swap && keepNumbers ? name.replace(NUMBER_WORD, NUMBER_STAND_IN) : name;
    for (const word of [...fold(text, swap).split(SEPARATOR), '']) {
      if ([...word].length === 1) { letters += word; continue; }
      if (letters) out.push(letters);
      letters = '';
      if (word) out.push(word);
    }
    return out;
  });
}

// Each letter may repeat: "fuck" also matches "fuuuck". Entries are letters and digits only after folding.
const pattern = (entry: string) => [...entry].map(c => `${c}+`).join('');

/**
 * 聊天词表（C-521）用同一格式、同一套比对：label 只用在报错里；keepNumbers 让整个是数字的词不按替写读成字母
 * （聊天里常写数字，455、5318 不该被当成词表词；昵称照旧替写）。
 */
export function parseNameBlocklist(text: string, options: { label?: string; keepNumbers?: boolean } = {}): NameBlocklist {
  const label = options.label ?? 'name blocklist';
  const anywhere: string[] = [];
  const whole: string[] = [];
  const phrases: string[] = [];
  let size = 0;
  text.split(/\r?\n/).forEach((raw, index) => {
    const line = raw.trim();
    if (!line || line.startsWith('#')) return;
    const exact = line.startsWith('=');
    const parts = fold(exact ? line.slice(1) : line, null).split(SEPARATOR).filter(Boolean);
    if (!parts.length) throw new Error(`${label} line ${index + 1}: no letters or digits in "${line}"`);
    size++;
    (exact ? whole : anywhere).push(pattern(parts.join('')));
    if (parts.length > 1) phrases.push(parts.map(pattern).join(' '));
  });
  const inside = anywhere.length ? new RegExp(anywhere.join('|'), 'u') : null;
  const alone = whole.length ? new RegExp(`^(?:${whole.join('|')})$`, 'u') : null;
  const together = phrases.length ? new RegExp(`(?:^| )(?:${phrases.join('|')})(?: |$)`, 'u') : null;
  return {
    size,
    blocks(name) {
      return spellings(name, options.keepNumbers).some(words => (together?.test(words.join(' ')) ?? false)
        || words.some(word => (inside?.test(word) ?? false) || (alone?.test(word) ?? false)));
    },
  };
}

/** 读不到文件或有空词时抛错，由进程入口拒绝启动，免得词表悄悄失效。 */
export function loadNameBlocklist(file = DEFAULT_NAME_BLOCKLIST): NameBlocklist {
  return parseNameBlocklist(readFileSync(file, 'utf8'));
}

let defaultList: NameBlocklist | undefined;
/** 没有另外配置时用仓库自带的词表。 */
export const defaultNameBlocklist = (): NameBlocklist => (defaultList ??= loadNameBlocklist());

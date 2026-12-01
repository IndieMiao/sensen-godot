/**
 * 昵称词表过滤（C-332，方案见 docs/plans/C-305.md 4.3）：取名和改名时拦住明显不良的昵称。
 *
 * 词表是纯文本文件，默认 server/data/name_blocklist.txt，环境变量 NAME_BLOCKLIST_FILE 可换成别的文件；
 * 服务启动时读一次，改了要重启。每行一个词，# 开头是注释：
 * - 普通行：昵称里任何位置出现就拦（适合不会出现在正常单词里的词）。
 * - `=` 开头：只在单独成词时拦，免得 Scunthorpe、Cassandra、Dickens 这类正常名字被误伤。
 *
 * 比对前两边都做同样的折叠：小写、去掉重音符号、把常见的西里尔或希腊同形字母换成拉丁字母、去掉空格和标点；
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

/** 一个名字折叠后的各种写法：整串去掉分隔符，以及按分隔符拆开的各个词。 */
function spellings(name: string): { compact: string[]; words: string[] } {
  const compact = new Set<string>();
  const words = new Set<string>();
  for (const swap of [null, LEET_I, LEET_L]) {
    const folded = fold(name, swap);
    compact.add(folded.replace(new RegExp(SEPARATOR.source, 'gu'), ''));
    for (const word of folded.split(SEPARATOR)) if (word) words.add(word);
  }
  return { compact: [...compact], words: [...words] };
}

// Each letter may repeat: "fuck" also matches "fuuuck". Entries are letters and digits only after folding.
const pattern = (entry: string) => [...entry].map(c => `${c}+`).join('');

export function parseNameBlocklist(text: string): NameBlocklist {
  const anywhere: string[] = [];
  const whole: string[] = [];
  text.split(/\r?\n/).forEach((raw, index) => {
    const line = raw.trim();
    if (!line || line.startsWith('#')) return;
    const exact = line.startsWith('=');
    const entry = fold(exact ? line.slice(1) : line, null).replace(new RegExp(SEPARATOR.source, 'gu'), '');
    if (!entry) throw new Error(`name blocklist line ${index + 1}: no letters or digits in "${line}"`);
    (exact ? whole : anywhere).push(pattern(entry));
  });
  const inside = anywhere.length ? new RegExp(anywhere.join('|'), 'u') : null;
  const alone = whole.length ? new RegExp(`^(?:${whole.join('|')})$`, 'u') : null;
  return {
    size: anywhere.length + whole.length,
    blocks(name) {
      const { compact, words } = spellings(name);
      if (inside && compact.some(s => inside.test(s))) return true;
      // A whole-word entry also catches the name spelled out with separators ("a.s.s").
      return alone !== null && [...words, ...compact].some(s => alone.test(s));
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

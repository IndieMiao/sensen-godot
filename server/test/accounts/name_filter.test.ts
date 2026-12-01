/**
 * 昵称词表过滤（C-332）。
 */
import { describe, expect, it } from 'vitest';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { defaultNameBlocklist, loadNameBlocklist, parseNameBlocklist } from '../../src/accounts/name_filter.js';
import { parseProfile } from '../../src/accounts/profile.js';

const NOW = Date.UTC(2026, 11, 2);

describe('name blocklist', () => {
  const list = defaultNameBlocklist();

  it('blocks listed words in common disguises', () => {
    for (const name of ['fuck', 'FUCK you', 'f.u.c.k', 'f u c k', 'Fuuuuck', 'fück', 'phuckfuck', 'xXfuckXx', 'Bitch123',
      'sh1t', 'B1tch', '$lut', 'a55', 'Big Ass', 'a.s.s', 'Big A S S', 'n1gger', 'Hitler Fan', 'ѕhit', 'Dick', 'MILF', '傻逼', '傻 逼',
      '你妈逼的', '操你妈', 'kill yourself', 'Pls Kill-Yourself', 'KillYourself', 'K1ll y0urself', 'white power 88'])
      expect(list.blocks(name), name).toBe(true);
  });

  it('leaves ordinary names alone', () => {
    for (const name of ['Lea', 'Lea M', 'Ada', 'Cassandra', 'Scunthorpe', 'Dickens', 'Hancock', 'Peacock', 'Yamashita', 'Kinoshita',
      'Therapist', 'Torpedo', 'Grape', 'Essex', 'Analyst', 'Canal', 'Nazir', 'Janus', 'Uranus', 'Fukuoka', 'Cucumber', 'Sussex',
      'Assassin', 'Class Act', 'Matsushita', 'Shitake', 'Hoe', 'Crackers', 'Isis', 'Lucky 88', 'Penistone', 'Classic Farmer',
      'Farmer Joe', 'Sunny Day', '小明', '日出', '大草原', '森森', 'Ольга', 'Μαρία',
      // Two ordinary words must not join into a listed one (review V-1059).
      'Chris Lutz', 'Hans Lutz', 'Jess Lutz', 'Russ Lutz', 'Gus Lutz', 'Bless Luther', 'Pierre Tardieu', 'Andre Tardif',
      'Kobi Tchen', 'Skill Yourself', 'White Powers', '今日你好', '小草你好', '体操你好'])
      expect(list.blocks(name), name).toBe(false);
  });

  it('reads anywhere and whole-word entries from a configurable file', () => {
    const dir = mkdtempSync(path.join(tmpdir(), 'name-blocklist-'));
    const file = path.join(dir, 'list.txt');
    writeFileSync(file, '# comment\n\nTurnip\n=Beet\nrotten carrot\n');
    const custom = loadNameBlocklist(file);
    expect(custom.size).toBe(3);
    expect(custom.blocks('Big Turnip')).toBe(true);
    expect(custom.blocks('Turniptown')).toBe(true);
    expect(custom.blocks('Beet')).toBe(true);
    expect(custom.blocks('Beetle')).toBe(false);
    expect(custom.blocks('Rotten Carrot')).toBe(true);
    expect(custom.blocks('RottenCarrot')).toBe(true);
    expect(custom.blocks('Rotten Carrots')).toBe(false);
    expect(custom.blocks('Rotten Egg Carrot')).toBe(false);
    // The shipped list is not used once another file is configured.
    expect(custom.blocks('fuck')).toBe(false);
  });

  it('refuses an entry with no letters or digits', () => {
    expect(() => parseNameBlocklist('ok\n=...\n')).toThrow(/line 2/);
    expect(parseNameBlocklist('').blocks('anything')).toBe(false);
  });

  it('turns a blocked new name into NAME_NOT_ALLOWED but keeps an unchanged one', () => {
    const blocklist = parseNameBlocklist('turnip\n');
    expect(parseProfile({ display_name: 'Turnip Lord' }, NOW, { blocklist })).toEqual({ ok: false, code: 'NAME_NOT_ALLOWED' });
    expect(parseProfile({ display_name: 'Turnip Lord' }, NOW, { blocklist, current: 'Turnip Lord' }).ok).toBe(true);
    expect(parseProfile({ display_name: 'Turnip Lord' }, NOW, { blocklist, current: 'Someone' }).ok).toBe(false);
    // Length and format are still checked first.
    expect(parseProfile({ display_name: 't' }, NOW, { blocklist })).toEqual({ ok: false, code: 'INVALID_NAME' });
    expect(parseProfile({ display_name: 'Turnip Lord' }, NOW).ok).toBe(true);
  });
});

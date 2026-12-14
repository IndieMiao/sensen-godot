/**
 * SEN-C-848：动态农场服务端随机结果的取数（稀有材料、施肥零头、披萨；SEN-C-857 起还有鱼笼的鱼），同一份存档上可以复现，客户端事先算不出。
 *
 * - 为什么要可复现（V-2962，C-780#22）：命令整批成败，每次请求新取随机数的话，改过的客户端可以在会出随机结果的命令后面接一条
 *   “结果不好就会失败”的命令（例如 [harvest, sell 作物 yield+1]），整批被拒、存档不变，再发一次就是重掷。所以掷数只看存档里的
 *   钥匙和这一掷的标签，重发同一批得到同样结果。
 * - 为什么不用 32 位盐 + hash32（C-780#29）：施肥零头 fertilizer_roll（0–99）、披萨订单的内容都会回给客户端，32 位盐几次观察就能
 *   离线穷举出来。所以钥匙 roll_key 是 32 字节（64 个十六进制字符）的密码学随机数，掷数 = HMAC-SHA256(钥匙, 标签) 的前 4 个字节
 *   （大端，0 到 2^32-1）。不用服务端密钥或环境变量：钥匙只在这份存档里（库里），回给客户端的存档里去掉（rollsView）。
 * - 钥匙跟人走（存档顶层，不在 plots.ts PLOT_FIELDS 里）：认领、进农场时定下（routes.ts）；还没有钥匙的老存档第一次发命令时
 *   路由先单独写入钥匙再执行这批命令。清档（ops/farm_wipe.ts）的新档没有钥匙，下次进农场重新定。
 * - 标签（各用各的类别，不会撞）：稀有材料 rare:<第几次掷>（rare.ts）；施肥零头 fertilizer:<地块>:<格子>:<种下时刻>（这一茬作物
 *   只能施一次，换一格施也改变不了这一格的结果）；披萨 pizza:<call|serve>:<单号>（pizza.ts，单号只增不减）；鱼笼的鱼
 *   trap:<这份存档第几次放鱼笼>:<第几条>（SEN-C-857，farm.ts，存档 trap_sets 只增不减）。
 * - 客户端本地替身和共用用例没有钥匙，照旧按各自的 hash32 算（两端一样）；正式服（FarmContext.keyed_rolls）必须有钥匙。
 */
import { createHmac } from 'node:crypto';
import type { ParcelFarmState } from './farm.js';

/** 钥匙的形状：64 个小写十六进制字符（32 字节）。 */
export const ROLL_KEY_RE = /^[0-9a-f]{64}$/;

/** 存档里的钥匙；没有或不成形为 undefined。 */
export function rollKeyOf(s: { roll_key?: unknown }): string | undefined {
  return typeof s.roll_key === 'string' && ROLL_KEY_RE.test(s.roll_key) ? s.roll_key : undefined;
}

/** 这把钥匙、这个标签的掷数（0 到 2^32-1）。 */
export function keyedRoll(key: string, label: string): number {
  return createHmac('sha256', Buffer.from(key, 'hex')).update(label).digest().readUInt32BE(0);
}

/**
 * 还没有钥匙（或不成形）的存档定下钥匙（就地改 s；fresh 是服务端的密码学随机来源，返回 64 个十六进制字符）；加了返回 true（要写回）。
 */
export function withRollKey(s: ParcelFarmState, fresh: () => string): boolean {
  if (rollKeyOf(s)) return false;
  const key = fresh();
  if (!ROLL_KEY_RE.test(key)) throw new Error('roll key must be 64 lowercase hex characters');
  s.roll_key = key;
  return true;
}

/** 回给客户端的存档：去掉钥匙（就地改，调用方传副本）。 */
export function rollsView<T extends { roll_key?: unknown }>(f: T): T {
  delete f.roll_key;
  return f;
}

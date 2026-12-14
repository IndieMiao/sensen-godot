/**
 * 动态农场的联机房间（C-326，方案 docs/plans/C-305.md 第一至三节）：码头、驿站同屏。
 *
 * 复用 P0 的房间服务（p0/online：分房、满员开新层、60 秒回原层、位置限速、快照帧、钓鱼动作广播），只换三处：
 * - 地址 WebSocket `/v1/parcels/online`，和 Journey 的 `/v1/online` 分开，那边不动；
 * - 身份是动态农场的登录 token（`authorization: Bearer`），只认正式账号；名单里带昵称 `name`（users.display_name），
 *   `player` 仍是单向哈希，不带账号编号；
 * - 房间表（编号、每房人数、可走范围、座位、有没有钓鱼广播）在 assets/farm/data/dynamic_farm.json 的 `online`，
 *   服务端和客户端共用，数值可配。
 * 房间只在内存里，不读也不写地块存档；钓鱼广播只是展示，钓到什么仍由各人自己的存档命令判定（parcels/fishing.ts）。
 * 登录 token 每 60 秒复查一次（P0OnlineHub recheck），失效就断开；登出、改密、删号时立刻断开。
 * 固定表情（C-394）：客户端 join 时在 `emotes` 写它画得出的表情，`{t:'emote'}` 只转发给同层里写了这个表情的人
 * （p0/online/hub.ts EMOTES）；0.4.8 的客户端没写，收不到，表情也不进快照帧的动作，所以不会被画成收线。
 * 改昵称成功后（C-396）同房的人马上收到带新昵称的 peer，不用重连。
 * 好友（SEN-C-522，friends.ts）：握手时读入这个人的好友，进房选层时先找有好友、又没满的层。
 * 社交连接（SEN-C-523，social.ts）：进房、离房时经 moved 告诉它，好友看到的所在地点跟着变。
 * 房间公共频道（SEN-C-529，方案 docs/plans/C-514.md 第 2.3 节）：`{t:'say'}` 先过聊天安全（chat_safety.ts ChatGuard：禁言、
 * 长短、重复、限流、词表），再以 `{t:'said'}` 发给同一层看得见说话人、join 里写了 `chat` 的人（p0/online/hub.ts say）。
 * 每句记进 safety.roomChat（每层最近 10 分钟，只在内存），举报时从这里取原文。房间表每个房间有频道开关 `chat`，
 * 不写为开（SEN-C-827，C-817#12 第 1 题：多人空间默认都带频道）：码头、驿站、农场（自己的和拜访的，`online.farm.chat`）都开，
 * 只有写了 `"chat": false` 的房间没有。以后的多人空间在 ROOM_KINDS 登记一处、房间表里写一行，就带频道。
 * 农场的频道就是此刻在这块地上的人（农场主和访客同一层，只有农场主一个人时也照常有）。发言先查聊天条款（C-526，SEN-C-557）：
 * 没同意当前版本回 TERMS_REQUIRED，这句不发、不记。年龄（SEN-C-720、SEN-C-782，age.ts）：没有记录或没过的发言回 AGE_GATE；
 * 进开着频道的房间时也查（和禁言一起查，P0OnlineHub RoomChat.barred），这次进房不给他频道：joined 回 `chat: false`，同层的发言
 * 不推给他，他的 say 直接回 AGE_GATE；查不出来也不给（ONLINE_UNAVAILABLE）。连着时答成“没过”（ageAnswered）马上收回
 * （SEN-C-791：按存下的答案收，不再读库）；
 * 答成“过”从下一次进房起给。开关 PARCEL_CHAT_AGE_GATE 关着时都不查。好友开关 PARCEL_FRIENDS 关着时（SEN-C-654），buildApp 把房间表的频道
 * 全当关传进来，这里按没有频道处理。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import type { IncomingMessage } from 'node:http';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import { tokenHash } from '../http/auth.js';
import type { PlayerRow } from '../http/store.js';
import type { P0Gate } from '../p0/gate.js';
import type { AppearanceCatalog } from '../p0/online/appearance.js';
import { P0OnlineHub, type RoomChat } from '../p0/online/hub.js';
import { OutpostRooms, type OutpostRole, type OutpostSpec } from '../p0/online/rooms.js';
import { RULES_FILE } from './rules.js';
import { AGE_GATE } from './age.js';
import { RecentChat, roomChatKey, type ChatGuard } from './chat_safety.js';
import type { ParcelFriends } from './friends.js';
import type { ParcelSafety } from './safety.js';
import type { ParcelVisits } from './visits.js';

export const ONLINE_PATH = '/v1/parcels/online';
export const PRESENCE_PATH = '/v1/parcels/online/presence';

/**
 * C-305 §2.4 前向兼容：没在 join 里写 `actions` 的客户端（第一版联机客户端），快照帧里只发这张表的前这么多个动作
 * （Journey 的 15 个加 P0 的 sit，idle 到 sit），以后往后加的（表情）对它们一律发 idle，不会被截成最后一项画成收线。
 * 这个数是第一版联机客户端认得的表长，往表后加动作时不改它。
 * 认得新动作的客户端在 join 里带 `actions: <它的表长>`。
 */
export const BASE_ACTIONS = 16;

/**
 * 房间表里的场景种类，和它在 P0 房间服务里的 role（驿站用 P0 室内据点的 post，码头是自己的 pier）。
 * 以后的多人空间只在这里登记一处（SEN-C-827）：编号格式 `df-<种类>:…`、房间表校验、P0 role 都从这张表来，
 * 频道不写就开，不用再一处处加。新空间要的是这里一行加房间表 `online.rooms` 一行；role 必须是 p0/online/rooms.ts 的 OutpostRole
 * （比如矿井要映射到已有的 role，或先在 OutpostRole 里加一个），编译时由 satisfies 检查。农场拜访的房间（`df-farm:…`）不在表里，按地块现开（visits.ts，C-390），频道看 `online.farm.chat`。
 */
export const ROOM_KINDS = { pier: 'pier', post: 'post' } as const satisfies Record<string, OutpostRole>;
export type RoomKind = keyof typeof ROOM_KINDS;

export interface ParcelRoom {
  /** 房间编号，`df-pier:<码头>`、`df-post:<驿站>`；客户端 join 时原样发。 */
  id: string;
  kind: RoomKind;
  /** 每层人数，满了开下一层。 */
  capacity: number;
  /** 可走范围的外接框 [min_x, max_x, min_z, max_z]（场景米数），越界的位置收回框内。 */
  bounds: [number, number, number, number];
  /** 座位锚点名（seat_…），一座一人，由服务端裁决；没有就空。 */
  seats: string[];
  /** 有没有钓鱼动作广播（码头有）。 */
  fishing: boolean;
  /** 有没有房间公共频道（SEN-C-529）；不写为有（SEN-C-827），写 false 才没有。 */
  chat: boolean;
}

/** 农场拜访的房间（C-390，visits.ts）：每块地一个，`df-farm:<社区>:<地块>`，只有一层。 */
export interface FarmRoomConfig {
  /** 每块地最多几个访客（农场主另算，总能进自家的）；满了拒绝，不开第 2 层。 */
  visitors: number;
  /** 可走范围的外接框 [min_x, max_x, min_z, max_z]（农场场景米数：x 向东、z 向南为负），越界的位置收回框内。 */
  bounds: [number, number, number, number];
  /** 农场房间（自己的和拜访的）有没有公共频道（SEN-C-529）；不写为有（SEN-C-827），写 false 才没有。 */
  chat: boolean;
}

export interface ParcelOnlineConfig {
  /** 同时连接上限，超出的新连接回 503，客户端照常单人。 */
  max_connections: number;
  rooms: ParcelRoom[];
  /** 农场拜访；dynamic_farm.json 没写时用 DEFAULT_FARM_ROOM。 */
  farm?: FarmRoomConfig;
}

/** 没写 `online.farm` 时的默认值：8 个访客（C-305 §2.3），范围盖住最大的地块（geometry.ts MAX_AXIS 格 × 0.8 米），带频道。 */
export const DEFAULT_FARM_ROOM: FarmRoomConfig = { visitors: 8, bounds: [-40, 480, -480, 40], chat: true };

const ID_RE = new RegExp(`^df-(${Object.keys(ROOM_KINDS).join('|')}):[a-z0-9_]{1,40}$`);
const SEAT_RE = /^seat_[a-z0-9_]+$/;
/** 快照帧一帧最多 64 人（frame.ts FRAME_MAX_MEMBERS），每层人数不能超过它。 */
export const MAX_CAPACITY = 64;
export const MAX_CONNECTIONS = 10_000;

const isInt = (v: unknown, lo: number, hi: number): v is number => Number.isInteger(v) && (v as number) >= lo && (v as number) <= hi;

/** dynamic_farm.json 的 `online`；格式不对就抛错，进程不启动（拼错不能悄悄变成别的人数）。 */
export function parseParcelOnline(raw: unknown): ParcelOnlineConfig {
  const fail = (what: string): never => { throw new Error(`${RULES_FILE}: online ${what}`); };
  const o = raw as Record<string, unknown> | undefined;
  if (!o || typeof o !== 'object' || Array.isArray(o)) return fail('缺失');
  if (!isInt(o.max_connections, 1, MAX_CONNECTIONS)) fail(`max_connections 必须是 1–${MAX_CONNECTIONS} 的整数`);
  if (!Array.isArray(o.rooms) || !o.rooms.length) fail('rooms 不能为空');
  const seen = new Set<string>();
  const rooms = (o.rooms as unknown[]).map((r, i): ParcelRoom => {
    const room = r as Record<string, unknown>;
    const at = `rooms[${i}]`;
    if (!room || typeof room !== 'object') fail(`${at} 不对`);
    const id = room.id, m = typeof id === 'string' ? ID_RE.exec(id) : null;
    if (!m || seen.has(id as string)) fail(`${at}.id 格式不对或重复`);
    seen.add(id as string);
    if (room.kind !== m![1]) fail(`${at}.kind 要和编号前缀一致（${m![1]}）`);
    if (!isInt(room.capacity, 1, MAX_CAPACITY)) fail(`${at}.capacity 必须是 1–${MAX_CAPACITY} 的整数`);
    const b = room.bounds;
    if (!Array.isArray(b) || b.length !== 4 || !b.every(v => typeof v === 'number' && Number.isFinite(v)) || !(b[0] < b[1] && b[2] < b[3]))
      fail(`${at}.bounds 要是 [min_x, max_x, min_z, max_z]`);
    const seats = room.seats ?? [];
    if (!Array.isArray(seats) || seats.some(s => typeof s !== 'string' || !SEAT_RE.test(s)) || new Set(seats).size !== seats.length)
      fail(`${at}.seats 不对`);
    if (room.fishing !== undefined && typeof room.fishing !== 'boolean') fail(`${at}.fishing 要是 true / false`);
    if (room.chat !== undefined && typeof room.chat !== 'boolean') fail(`${at}.chat 要是 true / false`);
    return { id: id as string, kind: room.kind as RoomKind, capacity: room.capacity as number, bounds: [...b as number[]] as ParcelRoom['bounds'],
      seats: [...seats as string[]], fishing: room.fishing === true, chat: room.chat !== false };
  });
  let farm = DEFAULT_FARM_ROOM;
  if (o.farm !== undefined) {
    const f = o.farm as Record<string, unknown>;
    if (!f || typeof f !== 'object' || Array.isArray(f)) fail('farm 不对');
    // 农场主另占一个位置：访客数加 1 不能超过一帧的人数
    if (!isInt(f.visitors, 1, MAX_CAPACITY - 1)) fail(`farm.visitors 必须是 1–${MAX_CAPACITY - 1} 的整数`);
    const b = f.bounds;
    if (!Array.isArray(b) || b.length !== 4 || !b.every(v => typeof v === 'number' && Number.isFinite(v)) || !(b[0] < b[1] && b[2] < b[3]))
      fail('farm.bounds 要是 [min_x, max_x, min_z, max_z]');
    if (f.chat !== undefined && typeof f.chat !== 'boolean') fail('farm.chat 要是 true / false');
    farm = { visitors: f.visitors as number, bounds: [...b as number[]] as FarmRoomConfig['bounds'], chat: f.chat !== false };
  }
  return { max_connections: o.max_connections as number, rooms, farm };
}

export function loadParcelOnline(contentDir: string): ParcelOnlineConfig {
  return parseParcelOnline((JSON.parse(readFileSync(path.join(contentDir, RULES_FILE), 'utf8')) as { online?: unknown }).online);
}

/** PARCEL_ONLINE：不设或 1 开，0 关；其它值返回 null，进程拒绝启动。 */
export function parcelOnlineFromEnv(env: Record<string, string | undefined>): boolean | null {
  const raw = env.PARCEL_ONLINE ?? '';
  return raw === '' || raw === '1' ? true : raw === '0' ? false : null;
}

/**
 * 房间公共频道跟好友开关 PARCEL_FRIENDS 走（SEN-C-654）：关着时房间表里码头、驿站、农场拜访的 `chat` 全当关（不改文件），
 * 开着时原样返回。buildApp 把它的结果交给房间服务和农场拜访，启动日志的 room_chat 也按它算。
 */
export function roomChannels(config: ParcelOnlineConfig, friendsOn: boolean): ParcelOnlineConfig {
  if (friendsOn) return config;
  // 没写 farm 时农场按 DEFAULT_FARM_ROOM（默认带频道），所以关的时候总要写上 farm 并关掉，不靠它在不在（SEN-C-827 V-2909）
  return { ...config, rooms: config.rooms.map(r => ({ ...r, chat: false })), farm: { ...(config.farm ?? DEFAULT_FARM_ROOM), chat: false } };
}

/**
 * 启动日志 farm-server listening 里的 room_chat（SEN-C-654）：房间开着（PARCEL_ONLINE、这个进程是房间写入方）、好友开关开着、
 * 房间表里至少一处开了频道时为 on，否则 off。部署后看这一项就能确认房间聊天关着，不用登录进房。
 */
export function roomChatLog(config: ParcelOnlineConfig | undefined, friendsOn: boolean, realtime: boolean): 'on' | 'off' {
  if (!config || !realtime) return 'off';
  const c = roomChannels(config, friendsOn);
  return c.rooms.some(r => r.chat) || c.farm?.chat !== false ? 'on' : 'off';
}

/** 房间表 → P0 房间服务的 spec（role 取 ROOM_KINDS 里登记的）。 */
export const roomSpec = (r: ParcelRoom): OutpostSpec =>
  ({ id: r.id, role: ROOM_KINDS[r.kind], capacity: r.capacity, bounds: r.bounds, seats: r.seats });

export interface ParcelOnlineDeps {
  config: ParcelOnlineConfig;
  appearances?: AppearanceCatalog;
  /** Bearer token 对应的正式账号玩家；游客、过期或没登录为 null。 */
  account: (authorization: string | undefined) => Promise<PlayerRow | null>;
  /** 名牌上的昵称；没设为 null（客户端退回 Traveller 加句柄前 4 位）。 */
  nameOf: (player: PlayerRow) => Promise<string | null>;
  now?: () => number;
  recheckMs?: number;
  /** 屏蔽（C-330）：握手时读入这个人的屏蔽关系，hub 的 hides 据此让两人互相看不见。不传就没有屏蔽。 */
  safety?: ParcelSafety;
  /** 农场拜访（C-390）：`df-farm:…` 房间的准入（admit / pass）和房间表（spec）。不传就没有农场房间。 */
  visits?: ParcelVisits;
  /** 好友（SEN-C-522）：握手时读入好友表，进房时先放进有好友的层；屏蔽时解除好友。不传就按原来的“第一个没满的层”。 */
  friends?: ParcelFriends;
  /**
   * SEN-C-509：这个人用金币买过的装扮部件（地块存档 parts_bought）。握手时读一次，房间只收他本人穿的这些按需包部件（appearances
   * 要按 owned 建，AppearanceCatalog 第三个参数）；连着时再买的由 bought 补上。读不出来时这次握手回 503，客户端按原节奏重连。不传就当没买过。
   */
  owned?: (player: PlayerRow) => Promise<Iterable<string>>;
  /** 有人进了或离开了一个房间（SEN-C-523：好友看到的所在地点跟着变，social.ts moved）。 */
  moved?: (player: string) => void;
  /** 房间公共频道的发言关口（SEN-C-529，C-521 的 ChatGuard）。不传就没有频道，`say` 按不认识的消息断开。 */
  chat?: ChatGuard;
  /** 聊天条款（C-526 ChatTerms.check，SEN-C-557）：没同意当前版本的不让在频道发言。不传就不查（只有 buildApp 没配 parcels 时）。 */
  terms?: { check(player: string): Promise<{ code: string; version?: number } | null> };
  /** 年龄（SEN-C-720 ParcelAges.check）：没有记录或没过的不让在频道发言，回 AGE_GATE。在条款之前查。不传就不查。
   * SEN-C-782：进开着频道的房间时也查，没过的这次进房不给频道（收不到同层的发言）。 */
  age?: { check(player: string): Promise<{ code: string } | null>; readonly chatGate?: boolean };
  /** 最低版本门（SEN-C-749，version_gate.ts）：版本低于最低版本的握手回 426 update_required，不升级。不传就不查。 */
  gate?: Pick<P0Gate, 'check'>;
}

export interface ParcelOnline { hub: P0OnlineHub; rooms: OutpostRooms; closePlayer: (playerId: string) => void;
  /** 改昵称成功后（C-396）：同房的人马上收到新名牌，不用重连。 */
  renamed: (playerId: string, name: string | null) => void;
  /** SEN-C-509：买到装扮部件后（地块命令 buy 成功）：连着房间的这个人马上能穿给别人看，不用重连。 */
  bought: (playerId: string, parts: string[]) => void;
  /** SEN-C-782：年龄答案存下以后（ParcelAges.answered）：存着的是“没过”就马上收回频道（开关关着时不收）。
   * SEN-C-791：直接按存下的答案（stored）收回，不再读库，读库出错也照样收回。 */
  ageAnswered: (playerId: string, stored: boolean) => Promise<void> }

/** 挂上 WebSocket 升级、在线人数接口，以及登出时立刻断开房间连接。 */
export function registerParcelOnline(app: FastifyInstance, deps: ParcelOnlineDeps): ParcelOnline {
  const visits = deps.visits, friends = deps.friends;
  const rooms = new OutpostRooms(deps.config.rooms.map(roomSpec), deps.now ?? Date.now, visits ? (id, layout) => visits.spec(id, layout) : undefined,
    friends ? (a, b) => friends.together(a, b) : undefined);
  const fishing = new Set(deps.config.rooms.filter(r => r.fishing).map(r => r.id));
  const chatRooms = new Set(deps.config.rooms.filter(r => r.chat).map(r => r.id)), farmChat = deps.config.farm?.chat !== false;
  // 频道原文记在屏蔽和举报那一层（举报从那里取）；没接屏蔽时只记在这里，没人取
  const recent = deps.safety?.roomChat ?? new RecentChat(), now = deps.now ?? Date.now;
  const guard = deps.chat, terms = deps.terms, age = deps.age;
  const chat: RoomChat | undefined = guard && {
    open: id => chatRooms.has(id) || (farmChat && !!visits?.isFarmRoom(id)),
    // 年龄（SEN-C-720）、条款在 ChatGuard 之前查（SEN-C-557）：没过、没同意时这句不算进限流和重复，回 AGE_GATE，
    // 或 TERMS_REQUIRED 和当前版本
    check: async (player, at, raw) => {
      const tooYoung = await age?.check(player);
      if (tooYoung) return { ok: false, code: tooYoung.code };
      const refused = await terms?.check(player);
      if (refused) return { ok: false, code: refused.code, version: refused.version };
      return guard.check(player, 'channel', roomChatKey(at), raw);
    },
    keep: (at, player, text) => recent.add(roomChatKey(at), player, text, now()),
    mutedUntil: player => guard.mutedUntil(player),
    told: (player, until) => guard.told(player, until),
    // SEN-C-782：进房时没有记录或没过的不给频道，收不到同层的发言
    ...(age ? { barred: async (player: string) => (await age.check(player))?.code ?? null } : {}),
  };
  const identify = async (req: IncomingMessage) => {
    const raw = req.headers.authorization;
    const p = await deps.account(raw);
    if (!p) return null;
    const credential = tokenHash(String(raw).slice(7));
    const name = await deps.nameOf(p);
    // 屏蔽关系先读进内存再进房（读不出来时这次握手回 503，客户端按原节奏重连），进房后名单和帧都已滤掉对方
    await deps.safety?.load(p.id);
    deps.safety?.seen?.(p.id, name);
    await friends?.load(p.id);
    const owned = await deps.owned?.(p);
    return { player: p.id, name, credential, ...(owned ? { owned } : {}),
      // 每 60 秒复查：同一个 token 仍是同一个正式账号（过期、登出、改密、删号后不是）
      still: async () => (await deps.account(raw))?.id === p.id };
  };
  const hub = new P0OnlineHub({ rooms, appearances: deps.appearances, identify, recheckMs: deps.recheckMs, ...(deps.gate ? { gate: deps.gate } : {}),
    fishingRoom: id => fishing.has(id), maxConnections: deps.config.max_connections, baseActions: BASE_ACTIONS, ...(chat ? { chat } : {}),
    ...(deps.safety ? { hides: (a: string, b: string) => deps.safety!.hides(a, b) } : {}),
    ...(visits ? { admit: (p: string, o: string) => visits.admit(p, o), pass: (p: string, o: string) => visits.pass(p, o) } : {}),
    ...(deps.moved ? { joined: (o: { player: string }) => deps.moved!(o.player), departed: (o: { player: string }) => deps.moved!(o.player) } : {}) });
  deps.safety?.attach(hub, rooms);
  visits?.attach(hub, rooms);
  friends?.attach(hub);
  // 屏蔽当下两人一个在对方的农场里：送走（C-390）；两人不再是好友（SEN-C-522）
  if (deps.safety && (visits || friends)) deps.safety.blocked = async (a, b) => { visits?.blocked(a, b); await friends?.blocked(a, b); };
  app.server.on('upgrade', (req, socket, head) => {
    if (req.url?.split('?')[0] === ONLINE_PATH) hub.upgrade(req, socket, head);
  });
  // 地图钉上的人数（LOCK-24）：每个房间各层合计。只有人数，没有名单。农场的访客房间不列（C-390：谁家有人不公开）。
  app.get(PRESENCE_PATH, async () => ({ ok: true,
    rooms: Object.fromEntries(Object.entries(rooms.presence()).filter(([id]) => !visits?.isFarmRoom(id))) }));
  // 登出（本 token / 全部 token）：响应成功后立刻断开对应的房间连接，不等 60 秒复查。
  const signOuts = new WeakMap<FastifyRequest, string>();
  app.addHook('preHandler', async req => {
    if (req.method === 'DELETE' && (req.url === '/v1/auth/token' || req.url === '/v1/auth/tokens')) {
      const p = await deps.account(req.headers.authorization);
      if (p) signOuts.set(req, p.id);
    }
  });
  app.addHook('onResponse', async (req, reply) => {
    const player = signOuts.get(req);
    if (!player || reply.statusCode >= 300) return;
    hub.closePlayer(player, req.url === '/v1/auth/token' ? tokenHash(String(req.headers.authorization).slice(7)) : undefined);
  });
  app.addHook('preClose', async () => hub.close());
  return { hub, rooms, closePlayer: playerId => hub.closePlayer(playerId),
    renamed: (playerId, name) => {
      // 只有连着房间的人要更新（内存屏蔽名单的名字也跟着换）；没连着的下次握手时 nameOf 读到的就是新昵称
      if (![...hub.conns].some(c => c.player === playerId)) return;
      deps.safety?.seen?.(playerId, name);
      hub.rename(playerId, name);
    },
    bought: (playerId, parts) => hub.own(playerId, parts),
    ageAnswered: async (playerId, stored) => {
      // SEN-C-791: the hook already has the answer kept; a second read (that could fail and leave the channel) is not needed
      if (!chat || !age || stored || age.chatGate === false) return;
      hub.chatBarred(playerId, AGE_GATE);
    } };
}

-- G1-A 存储（spec §8）。用裸 SQL 而不是 ORM 迁移工具：表只有六张，且 applyCommand 的
-- 事务语义（FOR UPDATE + 幂等 + 版本）必须逐字可读，ORM 会把它藏起来。

CREATE TABLE IF NOT EXISTS players (
  id                uuid PRIMARY KEY,
  install_key_hmac  text NOT NULL UNIQUE,
  created_at        bigint NOT NULL,
  last_seen_at      bigint NOT NULL
);

CREATE TABLE IF NOT EXISTS tokens (
  id            uuid PRIMARY KEY,
  player_id     uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  token_hash    text NOT NULL UNIQUE,
  created_at    bigint NOT NULL,
  last_used_at  bigint NOT NULL
);
CREATE INDEX IF NOT EXISTS tokens_player_idx ON tokens(player_id, last_used_at);

CREATE TABLE IF NOT EXISTS farms (
  id                    uuid PRIMARY KEY,
  owner_id              uuid NOT NULL UNIQUE REFERENCES players(id) ON DELETE CASCADE,
  region_id             text NOT NULL,
  layout_patch_id       text NOT NULL,
  blueprint_revision    int  NOT NULL,
  blueprint_checksum    text NOT NULL,
  content_version       text NOT NULL,
  domain_version        text NOT NULL,
  state_schema_version  int  NOT NULL,
  version               int  NOT NULL DEFAULT 0,
  state                 jsonb NOT NULL,
  qa                    boolean NOT NULL DEFAULT false,
  qa_clock              jsonb,
  visit_access          text NOT NULL DEFAULT 'only_me',
  location_visible      boolean NOT NULL DEFAULT true,
  created_at            bigint NOT NULL,
  updated_at            bigint NOT NULL
);

-- Existing farms retain their blueprint's original position; new placements are independent.
ALTER TABLE farms ADD COLUMN IF NOT EXISTS location jsonb CHECK (
  location IS NULL OR (
    jsonb_typeof(location) = 'object'
    AND location ?& ARRAY['lat', 'lng']
    AND jsonb_typeof(location -> 'lat') = 'number'
    AND jsonb_typeof(location -> 'lng') = 'number'
    AND (location ->> 'lat')::double precision BETWEEN -85 AND 85
    AND (location ->> 'lng')::double precision BETWEEN -180 AND 180
  )
);

-- Frozen geographic terrain is independent of save JSON; legacy farms retain their original plot.
ALTER TABLE farms ADD COLUMN IF NOT EXISTS farm_terrain jsonb CHECK (
  farm_terrain IS NULL OR (jsonb_typeof(farm_terrain) = 'object'
    AND farm_terrain ->> 'format' = '1' AND farm_terrain ?& ARRAY['layout_id', 'plot', 'source'])
);

-- 建农场的幂等记录。payload_hash 是必需的：同 key 换地区不能被当成重试
-- Entitlement is granted only by explicit domain migration, never on read or new creation.
ALTER TABLE farms ADD COLUMN IF NOT EXISTS relocation_available boolean NOT NULL DEFAULT false;
ALTER TABLE farms ADD COLUMN IF NOT EXISTS relocation_used boolean NOT NULL DEFAULT false;
ALTER TABLE farms ADD COLUMN IF NOT EXISTS relocation_draft jsonb;

-- （Codex 二审 Important 2）。
CREATE TABLE IF NOT EXISTS farm_creations (
  player_id        uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  idempotency_key  text NOT NULL,
  payload_hash     text NOT NULL,
  farm_id          uuid NOT NULL REFERENCES farms(id) ON DELETE CASCADE,
  created_at       bigint NOT NULL
);

-- 命令日志。**成功与失败都记**：只记成功的话，同一个幂等键稍后可能从失败变成功
-- （Codex 二审 Important 2）。effective_now / content_version / domain_version 让历史命令
-- 可以被确定性重放（Important 4）。
CREATE TABLE IF NOT EXISTS commands (
  id               bigserial PRIMARY KEY,
  farm_id          uuid NOT NULL REFERENCES farms(id) ON DELETE CASCADE,
  idempotency_key  text NOT NULL,
  base_version     int  NOT NULL,
  type             text NOT NULL,
  payload          jsonb NOT NULL,
  payload_hash     text NOT NULL,
  outcome          text NOT NULL,
  result           jsonb,
  effective_now    bigint NOT NULL,
  content_version  text NOT NULL,
  domain_version   text NOT NULL,
  applied_at       bigint NOT NULL,
  UNIQUE (farm_id, idempotency_key)
);

-- G2 的访客快照。三个版本列让「旧快照能不能继续下发」可判定（Codex 三审 O-I5）。
CREATE TABLE IF NOT EXISTS online_rooms (
  id text PRIMARY KEY,
  revision int NOT NULL,
  commit_id uuid NOT NULL,
  state jsonb NOT NULL,
  updated_at bigint NOT NULL
);
CREATE TABLE IF NOT EXISTS online_parties (
  id text PRIMARY KEY,
  code text NOT NULL UNIQUE,
  state jsonb NOT NULL
);
ALTER TABLE online_rooms ADD COLUMN IF NOT EXISTS rescued jsonb NOT NULL DEFAULT '[]';
CREATE TABLE IF NOT EXISTS online_players (
  player_id uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  instance_id text NOT NULL DEFAULT '',
  party_id text NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS online_players_instance ON online_players(instance_id);
ALTER TABLE online_players ADD COLUMN IF NOT EXISTS party_farm_access text NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS farm_snapshots (
  farm_id            uuid PRIMARY KEY REFERENCES farms(id) ON DELETE CASCADE,
  snapshot_revision  int  NOT NULL,
  snapshot_taken_at  bigint NOT NULL,
  body               jsonb NOT NULL,
  blueprint_revision int  NOT NULL,
  content_version    text NOT NULL,
  domain_version     text NOT NULL
);

-- 账号（SGODOT-135）。自有 uuid 是主键；邮箱账户自建（大陆可用），Apple / Google 经 Firebase
-- 只作为 user_identities 里的一条身份。每个账号对应一个 players 行（user_id 非空），
-- 农场、联机、队伍照旧按 player id 走；user_id 为空的 players 是游客，只读。
CREATE TABLE IF NOT EXISTS users (
  id              uuid PRIMARY KEY,
  email           text UNIQUE,
  email_verified  boolean NOT NULL DEFAULT false,
  password_hash   text,
  created_at      bigint NOT NULL,
  last_seen_at    bigint NOT NULL
);
-- 同一个库可能已有 D2（feat/next-feature）建的旧 users 表：它没有密码列、邮箱也不唯一。
ALTER TABLE users ADD COLUMN IF NOT EXISTS password_hash text;
CREATE UNIQUE INDEX IF NOT EXISTS users_email_key ON users(email);
-- (provider, provider_uid) 是并发首登的裁判：provider = 'email' | 'firebase'。
CREATE TABLE IF NOT EXISTS user_identities (
  provider          text NOT NULL,
  provider_uid      text NOT NULL,
  user_id           uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  sign_in_provider  text,
  created_at        bigint NOT NULL,
  PRIMARY KEY (provider, provider_uid)
);
CREATE INDEX IF NOT EXISTS user_identities_user_idx ON user_identities(user_id);
ALTER TABLE players ADD COLUMN IF NOT EXISTS user_id uuid UNIQUE REFERENCES users(id) ON DELETE CASCADE;
-- 验证码只存 HMAC；一个邮箱每种用途同时一个有效码。
CREATE TABLE IF NOT EXISTS email_codes (
  email       text NOT NULL,
  purpose     text NOT NULL,
  code_hash   text NOT NULL,
  expires_at  bigint NOT NULL,
  sent_at     bigint NOT NULL,
  attempts    int NOT NULL DEFAULT 0,
  PRIMARY KEY (email, purpose)
);
-- 用过的第三方 ID token nonce（C-132，防重放）：nonce_hash 是 token 里的 nonce 声明（原始 nonce 的 SHA-256）。
-- expires_at 之后 token 本身已过期，可以清掉。
CREATE TABLE IF NOT EXISTS id_token_nonces (
  provider    text NOT NULL,
  nonce_hash  text NOT NULL,
  expires_at  bigint NOT NULL,
  PRIMARY KEY (provider, nonce_hash)
);
CREATE INDEX IF NOT EXISTS id_token_nonces_expires_idx ON id_token_nonces(expires_at);
-- 账号成功登录过的网络（C-132）：旁人试错锁不住本人从这些网络登录。只存网络键的 HMAC，不存 IP。
CREATE TABLE IF NOT EXISTS login_networks (
  user_id          uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  network_hash     text NOT NULL,
  last_success_at  bigint NOT NULL,
  PRIMARY KEY (user_id, network_hash)
);
-- 删号墓碑：不带 FK、不留邮箱。
CREATE TABLE IF NOT EXISTS account_deletions (
  user_id           uuid PRIMARY KEY,
  provider_uid      text NOT NULL,
  requested_at      bigint NOT NULL,
  source            text NOT NULL,
  apple_revocation  text NOT NULL
);
-- 账号资料（2026-09-28）：昵称必填才算资料完整；性别与生日选填。生日只在满 13 岁时保存（COPPA）。
ALTER TABLE users ADD COLUMN IF NOT EXISTS display_name text;
ALTER TABLE users ADD COLUMN IF NOT EXISTS gender text;
ALTER TABLE users ADD COLUMN IF NOT EXISTS gender_custom text;
ALTER TABLE users ADD COLUMN IF NOT EXISTS birth_date text;
-- Sign in with Apple：换码得到的 refresh token 与其 client_id，删号时用来撤销授权。
ALTER TABLE user_identities ADD COLUMN IF NOT EXISTS refresh_token text;
ALTER TABLE user_identities ADD COLUMN IF NOT EXISTS client_id text;

-- 账号头像图（SEN-C-322）：换装间保存装扮时客户端拍的 PNG 头肩照。每个账号一行（新的覆盖旧的），删号随 users 级联删除。
-- 只加表，旧版本服务端忽略它。大小在接口层按 DEFAULT_AVATAR_LIMITS 限制，这里再兜一道 1 MiB。
CREATE TABLE IF NOT EXISTS user_avatars (
  user_id     uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  png         bytea NOT NULL CHECK (octet_length(png) <= 1048576),
  sha256      text NOT NULL,
  updated_at  bigint NOT NULL
);

-- 动态农场地块认领与地块内农场状态（C-31）。主键保证同一社区同一层的一块地只有一个主人，
-- 并发认领只有一条 INSERT 成功；部分唯一索引保证每个玩家只有一块免费地。layer 本版恒为 0，
-- 分层时不改结构。kind 为以后购买、扩张预留（本版只有 'free'）。删号随 players 级联删除。
CREATE TABLE IF NOT EXISTS parcel_claims (
  community_id     text NOT NULL,
  layer            int  NOT NULL DEFAULT 0,
  parcel_id        text NOT NULL CHECK (parcel_id ~ '^p-[A-Za-z0-9_*-]{1,98}$'),
  player_id        uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  kind             text NOT NULL DEFAULT 'free',
  dataset_version  text NOT NULL,
  center_lat       double precision NOT NULL CHECK (center_lat BETWEEN -85 AND 85),
  center_lng       double precision NOT NULL CHECK (center_lng BETWEEN -180 AND 180),
  claimed_at       bigint NOT NULL,
  farm_version     int  NOT NULL DEFAULT 0,
  farm_state       jsonb NOT NULL CHECK (jsonb_typeof(farm_state) = 'object'),
  updated_at       bigint NOT NULL,
  PRIMARY KEY (community_id, layer, parcel_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS parcel_claims_one_free ON parcel_claims(player_id) WHERE kind = 'free';
CREATE INDEX IF NOT EXISTS parcel_claims_center ON parcel_claims(community_id, layer, center_lat, center_lng);

-- 闲置地块回收（C-100）：游客 30 天（可调）没有登录或用 token 的地块从 parcel_claims 删掉，整行连同最后活动时间
-- 和收回时间存在这里，之后谁都可以重新认领。只是存档：服务端不读它，需要时由运维按行恢复。只加表，旧版本忽略它。
CREATE TABLE IF NOT EXISTS parcel_reclaims (
  id               bigserial PRIMARY KEY,
  community_id     text NOT NULL,
  layer            int  NOT NULL,
  parcel_id        text NOT NULL,
  player_id        uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  kind             text NOT NULL,
  dataset_version  text NOT NULL,
  center_lat       double precision NOT NULL,
  center_lng       double precision NOT NULL,
  claimed_at       bigint NOT NULL,
  farm_version     int  NOT NULL,
  farm_state       jsonb NOT NULL,
  updated_at       bigint NOT NULL,
  last_active_at   bigint NOT NULL,
  reclaimed_at     bigint NOT NULL
);
CREATE INDEX IF NOT EXISTS parcel_reclaims_player ON parcel_reclaims(player_id);

-- 老存档清档的运行记录（C-751，R49，ops/farm_wipe.ts）：谁、什么时候、清档还是恢复、换代号、开关、各类条数和备份的指纹。
-- 只加表，旧版本服务端忽略它；不引用 players（记录不随删号消失，里面没有玩家编号）。
CREATE TABLE IF NOT EXISTS parcel_farm_wipes (
  id             bigserial PRIMARY KEY,
  action         text NOT NULL CHECK (action IN ('wipe', 'restore')),
  operator       text NOT NULL,
  os_user        text,
  started_at     bigint NOT NULL,
  finished_at    bigint NOT NULL,
  generation     int  NOT NULL,
  options        jsonb NOT NULL,
  counts         jsonb NOT NULL,
  backup_sha256  text
);

-- 动态农场房间里的屏蔽和举报（C-330）。只加表，旧版本服务端忽略它们。
-- 屏蔽：一行一个方向，两人之间任一方向有一行，在房间里就互相看不见。删号随 players 级联删除。
CREATE TABLE IF NOT EXISTS parcel_blocks (
  blocker_id  uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  blocked_id  uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  created_at  bigint NOT NULL,
  PRIMARY KEY (blocker_id, blocked_id),
  CHECK (blocker_id <> blocked_id)
);
CREATE INDEX IF NOT EXISTS parcel_blocks_blocked ON parcel_blocks(blocked_id);
-- 举报：固定理由，不存自由文字；target_name 是举报时对方的昵称。保留期（默认 365 天）到了由服务端定时删除，
-- 运维用 src/ops/parcel_reports.ts 导出。举报人或被举报人删号时，这条随 players 级联删除。
CREATE TABLE IF NOT EXISTS parcel_reports (
  id           bigserial PRIMARY KEY,
  reporter_id  uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  target_id    uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  reason       text NOT NULL CHECK (reason IN ('offensive_name', 'harassment', 'cheating', 'other')),
  place        text NOT NULL CHECK (length(place) <= 64),
  layer        int  NOT NULL,
  target_name  text,
  created_at   bigint NOT NULL
);
CREATE INDEX IF NOT EXISTS parcel_reports_reporter ON parcel_reports(reporter_id, created_at);
CREATE INDEX IF NOT EXISTS parcel_reports_target ON parcel_reports(target_id);
CREATE INDEX IF NOT EXISTS parcel_reports_created ON parcel_reports(created_at);
-- 举报带原文（C-521）：理由加 offensive_message；context 是服务端自己记下的原文 [{from: target|reporter, text, at}]，最多 5 条，
-- 只有举报人和被举报人两个人的话，没有为 NULL。旧版本服务端忽略新列；理由的约束换成带新理由的一条（可重复执行）。
ALTER TABLE parcel_reports ADD COLUMN IF NOT EXISTS context jsonb CHECK (context IS NULL OR jsonb_typeof(context) = 'array');
DO $$
BEGIN
  -- v3（SEN-C-541，下面）已换上时不再加回 v2。
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'parcel_reports'::regclass
                 AND conname IN ('parcel_reports_reason_v2', 'parcel_reports_reason_v3')) THEN
    ALTER TABLE parcel_reports DROP CONSTRAINT IF EXISTS parcel_reports_reason_check;
    ALTER TABLE parcel_reports ADD CONSTRAINT parcel_reports_reason_v2
      CHECK (reason IN ('offensive_name', 'harassment', 'cheating', 'other', 'offensive_message'));
  END IF;
END $$;
-- 聊天禁言（C-521）：每人一行，muted_until 之前私聊和频道都发不了。运维命令（src/ops/chat_mutes.ts）和多人举报自动禁言
-- （created_by = 'auto'）写这里；到期的行留到举报保留期（PARCEL_REPORT_RETENTION_DAYS）过了再删。只加表，旧版本服务端忽略它。
-- 删号随 players 级联删除。
CREATE TABLE IF NOT EXISTS parcel_chat_mutes (
  player_id    uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  muted_until  bigint NOT NULL,
  reason       text NOT NULL CHECK (length(reason) BETWEEN 1 AND 200),
  created_at   bigint NOT NULL,
  created_by   text NOT NULL CHECK (length(created_by) BETWEEN 1 AND 32)
);

-- 动态农场拜访（C-390）：每个玩家一个“允许拜访”开关。没有这一行就是默认的允许（开）；关掉或再打开都存一行。
-- 只加表，旧版本服务端忽略它。删号随 players 级联删除。
CREATE TABLE IF NOT EXISTS parcel_visit_settings (
  player_id     uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  allow_visits  boolean NOT NULL,
  updated_at    bigint NOT NULL
);

-- 动态农场好友（SEN-C-522；方案 docs/plans/C-514.md 第 2.1 节）。只加表，旧版本服务端忽略它们；都随 players 级联删除。
-- 申请：一行一个方向，同意、撤回、屏蔽时删掉；30 天没处理由服务端定时删除。hidden：发的时候两人之间有屏蔽，
-- 或被对方拒绝过——发的人看起来和普通申请一样，对方永远看不到、也同意不了。
-- declined_until（SEN-C-564）：被拒绝时不删，改成 hidden 并记下这一列（拒绝时刻 + 7 天，可配），发的人到这一刻前仍看到“已申请”，
-- 到期后当作没有、由服务端定时删除；拒绝期内撤回再发的申请也记同一时刻。NULL 为没被拒绝。
CREATE TABLE IF NOT EXISTS parcel_friend_requests (
  from_id     uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  to_id       uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  hidden      boolean NOT NULL DEFAULT false,
  created_at  bigint NOT NULL,
  PRIMARY KEY (from_id, to_id),
  CHECK (from_id <> to_id)
);
ALTER TABLE parcel_friend_requests ADD COLUMN IF NOT EXISTS declined_until bigint;
CREATE INDEX IF NOT EXISTS parcel_friend_requests_to ON parcel_friend_requests(to_id);
CREATE INDEX IF NOT EXISTS parcel_friend_requests_created ON parcel_friend_requests(created_at);
-- 好友：一对好友两行（每个方向一行），在同一个事务里写、删；屏蔽时在加屏蔽的事务里删。
CREATE TABLE IF NOT EXISTS parcel_friends (
  player_id   uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  friend_id   uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  created_at  bigint NOT NULL,
  PRIMARY KEY (player_id, friend_id),
  CHECK (player_id <> friend_id)
);
CREATE INDEX IF NOT EXISTS parcel_friends_friend ON parcel_friends(friend_id);
-- 拒绝：from_id 的申请被 to_id 拒绝，until 之前 from_id 再申请存成 hidden。到期由服务端定时删除。
CREATE TABLE IF NOT EXISTS parcel_friend_declines (
  from_id  uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  to_id    uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  until    bigint NOT NULL,
  PRIMARY KEY (from_id, to_id)
);
CREATE INDEX IF NOT EXISTS parcel_friend_declines_to ON parcel_friend_declines(to_id);
-- 每人每天发出的申请数：从这一窗口的第一个申请起 24 小时，过了重新计。
CREATE TABLE IF NOT EXISTS parcel_friend_quota (
  player_id     uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  window_start  bigint NOT NULL,
  sent          int NOT NULL
);

-- 第一次聊天前同意使用条款（C-526）：每个玩家每个条款版本一行（谁、哪一版、什么时候同意的）。同意过当前版本才能发消息；
-- 版本升上去以后要再同意一次，旧版本的行留着。只加表，旧版本服务端忽略它。删号随 players 级联删除。
CREATE TABLE IF NOT EXISTS parcel_chat_terms (
  player_id  uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  version    int  NOT NULL CHECK (version > 0),
  agreed_at  bigint NOT NULL,
  PRIMARY KEY (player_id, version)
);

-- 动态农场私聊和在线状态（SEN-C-523；方案 docs/plans/C-514.md 第 2.2 节）。只加表，旧版本服务端忽略它们；都随 players 级联删除：
-- 任一方删号，两人之间的消息全部删掉。
-- 私聊：一条一行，只在好友之间（写的时候在好友锁里核对）；保留 PARCEL_DM_RETENTION_DAYS 天（默认 30，SEN-Q-835 D2）后由服务端定时删除。
-- nonce：客户端给的一次性编号，同一人同一个 nonce 重发不重复写。
CREATE TABLE IF NOT EXISTS parcel_dms (
  id          bigserial PRIMARY KEY,
  from_id     uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  to_id       uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  body        text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 200),
  nonce       text CHECK (nonce IS NULL OR length(nonce) <= 64),
  created_at  bigint NOT NULL,
  CHECK (from_id <> to_id)
);
CREATE INDEX IF NOT EXISTS parcel_dms_pair ON parcel_dms(to_id, from_id, id);
CREATE INDEX IF NOT EXISTS parcel_dms_created ON parcel_dms(created_at);
CREATE UNIQUE INDEX IF NOT EXISTS parcel_dms_nonce ON parcel_dms(from_id, nonce) WHERE nonce IS NOT NULL;
-- 每人每个会话一行：读到哪一条（last_read_id），以及删好友、屏蔽时的最后一条（hidden_before_id，这之前的对这个人不再显示）。
CREATE TABLE IF NOT EXISTS parcel_dm_reads (
  player_id         uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  peer_id           uuid NOT NULL REFERENCES players(id) ON DELETE CASCADE,
  last_read_id      bigint NOT NULL DEFAULT 0,
  hidden_before_id  bigint NOT NULL DEFAULT 0,
  PRIMARY KEY (player_id, peer_id),
  CHECK (player_id <> peer_id)
);
CREATE INDEX IF NOT EXISTS parcel_dm_reads_peer ON parcel_dm_reads(peer_id);
-- 最后在线：社交连接断开的时间，只给好友看（“Last seen …”）。
CREATE TABLE IF NOT EXISTS parcel_social_seen (
  player_id     uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  last_seen_at  bigint NOT NULL
);

-- 动态农场好友组队语音（SEN-C-541；方案 docs/plans/C-534.md 第二节）。队伍只在服务端内存里，不存库。只加表、换一条约束，
-- 旧版本服务端忽略它们；都随 players 级联删除。
-- 举报理由加 offensive_voice（Offensive voice chat）：不录音，所以没有原文；place 是 df-voice:<队伍编号>，layer 是举报时对方
-- 在这个队里待了多少秒。约束换成带新理由的一条（可重复执行）。
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'parcel_reports'::regclass AND conname = 'parcel_reports_reason_v3') THEN
    ALTER TABLE parcel_reports DROP CONSTRAINT IF EXISTS parcel_reports_reason_check;
    ALTER TABLE parcel_reports DROP CONSTRAINT IF EXISTS parcel_reports_reason_v2;
    ALTER TABLE parcel_reports ADD CONSTRAINT parcel_reports_reason_v3
      CHECK (reason IN ('offensive_name', 'harassment', 'cheating', 'other', 'offensive_message', 'offensive_voice'));
  END IF;
  -- 回滚到旧版本服务端时，它的 schema.sql 会在已有 v3 的表上加回 v2；再升级回来时在这里去掉，否则 offensive_voice 写不进去。
  ALTER TABLE parcel_reports DROP CONSTRAINT IF EXISTS parcel_reports_reason_v2;
END $$;
-- 禁语音：每人一行，muted_until 之前拿不到语音证、不能邀请或进队。结构和 parcel_chat_mutes 一样，两张表分开记、分开解
-- （文字禁言不挡语音，禁语音不挡文字）。运维命令（src/ops/chat_mutes.ts 的 voice 用法）和多人举报自动禁语音（created_by = 'auto'）
-- 写这里；到期的行留到举报保留期过了再删。
CREATE TABLE IF NOT EXISTS parcel_voice_bans (
  player_id    uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  muted_until  bigint NOT NULL,
  reason       text NOT NULL CHECK (length(reason) BETWEEN 1 AND 200),
  created_at   bigint NOT NULL,
  created_by   text NOT NULL CHECK (length(created_by) BETWEEN 1 AND 32)
);
-- 年龄页的答案（满 14 岁过了 / 没过，不记出生年份）：客户端答完年龄页后报上来，换设备不用再问。没答过没有这一行；
-- 答过“没过”的不能再改成“过”。年龄门开着时，没有“过”的拿不到语音证、不能邀请或进队。
CREATE TABLE IF NOT EXISTS parcel_age_answers (
  player_id    uuid PRIMARY KEY REFERENCES players(id) ON DELETE CASCADE,
  age_ok       boolean NOT NULL,
  answered_at  bigint NOT NULL
);

-- 一次性数据迁移的执行记录（SEN-C-600 起）：每项一行，和改数据在同一个事务里写入；已有这一行的迁移不再执行。
-- detail 记执行时改了多少（例如老存档动物只留一只：改了几块地、几栋、删了几只、删了几份还没下的产物）。只加表，旧版本忽略它。
CREATE TABLE IF NOT EXISTS data_migrations (
  id          text PRIMARY KEY,
  applied_at  bigint NOT NULL,
  detail      jsonb NOT NULL DEFAULT '{}'::jsonb
);

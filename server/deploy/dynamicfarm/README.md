# 动态农场正式服部署材料（C-96）

**状态：只准备，未部署。** 部署由 C-97 的主机操作员按本文执行。主机费用和正式建库开工前，先请所有者本人批准。准备过程中没有登录任何服务器。

**C-101 更新**：本目录的 compose 已改为开放邮箱注册和 Google 登录。正式服重新部署之前仍是只用邀请账号。重新部署要所有者本人同意，部署前先在 `.env` 填好 `SMTP_URL`、`MAIL_FROM`，并确认 Google Cloud 里已有动态农场安卓包的 Android 客户端。

## 部署的是什么

- **服务**：Journey 服务端（`server/`，镜像用 `server/Dockerfile` 构建）。动态农场用到的是地块认领、地块存档、市场（出售）和木匠（领蓝图），接口见 [docs/plans/C-31.md](../../../docs/plans/C-31.md)。Journey 的其它接口仍在，同样要账号。
- **隔离**：独立的 compose 项目 `dynamicfarm`（`compose.yml`），里面是 app 和 PostgreSQL 16。
  - 数据卷 `dynamicfarm_pgdata`，网络 `dynamicfarm_default`，都是本项目自己的。
  - 不加入 P0 或旧 farm 的网络，不挂它们的卷，不连 P0 演示服的数据。
  - 只有 app 在主机回环地址 `127.0.0.1:3160` 发布端口；数据库不发布端口。
- **正式配置**：以下设置写死在 `compose.yml`，`.env` 里写同名项不生效。`ops.sh check` 发现 `.env` 里有这些项会拒绝。
  - 开放邮箱注册（`ACCOUNT_SIGNUP=open`，C-101），邀请账号照常登录。注册后发验证码，找回密码和站外删号也发验证码，所以 `SMTP_URL`、`MAIL_FROM` 是 `.env` 必填项；`ops.sh check` 和 `deploy` 缺它们会拒绝（备份、回滚、恢复不查）。
  - Google 登录开启（C-101）：`GOOGLE_CLIENT_IDS` 写死为正式包实际使用的 OAuth Web 客户端 ID（`project.godot` 的 `sensen/auth/google_web_client_id`，所有者的正式 Google Cloud 项目，870347303349 开头；不是秘密），两边不一致时 `server/test/ops/dynamicfarm.test.ts` 和 `tools/android/test_worker_apk.py` 会失败。手机上能拿到令牌，还要求同一个项目里有包名 `com.gensen.mapfarm`（C-142 改名）加签名证书 SHA-1 的 Android 客户端，这一项由所有者在 Google Cloud 控制台配置（C-172 已建好正式包和内部包 `com.gensen.mapfarm.internal` 的两个客户端）。
  - **正式服主机实际用的是 `compose.production.yml`（SEN-C-586）**：所有者在 Q-243 定了正式服先只开邮箱注册，主机上的 `compose.yml` 把 `GOOGLE_CLIENT_IDS` 置空（Google 登录回 503 `GOOGLE_UNAVAILABLE`，冒烟按配置核对它关着）。`compose.production.yml` 就是这份主机版本：和 `compose.yml` 只差 `GOOGLE_CLIENT_IDS: ""` 这一行，部署时把它复制成主机部署目录里的 `compose.yml`，并按它的 sha256 比对主机文件。改 `compose.yml` 时同步改它，`server/test/ops/dynamicfarm.test.ts` 会比对两者。主机替换步骤和核对命令见 [docs/plans/C-586.md](../../../docs/plans/C-586.md)。正式服要开 Google 登录时另行拍板，到时直接换回 `compose.yml`。
  - Apple 登录关闭，返回 503 `APPLE_UNAVAILABLE`。
  - 以后要回到只用邀请账号：把 `ACCOUNT_SIGNUP` 改回 `closed` 再部署，邮箱注册和 Google 首次登录建号都回 403 `SIGNUP_CLOSED`，已有账号照常登录。
  - 没有游客入口（`GUEST_ACCOUNTS=closed`，C-146）：`/v1/auth/anonymous` 对新安装和已有游客一律回 403 `GUEST_CLOSED`，不建游客号；之前发出的游客 token 不再算登录（回 401 `UNAUTHENTICATED`）。已有的游客号按所有者在 Q-265 的选择删除，见下文“删除游客号”。
  - “放弃并重选”关闭：返回 403 `RESELECT_DISABLED`。
  - 不用 QA 固定验证码和 QA 玩家，验证码不写进日志。
  - Journey 的邀请码组队语音关闭（SEN-C-536）：`LIVEKIT_URL`、`LIVEKIT_API_KEY`、`LIVEKIT_API_SECRET` 在 `compose.yml` 里钉成空值，三项全空时服务端不开语音；同一套语音的 `LIVEKIT_ADMIN_URL`、`LIVEKIT_MODE`、`VOICE_NAMESPACE` 也一并钉空。`/v1/online/voice/join`、`heartbeat`、`leave` 回 503 `VOICE_UNAVAILABLE`，`/v1/online/status` 的 `voice.available` 是 `false`。原因：本服跑的是 Journey 服务端，Journey 的 `/v1/online/party`、`/v1/online/voice` 也挂着；这套语音只凭邀请码入队，不经过好友、年龄门和禁语音，一填这三项就会对动态农场的玩家开放（见 SEN-C-534 语音方案第 2.6 节）。`.env` 里写了也不生效，`ops.sh check` 发现这六项中任一项（含值为空、前面带 `export` 的写法）会拒绝。动态农场以后要开语音，走它自己的方案和开卡，不靠往 `.env` 里填这几项。
- **好友关闭（SEN-C-551）**：正式服 `.env` 不写 `PARCEL_FRIENDS`（或留空），好友就是关的：不挂 `/v1/parcels/friends` 的 6 个接口（回 404），进码头、驿站和农场拜访房间时不读好友表，举报理由 `offensive_message` 回 400 `SCHEMA`；码头、驿站、拜访、表情、屏蔽和其它举报理由照常。启动日志最后是 `friends=off`。原因：客户端还没有好友入口，对外隐私政策也还没有好友段落。好友上线时由对应的发版卡在政策发布后往 `.env` 写 `PARCEL_FRIENDS=1` 再重启，日志变成 `friends=200/50/20/7d`（当前上限和被拒绝的申请保留天数）。`PARCEL_FRIENDS` 只能是 0 或 1，其它值服务端拒绝启动。
- **数据**：从空库开始，不搬内网测试服的数据（C-95#5）。

## 入口路径

建议客户端（C-98）连 `https://farm.sensenjoy.cn/dynamicfarm/v1`，健康检查是 `…/dynamicfarm/v1/healthz`。最终地址以 C-97 实际接入的为准。

入口反向代理归美西迁移方。把下面这段加进 `farm.sensenjoy.cn` 的站点块，放在兜底转发之前：

```
handle_path /dynamicfarm/* {
    reverse_proxy 127.0.0.1:3160
}
```

`handle_path` 会去掉 `/dynamicfarm` 前缀，app 收到的是 `/v1/…`。联机用的 WebSocket（Journey 的 `/v1/online`，动态农场码头、驿站房间的 `/v1/parcels/online`，C-326；好友在线状态和私聊的社交连接 `/v1/parcels/social`，SEN-C-523）走同一条转发。房间的开关和部署核对见 [docs/plans/C-326.md](../../../docs/plans/C-326.md)；农场拜访（访客房间 `df-farm:…`、只读视图和“允许拜访”开关，随 `PARCEL_ONLINE` 一起开关，新表启动时自动建）见 [docs/plans/C-390.md](../../../docs/plans/C-390.md)。

- **代理在主机上**：连 `127.0.0.1:3160`。app 看到的来源是本项目网段的网关，默认 `172.30.96.1`，`TRUSTED_PROXIES` 填这个地址。
- **代理在容器里**：把代理容器加入 `dynamicfarm_default` 网络，转发到 `dynamicfarm-app-1:3000`，`TRUSTED_PROXIES` 填本项目网段（默认 `172.30.96.0/24`）。

接好以后要确认 app 记下的是玩家的地址，而不是代理的地址：临时在 `.env` 加 `HTTP_LOG=1` 后重启 app，看日志里请求的 `remoteAddress`，确认完删掉。地址不对时，所有玩家会共用一份登录限流额度。

## 必需配置项（只列名字）

值只放在主机的 `.env` 里（0600），不进仓库、不进卡片。模板见 `env.example`。

| 类别 | 名字 |
|---|---|
| `.env` 必填 | `POSTGRES_PASSWORD`、`TOKEN_PEPPER`、`TRUSTED_PROXIES`、`INVITE_EMAIL_DOMAIN`、`PG_IMAGE`、`AGE_RECIPIENT`、`SMTP_URL`、`MAIL_FROM`（后两项 C-101 起必填，含发信密码，只放 `.env`） |
| `ops.sh deploy` / `rollback` 写入，不要手改 | `APP_IMAGE`、`APP_IMAGE_ID`、`GIT_SHA` |
| `.env` 选填 | `DF_HOST_PORT`、`DF_SUBNET`、`DF_BACKUP_DIR`、`DF_BACKUP_KEEP`、`DF_MIN_VERSION` / `DF_UPDATE_URL`（最低版本门的下限，不写为关；平时用 `ops.sh gate`，见下文“最低版本门”；SEN-C-749）、`PARCEL_IDLE_RECLAIM_DAYS`（游客地块闲置多少天收回，不写为 30，0 为不收回；C-100）、`ANONYMOUS_SIGNUPS_PER_NETWORK_HOUR` / `ANONYMOUS_SIGNUPS_PER_BLOCK_HOUR` / `ANONYMOUS_SIGNUPS_PER_HOUR`（每小时新建匿名玩家的上限：每个网络、每个 IPv6 /48、合计，不写为 10 / 50 / 1000；C-120）、`PARCEL_STARTER_ZONE`（起步区，不写按配置文件、0 关、1 开；C-130）、`LOGIN_ATTEMPTS_PER_NETWORK_15MIN` / `LOGIN_ATTEMPTS_PER_ACCOUNT_15MIN` / `LOGIN_TRUSTED_NETWORK_DAYS`（密码尝试：每个邮箱每个网络、每个邮箱来自没登录过的网络合计，不写为 10 / 10；登录过的网络记 90 天；C-132）、`MAIL_PER_RECIPIENT_HOUR` / `MAIL_PER_RECIPIENT_DAY` / `MAIL_PER_HOUR` / `MAIL_PER_DAY`（验证信：每个收件邮箱、整个服务，不写为 5 / 10 / 200 / 1000；C-132）、`MIXPANEL_PROJECT_TOKEN` / `MIXPANEL_API_HOST`（产品分析上报，两项都填才开，不填不上报；见下文“产品分析（Mixpanel）”；C-203）、`MIXPANEL_GDPR_TOKEN`（删号时同步删除 Mixpanel 数据用的 GDPR OAuth 令牌，只能和前两项一起填；C-205）、`PARCEL_ONLINE`（码头、驿站联机房间，不写为开，0 关；C-326）、`PARCEL_REPORT_RETENTION_DAYS`（房间举报保留天数，不写为 365，0 为不删；C-330。隐私政策对外写的是 365 天：改值前先改 `docs/legal/dynamic-farm-privacy.md` 并重新发布，再改 `.env`；C-378）、`PARCEL_FRIENDS`（好友开关，不写或空为关，1 开，0 关，其它值拒绝启动；正式服不写，见上文“好友关闭”；SEN-C-551）、`PARCEL_FRIENDS_MAX` / `PARCEL_FRIEND_PENDING_MAX` / `PARCEL_FRIEND_REQUESTS_PER_DAY`（好友上限、发出的待处理申请上限、每人每天发出的申请数，不写为 200 / 50 / 20；好友开着时启动日志最后的 `friends=` 显示当前值，关着时是 `friends=off`；SEN-C-522）、`PARCEL_FRIEND_DECLINED_DAYS`（被拒绝的申请对发起方仍显示“已申请”的天数，到期清掉、可以重发，不写为 7，1–365；SEN-C-564）、`CHAT_BLOCKLIST_FILE`（聊天词表，不写为镜像里的 `server/data/chat_blocklist.txt`，读不到拒绝启动；C-521）、`CHAT_BLOCK_CONTACTS`（聊天里拦链接、邮箱、7 位以上数字，不写为 1，0 为不拦；C-521）、`CHAT_AUTO_MUTE_REPORTERS`（24 小时内几个不同的人以骚扰或不当消息举报同一人就自动禁言 24 小时，不写为 3，0 为不自动禁言；C-521）、`PARCEL_DM_RETENTION_DAYS`（私聊保留天数，不写为 30，1–3650；SEN-Q-835 D2。隐私政策对外写保留期：改值前先改政策并重新发布；SEN-C-523）、`PARCEL_SOCIAL_MAX_CONNECTIONS`（社交连接同时连着的上限，超过的回 503、客户端照常玩，不写为 2000；社交连接跟 `PARCEL_FRIENDS` 走，好友关着时不挂；启动日志最后的 `dm_retention_days=`、`social_max=` 显示当前值，好友关着时是 `social_max=off`；SEN-C-523）、`CHAT_TERMS_VERSION`（聊天前要同意的使用条款版本，1–9999 的整数，不写为 1；升上去以后所有人第一次聊天前要再同意一次；C-526。开语音 `DF_VOICE=1` 时不写为 2，写了也不能低于 2：第 2 版条款写了语音，跟语音一起上线，见 `docs/legal/dynamic-farm-terms.md`；SEN-C-559）、`CHAT_TERMS_URL`（条款页面地址，https，不写为空，客户端只显示文字、不带链接；正文和地址由合规卡定；C-526）、`PARCEL_CHAT_AGE_GATE`（私聊和房间频道发言前查服务端存的年龄页答案，没有记录或没过回 `AGE_GATE`；收也查：这样的账号进房不给频道、收不到同层的发言，私聊发给他不存不推，SEN-C-782；读也查：读私聊历史回 `AGE_GATE`、好友面板不带最近一条的原文，SEN-C-785；不写为开，0 关，其它值拒绝启动；启动日志的 `chat_age_gate=` 显示当前值；SEN-C-720）、`DF_LIVEKIT_URL` / `DF_LIVEKIT_ADMIN_URL` / `DF_LIVEKIT_API_KEY` / `DF_LIVEKIT_API_SECRET` / `DF_VOICE_NAMESPACE`（动态农场自己的语音，五项都填或都不填，见下文“动态农场语音”；SEN-C-556） |
| `compose.yml` 写死 | `ACCOUNT_SIGNUP`、`GUEST_ACCOUNTS`、`GUEST_WRITES`、`PARCEL_GUEST_WRITES`、`DYNAMIC_FARM_RESELECT`、`DYNAMIC_FARM_DEBUG_COINS`、`GOOGLE_CLIENT_IDS`、`APPLE_BUNDLE_IDS`、`QA_EMAIL_DOMAIN`、`QA_EMAIL_CODE`、`QA_PLAYER_IDS`、`EMAIL_LOG_CODES`、`LIVEKIT_URL`、`LIVEKIT_API_KEY`、`LIVEKIT_API_SECRET`、`LIVEKIT_ADMIN_URL`、`LIVEKIT_MODE`、`VOICE_NAMESPACE`（钉成空值，语音关闭）、`NODE_OPTIONS`、`DATABASE_URL` |
| 开语音时才写 | `DF_VOICE`（语音开关，只认一行 `DF_VOICE=1`，别的写法 `ops.sh check` 拒绝；开着时还要几项配套，见下文“好友组队语音”；SEN-C-739） |
| 只在操作员一侧，恢复加密备份时用 | `AGE_IDENTITY`（age 私钥文件的路径；私钥不放在服务器上） |

## 主机资源需求

括号里的数字来自本机演练（3 个邀请账号、2 块地），只作参考。

| 项 | 需求 |
|---|---|
| 内存 | app 上限 768 MB（演练常驻约 250 MB），PostgreSQL 上限 512 MB（演练约 90 MB）。合计预留约 1.3 GB |
| CPU | app 上限 1 核；平时空闲，认领和存档都是单条 SQL 事务 |
| 磁盘 | 每个版本的镜像约 0.5 GB，保留当前版和上一版 → 约 1 GB；库（演练 8.4 MB，每块地的存档只有几 KB）；本机备份 14 份（演练每份加密后约 36 KB）。合计预留 5 GB 足够 |
| 端口 | 只占 `127.0.0.1:3160`（`DF_HOST_PORT` 可改） |
| 出网 | C-37：app 要能用 HTTPS 访问地块数据集的托管地址（`assets/farm/data/dynamic_farm_datasets.json`，现为 `oss2.sensenjoy.cn`）。启动后先后取 r8、r6 的 manifest（各约 15 MB，取时内存临时涨一两百 MB，常驻约 45 MB），之后按地块取几 KB 的农场文件并缓存。取不到时认领、放建筑、开垦、外围采集、清院子杂物（C-354）回 503 `GEOMETRY_UNAVAILABLE`，其它命令不受影响；日志里有 `parcel geometry:` 开头的行 |
| 软件 | Docker 和 compose v2、curl、`sha256sum`、age |

P0 正式服那台机器还剩多少资源没有核过。C-97 开工前先看 `free -m`、`df -h`、`docker stats --no-stream` 和 `uname -m`（镜像要按主机架构构建）。不够时，加主机的费用先请所有者批。

## 首次部署（空库）

1. **构建镜像**：在能构建的机器上、仓库根目录执行，`<sha>` 写要部署的完整提交号。
   ```
   git checkout <sha>
   docker build --platform linux/amd64 -f server/Dockerfile -t dynamicfarm-server:<sha> .
   docker image inspect --format '{{.Id}}' dynamicfarm-server:<sha>      # 记下镜像 ID
   docker save dynamicfarm-server:<sha> | gzip > dynamicfarm-<sha>.tar.gz
   sha256sum dynamicfarm-<sha>.tar.gz                                   # 记下压缩包哈希
   ```
   主机是 arm64 时，把 `--platform` 改成 `linux/arm64`。
2. **建部署目录**：主机上建 `/opt/dynamicfarm`（0700），放 `compose.yml`、`ops.sh`、`env.example`。照 `env.example` 写 `.env`，`chmod 600`，填齐必填项。`POSTGRES_PASSWORD` 用 `openssl rand -hex 24` 生成，`TOKEN_PEPPER` 用 `openssl rand -hex 32` 生成。
3. `./ops.sh check`：核对 `.env` 和 compose 配置。
4. `./ops.sh load dynamicfarm-<sha>.tar.gz <压缩包哈希>`：先核对哈希再 `docker load`，打印出的镜像 ID 要和第 1 步记下的一致。
5. `./ops.sh deploy <sha> <镜像ID>`，依次做这几件事：
   - 核对镜像 ID；
   - 起数据库（容器第一次启动时按 `POSTGRES_DB` 建出空库 `sensen_dynamicfarm`）；
   - 用镜像里的 `schema.sql` 建表；
   - 起 app，等健康检查报出这个提交号。
6. **接入口**：按上面的“入口路径”接好，然后走正式入口跑一遍冒烟：`./ops.sh smoke https://farm.sensenjoy.cn/dynamicfarm/v1`。
7. **建邀请账号**：见下文“邀请账号”。
8. **定时备份**：在主机 crontab 加一行 `30 3 * * * /opt/dynamicfarm/ops.sh backup >> /opt/dynamicfarm/backup.log 2>&1`，照抄即可。cron 的 PATH 只有 `/usr/bin:/bin`，`ops.sh` 开头会自己补上 `/usr/local/sbin`、`/usr/local/bin`、`/usr/sbin`、`/sbin`、`/snap/bin`，装在这些地方的 docker（compose 是它的插件）和 age 都找得到。装在别处时，在 crontab 里这一行上面加一行 `PATH=<docker 和 age 所在目录>:/usr/bin:/bin`。异地副本交给主机现有的备份方案（美西的备份归迁移方），复制的是 `backups/` 下的 `*.dump.age` 和同名的 `*.counts`。

`ops.sh` 的每一步都单独运行，出错就停下，不会自动回滚。会改东西的步骤（`load`、`deploy`、`init-db`、`rollback`、`backup`、`restore`）互斥：同时只能跑一个，另一个直接报错退出（例如定时备份撞上手工部署）。步骤被强行杀掉留下的锁目录 `.ops.lock`，确认没有 `ops.sh` 在跑后手工删掉。

## 升级

先 `ops.sh load`，再 `ops.sh deploy <新提交号> <新镜像ID>`。库里已有数据时，部署前会自动备份一份，标签是 `pre-<新提交号前 12 位>`。表结构只加不改（`schema.sql` 全是 `IF NOT EXISTS`），app 启动时也会再执行一遍。

## 回滚

- **只换回镜像**：`./ops.sh rollback`，回到部署当前版本那一刻正在跑的那一版（按 `releases.log`，deploy 和 rollback 记录都算；例如 A → B → 回滚到 A → C，再回滚回到 A，不会回到 B）；也可以写明 `./ops.sh rollback <提交号>`。已经回滚过一次时（最后一条记录是回滚），必须写明提交号，脚本不猜。新版加的表和列会留着，旧版不读它们，照常工作。
- **连数据一起回到升级前**：
  ```
  AGE_IDENTITY=<私钥文件> ./ops.sh rollback <旧提交号> --restore backups/dynamicfarm-<时间>-pre-<新版前12位>.dump.age
  ```
  这份备份之后写入的数据（新的认领、存档）都会丢，先约好停服时间。恢复前，脚本会再把当前的库备份一份，标签是 `pre-restore`。
- **脚本不可用时**：把 `.env` 里 `APP_IMAGE`、`APP_IMAGE_ID`、`GIT_SHA` 三行改回上一版（`releases.log` 里有），再执行 `docker compose -f compose.yml --env-file .env up -d --no-deps app`。

## 备份与恢复

`./ops.sh backup [标签]` 依次做这几件事：

1. `pg_dump -Fc`。
2. 在同一个数据库实例里建临时库 `sensen_dynamicfarm_verify`，真恢复一遍，从恢复出来的库算行数和指纹，写进同名的 `.counts`，然后删掉临时库。指纹包括账号、玩家、认领的条数，以及账号和地块存档的 md5。
3. 用 `AGE_RECIPIENT` 加密成 `.dump.age`，删掉明文（备份里有邮箱和密码哈希，一律加密）。中途失败时，写了一半的文件在退出时删掉。
4. 不带标签的（定时备份）本机保留最近 `DF_BACKUP_KEEP` 份（默认 14）。带标签的（部署前 `pre-<提交号>`、恢复前 `pre-restore`、手工加的标签）不参与轮换，回滚时要用；确认升级没问题、不再需要后，连同同名 `.counts` 手工删掉。

所有文件都是 0600，目录是 0700。

`AGE_IDENTITY=<私钥文件> ./ops.sh restore <备份> --confirm-drop` 依次做这几件事：

1. 读出 `.counts`，把备份解密到备份目录里的临时文件；停 app。
2. 先把当前的库备份一份（标签 `pre-restore`）。这一份不做轮换，不会删掉正要恢复的备份。
3. 删库、重建。
4. `pg_restore`。
5. 核对行数和指纹，必须和 `.counts` 完全一致，不一致就让 app 保持停止。
6. 起 app，等健康检查通过。

解密出来的明文在脚本退出时删掉。私钥只在恢复时临时带到主机，用完即删。

## 老存档动物只留一只（SEN-C-600）

所有者在 SEN-C-592#3 定了老玩家棚子里的动物删到只留一只（原话：“老玩家的动物移除进保留一只(当前是内部测试可以修改玩家存档)”）。从带这项改动的镜像起：

- **什么时候跑**：app 启动、开始接请求之前自动跑一次（`server/src/parcels/livestock_trim.ts`，`index.ts` 在建表之后调用），不用另外执行命令。正式服和测试服谁先部署这一版，谁就在那次启动时跑。
- **改什么**：`parcel_claims` 里每块地的每栋养殖建筑（鸡棚、牛棚、羊圈，存档里带 `animals` 的）只留第一只；删掉的那几只喂过、还没下的蛋、奶、羊毛一起删，不退饲料；地上已经下了的不论是哪只下的都留着，照样能捡；第一只正在产的照常产。改过的地块 `farm_version` 加 1（在线的客户端会重新读档）。`parcel_reclaims`（收回地块的存档）不改。
- **只跑一次**：执行记录写在 `data_migrations` 表（编号 `sen-c-600-livestock-one`，`detail` 里是改了几块地、几栋、删了几只、删了几份还没下的产物），和改存档在同一个事务里提交。表里已有这一条就什么都不做，所以重启、回滚后再部署都不会再删玩家之后买的动物。中途出错整体回滚、app 起不来（日志里有报错），修好后再部署会重跑。
- **执行前备份**：`ops.sh deploy` 在库里有数据时先自动备份（标签 `pre-<新提交号前 12 位>`），这份就是迁移前的存档，**确认这份备份生成成功（`ops.sh status` 能看到、`.counts` 在）再往下走**；`deploy` 报备份失败就停下，不要绕过。测试服（`/opt/sensen-journey-test`）不用 `ops.sh` 部署时，先按它自己的流程手工备份一次库再换镜像。
- **核对**：启动日志里有一行 `livestock trim (SEN-C-600): N parcel(s), …`（已经跑过的库没有这一行）；也可以查 `SELECT applied_at, detail FROM data_migrations WHERE id = 'sen-c-600-livestock-one'`。
- **回滚**：
  - 只换回旧镜像（`./ops.sh rollback`）**不会**把删掉的动物放回来：旧版照常读一只动物的棚子，没有影响，`data_migrations` 留着、旧版不读它。之后再部署新版不会再删。
  - 要连动物一起回到迁移前：用部署前那份备份恢复，`AGE_IDENTITY=<私钥文件> ./ops.sh rollback <旧提交号> --restore backups/dynamicfarm-<时间>-pre-<新版前12位>.dump.age`（见上面“回滚”）。这份备份之后的所有写入（包括买的动物、新的认领和存档）都会丢，先约好停服时间。恢复后表里没有执行记录，再部署新版会重新跑一次迁移。

## 邀请账号

邀请账号是普通的邮箱加密码账号。客户端在现有登录面板用“邮箱 + 密码”登录（`/v1/auth/email/login`）。邮箱形如 `df-k3mq7hxa@<INVITE_EMAIL_DOMAIN>`，只当登录名用，不收信。密码形如 `k3mq-7hxa-pt2d-wz9e`，不含容易看错的字符。库里只存密码的 scrypt 哈希。

| 操作 | 命令（在操作员自己的机器上执行） |
|---|---|
| 建一批 | `ssh <主机> '/opt/dynamicfarm/ops.sh invites create --count 20 --batch wave-1' > <受控目录>/dynamicfarm-wave-1.csv` |
| 列出（不含密码） | `ssh <主机> '/opt/dynamicfarm/ops.sh invites list [--batch wave-1]'` |
| 忘了密码，重置 | `ssh <主机> '/opt/dynamicfarm/ops.sh invites reset --email <邮箱>' > <受控目录>/reset.csv`（同时作废这个账号的全部登录令牌） |
| 停用 | `ssh <主机> '/opt/dynamicfarm/ops.sh invites disable --email <邮箱>'`（不能再登录，登录令牌作废；地块和存档保留） |

重置和停用之后，旧令牌发出的 HTTP 请求立即被拒。工具在 app 进程外运行，关不掉已经连着的联机（WebSocket）连接：它会保持到对方断线重连；要立刻断开，就重启 app（`docker compose -f compose.yml --env-file .env restart app`）。

- **输出位置**：`create` 和 `reset` 输出的 CSV（`email,password,batch`）含密码，只写到重定向的地方。标准输出是终端时，`ops.sh` 在连库之前就拒绝。不要在服务器上落文件，不要贴进卡片、仓库或聊天。
- **受控存储**：所有者指定的密码库或加密目录。导入之后删掉本地的 CSV。
- **发给玩家**：由所有者本人发（C-95#5）。
- **直接调工具**：`tools/invite_accounts.ts` 也可以直接用。用 `--out <新文件>` 时，文件必须是新建的（0600），而且不能在 Git 工作区里。

## 删除游客号

所有者在 Q-265 选了删除所有游客号和它们的地块、进度（C-146）。游客号是 `players` 里没有账号（`user_id` 为空）、`install_key_hmac` 是安装密钥 HMAC（64 位十六进制）的行；邮箱账号、邀请账号和预置农场的系统玩家都不会被选中。一并删除的是这些玩家的登录令牌、Journey 农场（含建农场记录、命令记录、访客快照）、联机座位、地块和地块存档、收回地块的存档，以及涉及他们的房间屏蔽和举报（C-330；房间只认账号，正式服上应为 0 条）、拜访开关（C-390）、好友四张表（SEN-C-522；好友只认账号，应为 0 条，备份格式 `sensen-guest-backup/4`）、聊天禁言（C-521；游客不能聊天，应为 0 条，备份格式 `sensen-guest-backup/5`）、聊天条款同意记录（C-526；只有账号能同意，应为 0 条，备份格式 `sensen-guest-backup/6`）、私聊三张表（SEN-C-523；私聊只在账号好友之间，应为 0 条，备份格式 `sensen-guest-backup/7`）和禁语音、年龄答案两张表（SEN-C-541；语音只认账号，应为 0 条，备份格式升到 `sensen-guest-backup/8`）。C-330 之前做的备份（格式 `sensen-guest-backup/1`）照常能核对、删除和恢复，缺的两张表按空处理。库里出现别的表引用这些表时，工具拒绝运行。

| 步骤 | 命令（在主机部署目录） |
|---|---|
| 预演（只看不删） | `./ops.sh guests plan`：列出每张表会删的条数和保留的账号玩家数，不改数据 |
| 删除 | `./ops.sh guests purge --confirm-delete` |
| 恢复 | `AGE_IDENTITY=<私钥文件> ./ops.sh guests restore <backups/dynamicfarm-guests-….txt.age> --confirm-restore` |

`purge` 的顺序，任何一步失败都停下，什么都不删：

1. 整库备份（标签 `pre-guest-purge`，同“备份与恢复”，试恢复核对后加密）。
2. 游客数据单独备份到主机上的明文临时文件，`verify` 核对格式、SHA-256 和每张表的条数。
3. 用 `AGE_RECIPIENT` 加密成 `backups/dynamicfarm-guests-<时间>.txt.age`。
4. 把同一份备份交给工具删：工具锁住这些表，重新取一遍游客数据，必须和备份逐字节相同才删（备份之后有人登录、存档就不删，重跑一次即可）；删完核对每张表删掉的条数等于备份条数、账号玩家和系统玩家一条没少，不对就整体回滚。
5. 删掉明文临时文件，只留 `.age`。

恢复把备份里的行原样插回，再核对和备份逐字节相同才提交；那块地已经被别人认领等冲突时整体回滚，库保持原样。整库备份 `pre-guest-purge` 仍可按“备份与恢复”整体恢复。

工具也可以直接用（`tools/guest_purge.ts plan | backup --out <新文件|-> | verify | purge | restore`，只连 `DATABASE_URL`），`purge` 和 `restore` 要写 `--confirm-database <库名>`。正式服上实际删除随正式服部署（H-71）另行确认，由主机操作员执行。

## 老存档清档（C-751）

动态农场方案最终版第 15 节 R49（所有者 SEN-Q-1164 第 1 点、SEN-Q-1201 选 A）：新规则上线的那一版一次清完，农场从头来，家和衣柜留着，不分批、不做新旧并存。本节只是工具；在正式服哪一版、哪天执行由所有者另行确认，由主机操作员执行，并提前在游戏里公告。

- 清掉：每块已认领地块（`parcel_claims`）和闲置回收归档的存档（`parcel_reclaims`）的农场存档整份换成新档——农场等级、金币、背包、建筑、作物、动物、掉落、厨房和厨房升级、委托、钓鱼、披萨店进度和存档里任何别的字段（以后加的仓库、加工队列、技能经验也一样）。下次进入自家地块时首次赠品和一次性补发照新玩家重新发。
- 留下：认领行本身（哪块地归谁、数据集、中心点、认领时间），所以地块归属和城市 3D 楼的认领同步（SEN-C-725）不变；衣柜（买过的装扮部件 `parts_bought`、保存的穿搭 `outfit`）从旧档挑出来放回新档。别的表一张不碰：账号和登录、名字、好友、聊天、屏蔽、举报、禁言、语音封禁、年龄回答、串门设置。
- 新档带换代号 `generation`（第一次清是 1，之后每清一次加一）。客户端读到的换代号和设备上记的不同，就清掉设备上这块地的引导标记（`modules/dynamic_farm/parcel_generation.gd`）。

运维开关写在 `.env`（不写按默认）：

| 开关 | 取值 | 默认 |
|---|---|---|
| `PARCEL_WIPE_BACKUP` | `1` 清档前整库备份并单独备份地块存档；`0` 不备份直接清 | `1` |
| `PARCEL_WIPE_BACKUP_DAYS` | 清档备份留几天，1–3650 | `30` |
| `PARCEL_WIPE_WARDROBE` | `keep` 衣柜留着；`coins` 买过的部件按 `wardrobe.prices` 现价折成新档金币（已下架的按 0），用到买来部件的穿搭一起去掉 | `keep` |

| 步骤 | 命令（在主机部署目录） |
|---|---|
| 演练（只统计、不写库） | `./ops.sh farm-wipe plan`：受影响的账号数（有账号的、游客）、各类数据条数、存档里的字段、衣柜件数、会用的换代号 |
| 清档 | `./ops.sh farm-wipe run --operator <执行人> --confirm-wipe` |
| 恢复到清档前 | `AGE_IDENTITY=<私钥文件> ./ops.sh farm-wipe restore <backups/dynamicfarm-farm-wipe-….txt.age> --operator <执行人> --confirm-restore` |
| 删过期的清档备份 | `./ops.sh farm-wipe prune`（每次清档后也自动跑一次） |
| 运行记录 | `./ops.sh farm-wipe runs`：每次清档、恢复的执行人、时间、开关、各类条数和备份指纹（表 `parcel_farm_wipes`） |

`run` 的顺序（`PARCEL_WIPE_BACKUP=1` 时），任何一步失败都停下，什么都不清：整库备份（标签 `pre-farm-wipe`）→ 地块存档备份到主机明文临时文件、`verify` 核对 → 用 `AGE_RECIPIENT` 加密成 `backups/dynamicfarm-farm-wipe-<时间>-keep<天>d.txt.age` → 把同一份备份交给工具：工具锁住两张表，重新取一遍，必须和备份逐字节相同才清（备份之后有人存档就不清，请在维护窗口里做）；清完核对每行都是新档、认领一行没少没换主人，写运行记录，不对就整体回滚 → 删掉明文，按文件名里的天数删过期的清档备份。

恢复：认领还在、还是同一个玩家的，存档恢复成清档前（版本号只增不减，拿着清档后版本的客户端会重新读档）；认领已不在、玩家还在、这块地也没人占的，整行插回；账号已删的不插回；这块地已归别人或他已有别的地块的算冲突，默认整体不恢复，确认后加 `--skip-conflicts` 跳过它们。清档后才认领的地块不动。

工具也可以直接用（`tools/farm_wipe.ts plan | backup --out <新文件|-> | verify | wipe | restore | runs`，只连 `DATABASE_URL`，开关同上，也可用同名选项），`wipe` 和 `restore` 要写 `--confirm-database <库名>` 和 `--operator <执行人>`。

## 房间里的举报（C-330）

玩家在码头、驿站房间里举报别人时，服务端存一行到 `parcel_reports`：举报人、被举报人、理由（`offensive_name` / `harassment` / `cheating` / `other`，C-521 加 `offensive_message`；不收自由文字，这两种附服务端记下的原文，见“聊天禁言”）、房间编号和层号、举报时对方的昵称、时间。同一人对同一对象 24 小时只记一次，每人 24 小时最多 20 次。不发邮件，由人定期导出来看；处理先只有“重置昵称”和“停用账号”两种，由所有者执行（C-299#9 第 2 题）。

| 用途 | 命令（在主机部署目录） |
|---|---|
| 数一数（按理由） | `./ops.sh reports count [--days 30]` |
| 导出（每行一条 JSON） | `ssh <主机> '/opt/dynamicfarm/ops.sh reports export [--days 30 \| --since 2026-12-01]' > <受控目录>/reports.jsonl` |

- 导出含双方的玩家编号、账号编号（`users.id`）和昵称，只能重定向到受控存储，标准输出是终端时 `ops.sh` 拒绝。不要贴进卡片、仓库或聊天。
- 默认导出最近 365 天。保留期由 `.env` 的 `PARCEL_REPORT_RETENTION_DAYS` 定（不写为 365，0 为不删），app 启动时和之后每小时删掉更早的举报；启动日志最后的 `report_retention_days=` 显示当前值。
- 隐私政策（`docs/legal/dynamic-farm-privacy.md`）对玩家承诺举报保留 365 天后删除、删号时一并删除。要改 `PARCEL_REPORT_RETENTION_DAYS`（包括改成 0）时，先改政策并重新发布，再改 `.env` 重启 app；政策没改之前保持 365（C-378）。
- 屏蔽记录在 `parcel_blocks`（一行一个方向），没有保留期，解除屏蔽就删。删号时，这个账号的屏蔽、它提交的举报和针对它的举报都随账号一起删除。
- 好友（SEN-C-522）：好友在 `parcel_friends`（一对两行），申请在 `parcel_friend_requests`（30 天没处理自动删），拒绝记录在 `parcel_friend_declines`（7 天后自动删），每天发出的申请数在 `parcel_friend_quota`。屏蔽时两人的好友、申请和拒绝记录在同一个事务里删掉；删号时这四张表里这个账号的行随账号一起删除。新表启动时自动建，只加表。`PARCEL_FRIENDS` 关着时（正式服默认）这四张表是空的：没有接口写入，进房也不读；屏蔽时的删除和 30 天、7 天的定时清理照常跑。
- 私聊（SEN-C-523）：消息在 `parcel_dms`（只在好友之间，一条一行），读到哪一条在 `parcel_dm_reads`，最后在线时间在 `parcel_social_seen`。消息保留 `PARCEL_DM_RETENTION_DAYS` 天（不写为 30），app 启动时和之后每小时删掉更早的；删好友、屏蔽之后会话对两人隐藏，行留到保留期到了再删。删号时两人之间的消息随账号一起删除。在私聊里举报（理由 `offensive_message`、`harassment`）附这个会话里两个人的最近 5 条原文，`place` 是 `dm`；举报的原文跟举报一起保留 365 天。`PARCEL_FRIENDS` 关着时不挂社交连接，这三张表是空的，到期清理照常跑。新表启动时自动建，只加表。

导出文件的删除规则（C-378）。库里的举报按上面的保留期和删号规则删除，导出文件在操作员本机，服务端删不到，由人按下面做，保证导出不比库里留得久：

- 谁删：执行导出的人。导出只放在一个受控目录，文件名带导出日期（如 `reports-2026-12-01.jsonl`），不复制到别处，不放进会同步或备份的目录。
- 多久内删：处理完（看完、需要的重置昵称或停用账号做完）就删，最长不超过导出后 7 天。不把导出内容抄到别处留存。下次要看时重新导出，不留旧导出做对比。
- 删号后：服务端已删掉这个账号的举报，但删号前做的导出里还有。知道有人删号（例如处理删号请求）时，手上的导出立即删掉，需要时重新导出；其余情况旧导出最晚在导出后 7 天随上一条规则删掉。
- `ops.sh` 不在主机上留导出文件（导出只写到标准输出），所以没有自动清理；主机上不要把导出重定向到文件。

## 聊天禁言（C-521）

私聊和房间频道发言前，服务端按顺序核对：禁言 → 长短（1–200 字）→ 30 秒内重复 → 限流 → 词表和联系方式。禁言存在 `parcel_chat_mutes`（每人一行），服务端每条发言都查这张表，所以下面的命令马上生效，不用重启。被禁言的人私聊和频道都发不了，好友申请、表情、走动不受影响。

| 用途 | 命令（在主机部署目录） |
|---|---|
| 禁言 | `./ops.sh chat mute <玩家或账号编号> <小时数> <原因…> --by <操作人缩写>`（1–8760 小时；已在禁言中的改成这次的时长和原因） |
| 解除 | `./ops.sh chat unmute <玩家或账号编号>` |
| 列出（每行一条 JSON） | `ssh <主机> '/opt/dynamicfarm/ops.sh chat list [--all]' > <受控目录>/mutes.jsonl` |

- 编号用举报导出里的 `target_player` 或 `target_user`。`--by` 写人名缩写，不写凭据。
- 自动禁言：24 小时内有 3 个不同的人以 `harassment` 或 `offensive_message` 举报同一人，自动禁言 24 小时（`created_by` 是 `auto`），等人看；已有更长的禁言不缩短。人数由 `CHAT_AUTO_MUTE_REPORTERS` 定。`unmute` 可以提前解除。
- 列表含账号编号和昵称，同举报导出，只能重定向到受控存储，按上面“导出文件的删除规则”删。
- 到期的禁言行留到举报保留期（`PARCEL_REPORT_RETENTION_DAYS`）过了再删；删号时随账号一起删除。
- 举报理由 `offensive_message`（Offensive message）和 `harassment` 附原文：服务端从自己记下的发言里取举报人和被举报人两个人的话，最多 5 条，存进 `parcel_reports.context`，`reports export` 多一列 `context`。不收客户端传来的文字。`offensive_message` 跟好友开关走（SEN-C-551）：`PARCEL_FRIENDS` 不开时（正式服现在）回 400 `SCHEMA`，只有 `harassment` 附原文。

## 最低版本门（SEN-C-749）

新规则上线那一版要挡住旧客户端时用（SEN-C-748 的前置）。客户端在每个 `/v1/parcels` 请求、房间和社交连接的握手里带自己的 versionCode（`x-df-version`，打包时写进包里）；低于最低版本、或者不带版本号的（本卡之前的包都不带），服务端回 426 `{"ok":false,"code":"update_required","url":"<下载地址>"}`，新包收到后整屏提示 `Update required`，按 `Update` 打开下载地址。登录、账号（含删号）和 Journey 自己的接口不拦。做法照搬 P0 的门禁（`server/src/p0/gate.ts`）。

| 用途 | 命令（在主机部署目录） |
|---|---|
| 看现在的设置 | `./ops.sh gate show`：健康检查报的生效值（`df_min_version`，0 为关）、`.env` 下限、运行时文件和 `gate.log` 最近 5 行 |
| 开或改 | `./ops.sh gate min-version <版本号> [<下载地址>] --by <操作人缩写>`：不给下载地址就沿用原来的 |
| 关 | `./ops.sh gate min-version 0 --by <操作人缩写>` |

- 不重启：命令把 `{"min_version": N, "update_url": "…"}` 原子写进部署目录的 `gate/gate.json`（只读挂进 app 容器，`DF_GATE_FILE`），服务端 2 秒内重读，在容器日志记一行 `{"df_gate":"reloaded","from":…,"to":…}`；命令等健康检查报出新值才算完成，10 秒内没报出就报错。
- 留记录：每次改动在部署目录的 `gate.log` 记一行（UTC 时间、`--by`、改前、改后）。
- 没有下载地址时最低版本不生效（玩家被挡住却没处下载），命令也会拒绝开；地址只收简单的 `https://` 地址。
- `.env` 的 `DF_MIN_VERSION` / `DF_UPDATE_URL` 是下限：改了要重启 app；文件只能把最低版本调得更高，文件里没有地址时用 `.env` 的。默认都不写：关着，现状不变。
- 文件坏了（手改出错）服务端保持原来的设置并记一行 `{"df_gate":"unreadable"}`；删掉文件回到 `.env` 的值。
- 版本号就是包的 versionCode（如 `2026112907`），见交付记录里的 `version_code`。改之前先确认新包已经能下载。

## 产品分析（Mixpanel）

C-203。服务端把玩家的关键行为批量上报到 Mixpanel，游戏客户端不上报。默认关闭：`.env` 里 `MIXPANEL_PROJECT_TOKEN`、`MIXPANEL_API_HOST` 都空着时不建队列、不发任何外部请求；只填一项或地址不是 Mixpanel 的地区接口，app 拒绝启动。启动日志最后的 `analytics=` 显示 `off` 或接口主机名。事件和属性清单见 `docs/plans/C-203.md`。

开启前必须先完成：所有者建好 Mixpanel 项目（数据存放地区建项目后不能改）、隐私政策加上分析服务商、Google Play 数据安全表单补“应用活动”。之后：

1. 在 `.env` 填 `MIXPANEL_PROJECT_TOKEN`（项目设置里的 Project Token）、`MIXPANEL_API_HOST`（美国 `https://api.mixpanel.com`、欧盟 `https://api-eu.mixpanel.com`、印度 `https://api-in.mixpanel.com`，按项目地区）和 `MIXPANEL_GDPR_TOKEN`（删号同步删除用，见下文），然后 `ops.sh deploy` 或重启 app。
2. 看启动日志的 `analytics=` 是接口主机名、`analytics_delete=on`；在 Mixpanel 的 Events 页面能看到新的 `login` 等事件。日志里出现 `[analytics]` 开头的行表示某批没发出去（重试一次后已丢弃，玩家不受影响）。
3. 可选：把已有注册补进去，方便从开服第一天算留存。在部署目录里先只数：`docker compose -f compose.yml --env-file .env exec -T app ./node_modules/.bin/tsx tools/mixpanel_backfill_signups.ts`，确认数量后加 `--send` 再跑一次（可加 `--since YYYY-MM-DD`）。重跑或与实时上报重叠都不会重复计数。

删号同步删除（C-205）：玩家删号后，服务端丢掉队列里这个人还没发出的事件，并向 Mixpanel 的 GDPR 删除接口（与上报同地区：`mixpanel.com`、`eu.mixpanel.com`、`in.mixpanel.com` 的 `/api/app/data-deletions/v3.0/`）提交删除任务，Mixpanel 最长 30 天内删完。这个接口要另一个凭据 `MIXPANEL_GDPR_TOKEN`：项目所有者或管理员在 Mixpanel 右上角头像 → Profile & Preferences → Data & Privacy 生成的 GDPR OAuth 令牌，有效期一年，到期前生成新的、换进 `.env` 并重启 app。启动日志 `analytics_delete=on/off` 显示是否已配。没配或提交失败时删号照常成功，日志记一行（`MIXPANEL_GDPR_TOKEN not set ...` 或 `Mixpanel deletion for user <编号> not requested ...`，含用户编号），由人在 Mixpanel 后台按该编号补删；成功时记 `Mixpanel deletion requested for user <编号>, task <任务号>`。

关停时限（C-205）：app 关停时最后一次发送（含删除请求）最多等 5 秒，超时丢弃剩下的并记 `[analytics] shutdown limit ...`，保证在 `docker stop` 的 10 秒宽限期内退出。

关闭：把两项（和 `MIXPANEL_GDPR_TOKEN`）清空后重启 app。已经发到 Mixpanel 的数据要在 Mixpanel 后台删。

## 动态农场语音（SEN-C-556）

语音服务器是美西专用机 US-voice 上的 LiveKit，部署、密钥生成和回滚见 [server/deploy/voice/README.md](../voice/README.md)。正式服 `.env` 放它生成的 `private/df-prod.env` 五行：`DF_LIVEKIT_URL`（`wss://df-voice.prismoworks.com`）、`DF_LIVEKIT_ADMIN_URL`（内网 `http://10.94.1.6:7880`）、`DF_LIVEKIT_API_KEY`、`DF_LIVEKIT_API_SECRET`、`DF_VOICE_NAMESPACE`（`df-prod`）。

- `ops.sh check`：五项要么都不填，要么都填对（正式的 `wss://` 地址、内网 `http://10.x.x.x:端口` 管理地址、`df-prod`、32 位以上字母数字密钥），每项只写一行，不打印值。语音开关 `DF_VOICE` 的核对见下文“好友组队语音”。
- `ops.sh voice-check`：用当前镜像起一个一次性 app 容器，拿这五项调一次 US-voice 的管理接口列房间，核对内网连通和密钥。只读，不重启 app。
- 放好这五项不用重启 app；语音开关没开时，服务端不发语音凭证。
- 测试服（上海隔离测试服 SEN-C-38，部署目录 `/opt/sensen-journey-test`）和 US-voice 没有内网，经 HTTPS 连测试域名上的管理接口，`DF_LIVEKIT_ADMIN_URL` 是 `https://df-voice-dev.prismoworks.com`，US-voice 的 Caddy 只对测试服的公网出口放行。放密钥、连通核对和回滚见 [server/deploy/voice/README.md](../voice/README.md)“测试服接语音”（SEN-C-558）。

### 好友组队语音（SEN-C-541）

服务端代码已在镜像里，开关是 `DF_VOICE`（`1` 开；不写、空、`0` 为关）。所有者已批准正式服开语音（SEN-C-697#19，真机 SEN-C-544 已通过），步骤见 SEN-C-735 的部署方案。关着时 `/v1/parcels/voice/*` 一律回 503 `VOICE_UNAVAILABLE`，举报理由 `offensive_voice` 回 400，客户端不显示入口；Journey 的 `/v1/online/voice` 仍按 SEN-C-536 钉空，和这里无关。开着时还要 `PARCEL_FRIENDS=1` 和房间（`PARCEL_ONLINE` 不为 0），否则 app 拒绝启动。开语音时聊天条款自动升到第 2 版（`CHAT_TERMS_VERSION` 不写为 2，写 1 拒绝启动；SEN-C-559），同意过第 1 版的玩家下次打开聊天、好友或语音前要再同意一次；开之前先把 `docs/legal/dynamic-farm-terms.md` 第 2 版和隐私政策的语音句子发布到条款、政策页面。

- `ops.sh check`、`deploy`、`voice-check` 对开关的核对（SEN-C-739）：`.env` 里只认一行 `DF_VOICE=1`（行首不加空格或 `export`，等号两边不加空格）；
  空值、`0`、`on`、`export DF_VOICE=…`、写两行都拒绝，不开语音就删掉这一行。有 `DF_VOICE=1` 时下面几项缺一项就拒绝，一次列出缺的是哪几项，不打印值：
  上面的五项 `DF_LIVEKIT_*`／`DF_VOICE_NAMESPACE`；`PARCEL_FRIENDS=1`；房间开着（`PARCEL_ONLINE`、`REALTIME_ENABLED` 不写或写 `1`）；
  `CHAT_TERMS_VERSION` 写 `2` 或不写；`CHAT_TERMS_URL` 是 `https://` 条款页面地址（不写的话同意卡上没有条款链接）。
  这些 app 启动时大多也会拒绝，在 `check` 里先拦住，免得 `deploy` 备份、换了镜像后 app 才起不来。不写 `DF_VOICE` 时这几项照旧不核对。
- 建议写明 `CHAT_TERMS_VERSION=2`：不写时新镜像开语音默认第 2 版，但回滚到 0.4.12 的镜像（`eb0649f4`）时它不会自动升到第 2 版，写死才不倒退（SEN-C-735 部署方案第 4 节）。

- 选填（不写用默认值）：`DF_VOICE_TEAM_MAX`（每队人数，2–8，默认 8，LOCK-30）、`DF_VOICE_MAX_TOTAL`（全局语音席位，默认 32，满了回 `VOICE_BUSY`，流量费因此封顶）、`DF_VOICE_AGE_GATE`（年龄门，默认 1；开着时没在年龄页答“满 14 岁”的拿不到语音证）、`DF_VOICE_AUTO_BAN_REPORTERS`（自动禁语音人数，默认 3，0 为不自动）。启动日志最后的 `df_voice=` 显示 `命名空间/每队人数/全局席位/age_gate=…/auto_ban=…`，关着时是 `off`。
- 队伍只在内存里，app 重启后队伍没了，大家的语音也会断，客户端重新组队。邀请 60 秒有效，每人每分钟最多邀请 10 次、同一个人 60 秒内一次；社交连接断开后队里的位置保留 3 分钟（这几个数在 `VOICE_TEAM_DEFAULTS`，`server/src/parcels/voice_team.ts`）。
- 规则（所有者 Q-871 结案前按 C-534 第 5.3 节推荐）：只能邀请队长自己的好友，队员之间不要求互为好友；屏蔽队友时，屏蔽的人是队长就把对方移出，不是就自己退出；举报队友可选 `offensive_voice`，不录音、没有原文，`reports export` 里 `place` 是 `df-voice:<队伍编号>`、`layer` 是举报时对方在队里待了多少秒。
- 年龄答案在 `parcel_age_answers`（每人一行，只记过或没过，不记出生年份；答过“没过”的改不成“过”）；禁语音在 `parcel_voice_bans`。两张表启动时自动建，只加表；删号随账号一起删除，删游客工具（备份格式 `sensen-guest-backup/8`）一并备份和删除。到期的禁语音行留到举报保留期过了再删。

| 用途 | 命令（在主机部署目录） |
|---|---|
| 禁语音 | `./ops.sh voice ban <玩家或账号编号> <小时数> <原因…> --by <操作人缩写>`（1–8760 小时；已在禁语音中的改成这次的时长和原因） |
| 解除 | `./ops.sh voice unban <玩家或账号编号>` |
| 列出（每行一条 JSON） | `ssh <主机> '/opt/dynamicfarm/ops.sh voice list [--all]' > <受控目录>/voice-bans.jsonl` |

- 禁语音直接写库：服务端发证、邀请、进队都查这张表，不用重启。被禁语音的人还在队里时能听不能说（SEN-C-638，设计稿“能听不能说”）：已发的语音证在下一次心跳（5 秒一次）时收回，重新拿到的是只收听的证（不能发麦克风，回包 `can_speak: false`）；邀请、进队回 `VOICE_BANNED`。禁语音到期或 `unban` 后，下一次心跳同样换证，恢复能说。不在队里（没拿着语音证、没有心跳）的人，服务端每 30 秒查一次连着的人的禁语音，变了就推 `voice_changed`，客户端重读状态，好友页的邀请图标不用重进就回来（SEN-C-763）。禁语音不挡文字聊天，文字禁言也不挡语音。
- 自动禁语音：24 小时内有 3 个不同的人以 `offensive_voice` 或 `harassment` 举报同一人，自动禁语音 24 小时（`created_by` 是 `auto`），马上换成只收听的证；已有更长的不缩短。队伍举报里选 `Offensive chat`（`offensive_message`）的照原理由记下，不计入自动禁语音（SEN-C-638）；和别处的 `offensive_message` 一样算进文字聊天的自动禁言。`harassment` 同时也算进自动禁言。`unban` 可以提前解除。
- 列表含账号编号和昵称，同举报导出，只能重定向到受控存储，按上面“导出文件的删除规则”删。

## 全城 3D 楼的认领表（SEN-C-725）

`./ops.sh city3d-claims` 输出一行 JSON 数组：社区 `sf` 所有已认领地块的编号（升序），条数写在标准错误。只读，只有地块编号，不含玩家信息。
控制主机上的全城 3D 楼定时任务（`tools/city3d/sync.mjs`）每 5 分钟经 ssh 取一次，认领有变化就重生成那几块楼并上传。
给它用的 ssh 密钥在 `authorized_keys` 里限定为这一条命令：`command="/opt/dynamicfarm/ops.sh city3d-claims",restrict ssh-ed25519 …`。
步骤见 [docs/plans/C-725.md](../../../docs/plans/C-725.md)。

## 冒烟

`./ops.sh smoke [--invite] [<入口地址>]` 默认在 app 容器里打它自己的端口。逐项检查：

- 健康检查通过，运行的是 `.env` 里写的提交号；
- 邮箱注册已开放：用一个太短的密码试注册，应回 400 `WEAK_PASSWORD`（不建号、不发信）；
- Google 登录按 app 容器里的 `GOOGLE_CLIENT_IDS` 判断（C-259）：开着时显示“Google 登录已开启”，用一个不成形的令牌试登录，应回 401 `GOOGLE_TOKEN_*`（不去 Google 取公钥）；置空（正式服按所有者 Q-243 只开邮箱注册）时显示“Google 登录已关闭（按配置）”，应回 503 `GOOGLE_UNAVAILABLE`。冒烟开头会打一行“Google 登录按配置判断：开着／关着”。ops.sh 的命令行不变，回滚到旧镜像时旧工具照旧按开着检查；
- 游客入口已关：用一个随机安装密钥试游客登录，应回 403 `GUEST_CLOSED`（不建号）；
- 不登录不能认领、不能存档（401 `UNAUTHENTICATED`）。

带 `--invite` 并从标准输入给一行 `email,password` 时，再加两项：邀请账号能登录，“放弃并重选”被拒。例如 `ssh <主机> '/opt/dynamicfarm/ops.sh smoke --invite' < 冒烟账号.csv`。

冒烟不建号，也不留游客玩家行（C-146 之前每次冒烟会留下一个，它们由下文“删除游客号”一并删掉）。正式服上的冒烟不认领地块，因为认领会永久占用一块地。认领和存档只在隔离环境里验证，见下文“隔离演练”。

## 隔离演练

`server/deploy/dynamicfarm/rehearse-local.sh` 在本机走完整套流程，不连服务器，也不需要 Docker：

- 用临时的 PostgreSQL 16 代替数据库容器；
- 用提交的源码快照代替镜像；
- 用一个替身代替 docker 命令，替身只支持 `ops.sh` 用到的那几种调用；
- `ops.sh` 原样运行。

走一遍的顺序：

1. 空库部署；
2. 只读冒烟；
3. 建邀请账号，确认输出到终端时被拒；
4. 两个邀请账号认领、进入、存档并读回；
5. 备份；
6. 删库；
7. 恢复，核对指纹，读回的存档和备份前逐字节相同；
8. 部署下一版（模拟迁移：加一列）；
9. 回滚；
10. 再部署下一版，然后带恢复回滚。

需要的环境：

- 工作区干净；
- 已执行 `pnpm install`；
- 本机有 PostgreSQL 16 和 age。

结果记录在 [docs/plans/C-96.md](../../../docs/plans/C-96.md)。

演练没有覆盖这几项，第一次在主机上执行时要看：

- 真实的 `docker build` / `save` / `load`；
- compose 解析；
- 入口代理和 `TRUSTED_PROXIES`。

# Gensen 隐私政策（动态农场 App，整份，中英）

SEN-C-242。适用 Play 上的 Gensen 应用（动态农场 App，`com.gensen.mapfarm`，连 `https://farm.sensenjoy.cn/dynamicfarm/v1`）。玩家可见文本待 PM 按 SEN-C-45 定稿，再交所有者本人确认；合入不等于发布，页面上线另交所有者批准发布。

“产品分析”一节是 SEN-C-204 已定稿、所有者确认（Q-356）的原文，逐字并入，不改（`docs/legal/dynamic-farm-privacy-analytics.md`）。

头像上传服务器（SEN-C-321、SEN-C-322）的改动由 SEN-C-323 写入：“Your profile picture／你的头像”一段，以及其他玩家能看到、保留多久、删除账号三处。头像上传开关默认关，按本文件重新发布页面之后才能打开。

多人房间（SEN-C-326 房间服务、SEN-C-328 驿站同屏、SEN-C-329 码头同屏）和屏蔽、举报（SEN-C-330）的改动由 SEN-C-331 写入：“In shared places／在共享场景里”“Blocking and reporting／屏蔽和举报”两段，以及其他玩家能看到、怎么用、保留多久、删除账号四处。多人功能随正式包上线前，要先按本文件重新发布页面。现在只写码头和驿站；农场拜访和表情还没有实现卡，做的时候再改本文件。

## 页面托管方案

- 地址：`https://gensen.app/privacy-dynamic-farm`。和 P0 的 Gensen App 两份政策（`/privacy`、`/privacy-android`）放在同一个站点，同一个开发者名下；Play Console 的“隐私权政策网址”也填这个地址。
- 不放正式服域名（`farm.sensenjoy.cn`）：正式服合并后自动部署，放在服务端路由里等于合并即上线，越过“上线另行批准”。
- 应用名 2026-12-01 改成 Gensen（所有者，SEN-C-1#381；SEN-C-283 改本文件）。线上页面仍是 11-28 发布的旧名 Dynamic Farm／动态农场，地址不变；按本文件重新发布另走所有者批准。
- 本文件是网页的源文本。发布时由有 gensen.app 权限的人把下面的英文（和中文，如要放）做成页面；“Last updated”写成实际上线日期。
- App 入口：设置 › Legal 第一行 `Privacy Policy ›`，在系统浏览器里打开上面的地址（`scenes/dynamic_farm/parcel_profile.gd` 的 `PRIVACY_URL`）。页面上线前 `PRIVACY_LIVE` 为 `false`，这一行不显示，免得玩家点开 404；页面 2026-11-28 上线（SEN-C-203#91），SEN-C-255 改成 `true`（和 Gensen App 的 `P0Legal.PRIVACY_LIVE` 同一做法）。

## 英文

# Gensen Privacy Policy

Last updated: [date of publication]

This policy covers the Gensen app and its game service. "We" means Gensen, its maker.

## What we collect

**Your account**

- Your email address and password, if you sign up with email. We store your password only in a form that can't be turned back into it.
- If you sign in with Google: your Google account ID, your email address, and your first name as your starting nickname.
- Your nickname, and your gender and birthday if you add them. We don't save a birthday if you're under 13.

**Your farm**

- The plot you claim on the map and where it is.
- What's on your farm, such as crops, animals, buildings, items and coins.
- When you created your account, claimed your plot and last played.

**Sign-in and security**

- Your sign-ins on each phone and the codes we email you.
- When you sign in, we use your IP address to stop repeated attempts. We keep only a coded form of the networks you've signed in from, not your IP address.

**Your profile picture**

- When you save your outfit, the game makes a picture of your character's head and shoulders. We store the latest one with your account, so it shows on any phone you sign in on.

**In shared places**

- When you're signed in and go to the pier or Washington Square, you join a room there with other players. While you're in the room, we pass your nickname, your outfit, where your character is and what it's doing to the other players in the same room.
- We don't store your outfit or where you are in these places. We keep them only in memory while you're in the room. Your profile picture is separate: see "Your profile picture" above.
- Where you are in these places means your character's position in the game, not your phone's location.

**Blocking and reporting**

- When you block a player, we store who you blocked and when.
- When you report a player, we store who made the report, who it's about, the reason you picked, the place and when, and that player's nickname at the time. You pick the reason from a list; you can't write a message.

Your outfit itself is saved only on your phone. In shared places it's passed to other players but not stored. The game doesn't use your phone's location.

## What other players see

Other players see your nickname on the plot you claimed. When you play with other players, they also see your profile picture.

At the pier and Washington Square, players in the same room see your character in your outfit with your nickname over it, and see it walk, sit and fish, including what you catch.

If you block a player, or they block you, neither of you sees the other in any room. They aren't told. Reports are private: the player you report isn't told who reported them.

## How we use it

- To run your account and your farm
- To email you verification and password reset codes
- To protect accounts from misuse
- To show your profile picture on your phones and to players you play with
- To show you to other players in shared places, and hide you from players you've blocked
- To review reports and protect players from abuse
- For product analytics, described below

We don't sell your data or use it for ads.

## Services we use

- Mixpanel: product analytics, described below.
- Mapbox: the map. Your phone loads the map from Mapbox, so Mapbox receives your IP address and device details. With Share anonymous map usage on (Settings › Licenses › Mapbox), Mapbox also collects anonymous usage data. You can turn it off there.
- Google: Google sign-in, if you use it.
- An email service that delivers our emails.

Our servers are in the United States.

### Product analytics

We use Mixpanel, a US company, to see how the game is used so we can improve it. Our server sends Mixpanel a record when you:

- create an account or sign in, and how you signed in
- claim a farm plot or enter your farm
- do something on your farm, such as tilling or selling, and whether it worked
- sell items or claim a blueprint

Each record has your account's internal ID, the time, the map area your farm is in, and game details such as the item, amount and coins earned. It does not include your email, nickname, profile, IP address, location coordinates or which plot is yours.

Mixpanel stores this data in the United States. We use it only to improve the game, not for ads.

When you delete your account, we ask Mixpanel to delete this data. Mixpanel completes deletion within 30 days.

## How long we keep it

We keep your account and farm until you delete your account. We keep only your latest profile picture, and delete it when you delete your account. Email codes stop working after 10 minutes.

We keep a block until you unblock the player or one of you deletes their account. We keep each report for 365 days, then delete it.

Our encrypted backups can keep deleted data until those backups are deleted. After you delete your account, we keep a record that it was deleted: the account's internal ID, a coded form of your email address and the time.

## Delete your account

Delete your account at https://farm.sensenjoy.cn/dynamicfarm/v1/account/delete. This deletes your account, profile, profile picture and farm. It also deletes any blocks between you and other players, and reports you made or that are about you.

## Children

Gensen isn't meant for children under 13. We don't knowingly collect personal information from children under 13.

## Contact us

For questions or requests about your data, email shaojie@gensen.app.

## Changes

When we change this policy, we update it here and change the date above.

## 中文

# Gensen 隐私政策

更新日期：[上线日期]

本政策适用于 Gensen App 及其游戏服务。“我们”指它的开发者 Gensen。

## 我们收集什么

**你的账号**

- 用邮箱注册时：你的邮箱地址和密码。密码只以无法还原的形式保存。
- 用 Google 登录时：你的 Google 账号编号、邮箱地址，以及作为初始昵称的名字。
- 你的昵称，以及你选填的性别和生日。未满 13 岁的生日不保存。

**你的农场**

- 你在地图上认领的地块及其位置。
- 农场里的东西，例如作物、动物、建筑、物品和金币。
- 你注册、认领地块和最近一次玩的时间。

**登录和安全**

- 你在各台手机上的登录，以及我们发给你的邮件验证码。
- 你登录时，我们用 IP 地址限制反复尝试。我们只保存你登录过的网络的编码形式，不保存 IP 地址。

**你的头像**

- 你保存装扮时，游戏会给你的角色拍一张头肩像。我们把最新的一张存在你的账号下，你在哪台手机上登录都能显示。

**在共享场景里**

- 你登录后去码头或驿站（Washington Square），会和那里的其他玩家进同一个房间。你在房间里时，我们把你的昵称、装扮、角色所在的位置和正在做的动作转给同一房间的其他玩家。
- 我们不保存你在这些场景里的装扮和位置，只在你待在房间里时放在内存里。头像另见上面的“你的头像”。
- 这里的位置是游戏里角色的位置，不是你手机的位置。

**屏蔽和举报**

- 你屏蔽一位玩家时，我们保存你屏蔽了谁、什么时候屏蔽的。
- 你举报一位玩家时，我们保存举报人、被举报人、你选的理由、地点和时间，以及对方当时的昵称。理由只能从列表里选，不能写留言。

装扮本身只存在你的手机上。在共享场景里，装扮会转给其他玩家，但不保存。游戏不使用你手机的位置。

## 其他玩家能看到什么

其他玩家能在你认领的地块上看到你的昵称。你和其他玩家一起玩时，他们也能看到你的头像。

在码头和驿站，同一房间的玩家能看到你穿着装扮的角色和头顶的昵称，看到它走动、坐下和钓鱼，包括你钓到了什么。

你屏蔽了一位玩家，或对方屏蔽了你，你们在任何房间里都互相看不见，对方不会收到通知。举报是保密的：被举报的玩家不会知道是谁举报的。

## 我们怎么用

- 运行你的账号和农场
- 给你发验证码和重设密码的验证码
- 防止账号被滥用
- 在你的手机上和一起玩的玩家那里显示你的头像
- 在共享场景里让其他玩家看到你，并对你屏蔽的玩家隐藏你
- 查看举报，保护玩家不受骚扰和滥用
- 产品分析，见下文

我们不出售你的数据，也不用于广告。

## 我们使用的服务

- Mixpanel：产品分析，见下文。
- Mapbox：地图。你的手机从 Mapbox 加载地图，所以 Mapbox 会收到你的 IP 地址和设备信息。打开“Share anonymous map usage”（设置 › Licenses › Mapbox）时，Mapbox 还会收集匿名使用数据，你可以在那里关掉。
- Google：Google 登录，如果你使用。
- 替我们发送邮件的邮件服务。

我们的服务器在美国。

### 产品分析

我们使用美国公司 Mixpanel 了解游戏的使用情况，用来改进游戏。你做下面这些事时，我们的服务器会发一条记录给 Mixpanel：

- 注册或登录账号，以及用什么方式登录
- 认领地块或进入自己的农场
- 在农场里操作（例如翻地、出售），以及是否成功
- 出售物品或领取蓝图

每条记录包含你账号的内部编号、时间、农场所在的地图区域，以及物品、数量、所得金币这类游戏信息；不包含你的邮箱、昵称、个人资料、IP 地址、位置坐标，也不包含你是哪块地。

Mixpanel 把这些数据存放在美国。我们只用它改进游戏，不用于广告。

你删除账号后，我们会请求 Mixpanel 删除这些数据，Mixpanel 在 30 天内删完。

## 保留多久

你的账号和农场保留到你删除账号为止。头像只保留最新的一张，删除账号时一起删掉。邮件验证码 10 分钟后失效。

屏蔽记录保留到你解除屏蔽，或你们其中一人删除账号为止。每条举报保留 365 天，到期删除。

加密备份里可能留有已删除的数据，直到这些备份被删除。你删除账号后，我们保留一条删除记录：账号内部编号、邮箱地址的编码形式和删除时间。

## 删除账号

在 https://farm.sensenjoy.cn/dynamicfarm/v1/account/delete 删除账号。删除后你的账号、资料、头像和农场都会删掉，你和其他玩家之间的屏蔽、你提交的举报和针对你的举报也一并删掉。

## 儿童

Gensen 不面向 13 岁以下的儿童。我们不会有意收集 13 岁以下儿童的个人信息。

## 联系我们

关于你的数据的问题或请求，请发邮件到 shaojie@gensen.app。

## 变更

政策有变化时，我们会在这里更新，并改上面的日期。

## 每节对应的代码和表

| 政策里的说法 | 代码或表 |
|---|---|
| 邮箱、密码只存无法还原的形式 | `users.email`、`users.email_verified`、`users.password_hash`（scrypt，`server/src/accounts/password.ts`）；`server/src/db/schema.sql` |
| Google 账号编号、邮箱、名字作初始昵称 | `user_identities`（`provider='google'`、`provider_uid`=Google `sub`）；只在 Google 标明已验证时存邮箱；没有昵称时用 `given_name` 作 `users.display_name`（`server/src/accounts/routes.ts` 的 `resolveIdentityUser`、`google_token.ts`）。正式服 Apple 登录关闭（`server/deploy/dynamicfarm/README.md`），所以政策不写 Apple |
| 昵称、选填的性别和生日；未满 13 岁的生日不保存 | `users.display_name`（必填）、`gender`、`gender_custom`、`birth_date`；不足 13 岁整条拒绝（`server/src/accounts/profile.ts` 的 `MIN_AGE`）；客户端 `scenes/account/account_panel.gd` 的 Your profile |
| 认领的地块及其位置；农场里的东西 | `parcel_claims`：`community_id`、`parcel_id`、`dataset_version`、`center_lat`/`center_lng`（地块中心，不是手机位置）、`farm_state`（作物、动物、建筑、物品、金币）、`claimed_at`、`updated_at`（`server/src/parcels/pg_store.ts`） |
| 注册、最近一次玩的时间 | `users.created_at`、`users.last_seen_at`、`players.created_at`、`players.last_seen_at` |
| 各台手机上的登录 | `tokens`（只存 `token_hash`，`created_at`、`last_used_at`），每个账号对应一行 `players`（`players.user_id`，`install_key_hmac`） |
| 邮件验证码，10 分钟失效 | `email_codes`（邮箱、用途、`code_hash`、`expires_at`、`attempts`）；`CODE_TTL_MS = 10 分钟`（`server/src/accounts/email.ts`）；删号时一并删除（`pg_store.ts` 的 `deleteUser`） |
| 用 IP 限制反复尝试；只存网络的编码形式 | 限流按 `req.ip` 在进程内存里计数（`server/src/accounts/routes.ts`、`server/src/http/app.ts`，网络键见 `http/network.ts` 的 `networkKey`）；`login_networks.network_hash` 是网络键的 HMAC，不存 IP（`routes.ts` 的 `trustNetwork`）。请求日志默认关闭（`HTTP_LOG` 不设，`server/src/http/app.ts`） |
| 头像：保存装扮时拍头肩像，服务器只存最新一张，随账号保存、删号时删除 | SEN-C-322 实现：换装间点 Done（`Avatar.outfit_saved`）时离屏拍照，开关打开时上传到当前账号下；服务端限大小和格式，每个账号只留一张，读取接口先只开放读自己的，删号时一并删除。SEN-C-322 合入后在这里补上文件、表名和开关名；开关打开前要核对这一行 |
| 其他玩家一起玩时看到头像 | 现在没有别人读取头像的接口（SEN-C-322 只开放读自己的）；多人功能（SEN-C-299，方案 `docs/plans/C-305.md`）开放读取时，这一行补上出处 |
| 装扮本身只在手机上；共享场景里转给别人但不保存 | `modules/avatar/persistence/outfit_store.gd` 写 `user://`；头像图是装扮拍出来的图片，不含装扮零件列表。房间里转的是装扮零件编号：客户端 join 时带 `OnlineAppearance.payload(Avatar.load_outfit())`（SEN-C-328 `modules/dynamic_farm/parcel_room_online.gd` 的 `connection`），服务端按零件表校验后只放在房间内存里转给同房的人（`server/src/p0/online/appearance.ts`、`hub.ts`），不写库 |
| 在码头、驿站进房间，转昵称、装扮、位置和动作，不保存 | SEN-C-326 `server/src/parcels/online.ts`：`/v1/parcels/online` 只认正式账号的登录 token，房间只有 `df-pier:aquatic_park`、`df-post:washington_square`（`ROOM_KINDS`，农场拜访还没有），每层 12 人（`assets/farm/data/dynamic_farm.json` 的 `online`）；名单带昵称 `name`（`users.display_name`），`player` 是单向哈希，不带账号编号；快照帧带房间里的坐标、朝向、动作（`p0/online/frame.ts`）；码头另有钓鱼广播：落点、咬钩、收线、结果和鱼种（`hub.ts` 的 `fish`），结果仍由各人存档判定。房间只在内存里，不读不写存档（`docs/plans/C-326.md`）；断线 60 秒内回原层（`REJOIN_MS`），这 60 秒只记房间和层号，不记位置和装扮（`p0/online/rooms.ts` 的 `recent`）。房间服务没有按人写日志。客户端登录后进码头、驿站自动连（SEN-C-328 `parcel_room_online.gd` 的 `can_join`；SEN-C-329 码头），玩家没有单独的开关 |
| 坐标是游戏里的位置，不是手机位置 | 快照帧里的 x、z 是场景里的米数，服务端限在房间范围内、不超过步行速度（`p0/online/rooms.ts`）；客户端不读定位（见“游戏不使用手机位置”一行） |
| （正文不写）地图上的人数 | `GET /v1/parcels/online/presence` 只返回每个房间各层合计的人数，没有名单、昵称或编号（`online.ts` 的 `PRESENCE_PATH`），不是个人数据；客户端现在还没用它，所以正文不写 |
| 屏蔽：互相看不见、不通知、存谁屏蔽了谁和时间 | SEN-C-330 `server/src/parcels/safety.ts`：`parcel_blocks`（`blocker_id`、`blocked_id`、`created_at`，一行一个方向，`server/src/db/schema.sql`）；hub 的 `hides(a, b)` 任一方向有屏蔽就在名单、快照帧、钓鱼广播里互相滤掉；解除屏蔽就删这一行，没有保留期 |
| 举报：固定理由、存什么、365 天、保密 | SEN-C-330 `parcel_reports`：`reporter_id`、`target_id`、`reason`（`offensive_name`/`harassment`/`cheating`/`other`，CHECK 约束，不收自由文字）、`place`（房间编号）、`layer`、`target_name`（举报时对方的昵称）、`created_at`；同一对象 24 小时一次、每人 24 小时 20 次；`SAFETY_LIMITS.retention_days = 365`（`.env` 的 `PARCEL_REPORT_RETENTION_DAYS`），app 启动时和之后每小时删掉更早的；运维导出 `ops.sh reports export`，只能写到受控存储（`server/deploy/dynamicfarm/README.md`“房间里的举报”）。不发邮件，不告诉被举报人是谁举报的（举报原因抽屉的说明行 `Reports are private. %s won't know it was you.`，SEN-C-327#33） |
| 游戏不使用手机位置 | 动态农场地图不调用 `start_location`（`scenes/dynamic_farm/dynamic_farm_map.gd`）；地图插件清单去掉了定位权限（`tools/android/overlay/AndroidManifest.xml`）。“定位”键只回到自己的地块 |
| 其他玩家看到地块上的昵称 | `GET /v1/parcels` 返回每块已认领地块的 `nickname`（`users.display_name`），不返回对方账号编号（`server/src/parcels/routes.ts`） |
| 发验证码 | `server/src/accounts/mailer.ts`，正式服经 `.env` 的 `SMTP_URL`、`MAIL_FROM` 发信 |
| Mixpanel 产品分析 | 见 `docs/legal/dynamic-farm-privacy-analytics.md`（SEN-C-204） |
| Mapbox 地图和匿名使用数据开关 | 手机直接从 Mapbox 加载地图；`Share anonymous map usage` 是 Mapbox SDK 自己的遥测开关，默认开（`scenes/map_poc/map_usage.gd`，设置 › Licenses › Mapbox › Map data） |
| Google 登录 | Android Credential Manager 在手机上取 Google ID token，服务端校验（`server/src/accounts/google_token.ts`） |
| 服务器在美国 | 正式服在美西（`tools/android/dynamic_farm_export.py` 的 `RELEASE_TARGET`，`server/deploy/dynamicfarm/README.md`） |
| 保留到删除账号 | 账号和农场没有按时间自动删除；闲置回收只针对游客（`PARCEL_IDLE_RECLAIM_DAYS`），正式服没有游客（`GUEST_ACCOUNTS=closed`） |
| 加密备份 | `ops.sh backup`：每天一次，`age` 加密；定时备份本机留最近 14 份（`DF_BACKUP_KEEP`），部署前等带标签的备份不轮换、要手工删，异地副本归主机备份方案（`server/deploy/dynamicfarm/README.md`“备份与恢复”） |
| 删除记录 | `account_deletions`：`user_id`、`provider_uid`（邮箱账号是邮箱的 HMAC `email:<emailKey>`）、`requested_at`、`source`、`apple_revocation`；不带外键、不存邮箱原文 |
| 删除账号 | 网页 `GET/POST /v1/account/delete`（邮箱验证码确认）；删除 `users` 行，级联删除 `user_identities`、`login_networks`、`players`→`tokens`、`parcel_claims`、`parcel_reclaims`、联机行，再删 `email_codes`，最后请求 Mixpanel 删除（`routes.ts` 的 `deleteUserEverywhere`、`pg_store.ts` 的 `deleteUser`）。头像随删号删除由 SEN-C-322 实现，合入后补出处。屏蔽和举报（SEN-C-330）：`parcel_blocks` 两列、`parcel_reports` 的 `reporter_id`、`target_id` 都 `REFERENCES players(id) ON DELETE CASCADE`，删号时它屏蔽的、屏蔽它的、它提交的和针对它的举报一并删除；删号同时断开它所有的房间连接（`docs/plans/C-326.md`） |
| 13 岁以下 | 生日不足 13 岁拒绝保存（`profile.ts`）；生日选填，不做年龄验证 |
| 联系邮箱 | `P0Legal.SUPPORT_EMAIL`（所有者 11-12 指定的地址） |

## 核对时发现的问题（不在本卡改）

- **App 里的删号入口已有（SEN-C-243，SEN-C-272 核对后更新本条）**。登录后在 Profile（地图左下角的头像键，或农场顶栏的头像）› 右上角齿轮 Settings › Delete account 删号，确认页点 Delete permanently；有密码的账号要再输一次密码（`scenes/dynamic_farm/parcel_profile.gd`，`tests/dynamic_farm/test_parcel_profile.gd`）。`docs/legal/dynamic-farm-play-data-safety.md` 第 3 节已按应用内加网页两种方式填写。政策正文“Delete your account”仍只写网页删号地址，没有写应用内路径；要不要补，按政策定稿流程另定。
- 备份没有固定的保留期限：带标签的备份和异地副本不轮换，所以政策写“直到这些备份被删除”，不写天数。要写天数，先定备份保留规则。
- 法律主体只写了“Gensen”，仓库里没有公司全称；发信服务商（SMTP）由所有者提供（SEN-H-70），仓库里看不到是哪家，政策写“替我们发送邮件的邮件服务”。
- 正式包最终合并的安卓权限没有核（要看实际 APK 的清单）；政策只写“游戏不使用手机位置”，不写权限清单。
- `/v1/users/me/export`（导出账号和 Journey 农场）在 App 里没有入口，也不导出地块；政策不写导出，数据请求走联系邮箱。
- 头像（SEN-C-323）：上传开关（SEN-C-322）默认关。顺序是：本文件定稿、所有者确认，按本文件重新发布页面，Play 数据安全表单同步改好（`docs/legal/dynamic-farm-play-data-safety.md` 第 5 节），然后才打开开关。页面没重新发布前不能打开。
- 头像和多人（SEN-C-305 第 4.1 节，SEN-C-331 已按此写）：房间里实时转发的是装扮零件编号，不保存；服务器保存的只有头像图。“Your outfit itself is saved only on your phone”保留，后面补一句“在共享场景里转给别人但不保存”；“In shared places”一段写“不保存装扮和位置”，并注明头像另见“Your profile picture”，没有写成“外观都不保存”。
- 多人（SEN-C-331）：“When you play with other players, they also see your profile picture.”是 SEN-C-323 定稿句，原样保留。现在房间里显示的是按装扮零件拼的 3D 人物，还没有别人读取头像的接口（见对照表“其他玩家一起玩时看到头像”一行）；这句说的是以后，不矛盾，但开放读取时要补出处。
- 多人（SEN-C-331）：举报跟着被举报人的账号一起删（SEN-C-330 的实现），所以被举报的账号删除后，针对这个账号的举报也一起删掉。政策照实现写。要改成“被举报人删号后举报仍保留到期”，先改 SEN-C-330 的表结构，再改本文件。
- 多人（SEN-C-331）：只写了码头和驿站。农场拜访（别人能看到你农场里的什么、拜访开关）和固定表情还没有实现卡，做的时候按 `docs/plans/C-305.md` 第 4.1 节第 2 条再改本文件和数据安全表单。
- 多人（SEN-C-331）：举报怎么处理（重置昵称、停用账号）还没有工具，由所有者执行（SEN-C-299#9 第 2 题），政策只写“查看举报，保护玩家”，不承诺具体处理方式。

# Gensen 隐私政策（动态农场 App，整份，中英）

SEN-C-242。适用 Play 上的 Gensen 应用（动态农场 App，`com.gensen.mapfarm`，连 `https://farm.sensenjoy.cn/dynamicfarm/v1`）。玩家可见文本待 PM 按 SEN-C-45 定稿，再交所有者本人确认；合入不等于发布，页面上线另交所有者批准发布。

“产品分析”一节是 SEN-C-204 已定稿、所有者确认（Q-356）的原文，逐字并入，不改（`docs/legal/dynamic-farm-privacy-analytics.md`）。

头像上传服务器（SEN-C-321、SEN-C-322）的改动由 SEN-C-323 写入：“Your profile picture／你的头像”一段，以及其他玩家能看到、保留多久、删除账号三处。头像上传开关默认关，按本文件重新发布页面之后才能打开。

多人房间（SEN-C-326 房间服务、SEN-C-328 驿站同屏、SEN-C-329 码头同屏）和屏蔽、举报（SEN-C-330）的改动由 SEN-C-331 写入：“In shared places／在共享场景里”“Blocking and reporting／屏蔽和举报”两段，以及其他玩家能看到、怎么用、保留多久、删除账号四处。多人功能随正式包上线前，要先按本文件重新发布页面。

农场拜访（SEN-C-390 服务端，SEN-C-391 访客一侧、SEN-C-392 农场主一侧）和固定表情（SEN-C-394）的改动由 SEN-C-395 写入：“Your farm／你的农场”加拜访设置一条，“In shared places／在共享场景里”加农场房间、表情和不记拜访，以及其他玩家能看到、怎么用、保留多久、删除账号四处。拜访对外上线前，要先按本文件重新发布页面。

好友、私聊和房间聊天（需求 SEN-C-513，方案 `docs/plans/C-514.md` 第 4.1 节）的改动由 SEN-C-527 写入：新加“Friends and private messages／好友和私聊”“Room chat／房间聊天”“Keeping chat safe／聊天安全”三段；“Your account／你的账号”加同意条款一条；“Blocking and reporting／屏蔽和举报”改举报带原文；以及其他玩家能看到、怎么用、保留多久、删除账号、儿童五处。同时新写了使用条款 `docs/legal/dynamic-farm-terms.md`。

- 依据：服务端卡 SEN-C-521（聊天安全）、SEN-C-522（好友）、SEN-C-523（社交连接和私聊）、SEN-C-529（房间频道），客户端卡 SEN-C-526（同意条款）、SEN-C-531（年龄页），写本文件时都还没合并，正文按 C-514 方案和各卡卡面写。SEN-C-717 已在 integration/dynamicfarm `e27ee4da4` 上对照已合并的代码逐句核对，改了有出入的句子（见文末对照表和 `docs/plans/C-717.md`）。
- 保留期、好友看到的地点、自动禁言、年龄按 SEN-Q-835 的推荐写（D1～D4）。所有者已在 SEN-Q-835 选“9 条都按推荐”（SEN-C-515#70），没有选退路；下表留作以后改口径时的索引。
- 原计划分两批上线（C-514 第六节）。0.4.13 好友、私聊、房间聊天和年龄页一起上线（所有者 SEN-C-697#19、#29），原来“第二批才有的句子”全部保留，不再删句子（SEN-C-717）。好友、私聊上线前，要先按本文件重新发布页面。

### 随 SEN-Q-835 改的句子

| 拍板点 | 推荐（本文件按这个写） | 选了退路时怎么改 |
|---|---|---|
| D1 好友看到你在哪 | 好友看得到在不在线、所在地点（码头、Washington Square、自己的农场、在拜访）、最后在线时间；陌生人看不到；没有开关 | “What other players see”第二段的 “and, while you're online, where you are in the game: …” 删掉，只写在不在线和最后在线时间；“Friends and private messages” 第四条的 “and where you are in the game” 同删；中文对应两处同改 |
| D2 私聊保留期 | 30 天 | 改 “Friends and private messages” 和 “How long we keep it” 里的 30（中文两处同改），使用条款第 8 节同改 |
| D3 自动禁言 | 24 小时内 3 个不同的人举报，自动禁言 24 小时，之后有人复核 | 删 “Keeping chat safe” 的 “If 3 different players report someone …” 一条（中文“24 小时内有 3 位不同的玩家……”一条），使用条款第 7 节同删 |
| D4 年龄 | 第一批不加年龄门，维持“不适合 13 岁以下”；第二批上线前加首次打开年龄页，满 14 岁才能聊天 | 第一批就加年龄页时，“Children”第二段改成第一批就发布（从“第二批才有的句子”里拿掉）；所有者定别的年龄时改 14 |

好友组队语音（需求 SEN-C-520，方案 `docs/plans/C-534.md` 第 4.1 节，设计稿 SEN-C-540 第 2 版）的改动由 SEN-C-543 写入：新加“Voice chat／语音聊天”一段；“Your account／你的账号”加年龄记录一条；“Blocking and reporting／屏蔽和举报”加语音举报一条；以及其他玩家能看到、怎么用、服务器所在地、保留多久、删除账号、儿童六处。

- 依据：服务端卡 SEN-C-541（组队、发证、禁语音、年龄记录）、客户端卡 SEN-C-542、语音服务器部署 SEN-C-539，写本文件时都还没合并或没开工，正文按 C-534 方案、设计稿 SEN-C-540 和各卡卡面写。SEN-C-717 已对照已合并的 SEN-C-541、SEN-C-638、SEN-C-542、SEN-C-642 和语音机部署文件 SEN-C-556 逐句核对（见文末对照表）。
- 语音服务器所在地按 SEN-Q-854（所有者选“美西新买一台小机器自建”）写成美国，不按 C-534 方案原写的香港（C-534#55 更正，C-543#3）。
- 谁能被邀请、自动禁语音、服务端记年龄按 SEN-Q-871 的推荐写（C-534 第 5.3 节第 4～6 点）。SEN-Q-871 已结案：所有者 2026-12-09 选“5 条都按推荐做”（approve_all，登记在 `docs/governance/locked-components.md` LOCK-30 同一复议结论“同一拍板的玩家规则”），三条都按推荐，下表的退路都不用，正文不改（SEN-C-717 核对）。下表留作以后改口径时的索引；使用条款第 2 版（SEN-C-559）同名一节同样不改。
- 语音要等真机测试 SEN-C-544 通过才开（SEN-C-697#32）。发布用哪一版见下面“0.4.13 发布用的全文”。

### 随 SEN-Q-871 改的句子

| 拍板点 | 推荐（本文件按这个写） | 选了退路时怎么改 |
|---|---|---|
| 第 4 点 谁能被邀请 | 只有队长能邀请，只能邀请队长自己的好友；队员之间不要求互为好友 | “Voice chat”第一条改成 “You can start a voice team of up to 8 players. You can only invite a player who's friends with everyone already in the team.”；中文改成“你可以和好友组一个语音队，最多 8 人。被邀请的人必须和队里每个人都是好友。” |
| 第 5 点 自动禁语音 | 24 小时内 3 个不同的人以骚扰或不当语音举报，自动禁语音 24 小时，之后有人复核 | 删 “Voice chat” 的 “If 3 different players report someone …” 一条（中文“24 小时内有 3 位不同的玩家……”一条） |
| 第 6 点 服务端记年龄 | 服务端随账号记“是否达到聊天年龄”，换手机不用再答 | 删 “Your account” 的 “Whether you're old enough …” 一条（中文“你是否达到……”一条）；“Children”第二段删 “Once you're signed in, we also store this answer with your account, so you aren't asked again on another phone.”（中文“登录后我们也把这个答案存在你的账号下，换手机不用再答。”）；“Delete your account”的 “and whether you're old enough to chat” 删掉（中文“和你是否达到聊天年龄的记录”） |

### 0.4.13 发布用的全文（SEN-C-717）

好友、私聊、房间聊天在 0.4.13 一起上线（所有者 SEN-C-697#29）；组队语音看真机测试 SEN-C-544（SEN-C-697#32）。两种情况各有一份可以直接发布的全文，不用再删句子：

| 情况 | 隐私政策发布用 | 使用条款发布用 | 正式服条款版本 |
|---|---|---|---|
| SEN-C-544 通过，语音一起开 | 本文件下面的“英文”“中文”两节（含语音） | `docs/legal/dynamic-farm-terms.md` 的“英文”“中文”两节（第 2 版） | `CHAT_TERMS_VERSION` 不写（开语音时默认 2） |
| SEN-C-544 没过，语音不开 | `docs/legal/dynamic-farm-privacy-no-voice.md`（不含语音） | `docs/legal/dynamic-farm-terms-v1.md`（第 1 版） | `CHAT_TERMS_VERSION` 不写（不开语音时默认 1） |

不含语音的一版是从本文件全文去掉语音句子得到的，其余逐字相同；以后改本文件正文时两份同改。之后再开语音时，换成本文件全文和条款第 2 版重新发布，玩家下次聊天前再同意一次。开关和版本的对应见 `docs/plans/C-717.md`。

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
- When you agreed to our Terms of Service, and to which version.
- Whether you're old enough to use chat and voice chat: only yes or no, not your birth year.

**Your farm**

- The plot you claim on the map and where it is.
- What's on your farm, such as crops, animals, buildings, items and coins.
- When you created your account, claimed your plot and last played.
- Your Farm visits setting: whether other players can visit your farm.

**Sign-in and security**

- Your sign-ins on each phone and the codes we email you.
- When you sign in, we use your IP address to stop repeated attempts. We keep only a coded form of the networks you've signed in from, not your IP address.

**Your profile picture**

- When you save your outfit, the game makes a picture of your character's head and shoulders. We store the latest one with your account, so it shows on any phone you sign in on.

**In shared places**

- When you're signed in and go to the pier or Washington Square, visit another player's farm, or are on your own farm, you join a room there with other players. While you're in the room, we pass your nickname, your outfit, where your character is, what it's doing and the emotes you use to the other players in the same room.
- We don't store your outfit, where you are or your emotes in these places. We keep them only in memory while you're in the room. Your profile picture is separate: see "Your profile picture" above.
- We don't keep a record of whose farms you visit or who visits yours.
- Where you are in these places means your character's position in the game, not your phone's location.

**Friends and private messages**

- Your friends, the friend requests you send and receive, and when, and how many requests you've sent in the last day, to stop spam. After a player declines your request, we keep a note of it for 7 days; a request you send them during that time isn't shown to them.
- The private messages you send and receive: who sent each one, who it was to, what it says and when. We keep each message for 30 days, then delete it.
- Which messages you've read, so we can show you what's new.
- Whether you're online, and where you are in the game. We keep this only in memory while you're connected, and store when you were last online.

**Room chat**

- When you chat at the pier, at Washington Square, on your own farm or on a farm you're visiting, we pass what you write to the players in the same room and layer who can see you.
- We don't store room chat. We hold each layer's recent chat in memory only so that the last 10 minutes of it can be added to a report. It's gone when our server restarts.

**Keeping chat safe**

- Before a private message or room chat message is sent, we check it automatically. A message with words on our block list, a link, an email address or a long number isn't sent, and we don't store it.
- We count how fast you send messages, in memory only, to stop spam.
- If you're muted, we store that you're muted, until when and why.
- If 3 different players report someone for harassment or inappropriate messages within 24 hours, that player is automatically muted for 24 hours, and we then review it.

**Voice chat**

- You can start a voice team with your friends, up to 8 players. Only the team leader can invite players, and only their own friends.
- Your microphone is off when you join a team. Only while you're in a team and your microphone is on do we pass what you say, as you say it, to the other players in your team.
- Voice chat goes through our own voice server in the United States. We don't record voice chat, and we don't store what anyone says.
- We keep who's in each team only in memory, while the team lasts. When you leave the app, voice chat disconnects and your microphone turns off.
- The app asks for access to your microphone only the first time you turn your microphone on. If you don't allow it, you can still hear your team.
- If you're banned from voice chat, we store that you're banned, until when and why.
- If 3 different players report someone for harassment or offensive voice chat within 24 hours, that player is automatically banned from voice chat for 24 hours, and we then review it.

**Blocking and reporting**

- When you block a player, we store who you blocked and when.
- When you report a player, we store who made the report, who it's about, the reason you picked, the place and when, and that player's nickname at the time. You pick the reason from a list; you can't write a message.
- When you report a player for something they wrote, we also store up to 5 recent messages written by you or that player, taken from our own records. We don't store other players' messages with the report.
- When you report a player for voice chat, there's no recording to store. We store whether you were both in the same voice team, which team it was, and how long that player had been in it.

Your outfit itself is saved only on your phone. In shared places it's passed to other players but not stored. The game doesn't use your phone's location.

## What other players see

Other players see your nickname on the plot you claimed. When you play with other players, they also see your profile picture.

Your friends see whether you're online and, while you're online, where you are in the game: at the pier, at Washington Square, on your farm, or visiting a farm (but not whose). When you're offline, they see when you were last online. Players who aren't your friends don't see any of this. Only your friends can send you private messages.

In shared places, players in the same room see your character in your outfit with your nickname over it. They see it walk, sit and fish, including what you catch, and see the emotes you use. They see what you say in room chat.

In a voice team, the other players in your team see your nickname, see when you're talking, and hear you while your microphone is on. A friend you invite sees who's already in the team before joining.

Other players can visit your farm. Visitors see your farm as it is now: your buildings and animals, fields and crops, items lying on the ground, your yard, your farm level and your nickname. They can walk around and look, but can't change anything on your farm. They can't see your bag, coins, energy, requests, kitchen or fishing.

Farm visits is on unless you turn it off. To turn it off, go to Settings › Privacy and switch off Farm visits. Anyone visiting your farm is then sent back to the map, and no one can visit until you turn it back on.

If you block a player, or they block you, neither of you sees the other in any room, and neither of you can visit the other's farm. A visit going on at the time ends. You stop being friends, and your private messages with each other are hidden from both of you. If you block a player who's in your voice team, they're removed from the team if you lead it; otherwise you leave the team. They aren't told. Reports are private: the player you report isn't told who reported them.

## How we use it

- To run your account and your farm
- To email you verification and password reset codes
- To protect accounts from misuse
- To show your profile picture on your phones and to players you play with
- To show you to other players in shared places, and hide you from players you've blocked
- To let other players visit your farm while Farm visits is on
- To let you add friends, show your friends whether you're online, and deliver your private messages
- To pass on what you say in room chat
- To run voice teams, and pass what you say to your team while your microphone is on
- To review reports, check messages, stop spam, and mute players who break the rules or ban them from voice chat, to protect players from abuse
- For product analytics, described below

We don't sell your data or use it for ads.

## Services we use

- Mixpanel: product analytics, described below.
- Mapbox: the map. Your phone loads the map from Mapbox, so Mapbox receives your IP address and device details. With Share anonymous map usage on (Settings › Licenses › Mapbox), Mapbox also collects anonymous usage data. You can turn it off there.
- Google: Google sign-in, if you use it.
- An email service that delivers our emails.

Our servers, including our voice chat server, are in the United States.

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

We keep your account, farm and Farm visits setting until you delete your account. We keep only your latest profile picture, and delete it when you delete your account. Email codes stop working after 10 minutes.

We keep a block until you unblock the player or one of you deletes their account. We keep each report, with any messages stored with it, for 365 days, then delete it.

We keep each private message for 30 days, then delete it, even if you've removed that friend or blocked the player before then. We keep a friendship until one of you removes or blocks the other, or deletes their account. We keep a friend request until it's accepted, declined or cancelled, or for 30 days. We keep a record of each mute for 365 days after it ends. We keep a record of each voice chat ban for 365 days after it ends. We keep your agreement to our Terms of Service until you delete your account.

Our encrypted backups can keep deleted data until those backups are deleted. After you delete your account, we keep a record that it was deleted: the account's internal ID, a coded form of your email address and the time.

## Delete your account

Delete your account at https://farm.sensenjoy.cn/dynamicfarm/v1/account/delete. This deletes your account, profile, profile picture, farm and Farm visits setting. It also deletes any blocks between you and other players, and reports you made or that are about you. It also deletes your friends and friend requests, all private messages between you and other players, any mute, any voice chat ban and whether you're old enough to chat, and your agreement to our Terms of Service. If you're in a voice team, you leave it and voice chat disconnects right away.

## Children

Gensen isn't meant for children under 13. We don't knowingly collect personal information from children under 13.

When you first open Gensen, or first open it after an update, it asks your birth year. If you're under 14, you can't send private messages, use room chat or use voice chat. We keep only whether you're old enough to chat, not your birth year. Once you're signed in, we also store this answer with your account, so you aren't asked again on another phone.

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
- 你同意使用条款的时间，以及同意的是哪一版。
- 你是否达到聊天和语音聊天的年龄：只记是或否，不记出生年份。

**你的农场**

- 你在地图上认领的地块及其位置。
- 农场里的东西，例如作物、动物、建筑、物品和金币。
- 你注册、认领地块和最近一次玩的时间。
- 你的“Farm visits”设置：是否允许其他玩家来拜访你的农场。

**登录和安全**

- 你在各台手机上的登录，以及我们发给你的邮件验证码。
- 你登录时，我们用 IP 地址限制反复尝试。我们只保存你登录过的网络的编码形式，不保存 IP 地址。

**你的头像**

- 你保存装扮时，游戏会给你的角色拍一张头肩像。我们把最新的一张存在你的账号下，你在哪台手机上登录都能显示。

**在共享场景里**

- 你登录后去码头或驿站（Washington Square）、拜访别人的农场，或待在自己的农场里时，会和那里的其他玩家进同一个房间。你在房间里时，我们把你的昵称、装扮、角色所在的位置、正在做的动作和你发的表情转给同一房间的其他玩家。
- 我们不保存你在这些场景里的装扮、位置和表情，只在你待在房间里时放在内存里。头像另见上面的“你的头像”。
- 我们不记录你拜访过谁的农场，也不记录谁拜访过你的农场。
- 这里的位置是游戏里角色的位置，不是你手机的位置。

**好友和私聊**

- 你的好友、你发出和收到的好友申请，以及时间；为防止刷屏，还记你最近一天发了几个申请。对方拒绝你的申请后，我们记下这件事，保留 7 天；这 7 天里你再向对方发申请，对方看不到。
- 你发出和收到的私聊：每条是谁发的、发给谁、内容和时间。每条消息保留 30 天，到期删除。
- 你读到了哪一条，用来告诉你有哪些新消息。
- 你在不在线、在游戏里的哪个地方。这些只在你连着时放在内存里；我们保存你最后在线的时间。

**房间聊天**

- 你在码头、驿站（Washington Square）、自己的农场里，或拜访别人的农场时聊天，我们把你写的话转给同一房间、同一层里看得见你的玩家。
- 我们不保存房间聊天。每一层最近的聊天只放在内存里，只用来把最近 10 分钟的话附进举报；服务器重启后就没了。

**聊天安全**

- 私聊和房间聊天的消息发出前，我们会自动检查。含屏蔽词、链接、邮箱地址或长串数字的消息不会发出，我们也不保存它。
- 我们只在内存里统计你发消息的速度，用来防止刷屏。
- 你被禁言时，我们保存你被禁言、到什么时候、原因。
- 24 小时内有 3 位不同的玩家因骚扰或不当消息举报同一位玩家，该玩家会被自动禁言 24 小时，之后由我们复核。

**语音聊天**

- 你可以和好友组一个语音队，最多 8 人。只有队长能邀请，而且只能邀请队长自己的好友。
- 进队时你的麦克风是关的。只有你在队里、而且麦克风开着时，我们才把你说的话实时转给同队的其他玩家。
- 语音经我们自己在美国的语音服务器转发。我们不录音，也不保存任何人说的话。
- 每个队里有谁，只在队伍存在期间放在内存里。你离开 App 时，语音会断开，麦克风会关掉。
- App 只在你第一次打开麦克风时请求麦克风权限。不允许也能听到队友说话。
- 你被禁语音时，我们保存你被禁语音、到什么时候、原因。
- 24 小时内有 3 位不同的玩家因骚扰或不当语音举报同一位玩家，该玩家会被自动禁语音 24 小时，之后由我们复核。

**屏蔽和举报**

- 你屏蔽一位玩家时，我们保存你屏蔽了谁、什么时候屏蔽的。
- 你举报一位玩家时，我们保存举报人、被举报人、你选的理由、地点和时间，以及对方当时的昵称。理由只能从列表里选，不能写留言。
- 因为对方写的内容举报时，我们还会从自己的记录里取出你和对方最近写的最多 5 条消息，和举报一起保存。其他玩家的消息不会存进举报。
- 因为语音举报时，没有录音可存。我们保存你们当时是否在同一个语音队、是哪个队，以及对方在队里待了多久。

装扮本身只存在你的手机上。在共享场景里，装扮会转给其他玩家，但不保存。游戏不使用你手机的位置。

## 其他玩家能看到什么

其他玩家能在你认领的地块上看到你的昵称。你和其他玩家一起玩时，他们也能看到你的头像。

你的好友能看到你在不在线；在线时还能看到你在游戏里的哪个地方：码头、Washington Square、自己的农场，或在拜访别人的农场（不显示是谁的）。你离线时，他们能看到你最后在线的时间。不是好友的玩家什么都看不到。只有好友能给你发私聊。

在共享场景里，同一房间的玩家能看到你穿着装扮的角色和头顶的昵称，看到它走动、坐下和钓鱼，包括你钓到了什么，也能看到你发的表情，还有你在房间聊天里说的话。

在语音队里，同队的其他玩家能看到你的昵称、看到你什么时候在说话，在你开着麦克风时听到你说话。你邀请的好友在加入前能看到队里已经有谁。

其他玩家可以来拜访你的农场。访客看到的是你农场现在的样子：建筑和动物、田和作物、地上的物品、院子、农场等级和你的昵称。访客只能走动和观看，不能改动你农场里的任何东西，也看不到你的背包、金币、体力、委托、厨房和钓鱼。

“Farm visits”默认打开，除非你关掉。要关掉，到设置 › Privacy 关掉“Farm visits”。关掉后，正在拜访的人会被送回地图，在你重新打开之前，谁都不能来拜访。

你屏蔽了一位玩家，或对方屏蔽了你，你们在任何房间里都互相看不见，也不能拜访对方的农场，正在进行的拜访会结束。你们不再是好友，你们之间的私聊对两人都不再显示。如果你屏蔽的玩家和你在同一个语音队里：你是队长，就把对方移出队伍；不是，就由你退出。对方不会收到通知。举报是保密的：被举报的玩家不会知道是谁举报的。

## 我们怎么用

- 运行你的账号和农场
- 给你发验证码和重设密码的验证码
- 防止账号被滥用
- 在你的手机上和一起玩的玩家那里显示你的头像
- 在共享场景里让其他玩家看到你，并对你屏蔽的玩家隐藏你
- 在“Farm visits”打开时让其他玩家拜访你的农场
- 让你加好友，告诉好友你在不在线，传送你的私聊
- 转发你在房间聊天里说的话
- 组语音队，在你开着麦克风时把你说的话转给同队的人
- 查看举报、检查消息、防止刷屏、禁言或禁语音违反规则的玩家，保护玩家不受骚扰和滥用
- 产品分析，见下文

我们不出售你的数据，也不用于广告。

## 我们使用的服务

- Mixpanel：产品分析，见下文。
- Mapbox：地图。你的手机从 Mapbox 加载地图，所以 Mapbox 会收到你的 IP 地址和设备信息。打开“Share anonymous map usage”（设置 › Licenses › Mapbox）时，Mapbox 还会收集匿名使用数据，你可以在那里关掉。
- Google：Google 登录，如果你使用。
- 替我们发送邮件的邮件服务。

我们的服务器（包括语音服务器）在美国。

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

你的账号、农场和“Farm visits”设置保留到你删除账号为止。头像只保留最新的一张，删除账号时一起删掉。邮件验证码 10 分钟后失效。

屏蔽记录保留到你解除屏蔽，或你们其中一人删除账号为止。每条举报（连同和它一起保存的消息）保留 365 天，到期删除。

每条私聊保留 30 天，到期删除；在这之前删了好友或屏蔽了对方，也一样保留到 30 天。好友关系保留到你们其中一人删除或屏蔽对方，或删除账号为止。好友申请保留到被同意、拒绝或撤回，最长 30 天。每条禁言记录保留到禁言结束后 365 天。每条禁语音记录保留到禁语音结束后 365 天。你同意使用条款的记录保留到你删除账号为止。

加密备份里可能留有已删除的数据，直到这些备份被删除。你删除账号后，我们保留一条删除记录：账号内部编号、邮箱地址的编码形式和删除时间。

## 删除账号

在 https://farm.sensenjoy.cn/dynamicfarm/v1/account/delete 删除账号。删除后你的账号、资料、头像、农场和“Farm visits”设置都会删掉，你和其他玩家之间的屏蔽、你提交的举报和针对你的举报也一并删掉。你的好友和好友申请、你和其他玩家之间的全部私聊、禁言记录、禁语音记录和你是否达到聊天年龄的记录，以及你同意使用条款的记录也一并删掉。如果你在语音队里，会离开队伍，语音立即断开。

## 儿童

Gensen 不面向 13 岁以下的儿童。我们不会有意收集 13 岁以下儿童的个人信息。

你第一次打开 Gensen，或更新后第一次打开时，它会问你的出生年份。未满 14 岁不能发私聊，也不能用房间聊天和语音聊天。我们只保存你是否达到聊天的年龄，不保存出生年份。登录后我们也把这个答案存在你的账号下，换手机不用再答。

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
| 其他玩家一起玩时看到头像 | SEN-C-824：组队语音里，同队的人和收到这支队邀请的人看得到队员的头像（`server/src/parcels/voice_team.ts` 队伍里每人带头像图的 sha256，图按句柄从 `GET /v1/parcels/voice/team/avatar/:handle` 取，只给同队或有未过期邀请的人，有屏蔽的取不到；客户端 `modules/dynamic_farm/parcel_team_pictures.gd` 只放内存）。房间、好友列表等别处仍不读别人的头像，以后开放时在这里补上出处 |
| 装扮本身只在手机上；共享场景里转给别人但不保存 | `modules/avatar/persistence/outfit_store.gd` 写 `user://`；头像图是装扮拍出来的图片，不含装扮零件列表。房间里转的是装扮零件编号：客户端 join 时带 `OnlineAppearance.payload(Avatar.load_outfit())`（SEN-C-328 `modules/dynamic_farm/parcel_room_online.gd` 的 `connection`），服务端按零件表校验后只放在房间内存里转给同房的人（`server/src/p0/online/appearance.ts`、`hub.ts`），不写库 |
| 在码头、驿站进房间，转昵称、装扮、位置和动作，不保存 | SEN-C-326 `server/src/parcels/online.ts`：`/v1/parcels/online` 只认正式账号的登录 token，房间只有 `df-pier:aquatic_park`、`df-post:washington_square`（`ROOM_KINDS`；农场拜访的房间不在表里，按地块现开，见下面“农场房间”一行），每层 12 人（`assets/farm/data/dynamic_farm.json` 的 `online`）；名单带昵称 `name`（`users.display_name`），`player` 是单向哈希，不带账号编号；快照帧带房间里的坐标、朝向、动作（`p0/online/frame.ts`）；码头另有钓鱼广播：落点、咬钩、收线、结果和鱼种（`hub.ts` 的 `fish`），结果仍由各人存档判定。房间只在内存里，不读不写存档（`docs/plans/C-326.md`）；断线 60 秒内回原层（`REJOIN_MS`），这 60 秒只记房间和层号，不记位置和装扮（`p0/online/rooms.ts` 的 `recent`）。房间服务没有按人写日志。客户端登录后进码头、驿站自动连（SEN-C-328 `parcel_room_online.gd` 的 `can_join`；SEN-C-329 码头），玩家没有单独的开关 |
| 坐标是游戏里的位置，不是手机位置 | 快照帧里的 x、z 是场景里的米数，服务端限在房间范围内、不超过步行速度（`p0/online/rooms.ts`）；客户端不读定位（见“游戏不使用手机位置”一行） |
| 农场房间：拜访别人或待在自家农场时进房间，转的东西和码头、驿站相同，不保存 | SEN-C-390 `server/src/parcels/visits.ts`：每块地一个房间 `df-farm:<社区>:<地块>`，走同一个房间服务（`online.ts` 的 `visits`、`p0/online/hub.ts`），只有一层；访客最多 8 个（`dynamic_farm.json` 的 `online.farm.visitors`），农场主另占一位、总能进自家的。访客只认正式账号（游客 401）。名单（昵称）和快照帧（坐标、朝向、动作）和码头、驿站相同，只在内存，不写库（`docs/plans/C-390.md`）。客户端：访客从地块卡 `Visit farm` 进（SEN-C-391），农场主在自家农场时连房间、看到访客的人物和名牌（SEN-C-392）。在访客房间里举报时，`parcel_reports.place` 是这个房间编号（含地块编号），超过 64 个字符截断 |
| 访客看到你农场的什么、看不到什么，只能看 | 只读视图 `GET /v1/parcels/visit` 只给 `VISIT_FARM_FIELDS`：`v`、`level`、`buildings`（养殖建筑带 `animals`）、`house`、`cleared`、`tilled`、`crops`、`drops`（只给已落地的）、`gathered`（外围物件采过没有）、`yard`、`wild`（`visits.ts` 的 `visitorFarm`），另有农场主昵称 `owner.name`、单向哈希句柄 `owner.handle`，以及地块编号和中心点（地图上本来公开）。不给 `bag`、`coins`、`energy`、`board`（委托）、`kitchen`、`fishing`、`grants`、`pail_water`、`seed_aid_day`、`blueprints_claimed`、`sales`。正文的对应：buildings and animals = `buildings`；fields and crops = `cleared`、`tilled`、`crops`；items lying on the ground = `drops`；yard = `yard`、`wild`、`gathered`；farm level = `level`；requests = `board`。改农场的接口仍全是 `/v1/parcels/mine/…`，按 token 找自己的地，访客写不到别人的地（`docs/plans/C-390.md`“只能看”，测试 `server/test/parcels/visits.test.ts`） |
| Farm visits 默认开、怎么关、关掉送走访客 | `parcel_visit_settings`（`player_id`、`allow_visits`、`updated_at`），没有这一行就是开（`visits.ts` 的 `allows`，SEN-C-299#9 第 1 题按默认，SEN-C-299#11）；`GET`／`PUT /v1/parcels/visits/settings`。关掉时正在拜访的人收到 `{t:'departed', code:'VISIT_ENDED'}`（`setAllow` → `endVisits`），客户端回地图并提示 `The visit has ended`（SEN-C-391）；关着时视图和进房都回 `VISIT_UNAVAILABLE`。入口 Settings › Privacy › `Farm visits`（设计稿 SEN-C-327 图 5，文案 SEN-C-327#33），由 SEN-C-392 做 |
| 屏蔽后不能互相拜访，正在进行的拜访结束，对方不知道 | `visits.ts` 的 `welcome`：屏蔽（任一方向）和关了拜访回同一个 `VISIT_UNAVAILABLE`，而且先判这两种，所以被屏蔽的人在人满时也看不到 `VISIT_FULL`；加屏蔽时 `ParcelSafety.blocked` → `ParcelVisits.blocked`，在对方农场里的人被送走，收到的和关了拜访相同（`VISIT_ENDED`） |
| 不记录谁拜访了谁 | 访客房间的农场主和成员只在进程内存（`visits.ts` 的 `farms`，没人以后 10 分钟删）；拜访不写库、不记次数、不发奖励，`visits.ts` 没有 Mixpanel 事件。`GET /v1/parcels/online/presence` 不列访客房间（`online.ts`），地图上看不出谁家有人 |
| 表情：同房的人看到，不保存 | SEN-C-394（交付 D-1077，写本文件时待合并）`p0/online/hub.ts` 的 `emote`：4 个固定表情（`EMOTES`：`wave`、`thumbs_up`、`heart`、`laugh`），没有文字；转给同一层里看得见发送者（屏蔽了的收不到）、且 join 时声明画得出这个表情的人；每人 2.75 秒只算一次，只记内存里的时间。不进存档、不进快照帧、不写库、不发奖励。码头、驿站和农场房间共用同一个房间服务（`docs/plans/C-394.md`） |
| （正文不写）地图上的人数 | `GET /v1/parcels/online/presence` 只返回每个房间各层合计的人数，没有名单、昵称或编号（`online.ts` 的 `PRESENCE_PATH`），不是个人数据；客户端现在还没用它，所以正文不写 |
| 屏蔽：互相看不见、不通知、存谁屏蔽了谁和时间 | SEN-C-330 `server/src/parcels/safety.ts`：`parcel_blocks`（`blocker_id`、`blocked_id`、`created_at`，一行一个方向，`server/src/db/schema.sql`）；hub 的 `hides(a, b)` 任一方向有屏蔽就在名单、快照帧、钓鱼广播里互相滤掉；解除屏蔽就删这一行，没有保留期 |
| 举报：固定理由、存什么、365 天、保密 | SEN-C-330 `parcel_reports`：`reporter_id`、`target_id`、`reason`（`offensive_name`/`harassment`/`cheating`/`other`，CHECK 约束，不收自由文字）、`place`（房间编号）、`layer`、`target_name`（举报时对方的昵称）、`created_at`；同一对象 24 小时一次、每人 24 小时 20 次；`SAFETY_LIMITS.retention_days = 365`（`.env` 的 `PARCEL_REPORT_RETENTION_DAYS`），app 启动时和之后每小时删掉更早的；运维导出 `ops.sh reports export`，只能写到受控存储（`server/deploy/dynamicfarm/README.md`“房间里的举报”）。不发邮件，不告诉被举报人是谁举报的（举报原因抽屉的说明行 `Reports are private. %s won't know it was you.`，SEN-C-327#33） |
| 游戏不使用手机位置 | 动态农场地图不调用 `start_location`（`scenes/dynamic_farm/dynamic_farm_map.gd`）；地图插件清单去掉了定位权限（`tools/android/overlay/AndroidManifest.xml`）。“定位”键只回到自己的地块 |
| 其他玩家看到地块上的昵称 | `GET /v1/parcels` 返回每块已认领地块的 `nickname`（`users.display_name`），不返回对方账号编号（`server/src/parcels/routes.ts`） |
| 发验证码 | `server/src/accounts/mailer.ts`，正式服经 `.env` 的 `SMTP_URL`、`MAIL_FROM` 发信 |
| Mixpanel 产品分析 | 见 `docs/legal/dynamic-farm-privacy-analytics.md`（SEN-C-204） |
| Mapbox 地图和匿名使用数据开关 | 手机直接从 Mapbox 加载地图；`Share anonymous map usage` 是 Mapbox SDK 自己的遥测开关，默认开（`scenes/map_poc/map_usage.gd`，设置 › Licenses › Mapbox › Map data） |
| Google 登录 | Android Credential Manager 在手机上取 Google ID token，服务端校验（`server/src/accounts/google_token.ts`） |
| 服务器在美国（包括语音服务器） | 正式服在美西（`tools/android/dynamic_farm_export.py` 的 `RELEASE_TARGET`，`server/deploy/dynamicfarm/README.md`）。语音服务器按 SEN-Q-854 在美西新买一台机器自建 LiveKit（SEN-C-539 部署，C-534#55 更正了方案里的香港）；SEN-C-539 部署后在这里补机器所在地域和地址。香港那台自建 LiveKit 已释放（C-539#16），动态农场不用它 |
| 保留到删除账号 | 账号和农场没有按时间自动删除；闲置回收只针对游客（`PARCEL_IDLE_RECLAIM_DAYS`），正式服没有游客（`GUEST_ACCOUNTS=closed`） |
| 加密备份 | `ops.sh backup`：每天一次，`age` 加密；定时备份本机留最近 14 份（`DF_BACKUP_KEEP`），部署前等带标签的备份不轮换、要手工删，异地副本归主机备份方案（`server/deploy/dynamicfarm/README.md`“备份与恢复”） |
| 删除记录 | `account_deletions`：`user_id`、`provider_uid`（邮箱账号是邮箱的 HMAC `email:<emailKey>`）、`requested_at`、`source`、`apple_revocation`；不带外键、不存邮箱原文 |
| 删除账号 | 网页 `GET/POST /v1/account/delete`（邮箱验证码确认）；删除 `users` 行，级联删除 `user_identities`、`login_networks`、`players`→`tokens`、`parcel_claims`、`parcel_reclaims`、联机行，再删 `email_codes`，最后请求 Mixpanel 删除（`routes.ts` 的 `deleteUserEverywhere`、`pg_store.ts` 的 `deleteUser`）。头像随删号删除由 SEN-C-322 实现，合入后补出处。屏蔽和举报（SEN-C-330）：`parcel_blocks` 两列、`parcel_reports` 的 `reporter_id`、`target_id` 都 `REFERENCES players(id) ON DELETE CASCADE`，删号时它屏蔽的、屏蔽它的、它提交的和针对它的举报一并删除；删号同时断开它所有的房间连接（`docs/plans/C-326.md`）。拜访开关（SEN-C-390）：`parcel_visit_settings.player_id` 同样 `ON DELETE CASCADE`；删号时它农场里的访客被送走（`visits.ts` 的 `forget`，`docs/plans/C-390.md`“删号”） |
| 13 岁以下 | 生日不足 13 岁拒绝保存（`profile.ts`）；生日选填，不做年龄验证 |
| 联系邮箱 | `P0Legal.SUPPORT_EMAIL`（所有者 11-12 指定的地址） |
| （SEN-C-717 核对说明） | 下面好友、聊天、年龄、语音各行由 SEN-C-717 在 integration/dynamicfarm `e27ee4da4` 上对照已合并的代码重写，括号里是引入它的合并提交。逐条结论和有出入的处理见 `docs/plans/C-717.md` |
| 同意使用条款：时间和版本 | SEN-C-526（`b873c209c`）、SEN-C-557（`2cd96de49`）：`parcel_chat_terms`（`player_id`、`version`、`agreed_at`，每个版本一行，`ON DELETE CASCADE`，`server/src/db/schema.sql`）；接口 `GET/POST /v1/parcels/chat/terms`；客户端第一次打开 Friends 页（`scenes/dynamic_farm/parcel_profile.gd`）、私聊（`chat_page.gd`）、码头驿站聊天条（`parcel_room_chat.gd`）前弹同意卡；服务端发私聊、房间发言都要求同意当前版本。版本 `CHAT_TERMS_VERSION`（默认 1，开语音时默认且最低 2，`server/src/parcels/chat_terms.ts`，SEN-C-559 `192eb753d`） |
| 好友、申请、被拒后 7 天、申请最长 30 天、每天申请数 | SEN-C-522（`06316b44f`）、SEN-C-564（`b60b2a816`）：`parcel_friends`（一对两行）、`parcel_friend_requests`（`created_at`、`hidden`、`declined_until`）、`parcel_friend_declines`（`until`）、`parcel_friend_quota`（`window_start`、`sent`，24 小时一窗），都随账号级联删除；默认 `decline_ms` 7 天（`PARCEL_FRIEND_DECLINED_DAYS`）、`request_ttl_ms` 30 天，每小时清理（`server/src/parcels/friends.ts`）。被拒后申请不删，标 `hidden`、对发起方仍显示“已申请”，7 天内再发也存成 `hidden`，对方看不到（`friends.ts` 的 `request`、`decline`）——所以正文写“对方看不到”，不写“不能再申请”。屏蔽时同一事务删两人的好友、申请和拒绝记录（`unlinkFriends`，`safety.ts`）；屏蔽着发来的申请存成 `hidden`，30 天删 |
| 私聊：谁发、发给谁、内容、时间，30 天；读到哪一条；删好友或屏蔽后隐藏但保留到期 | SEN-C-523（`b526b840a`）：`parcel_dms`（`from_id`、`to_id`、`body` 1～200 字、`nonce`、`created_at`）、`parcel_dm_reads`（`last_read_id`、`hidden_before_id`）；`PARCEL_DM_RETENTION_DAYS` 默认 30（SEN-Q-835 D2），启动时和之后每小时清（`server/src/parcels/social.ts`）；删好友、屏蔽后按 `hidden_before_id` 对两人隐藏，行留到到期；只有好友能发（`social.ts`，加锁后再查一次）；任一方删号级联删除 |
| 在线和所在地点只在内存，保存最后在线时间；只有好友看得到 | SEN-C-523：连着社交连接 `/v1/parcels/social` 就算在线；地点现查房间内存：码头 `df-pier:aquatic_park`、驿站 `df-post:washington_square`、自家农场 `home`、别人农场只给 `visiting`（不给是谁的），地图、厨房、披萨店不给地点；只推给好友（SEN-Q-835 D1）。最后在线时间存 `parcel_social_seen.last_seen_at`，断开时写，随账号删除 |
| 房间聊天：同房同层看得见你的人收到；不存库；举报只取最近 10 分钟 | SEN-C-529（`372dba561`）、SEN-C-654（`f3bb9d98c`）：码头、驿站开频道（`server/src/parcels/online.ts`）；SEN-C-827 起自家农场、拜访的农场也开（`online.farm.chat` 不写为开，农场的频道就是此刻在这块地上的农场主和访客；依据所有者 SEN-C-817#12 第 1 题答复，原来“农场拜访不开”出自 PM SEN-C-515#14，已被取代），客户端底部聊天栏 SEN-C-828；以后新登记的多人空间默认带频道；`PARCEL_FRIENDS` 关着时频道全关（农场的也关）。`hub.ts` 只转给同层看得见发送者、join 时声明了 `chat` 的人。内存 `RecentChat`（`chat_safety.ts`，`recent: {keep_ms: 10 分钟, max: 100, context: 5}`）不写库；超过 10 分钟的行在下次有人说话或定期扫时去掉，没人说话的层不会立刻清，所以正文写“服务器重启后就没了”、举报只取最近 10 分钟，不写“所有人离开后就没了”。删号时这个人的话从内存删掉 |
| 消息发出前自动检查，被拦的不保存；限流只在内存 | SEN-C-521（`adfff6748`）、SEN-C-535（`cd799c414`）：`chat_filter.ts` 的 `CHAT_FILTER_DEFAULTS`（`contacts: true`、`digit_run: 7`，即连续 7 位以上数字），词表、链接、邮箱都拦；被拦的消息不写库，代码里没有记录原文或原因的日志；限流计数和 30 秒内的上一句（查重复）只在内存（`chat_safety.ts`）。正式服不写 `CHAT_BLOCK_CONTACTS`，即开 |
| 禁言：被禁言、到什么时候、原因；结束后 365 天删；自动禁言 | SEN-C-521：`parcel_chat_mutes`（`muted_until`、`reason`、`created_at`、`created_by`）；结束超过 `PARCEL_REPORT_RETENTION_DAYS`（默认 365）天的行由 `index.ts` 的 “chat mute purge” 删掉，不是结束就删——正文按代码改成“结束后 365 天”。自动禁言 `{reporters: 3, window_ms: 1 天, duration_ms: 1 天, reasons: ['harassment','offensive_message']}`，不缩短已有的更长禁言；人数 `CHAT_AUTO_MUTE_REPORTERS`（默认 3，0 为关）。**正式服 `.env` 现在是 `CHAT_AUTO_MUTE_REPORTERS=0`（SEN-C-651 第 2.5、2.6 节），聊天上线部署时要删掉这一行，否则正文这句不成立** |
| 举报带原文：最多 5 条，只有举报人和被举报人写的 | SEN-C-521、SEN-C-523：`parcel_reports.context`；私聊取举报人选的这一会话里的消息，没选就取两边最近 5 条（`social.ts`）；房间取举报人选的两人的话，没选就取被举报人最近的，最多 5 条（`RecentChat.pick`）；不附第三人的话。随举报 365 天删除，随删号级联删除 |
| 首次打开问出生年，未满 14 岁不能聊天，只存是否达到 | SEN-C-531（`82ef7ce4b`）、SEN-C-530（`f201e6dd3`，默认打开）：`modules/dynamic_farm/age_gate.gd`，`DEFAULT_ON := true`，`project.godot`、`export_presets.cfg`、`tools/android/dynamic_farm_export.py` 都没有改它，正式包是开的；答案只存手机 `user://dynamic_farm_age.json` 的 `age_ok`；这台手机没答过就问（新装、或从没问过的旧版更新上来），答过不再问。按“今年 − 出生年 ≥ 14”算（照 P0 `p0_age_card.gd`）。客户端拦私聊、房间聊天、语音的入口（`chat_allowed()`、`voice_allowed()`）；服务端也查 `parcel_age_answers`，没有记录或没过的账号发、收、读都不行（开关 `PARCEL_CHAT_AGE_GATE`，默认开；关着时三样都不查），语音照旧查 `age_ok`：发——SEN-C-720 起私聊（`social.ts` 的 `dm`）、房间频道发言（`online.ts` 的 `say`）发出前查，回 `AGE_GATE`，不发不存；收——SEN-C-782 起进开着频道的房间时查，不给这次进房的频道（`joined` 回 `chat: false`，同层的发言不推给他），连着时答成“没过”马上收回，私聊发给他的不存不推（发件人收到 `AGE_GATE` 和 `recipient: true`）；读——SEN-C-785 起读一个会话的历史（`GET /v1/parcels/dms`）回 `AGE_GATE`，好友面板里不带最近一条消息的原文（查年龄出错时也不给），所以 SEN-C-782 之前已经存进库、发给他的旧私聊也读不到 |
| 服务端随账号记是否达到聊天年龄，换手机不用再答；删号时删 | SEN-C-541（`8dc3cc149`）、SEN-C-542（`bd7682cba`）：接口 `POST /v1/parcels/voice/age {ok}`，表 `parcel_age_answers`（`age_ok`、`answered_at`，随账号级联删除），“没过”之后不能改成“过”；`DF_VOICE_AGE_GATE` 默认开，发证、邀请、接受都要求 `age_ok = true`。SEN-C-718：客户端登录后先读服务端的答案，有就不再问（换手机不用再答）。SEN-C-720：另有不依赖语音的接口 `GET`／`POST /v1/parcels/age`（`server/src/parcels/age.ts`，同一张表），客户端答完年龄页、或手机上答过而服务端没有时都经它上传（`modules/dynamic_farm/parcel_age_api.gd`），所以语音关着时服务端也存；旧的语音接口照收。正文和代码一致 |
| 语音队：最多 8 人，只有队长能邀请，只能邀请队长的好友；队伍只在内存 | SEN-C-541：`voice_team.ts` 的 `team_max: 8`（`DF_VOICE_TEAM_MAX` 只能调低，2～8）；`invite` 要求对方是邀请人自己的好友，不是队长回 `NOT_LEADER`，没有队的人邀请就成为新队队长；`kick` 只有队长，`leave` 谁都可以；`accept` 不要求和其他队员是好友（SEN-Q-871 第 4 点推荐）。队伍只在服务端内存，不建表。队员变了就换语音房间（`server/src/realtime/voice.ts` 的 `rotate`） |
| 进队麦克风关；开着麦克风才转给同队的人 | SEN-C-542、SEN-C-642（`8d3a6b6fe`）：`modules/net/voice_session.gd` 进队是只听、麦克风关；队员变动、断网自动重连时沿用自己原来的麦克风选择（测试 `test_automatic_room_rejoin_preserves_user_audio_choice_but_leave_resets_it`），离开再进才重置为关——正文写的是“进队时关”，不受影响。语音证只发给队里的人（`realtime/voice.ts`，不在队回 `VOICE_NO_PARTY`），只能发麦克风 |
| 经我们自己在美国的语音服务器转发；不录音、不存声音 | SEN-C-556（`4b0161263`）、SEN-C-558（`aeae10a05`）：`server/deploy/voice/`：自建 LiveKit，阿里云美西（硅谷）专用机 US-voice，正式域名 `df-voice.prismoworks.com`；compose 只有 LiveKit 和 Caddy，没有 Egress（录制）服务；Caddy 不记访问日志；安卓插件只计数，不录、不存、不传 PCM。**没核到**：LiveKit 日志（`level: info`，Docker 按大小轮换 3×10 MB）记不记玩家 IP、留多久，仓库里没有依据，开语音前要在机器上确认（`docs/plans/C-717.md`） |
| 离开 App 时语音断开、麦克风关 | SEN-C-542：退到后台 `voice_session.gd` 调 `leave()`（麦克风关），插件 `onMainPause`／`onMainStop` 断开；回来不自动重连，要点 Reconnect；队伍位置保留 3 分钟（`away_grace_ms`） |
| 第一次开麦才要麦克风权限，不给也能听 | SEN-C-542：进队不要权限，第一次点开麦才 `request_permission`；拒绝后仍能听，再点出说明卡（`voice_team_ui.gd`）。安卓清单加 `RECORD_AUDIO`、`MODIFY_AUDIO_SETTINGS`、`BLUETOOTH_CONNECT`（`tools/android/prepare_voice_plugin.py`），运行时只请求 `RECORD_AUDIO`；`dynamic_farm_export.py` 的读回要求三项都在 |
| 禁语音：被禁、到什么时候、原因；结束后 365 天删；自动禁语音；还能听 | SEN-C-541、SEN-C-638（`2b94e56c1`）：`parcel_voice_bans`（`muted_until`、`reason`、`created_at`、`created_by`，随账号级联删除）；结束超过 `PARCEL_REPORT_RETENTION_DAYS`（默认 365）天才由 “voice ban purge” 删——正文按代码改成“结束后 365 天”。被禁时邀请、接受回 `VOICE_BANNED` 带 `until`，语音证只给收听（`canPublish: false`）；客户端 `Voice chat is off for you until %s.`（`parcel_voice_team.gd`）。自动禁语音 `auto_ban: {reporters: 3, window_ms: 1 天, duration_ms: 1 天, reasons: ['offensive_voice','harassment']}`，`DF_VOICE_AUTO_BAN_REPORTERS` 默认 3；`harassment` 同时计入文字自动禁言。“之后有人复核”没有代码，靠运维 `ops.sh voice list`／`unban` |
| 语音举报：没有录音，只存是否同队、队伍、对方在队里待了多久 | SEN-C-541：只能举报当时和自己同队的人；`place` 存 `df-voice:<队伍编号>`、`layer` 存对方在队里待了多少秒、`target_name` 存当时的昵称，`context` 为空，不收客户端的文字或音频。随举报 365 天删除，随删号级联删除 |
| 同队的人看到昵称、谁在说话，开麦时听到；被邀请的人加入前看到队里有谁 | SEN-C-541：队伍视图 `{handle, name}`，LiveKit 身份用单向句柄、显示名用昵称；邀请推送 `team_invite` 带 `members`（句柄和昵称）。SEN-C-542：说话亮环、麦克风状态（`voice_team_ui.gd`）。好友行不加“在语音里”的标记，所以正文不写好友能看到你在语音里 |
| 屏蔽时同队：队长移出对方，不是队长就自己退出；对方不知道 | SEN-C-541 `voice_team.ts` 的 `blocked`：屏蔽方是队长就把对方移出（对方只看到队伍结束），不是就自己退出；邀请静默取消。屏蔽同时解除好友（SEN-C-522），对方在好友列表里看得出你不见了，和删好友一样（设计稿 SEN-C-515 图 5），正文“对方不会收到通知”指没有通知 |
| 删号时离队、语音断开，删禁语音记录 | SEN-C-541、SEN-C-618（`32be00e69`）：删号先 `closeSessions` → 离队并收回语音证（删掉 LiveKit 房间），再 `forget`（`server/src/http/app.ts`）；`parcel_voice_bans`、`parcel_age_answers` 随账号级联删除 |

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
- 多人（SEN-C-331）：只写了码头和驿站。农场拜访和固定表情由 SEN-C-395 补上（见下面几条）。
- 拜访和表情（SEN-C-395）：正文依据的是已合并的服务端 SEN-C-390，以及设计稿 SEN-C-327、文案 SEN-C-327#33 和三张客户端卡的卡面（SEN-C-391 访客、SEN-C-392 农场主和设置开关、SEN-C-394 表情）。写本文件时这三张还没合并；合并后核对设置入口 Settings › Privacy › Farm visits、关掉后访客回地图、农场主在自家农场时连房间这三处，有出入就改本文件。
- 拜访和表情（SEN-C-395）：“What other players see”写访客看到的东西用的是玩家能认出的说法（建筑和动物、田和作物、地上的物品、院子、农场等级、昵称），没有逐个列字段；字段和正文的对应见对照表“访客看到你农场的什么”一行。“看不到”列的是背包、金币、体力、委托、厨房和钓鱼，补发、水桶、种子兜底、蓝图领取这些玩家看不到名字的记录也不给，正文不逐个写。
- 拜访和表情（SEN-C-395）：农场主放弃地块时，正在拜访的人不会马上被送走，下次进房或拿视图时才被拒（SEN-C-390#18）。放弃只在内部测试服打开，正文不写；正式服打开放弃之前要补上送走访客，或者在本文件补一句。
- 拜访和表情（SEN-C-395）：“We don't keep a record of whose farms you visit”说的是拜访本身不留记录。在农场房间里举报时，举报记录的地点是这个农场的房间编号（含地块编号），这已在“Blocking and reporting”的“the place”里写明，不另写。
- 拜访和表情（SEN-C-395）：Play 审核说明（`docs/legal/play-review-access.md`）还是单人流程，审核员要看拜访得有两个账号，按 SEN-C-305 第 4.4 节在拜访上线那一版的审核说明里一起改，不在本卡。
- 多人（SEN-C-331）：举报怎么处理（重置昵称、停用账号）还没有工具，由所有者执行（SEN-C-299#9 第 2 题），政策只写“查看举报，保护玩家”，不承诺具体处理方式。
- 好友和聊天（SEN-C-527）：保留期、好友看到的地点、自动禁言、年龄按 SEN-Q-835 的推荐写，所有者已选“9 条都按推荐”（SEN-C-515#70）。自动禁言、条款第 1 节、年龄页三处措辞按 PM 定稿（SEN-C-527#13）改过。以后改口径时按开头“随 SEN-Q-835 改的句子”改，使用条款同步改。
- 好友和聊天（SEN-C-527）：自动禁言写了“we then review it”。现在举报没有人值班，靠所有者导出看（C-330“没做的”）；上线后举报多了，要另定谁来复核。
- 好友和聊天（SEN-C-527）：同一人对同一对象 24 小时只能举报一次（SEN-C-330）。同一个人先在房间聊天、再在私聊里骚扰时，第二次举报存不下新的原文（C-514 审核建议 2，交给 SEN-C-521）。正文只写“最多 5 条”，不受影响。
- 好友和聊天（SEN-C-527）：删好友后私聊对两人都隐藏、保留到 30 天，写在“How long we keep it”；“What other players see”只写了屏蔽后隐藏，删好友在对方看来和屏蔽一样（设计稿 SEN-C-515 图 5），不另写。
- 好友和聊天（SEN-C-527）：Play 数据安全表单的改法在 `docs/legal/dynamic-farm-play-data-safety.md` 第 8 节；分级问卷（IARC）的现行回答仓库里没有记录，改答按 C-514 第 4.3 节，合并后另开待办，所有者本人确认后提交。
- 语音（SEN-C-543）：正文按 C-534 方案、设计稿 SEN-C-540 第 2 版和 SEN-C-541、SEN-C-542、SEN-C-539 的卡面写，写的时候三张都还没合并。SEN-C-717 已按对照表的语音几行逐行核对：禁语音记录保留期按代码改了正文，其余和代码一致；服务端记年龄“换手机不用再答”列为代码问题（见下面 SEN-C-717 几条）。
- 语音（SEN-C-543）：谁能被邀请、自动禁语音、服务端记年龄按 SEN-Q-871 的推荐写。SEN-Q-871 已结案，所有者选“5 条都按推荐做”，三条都按推荐，不用改（SEN-C-717）。
- 语音（SEN-C-543）：服务器所在地按 SEN-Q-854 写成美国（C-534#55）。C-534 方案第 4.1 节原写“语音服务器在香港”，已不适用。语音服务器的 IP 地址：LiveKit 连接时会看到玩家的 IP 地址（WebRTC 建连需要），正文没有写语音服务器记不记 IP。SEN-C-539 部署时要确认 LiveKit 日志不长期保存 IP 地址；做不到就在“Voice chat”补一句保存了什么、多久。SEN-C-717 核对时仓库里仍没有这项依据（语音机部署文件只写了日志级别 `info` 和按大小轮换），开语音前要在机器上确认。
- 语音（SEN-C-543）：使用条款 `docs/legal/dynamic-farm-terms.md` 本卡没改（卡面只列隐私政策、数据安全表单、分级和审核说明）。条款第 4 节“In chat, your nickname and anywhere else in the game”已包含语音里说的话；第 5 节只写了禁言，没写禁语音。要不要给条款补禁语音一条（实质改动，条款版本要从 1 加到 2，玩家下次聊天前要再同意一次），交 PM 另定。后来 SEN-C-559 已补，条款第 2 版随语音生效。
- 语音（SEN-C-543）：“Voice chat”写的是“你离开 App 时语音断开”，没写“3 分钟内回来仍在队里”。队伍位置只在内存里，属于玩法细节，不涉及收集数据，正文不写。
- 语音（SEN-C-543）：网页删号页（`GET /v1/account/delete`，测试 `server/test/http/accounts.test.ts` 核对的那几句）列了删号时删什么。语音上线时，删号页要补上禁语音记录和年龄记录，由服务端卡 SEN-C-541 照本文件“Delete your account”改，本卡只改 docs/legal。SEN-C-717 核对：C-541 没有改删号页（`server/src/accounts/delete_page.ts`，最后一次改是 SEN-C-406），好友、申请、私聊、禁言、禁语音、年龄记录、同意条款记录都没列；服务端实际都删了。列为代码问题，见 `docs/plans/C-717.md`。
- 好友和聊天、语音（SEN-C-717）：在 integration/dynamicfarm `e27ee4da4` 上逐句对照已合并的代码。按代码改了四处正文（中英同改）：被拒后 7 天“不能再申请”改成“再发的申请对方看不到”，并补记每天申请数；房间聊天“所有人离开就没了”改成“服务器重启后就没了”；禁言、禁语音记录“保留到结束”改成“结束后 365 天”。列为代码问题、正文暂不改的：换手机仍会再问年龄（和 SEN-Q-871 第 6 点不一致）、网页删号页没列社交和语音的记录、语音机日志是否存 IP 没核到。详见 `docs/plans/C-717.md`。
- 年龄（SEN-C-720）：服务端不管语音开不开都存年龄页的答案（`/v1/parcels/age`），私聊和房间聊天发出前服务端也查年龄（防改过的客户端绕过，SEN-C-717 第七节第 4 条）。本文件正文原来就写了“你的账号”年龄一条、“儿童”的“登录后存在账号下”和删号里的年龄记录，不用改，只改了对照表两行。不含语音的一版（`docs/legal/dynamic-farm-privacy-no-voice.md`）照本文件原句加回这三处，改前改后见 `docs/plans/C-720.md`，发布前交所有者本人批。
- 年龄（SEN-C-782、SEN-C-785，来源 SEN-Q-1238 所有者选 A）：服务端对没有记录或未满龄的账号连收和读也拦（房间频道不给、私聊不存不推、私聊历史和好友面板的最近一条不给原文），和正文“未满 14 岁不能发私聊，也不能用房间聊天”对得上。正文（含 SEN-Q-1238 批过的三句）和不含语音的一版都不用改，只改了对照表年龄一行。

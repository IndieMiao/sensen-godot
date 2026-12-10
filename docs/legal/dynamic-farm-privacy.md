# Gensen 隐私政策（动态农场 App，整份，中英）

SEN-C-242。适用 Play 上的 Gensen 应用（动态农场 App，`com.gensen.mapfarm`，连 `https://farm.sensenjoy.cn/dynamicfarm/v1`）。玩家可见文本待 PM 按 SEN-C-45 定稿，再交所有者本人确认；合入不等于发布，页面上线另交所有者批准发布。

“产品分析”一节是 SEN-C-204 已定稿、所有者确认（Q-356）的原文，逐字并入，不改（`docs/legal/dynamic-farm-privacy-analytics.md`）。

头像上传服务器（SEN-C-321、SEN-C-322）的改动由 SEN-C-323 写入：“Your profile picture／你的头像”一段，以及其他玩家能看到、保留多久、删除账号三处。头像上传开关默认关，按本文件重新发布页面之后才能打开。

多人房间（SEN-C-326 房间服务、SEN-C-328 驿站同屏、SEN-C-329 码头同屏）和屏蔽、举报（SEN-C-330）的改动由 SEN-C-331 写入：“In shared places／在共享场景里”“Blocking and reporting／屏蔽和举报”两段，以及其他玩家能看到、怎么用、保留多久、删除账号四处。多人功能随正式包上线前，要先按本文件重新发布页面。

农场拜访（SEN-C-390 服务端，SEN-C-391 访客一侧、SEN-C-392 农场主一侧）和固定表情（SEN-C-394）的改动由 SEN-C-395 写入：“Your farm／你的农场”加拜访设置一条，“In shared places／在共享场景里”加农场房间、表情和不记拜访，以及其他玩家能看到、怎么用、保留多久、删除账号四处。拜访对外上线前，要先按本文件重新发布页面。

好友、私聊和房间聊天（需求 SEN-C-513，方案 `docs/plans/C-514.md` 第 4.1 节）的改动由 SEN-C-527 写入：新加“Friends and private messages／好友和私聊”“Room chat／房间聊天”“Keeping chat safe／聊天安全”三段；“Your account／你的账号”加同意条款一条；“Blocking and reporting／屏蔽和举报”改举报带原文；以及其他玩家能看到、怎么用、保留多久、删除账号、儿童五处。同时新写了使用条款 `docs/legal/dynamic-farm-terms.md`。

- 依据：服务端卡 SEN-C-521（聊天安全）、SEN-C-522（好友）、SEN-C-523（社交连接和私聊）、SEN-C-529（房间频道），客户端卡 SEN-C-526（同意条款）、SEN-C-531（年龄页），写本文件时都还没合并，正文按 C-514 方案和各卡卡面写。各卡合并后按下面对照表逐行核对，有出入就改本文件。
- 保留期、好友看到的地点、自动禁言、年龄按 SEN-Q-835 的推荐写（D1～D4）。所有者已在 SEN-Q-835 选“9 条都按推荐”（SEN-C-515#70），没有选退路；下表留作以后改口径时的索引。
- 分两批上线（C-514 第六节）：第一批好友和私聊，第二批房间聊天和年龄页。正文按两批都上线后的样子写。第一批上线时重新发布的页面，删去下面“第二批才有的句子”；第二批上线前再按全文发布一次。两批一起上线就不用删。好友、私聊上线前，要先按本文件重新发布页面。

### 随 SEN-Q-835 改的句子

| 拍板点 | 推荐（本文件按这个写） | 选了退路时怎么改 |
|---|---|---|
| D1 好友看到你在哪 | 好友看得到在不在线、所在地点（码头、Washington Square、自己的农场、在拜访）、最后在线时间；陌生人看不到；没有开关 | “What other players see”第二段的 “and, while you're online, where you are in the game: …” 删掉，只写在不在线和最后在线时间；“Friends and private messages” 第四条的 “and where you are in the game” 同删；中文对应两处同改 |
| D2 私聊保留期 | 30 天 | 改 “Friends and private messages” 和 “How long we keep it” 里的 30（中文两处同改），使用条款第 8 节同改 |
| D3 自动禁言 | 24 小时内 3 个不同的人举报，自动禁言 24 小时，之后有人复核 | 删 “Keeping chat safe” 的 “If 3 different players report someone …” 一条（中文“24 小时内有 3 位不同的玩家……”一条），使用条款第 7 节同删 |
| D4 年龄 | 第一批不加年龄门，维持“不适合 13 岁以下”；第二批上线前加首次打开年龄页，满 14 岁才能聊天 | 第一批就加年龄页时，“Children”第二段改成第一批就发布（从“第二批才有的句子”里拿掉）；所有者定别的年龄时改 14 |

### 第二批才有的句子

第一批上线时发布的页面删去下面这些（英文、中文同删），其余照发：

| 位置 | 英文 | 中文 |
|---|---|---|
| What we collect › Room chat | 整段（小标题和两条） | 我们收集什么 › 房间聊天：整段（小标题和两条） |
| What we collect › Keeping chat safe 第一条 | “ or room chat message” | “和房间聊天” |
| What other players see 第三段末 | “ They see what you say in room chat.” | “，还有你在房间聊天里说的话” |
| How we use it | “To pass on what you say in room chat” 一条 | “转发你在房间聊天里说的话” 一条 |
| Children 第二段 | 整段 | 整段 |

好友组队语音（需求 SEN-C-520，方案 `docs/plans/C-534.md` 第 4.1 节，设计稿 SEN-C-540 第 2 版）的改动由 SEN-C-543 写入：新加“Voice chat／语音聊天”一段；“Your account／你的账号”加年龄记录一条；“Blocking and reporting／屏蔽和举报”加语音举报一条；以及其他玩家能看到、怎么用、服务器所在地、保留多久、删除账号、儿童六处。

- 依据：服务端卡 SEN-C-541（组队、发证、禁语音、年龄记录）、客户端卡 SEN-C-542、语音服务器部署 SEN-C-539，写本文件时都还没合并或没开工，正文按 C-534 方案、设计稿 SEN-C-540 和各卡卡面写。各卡合并后按下面对照表逐行核对，有出入就改本文件。
- 语音服务器所在地按 SEN-Q-854（所有者选“美西新买一台小机器自建”）写成美国，不按 C-534 方案原写的香港（C-534#55 更正，C-543#3）。
- 谁能被邀请、自动禁语音、服务端记年龄按 SEN-Q-871 的推荐写（C-534 第 5.3 节第 4～6 点）。写本文件时 SEN-Q-871 还没结案；所有者选了退路时按下面“随 SEN-Q-871 改的句子”改；使用条款第 2 版（SEN-C-559）也写了第 4、5 点，按使用条款同名一节一起改。
- 语音和第二批不一定同时上线。语音上线前发布的页面，删去下面“语音上线才有的句子”；语音上线前再按全文发布一次。

### 随 SEN-Q-871 改的句子

| 拍板点 | 推荐（本文件按这个写） | 选了退路时怎么改 |
|---|---|---|
| 第 4 点 谁能被邀请 | 只有队长能邀请，只能邀请队长自己的好友；队员之间不要求互为好友 | “Voice chat”第一条改成 “You can start a voice team of up to 8 players. You can only invite a player who's friends with everyone already in the team.”；中文改成“你可以和好友组一个语音队，最多 8 人。被邀请的人必须和队里每个人都是好友。” |
| 第 5 点 自动禁语音 | 24 小时内 3 个不同的人以骚扰或不当语音举报，自动禁语音 24 小时，之后有人复核 | 删 “Voice chat” 的 “If 3 different players report someone …” 一条（中文“24 小时内有 3 位不同的玩家……”一条） |
| 第 6 点 服务端记年龄 | 服务端随账号记“是否达到聊天年龄”，换手机不用再答 | 删 “Your account” 的 “Whether you're old enough …” 一条（中文“你是否达到……”一条）；“Children”第二段删 “Once you're signed in, we also store this answer with your account, so you aren't asked again on another phone.”（中文“登录后我们也把这个答案存在你的账号下，换手机不用再答。”）；“Delete your account”的 “and whether you're old enough to chat” 删掉（中文“和你是否达到聊天年龄的记录”） |

### 语音上线才有的句子

语音上线前发布的页面删去下面这些（英文、中文同删），其余照发：

| 位置 | 英文 | 中文 |
|---|---|---|
| What we collect › Your account | “Whether you're old enough …” 一条 | “你是否达到聊天和语音聊天的年龄……” 一条 |
| What we collect › Voice chat | 整段（小标题和各条） | 我们收集什么 › 语音聊天：整段（小标题和各条） |
| What we collect › Blocking and reporting | “When you report a player for voice chat …” 一条 | “因为语音举报时……” 一条 |
| What other players see | 语音队一段（“In a voice team, …”） | 语音队一段（“在语音队里，……”） |
| What other players see 屏蔽一段 | “If you block a player who's in your voice team, …” 一句 | “如果你屏蔽的玩家和你在同一个语音队里……” 一句 |
| How we use it | “To run voice teams …” 一条；“ or ban them from voice chat” 几个词 | “组语音队……” 一条；“或禁语音” 几个字 |
| Services we use 末句 | 恢复成 “Our servers are in the United States.” | 恢复成“我们的服务器在美国。” |
| How long we keep it | “ We keep a voice chat ban until it ends.” 一句 | “禁语音记录保留到禁语音结束。” 一句 |
| Delete your account | “, any voice chat ban and whether you're old enough to chat” 和末句 “If you're in a voice team, …” | “、禁语音记录和你是否达到聊天年龄的记录” 和末句“如果你在语音队里，……” |
| Children 第二段 | “you can't send private messages, use room chat or use voice chat” 恢复成 “you can't send private messages or use room chat”；删 “Once you're signed in, …” 一句 | “和语音聊天”几个字；删“登录后……”一句 |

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

- Your friends, the friend requests you send and receive, and when. After a player declines your request, we keep a note of it for 7 days, so you can't ask them again during that time.
- The private messages you send and receive: who sent each one, who it was to, what it says and when. We keep each message for 30 days, then delete it.
- Which messages you've read, so we can show you what's new.
- Whether you're online, and where you are in the game. We keep this only in memory while you're connected, and store when you were last online.

**Room chat**

- When you chat at the pier or at Washington Square, we pass what you write to the players in the same room and layer who can see you.
- We don't store room chat. We keep the last 10 minutes of each layer's chat in memory, only so it can be added to a report. It's gone when everyone leaves or our server restarts.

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

We keep each private message for 30 days, then delete it, even if you've removed that friend or blocked the player before then. We keep a friendship until one of you removes or blocks the other, or deletes their account. We keep a friend request until it's accepted, declined or cancelled, or for 30 days. We keep a mute until it ends. We keep a voice chat ban until it ends. We keep your agreement to our Terms of Service until you delete your account.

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

- 你的好友、你发出和收到的好友申请，以及时间。对方拒绝你的申请后，我们记下这件事，保留 7 天，这 7 天里你不能再向对方申请。
- 你发出和收到的私聊：每条是谁发的、发给谁、内容和时间。每条消息保留 30 天，到期删除。
- 你读到了哪一条，用来告诉你有哪些新消息。
- 你在不在线、在游戏里的哪个地方。这些只在你连着时放在内存里；我们保存你最后在线的时间。

**房间聊天**

- 你在码头或驿站（Washington Square）聊天时，我们把你写的话转给同一房间、同一层里看得见你的玩家。
- 我们不保存房间聊天。每一层最近 10 分钟的聊天只放在内存里，只用来附进举报；所有人离开或服务器重启后就没了。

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

每条私聊保留 30 天，到期删除；在这之前删了好友或屏蔽了对方，也一样保留到 30 天。好友关系保留到你们其中一人删除或屏蔽对方，或删除账号为止。好友申请保留到被同意、拒绝或撤回，最长 30 天。禁言记录保留到禁言结束。禁语音记录保留到禁语音结束。你同意使用条款的记录保留到你删除账号为止。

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
| 其他玩家一起玩时看到头像 | 现在没有别人读取头像的接口（SEN-C-322 只开放读自己的）；多人功能（SEN-C-299，方案 `docs/plans/C-305.md`）开放读取时，这一行补上出处 |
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
| 同意使用条款：时间和版本 | SEN-C-527 起下面这些行写的是方案和待合并的卡，合并后逐行核对。SEN-C-526：第一次打开好友面板、私聊或频道输入框时同意，服务端记同意时间和条款版本（版本号见 `docs/legal/dynamic-farm-terms.md`“条款版本”），随账号级联删除；表名、列名 C-526 合入后补 |
| 好友、申请、被拒后 7 天、申请最长 30 天 | SEN-C-522：按 C-514 第 2.1 节，`parcel_friend_requests`（`from_id`、`to_id`、`created_at`，30 天没处理自动删）、`parcel_friends`（`player_id`、`friend_id`、`created_at`，一对好友存两行）、`parcel_friend_declines`（`from_id`、`to_id`、`until`，7 天），都 `REFERENCES players(id) ON DELETE CASCADE`；屏蔽时同一事务删掉两人的好友、申请和拒绝记录，被屏蔽的人发来的申请不存。7 天、30 天是可配默认值，C-522 合入后按实际默认值核对 |
| 私聊：谁发、发给谁、内容、时间，30 天；读到哪一条；删好友或屏蔽后隐藏但保留到期 | SEN-C-523：按 C-514 第 2.2 节，`parcel_dms`（`id`、`from_id`、`to_id`、`body`、`created_at`）、`parcel_dm_reads`（`player_id`、`peer_id`、`last_read_id`、`hidden_before_id`）；`PARCEL_DM_RETENTION_DAYS` 默认 30（SEN-Q-835 D2），每小时清一次；删好友、屏蔽后按 `hidden_before_id` 对两人隐藏，行留到到期，供查后来的举报；任一方删号，两人之间的消息级联删除 |
| 在线和所在地点只在内存，保存最后在线时间；只有好友看得到 | SEN-C-523：社交连接 `/v1/parcels/social` 连着就算在线；地点从房间服务查（码头、驿站、自家农场；在别人农场里只写在拜访，不写是谁的），只推给好友（SEN-Q-835 D1）；最后在线时间 C-514 推荐在 `players` 加一列，C-523 合入后补列名 |
| 房间聊天：同房同层看得见你的人收到；不存库；每层内存 10 分钟 | SEN-C-529：房间连接上的 `say` / `said`，复用 `seenBy`（屏蔽的人收不到），只发给 join 时声明 `chat` 的客户端；每层在内存里留最近 10 分钟、最多 100 条，只供举报取原文。农场拜访房间这一期不开频道（PM 在 SEN-C-515#14 定），所以正文只写码头和驿站 |
| 消息发出前自动检查，被拦的不保存；限流只在内存 | SEN-C-521：`server/src/parcels/chat_filter.ts` 加聊天词表，命中整句不发；链接、邮箱、连续 7 位以上数字也拦（可配，默认开；关掉时删正文里这几个词）。**C-521 要做到被拦的消息不写库、不写日志**，做不到就改正文“we don't store it”。限流计数在进程内存 |
| 禁言：被禁言、到什么时候、原因；保留到结束；自动禁言 | SEN-C-521：`parcel_chat_mutes`（`player_id`、`until`、`reason`、`created_at`、`created_by`），运维命令 `ops.sh chat mute` / `unmute` / `list`；自动禁言按 SEN-Q-835 D3。正文写“保留到禁言结束”，C-521 要在到期后删行；不删的话改正文 |
| 举报带原文：最多 5 条，只有举报人和被举报人写的 | SEN-C-521：`parcel_reports` 加理由“不当消息”和 `context jsonb`，原文由服务端从自己的记录取，不收客户端传来的文字：私聊取这一会话最近 5 条（两边的）；房间聊天取这一层内存里被举报人最近 10 分钟的发言，最多 5 条；不附同层其他人的话。随举报 365 天删除，随删号级联删除 |
| 首次打开问出生年，未满 14 岁不能聊天，只存是否达到 | SEN-C-531（第二批前提，SEN-Q-835 D4，已合入）：`modules/dynamic_farm/age_gate.gd` 照 P0 `scenes/p0/account/p0_acc_age.gd`，答案只存在手机上（`user://dynamic_farm_age.json` 的 `age_ok`），不存年份；开关 `sensen/dynamic_farm/age_gate` 默认关，第二批和语音上线前打开。`voice_allowed()` 也看它，所以“Children”写了语音 |
| 服务端随账号记是否达到聊天年龄，换手机不用再答；删号时删 | SEN-C-541（SEN-Q-871 第 6 点推荐，C-534 第 2.5 节）：登录后客户端报 `POST /v1/parcels/age {ok}`，`players` 加一列 `age_ok boolean`（空 = 没答），“没过”之后不能改成“过”；年龄门打开时发证、邀请、接受都要求 `age_ok = true`。在 `players` 行上，删号随账号删除。列名和接口以 C-541 合入为准；所有者选退路（只存手机）时按开头“随 SEN-Q-871 改的句子”删 |
| 语音队：最多 8 人，只有队长能邀请，只能邀请队长的好友；队伍只在内存 | SEN-C-541（C-534 第 2.1、2.2 节；SEN-Q-871 第 4 点推荐；LOCK-30 每队 ≤ 8 人）：队伍只放在服务端内存里，不存库，进程重启就没了；邀请要求对方是邀请人的好友（SEN-C-522）、在线、队没满、双方过了年龄门和条款同意、没被禁语音；邀请 60 秒有效，每人每分钟 10 次。队员变了就换语音房间的代际，离队的人旧 token 进不了新房间 |
| 进队麦克风关；开着麦克风才转给同队的人 | SEN-C-542 客户端用现有 `PartyVoiceSession`（自动加载 `Voice`）：每次进队、重连都是麦克风关；语音房只有同队的人（发证接口 `POST /v1/parcels/voice/{join,heartbeat,leave}` 只给队里的人发证，SEN-C-541） |
| 经我们自己在美国的语音服务器转发；不录音、不存声音 | 自建 LiveKit（开源），SEN-C-539 部署在美西新机器（SEN-Q-854）。LiveKit 只做实时转发（SFU），不开录制（Egress）；SEN-C-539 部署时要确认没有启用 Egress / 录制，也不把音频写盘。动态农场用自己的一组密钥 `DF_LIVEKIT_*`（C-534 第 2.6 节），Journey 的邀请码语音在动态农场正式服钉死关闭（SEN-C-536） |
| 离开 App 时语音断开、麦克风关 | 现有行为：`Voice` 退到后台断开，麦克风重置为关（LOCK-30“退到后台或换账号时断开，同旧版”）；队伍里的位置保留 3 分钟，超时自动离队；回前台不自动开麦、不自动重连（C-534 第 2.3 节） |
| 第一次开麦才要麦克风权限，不给也能听 | SEN-C-542：安卓 `RECORD_AUDIO`（运行时）、`MODIFY_AUDIO_SETTINGS`、`BLUETOOTH_CONNECT`（安卓 12 起运行时），第一次点麦克风才弹系统框；不给时只能听（插件小改，C-534 第 1.2、4.4 节）。动态农场包现在没有语音插件和麦克风权限（C-272，`tools/android/dynamic_farm_export.py` 的读回会拒绝），C-542 放开 |
| 禁语音：被禁、到什么时候、原因；保留到结束；自动禁语音 | SEN-C-541：新表 `parcel_voice_bans`（`player_id`、`until`、`reason`、`created_at`、`created_by`，随账号级联删除），运维命令 `ops.sh voice ban` / `unban` / `list`；生效时立刻收回语音证。正文写“保留到禁语音结束”，C-541 要在到期后删行（照 C-521 禁言）；不删的话改正文。自动禁语音按 SEN-Q-871 第 5 点推荐：24 小时内 3 个不同的人以 `offensive_voice` 或 `harassment` 举报同一人，禁语音 24 小时（照 SEN-Q-835 D3）；`harassment` 同时触发文字禁言，两条正文都写了“harassment” |
| 语音举报：没有录音，只存是否同队、队伍、对方在队里待了多久 | SEN-C-541：`parcel_reports` 加理由 `offensive_voice`（界面 `Offensive voice chat`，设计稿 SEN-C-540 5E/5F，不预选）；`context` 存服务端知道的上下文：举报时两人是否在同一个队、队伍编号、对方这次在队里待了多久；不收客户端传来的文字或音频。随举报 365 天删除，随删号级联删除 |
| 同队的人看到昵称、谁在说话，开麦时听到；被邀请的人加入前看到队里有谁 | SEN-C-541：LiveKit 身份用单向句柄，显示名用昵称（`users.display_name`）；队伍推送 `{t:'team', id, leader, members}` 和邀请推送 `{t:'team_invite', from, team, expires}` 走社交连接（SEN-C-523）。设计稿 SEN-C-540：组队区头像、说话亮环（1B、1C），邀请卡显示队里已有的人（2B）。好友行不加“在语音里”的标记（设计稿 README 第六节），所以正文不写好友能看到你在语音里 |
| 屏蔽时同队：队长移出对方，不是队长就自己退出；对方不知道 | SEN-C-541（C-534 第 2.4 节，玩法方案 §12.1.6）：加屏蔽时在同一个队，屏蔽的一方是队长就移出对方，不是就自己退出；被屏蔽的人只看到有人离队。屏蔽同时解除好友（SEN-C-522），以后邀请不到 |
| 删号时离队、语音断开，删禁语音记录 | SEN-C-541：删号、换账号、登出时离队并收回语音证（`PartyVoice.revoke`）；`parcel_voice_bans` 随账号级联删除；`players.age_ok` 随 `players` 行删除 |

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
- 语音（SEN-C-543）：正文按 C-534 方案、设计稿 SEN-C-540 第 2 版和 SEN-C-541、SEN-C-542、SEN-C-539 的卡面写，写的时候三张都还没合并。合并后按对照表的语音几行逐行核对，有出入就改本文件。
- 语音（SEN-C-543）：谁能被邀请、自动禁语音、服务端记年龄按 SEN-Q-871 的推荐写，写的时候 SEN-Q-871 还没结案。结案后按开头“随 SEN-Q-871 改的句子”核一遍；三条都按推荐就不用改。
- 语音（SEN-C-543）：服务器所在地按 SEN-Q-854 写成美国（C-534#55）。C-534 方案第 4.1 节原写“语音服务器在香港”，已不适用。语音服务器的 IP 地址：LiveKit 连接时会看到玩家的 IP 地址（WebRTC 建连需要），正文没有写语音服务器记不记 IP。SEN-C-539 部署时要确认 LiveKit 日志不长期保存 IP 地址；做不到就在“Voice chat”补一句保存了什么、多久。
- 语音（SEN-C-543）：使用条款 `docs/legal/dynamic-farm-terms.md` 本卡没改（卡面只列隐私政策、数据安全表单、分级和审核说明）。条款第 4 节“In chat, your nickname and anywhere else in the game”已包含语音里说的话；第 5 节只写了禁言，没写禁语音。要不要给条款补禁语音一条（实质改动，条款版本要从 1 加到 2，玩家下次聊天前要再同意一次），交 PM 另定。
- 语音（SEN-C-543）：“Voice chat”写的是“你离开 App 时语音断开”，没写“3 分钟内回来仍在队里”。队伍位置只在内存里，属于玩法细节，不涉及收集数据，正文不写。
- 语音（SEN-C-543）：网页删号页（`GET /v1/account/delete`，测试 `server/test/http/accounts.test.ts` 核对的那几句）列了删号时删什么。语音上线时，删号页要补上禁语音记录和年龄记录，由服务端卡 SEN-C-541 照本文件“Delete your account”改，本卡只改 docs/legal。

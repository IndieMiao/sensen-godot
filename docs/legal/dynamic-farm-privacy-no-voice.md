# Gensen 隐私政策全文（不含语音，动态农场 App，中英）

SEN-C-717。0.4.13 好友、私聊、房间聊天上线而组队语音不开时（语音真机 SEN-C-544 没过，SEN-C-697#32）发布用的隐私政策全文，地址同 `https://gensen.app/privacy-dynamic-farm`。由 `docs/legal/dynamic-farm-privacy.md` 的“英文”“中文”两节去掉语音的句子得到（去掉的是：“Voice chat／语音聊天”整段、语音举报一条、语音队一段、屏蔽时同队一句、“怎么用”里语音一条和“或禁语音”、服务器所在地里的语音服务器、禁语音保留期、删号里的禁语音及离队一句、账号和儿童一节里的“语音聊天”几个字），其余逐字相同。依据、代码对照和发现的问题都看那份文件，本文件只放可以直接发布的正文。

- **SEN-C-720 改了三处（中英同改），发布前交所有者本人批**：服务端从 SEN-C-720 起不管语音开不开都存年龄页的答案（`GET`／`POST /v1/parcels/age`，表 `parcel_age_answers`），私聊和房间聊天服务端发、收、读都查（没有记录或没过的账号：发出前查，回 `AGE_GATE`；SEN-C-782 起收不到；SEN-C-785 起读不到私聊历史；开关 `PARCEL_CHAT_AGE_GATE` 关着时都不查，对照见 `docs/legal/dynamic-farm-privacy.md` 对照表的年龄一行，SEN-C-791 同步）。所以“你的账号”加回年龄记录一条、“删除账号”加回年龄记录、“儿童”加回“登录后存在账号下，换手机不用再答”一句，都照含语音一版的原句去掉语音。改前改后原文见 `docs/plans/C-720.md`。
- SEN-C-720 之前（0.4.13 发布的这一版）：年龄记录只有语音的接口会存到服务端（`POST /v1/parcels/voice/age`，语音关着时回 503），所以那时不开语音的一版“你的账号”和“儿童”里不写服务端存年龄。SEN-C-720 合并、正式服部署后，要发布本文件现在的正文（所有者批过以后）；没批之前不要把 SEN-C-720 部署到正式服，否则服务端存了年龄、政策却没写。
- 对应的使用条款是第 1 版 `docs/legal/dynamic-farm-terms-v1.md`，正式服 `CHAT_TERMS_VERSION` 不写（默认 1）。
- 之后开语音时，换成 `docs/legal/dynamic-farm-privacy.md` 全文和条款第 2 版一起重新发布，再开 `DF_VOICE`。
- 改 `docs/legal/dynamic-farm-privacy.md` 正文里和语音无关的句子时，本文件同改。
- 发布时“Last updated”／“更新日期”写实际上线日期。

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
- Whether you're old enough to use chat: only yes or no, not your birth year.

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

**Blocking and reporting**

- When you block a player, we store who you blocked and when.
- When you report a player, we store who made the report, who it's about, the reason you picked, the place and when, and that player's nickname at the time. You pick the reason from a list; you can't write a message.
- When you report a player for something they wrote, we also store up to 5 recent messages written by you or that player, taken from our own records. We don't store other players' messages with the report.

Your outfit itself is saved only on your phone. In shared places it's passed to other players but not stored. The game doesn't use your phone's location.

## What other players see

Other players see your nickname on the plot you claimed. When you play with other players, they also see your profile picture.

Your friends see whether you're online and, while you're online, where you are in the game: at the pier, at Washington Square, on your farm, or visiting a farm (but not whose). When you're offline, they see when you were last online. Players who aren't your friends don't see any of this. Only your friends can send you private messages.

In shared places, players in the same room see your character in your outfit with your nickname over it. They see it walk, sit and fish, including what you catch, and see the emotes you use. They see what you say in room chat.

Other players can visit your farm. Visitors see your farm as it is now: your buildings and animals, fields and crops, items lying on the ground, your yard, your farm level and your nickname. They can walk around and look, but can't change anything on your farm. They can't see your bag, coins, energy, requests, kitchen or fishing.

Farm visits is on unless you turn it off. To turn it off, go to Settings › Privacy and switch off Farm visits. Anyone visiting your farm is then sent back to the map, and no one can visit until you turn it back on.

If you block a player, or they block you, neither of you sees the other in any room, and neither of you can visit the other's farm. A visit going on at the time ends. You stop being friends, and your private messages with each other are hidden from both of you. They aren't told. Reports are private: the player you report isn't told who reported them.

## How we use it

- To run your account and your farm
- To email you verification and password reset codes
- To protect accounts from misuse
- To show your profile picture on your phones and to players you play with
- To show you to other players in shared places, and hide you from players you've blocked
- To let other players visit your farm while Farm visits is on
- To let you add friends, show your friends whether you're online, and deliver your private messages
- To pass on what you say in room chat
- To review reports, check messages, stop spam, and mute players who break the rules, to protect players from abuse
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

We keep your account, farm and Farm visits setting until you delete your account. We keep only your latest profile picture, and delete it when you delete your account. Email codes stop working after 10 minutes.

We keep a block until you unblock the player or one of you deletes their account. We keep each report, with any messages stored with it, for 365 days, then delete it.

We keep each private message for 30 days, then delete it, even if you've removed that friend or blocked the player before then. We keep a friendship until one of you removes or blocks the other, or deletes their account. We keep a friend request until it's accepted, declined or cancelled, or for 30 days. We keep a record of each mute for 365 days after it ends. We keep your agreement to our Terms of Service until you delete your account.

Our encrypted backups can keep deleted data until those backups are deleted. After you delete your account, we keep a record that it was deleted: the account's internal ID, a coded form of your email address and the time.

## Delete your account

Delete your account at https://farm.sensenjoy.cn/dynamicfarm/v1/account/delete. This deletes your account, profile, profile picture, farm and Farm visits setting. It also deletes any blocks between you and other players, and reports you made or that are about you. It also deletes your friends and friend requests, all private messages between you and other players, any mute and whether you're old enough to chat, and your agreement to our Terms of Service.

## Children

Gensen isn't meant for children under 13. We don't knowingly collect personal information from children under 13.

When you first open Gensen, or first open it after an update, it asks your birth year. If you're under 14, you can't send private messages or use room chat. We keep only whether you're old enough to chat, not your birth year. Once you're signed in, we also store this answer with your account, so you aren't asked again on another phone.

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
- 你是否达到聊天的年龄：只记是或否，不记出生年份。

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

**屏蔽和举报**

- 你屏蔽一位玩家时，我们保存你屏蔽了谁、什么时候屏蔽的。
- 你举报一位玩家时，我们保存举报人、被举报人、你选的理由、地点和时间，以及对方当时的昵称。理由只能从列表里选，不能写留言。
- 因为对方写的内容举报时，我们还会从自己的记录里取出你和对方最近写的最多 5 条消息，和举报一起保存。其他玩家的消息不会存进举报。

装扮本身只存在你的手机上。在共享场景里，装扮会转给其他玩家，但不保存。游戏不使用你手机的位置。

## 其他玩家能看到什么

其他玩家能在你认领的地块上看到你的昵称。你和其他玩家一起玩时，他们也能看到你的头像。

你的好友能看到你在不在线；在线时还能看到你在游戏里的哪个地方：码头、Washington Square、自己的农场，或在拜访别人的农场（不显示是谁的）。你离线时，他们能看到你最后在线的时间。不是好友的玩家什么都看不到。只有好友能给你发私聊。

在共享场景里，同一房间的玩家能看到你穿着装扮的角色和头顶的昵称，看到它走动、坐下和钓鱼，包括你钓到了什么，也能看到你发的表情，还有你在房间聊天里说的话。

其他玩家可以来拜访你的农场。访客看到的是你农场现在的样子：建筑和动物、田和作物、地上的物品、院子、农场等级和你的昵称。访客只能走动和观看，不能改动你农场里的任何东西，也看不到你的背包、金币、体力、委托、厨房和钓鱼。

“Farm visits”默认打开，除非你关掉。要关掉，到设置 › Privacy 关掉“Farm visits”。关掉后，正在拜访的人会被送回地图，在你重新打开之前，谁都不能来拜访。

你屏蔽了一位玩家，或对方屏蔽了你，你们在任何房间里都互相看不见，也不能拜访对方的农场，正在进行的拜访会结束。你们不再是好友，你们之间的私聊对两人都不再显示。对方不会收到通知。举报是保密的：被举报的玩家不会知道是谁举报的。

## 我们怎么用

- 运行你的账号和农场
- 给你发验证码和重设密码的验证码
- 防止账号被滥用
- 在你的手机上和一起玩的玩家那里显示你的头像
- 在共享场景里让其他玩家看到你，并对你屏蔽的玩家隐藏你
- 在“Farm visits”打开时让其他玩家拜访你的农场
- 让你加好友，告诉好友你在不在线，传送你的私聊
- 转发你在房间聊天里说的话
- 查看举报、检查消息、防止刷屏、禁言违反规则的玩家，保护玩家不受骚扰和滥用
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

你的账号、农场和“Farm visits”设置保留到你删除账号为止。头像只保留最新的一张，删除账号时一起删掉。邮件验证码 10 分钟后失效。

屏蔽记录保留到你解除屏蔽，或你们其中一人删除账号为止。每条举报（连同和它一起保存的消息）保留 365 天，到期删除。

每条私聊保留 30 天，到期删除；在这之前删了好友或屏蔽了对方，也一样保留到 30 天。好友关系保留到你们其中一人删除或屏蔽对方，或删除账号为止。好友申请保留到被同意、拒绝或撤回，最长 30 天。每条禁言记录保留到禁言结束后 365 天。你同意使用条款的记录保留到你删除账号为止。

加密备份里可能留有已删除的数据，直到这些备份被删除。你删除账号后，我们保留一条删除记录：账号内部编号、邮箱地址的编码形式和删除时间。

## 删除账号

在 https://farm.sensenjoy.cn/dynamicfarm/v1/account/delete 删除账号。删除后你的账号、资料、头像、农场和“Farm visits”设置都会删掉，你和其他玩家之间的屏蔽、你提交的举报和针对你的举报也一并删掉。你的好友和好友申请、你和其他玩家之间的全部私聊、禁言记录和你是否达到聊天年龄的记录，以及你同意使用条款的记录也一并删掉。

## 儿童

Gensen 不面向 13 岁以下的儿童。我们不会有意收集 13 岁以下儿童的个人信息。

你第一次打开 Gensen，或更新后第一次打开时，它会问你的出生年份。未满 14 岁不能发私聊，也不能用房间聊天。我们只保存你是否达到聊天的年龄，不保存出生年份。登录后我们也把这个答案存在你的账号下，换手机不用再答。

## 联系我们

关于你的数据的问题或请求，请发邮件到 shaojie@gensen.app。

## 变更

政策有变化时，我们会在这里更新，并改上面的日期。

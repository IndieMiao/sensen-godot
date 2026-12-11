# Gensen 使用条款和社区规则（动态农场 App，整份，中英）

SEN-C-527。适用 Play 上的 Gensen 应用（动态农场 App，`com.gensen.mapfarm`，连 `https://farm.sensenjoy.cn/dynamicfarm/v1`）。好友、私聊和房间频道（需求 SEN-C-513，方案 `docs/plans/C-514.md` 第 4.4 节）上线前补的：Google Play 的用户生成内容政策要求，玩家能发内容的应用要有使用条款或社区规则，玩家发内容前要先同意。动态农场包以前没有条款，也没有同意的地方（C-514 第 1.2 节）。

玩家可见文本待 PM 按 SEN-C-45 定稿，再交所有者本人确认；合入不等于发布，页面上线另交所有者批准发布。

第 2 版（SEN-C-559）：好友组队语音（需求 SEN-C-520，方案 `docs/plans/C-534.md`；服务端 SEN-C-541、客户端 SEN-C-542 已合入）上线时补上语音里的行为要求和禁语音，口径和隐私政策的语音部分（SEN-C-543）一致。逐句的改前改后见文末“第 2 版改动（改前改后原文）”。

## 依据

- 参照 P0 主农场包：首次打开的同意行 `I agree to the Terms of Service and Privacy Policy` 和零容忍那一句 `Gensen is an online game with other players. We have zero tolerance for objectionable content or abusive behavior.`（`scenes/p0/account/p0_acc_age.gd`）。下面第 4 节第一句沿用这句话。P0 的条款页 `https://gensen.app/terms` 的正文不在仓库里（`modules/p0/p0_legal.gd` 只有地址，`TERMS_LIVE = false`），本卡没有看到，所以这份是新写的，没有逐句照搬。
- 规则和处理办法按方案 C-514 第 2.4 节（过滤、限流、举报带原文、禁言）和拆卡 SEN-C-521（聊天安全底座）。
- 自动禁言、年龄、在线状态按 SEN-Q-835 的推荐写（D3、D4、D1）。所有者已在 SEN-Q-835 选“9 条都按推荐”（SEN-C-515#70）；下面“随 SEN-Q-835 改的句子”留作以后改口径时的索引。第 1 节、第 7 节自动禁言的措辞按 PM 定稿（SEN-C-527#13）。
- 不能交易：所有者 SEN-C-513 第 1 题（C-513#3 按默认）“只放开文字聊天，交易仍不做”。
- 语音（第 2 版）：按已合入的 SEN-C-541（`server/src/parcels/voice_team.ts`）、SEN-C-542 写，句子尽量照抄隐私政策“Voice chat”“Blocking and reporting”和屏蔽那一段（`docs/legal/dynamic-farm-privacy.md`）。被禁语音的队员仍拿得到只收听的语音证（SEN-C-638），所以第 7 节写“还能听到”；文字禁言不影响语音（`voice_team.ts` 只看禁语音表），所以禁言那一条没加语音。

## 页面托管方案

- 地址：`https://gensen.app/terms-dynamic-farm`。和隐私政策 `https://gensen.app/privacy-dynamic-farm` 放在同一个站点，同样带 `-dynamic-farm` 后缀。不用 P0 的 `https://gensen.app/terms`：那一页给已停用的 P0 应用（`app.gensen.maps`，SEN-C-1#383）准备的，现在是否上线、写的是什么，本卡没核。要改用 `/terms`，PM 定稿时一并定。
- 不放正式服域名，理由同隐私政策（合并即上线，越过“上线另行批准”）。
- 本文件是网页的源文本。发布时由有 gensen.app 权限的人把下面的英文（和中文，如要放）做成页面；“Last updated”写成实际上线日期。
- 正文按好友、私聊（第一批）和房间聊天（第二批）都上线后的样子写。0.4.13 三项一起上线（所有者 SEN-C-697#29），第 7 节禁言那一条的 “or chat in rooms”（中文“，也不能在房间里聊天”）保留，不再删句子（SEN-C-717）。
- **条款版本：2**（第 1 版 SEN-C-527；第 2 版 SEN-C-559 加语音）。SEN-C-526（第一次聊天前同意条款）的版本号按这个填、地址按上面填。正文有实质改动时版本加 1，玩家下次聊天前会再同意一次（C-526 第 3 条验收）；只改错字、排版不加。
- **第 2 版跟语音一起生效**：服务端开语音（`DF_VOICE=1`）时，`CHAT_TERMS_VERSION` 不写就是 2，写了也不能低于 2，否则拒绝启动（`VOICE_CHAT_TERMS_VERSION`，`server/src/parcels/chat_terms.ts`）；语音关着时仍是 1，玩家不会在语音上线前就被要求重新同意。同意过第 1 版的玩家，语音开了以后下次打开好友面板、私聊或频道输入框时，同意卡换成 `We've updated our terms` 再问一次（C-526）。页面同样跟着语音走：语音没开时按第 1 版全文 `docs/legal/dynamic-farm-terms-v1.md` 发布（由文末改动表换回“改前”得到，SEN-C-717 生成）；语音开时按本文件第 2 版全文发布，“Last updated”改成那天。0.4.13 用哪一版看语音真机 SEN-C-544（SEN-C-697#32），对应关系见隐私政策“0.4.13 发布用的全文”和 `docs/plans/C-717.md`。
- App 入口：第一次打开好友面板、私聊或频道输入框时的同意卡上的 `Terms of Service` 链接（SEN-C-526）。建议设置 › Legal 也加一行 `Terms of Service ›`，排在 `Privacy Policy ›` 前面（同 P0 的 Legal，`P0Legal.terms_url`），页面上线前不显示；这一行不在本卡，PM 决定放进 C-526 还是另开。

## 同意卡上的一行聊天规则（建议，给 SEN-C-526，由 PM 定稿）

- 英文：`Be kind. No harassment, hate, sexual content or contact details. Breaking the rules can get you muted.`
- 中文：`友善聊天。不骚扰、不发仇恨和色情内容、不留联系方式。违反规则会被禁言。`
- 下面接 `I agree to the Terms of Service`（C-526 卡面），`Terms of Service` 是链接，打开上面的地址。

## 随 SEN-Q-835 改的句子

| 拍板点 | 推荐（本文件按这个写） | 选了退路时怎么改 |
|---|---|---|
| D3 自动禁言 | 24 小时内 3 个不同的人以骚扰或不当消息举报同一个人，自动禁言 24 小时，之后有人复核 | 删掉第 7 节 “If 3 different players report someone …” 那一句（中文“24 小时内有 3 位不同的玩家……”那一句） |
| D4 年龄 | 第一批不加年龄门，维持 13 岁以上；第二批公共频道上线前加首次打开年龄页，满 14 岁才能聊天 | 第一批就加年龄页时，第 2 节不用改（写的是“应用会告诉你”）；如果所有者改成别的年龄，改第 2 节的 13 和隐私政策“Children” |
| D2 私聊保留期 | 30 天 | 改第 8 节末句的 30（中文同改），和隐私政策一起改 |
| D1 在线状态 | 好友能看到在不在线和所在地点 | 条款不涉及；只改隐私政策 |

## 随 SEN-Q-871 改的句子（第 2 版）

和隐私政策同名一节对应，两份一起改。SEN-Q-871 已结案：所有者 2026-12-09 选“5 条都按推荐做”（登记在 `docs/governance/locked-components.md` LOCK-30），第 4、5 点都按本文件的写法，正文不改（SEN-C-717 核对）。

| 拍板点 | 本文件按这个写（SEN-C-541 已实现的默认） | 改了时怎么改 |
|---|---|---|
| 第 4 点 谁能被邀请 | 只有队长能邀请，只能邀请队长自己的好友 | 第 6 节 “Only the team leader can invite players, and only their own friends.” 改成 “You can only invite a player who's friends with everyone already in the team.”；中文改成“被邀请的人必须和队里每个人都是好友。” |
| 第 5 点 自动禁语音 | 24 小时内 3 个不同的人以骚扰或不当语音举报，自动禁语音 24 小时，之后有人复核（`DF_VOICE_AUTO_BAN_REPORTERS` 默认 3） | 正式服设成 0 或改了人数、时长时，删掉或改第 7 节 “If 3 different players report someone for harassment or offensive voice chat …” 一句（中文“……自动禁语音 24 小时……”一句） |

## 英文

# Gensen Terms of Service

Last updated: [date of publication]

These terms cover the Gensen app and its game service. "We" means Gensen, its maker. They include our community rules for chatting and playing with other players.

## 1. Agreeing to these terms

By using chat, voice chat or friends in Gensen, you agree to these terms. Before you first add friends or chat, we ask you to agree to these terms in the app.

## 2. Who can use Gensen

You must be at least 13 to use Gensen. Some features, like chat and voice chat, may need you to be older; the app tells you when they do.

## 3. Your account

- Keep your password to yourself. You're responsible for what happens on your account.
- One account is for one person. Don't share, sell or trade your account.
- Use a nickname that follows the rules below. We may change a nickname that doesn't.

## 4. Community rules

Gensen is an online game with other players. We have zero tolerance for objectionable content or abusive behavior.

In chat, voice chat, your nickname and anywhere else in the game, don't:

- harass, bully, threaten or stalk anyone, or keep messaging someone who doesn't want to hear from you
- post hateful content, or attack people for who they are, such as their race, religion, gender, sexuality or disability
- post sexual content, or anything sexual involving children
- post violent content, or encourage anyone to hurt themselves or others
- share personal information, yours or anyone else's, such as a phone number, address, email, or account on another app
- record other players in voice chat, or share a recording, without their permission
- disrupt voice chat with loud noise, music or other sounds
- try to get other players to leave the game to talk or meet somewhere else
- scam, spam or advertise, or ask for money, passwords or account details
- buy, sell or trade coins, items or accounts for real money or anything outside the game
- pretend to be someone else, including Gensen staff
- cheat, use bots, or take advantage of bugs
- post anything illegal

These rules apply to what you say in voice chat just as to what you write.

## 5. How we keep chat and voice chat safe

- We check messages automatically before they're sent. A message with words on our block list, a link, an email address or a long number (like a phone number) isn't sent. Checking can't catch everything, so please report anything that breaks the rules.
- There's a limit on how fast you can send messages.
- Your microphone is off when you join a voice team; you choose when to turn it on. We don't record voice chat, and we don't store what anyone says.
- You can block any player. A player you block can't see you, message you or be your friend. If you block a player who's in your voice team, they're removed from the team if you lead it; otherwise you leave the team.
- You can report a player. When you report a player for something they wrote, we save the reported messages with the report so we can check what happened. When you report a player for voice chat, there's no recording, so we save whether you were both in the same voice team, which team it was, and how long that player had been in it. Reports are private: the player isn't told who reported them.

## 6. Friends and voice teams

You can send a friend request to a player you meet in the game. You become friends only when they accept. You can only send private messages to your friends. You can remove a friend or block a player at any time; they aren't told.

You can start a voice team with your friends, up to 8 players. Only the team leader can invite players, and only their own friends. The leader can remove a player from the team, and anyone can leave at any time.

## 7. If you break the rules

Depending on what happened, we may:

- stop a message from being sent
- mute you: while you're muted, you can't send private messages or chat in rooms. The app tells you how long.
- ban you from voice chat: while you're banned, you can't talk in voice chat, invite players or join a voice team, but you can still hear a team you're already in. The app tells you how long.
- change your nickname
- suspend or close your account

If 3 different players report someone for harassment or inappropriate messages within 24 hours, that player is automatically muted for 24 hours, and we then review it.

If 3 different players report someone for harassment or offensive voice chat within 24 hours, that player is automatically banned from voice chat for 24 hours, and we then review it.

We may act without warning when someone could get hurt or the law requires it. If you think we got it wrong, email us (see "Contact us").

## 8. What you post

You're responsible for the messages you send, what you say in voice chat and the nickname you choose. You let us store, pass on and show your messages and nickname to other players as needed to run the game, and to keep players safe as described in our Privacy Policy (https://gensen.app/privacy-dynamic-farm). Messages between friends are kept for 30 days. What you say in voice chat is passed to your team as you say it, only while your microphone is on; we don't record or store it.

## 9. Coins and items

Coins, items and everything else you earn in Gensen are part of the game. They have no real-world value, can't be exchanged for money, and can't be traded with other players.

## 10. Changes to Gensen and to these terms

We may change, pause or end features of Gensen. When we change these terms in a way that matters, we update them here, change the date above, and ask you to agree again before you next chat.

## 11. The game as it is

We work to keep Gensen running and safe, but we can't promise that it will always be available or free of errors, or that other players will always follow the rules. As far as the law allows, we provide Gensen as it is.

## 12. Contact us

To ask about these terms or a decision we made about your account, email shaojie@gensen.app.

## 中文

# Gensen 使用条款

更新日期：[上线日期]

本条款适用于 Gensen App 及其游戏服务。“我们”指它的开发者 Gensen。本条款包括和其他玩家聊天、一起玩时要遵守的社区规则。

## 1. 同意本条款

在 Gensen 里使用聊天、语音聊天或好友功能，即表示你同意本条款。你第一次加好友或聊天前，我们会在 App 里请你同意本条款。

## 2. 谁可以使用

年满 13 岁才能使用 Gensen。有些功能（例如聊天和语音聊天）可能要求更大的年龄，App 会告诉你。

## 3. 你的账号

- 密码请自己保管。你的账号上发生的事由你负责。
- 一个账号只给一个人用。不要共用、出售或交易账号。
- 昵称要遵守下面的规则。不遵守的，我们可能会改掉。

## 4. 社区规则

Gensen 是多人在线游戏，我们对不良内容和辱骂、骚扰行为零容忍。

在聊天、语音聊天、昵称和游戏里任何地方，都不要：

- 骚扰、欺负、威胁、跟踪任何人，或者在对方不想理你时一直给对方发消息
- 发仇恨内容，或者因为种族、宗教、性别、性取向、残障等身份攻击别人
- 发色情内容，或任何涉及儿童的性内容
- 发暴力内容，或怂恿别人伤害自己或他人
- 透露你自己或别人的个人信息，例如电话、地址、邮箱、其他应用的账号
- 未经对方同意录下其他玩家的语音，或者传播录音
- 在语音里用很大的噪音、音乐或其他声音干扰别人
- 引导其他玩家离开游戏，到别处聊天或见面
- 诈骗、刷屏、打广告，或者索要钱、密码、账号信息
- 用真钱或游戏外的东西买卖、交易金币、物品或账号
- 冒充别人，包括冒充 Gensen 的工作人员
- 作弊、用外挂脚本，或者利用漏洞
- 发违法内容

你在语音里说的话，和写下的文字适用同样的规则。

## 5. 我们怎么保护聊天和语音聊天

- 消息发出前会被自动检查。含屏蔽词、链接、邮箱地址或长串数字（例如电话号码）的消息不会发出。自动检查不可能拦住所有内容，看到违反规则的，请举报。
- 发消息的速度有上限。
- 加入语音队时麦克风是关着的，由你决定什么时候打开。我们不录音，也不保存任何人说的话。
- 你可以屏蔽任何玩家。被你屏蔽的玩家看不到你，不能给你发消息，也不能成为你的好友。如果你屏蔽的玩家和你在同一个语音队里：你是队长，就把对方移出队伍；不是，就由你退出。
- 你可以举报玩家。因为对方写的内容举报时，我们会把被举报的消息和举报一起保存，用来核实发生了什么。因为语音举报时，没有录音可存，我们保存你们当时是否在同一个语音队、是哪个队，以及对方在队里待了多久。举报是保密的：被举报的玩家不会知道是谁举报的。

## 6. 好友和语音队

你可以向在游戏里遇到的玩家发好友申请，对方同意后才成为好友。私聊只能发给好友。你随时可以删好友或屏蔽对方，对方不会收到通知。

你可以和好友组一个语音队，最多 8 人。只有队长能邀请，而且只能邀请队长自己的好友。队长可以把人移出队伍，任何人都可以随时退出。

## 7. 违反规则会怎样

视情况，我们可能会：

- 不让这条消息发出
- 禁言：禁言期间不能发私聊，也不能在房间里聊天。App 会告诉你禁言多久。
- 禁语音：禁语音期间不能在语音里说话，也不能邀请别人或加入语音队，已经在队里的仍能听到队友说话。App 会告诉你禁语音多久。
- 改掉你的昵称
- 暂停或关闭你的账号

24 小时内有 3 位不同的玩家因骚扰或不当消息举报同一位玩家，该玩家会被自动禁言 24 小时，之后由我们复核。

24 小时内有 3 位不同的玩家因骚扰或不当语音举报同一位玩家，该玩家会被自动禁语音 24 小时，之后由我们复核。

可能有人受到伤害，或法律要求时，我们可能不经提醒直接处理。你觉得我们处理错了，请发邮件给我们（见“联系我们”）。

## 8. 你发的内容

你发的消息、你在语音里说的话和你取的昵称由你负责。你允许我们为运行游戏保存、转发你的消息和昵称并展示给其他玩家，也允许我们按隐私政策（https://gensen.app/privacy-dynamic-farm）写的方式用它们保护玩家。好友之间的消息保存 30 天。你在语音里说的话只在你开着麦克风时实时转给同队的人，我们不录音、不保存。

## 9. 金币和物品

你在 Gensen 里得到的金币、物品等都是游戏的一部分，没有现实价值，不能兑换成钱，也不能和其他玩家交易。

## 10. Gensen 和本条款的变更

我们可能会改变、暂停或停止 Gensen 的某些功能。本条款有重要变化时，我们会在这里更新、改上面的日期，并在你下次聊天前请你重新同意。

## 11. 按现状提供

我们尽力让 Gensen 稳定、安全地运行，但不能保证它一直可用、没有错误，也不能保证其他玩家都遵守规则。在法律允许的范围内，Gensen 按现状提供。

## 12. 联系我们

对本条款或我们对你账号的处理有疑问，请发邮件到 shaojie@gensen.app。

## 每节对应的实现

| 条款里的说法 | 实现或出处 |
|---|---|
| 第一次加好友或聊天前在 App 里同意 | SEN-C-526：第一次打开好友面板、私聊或频道输入框时弹同意卡；服务端记同意时间和条款版本；没同意不能发消息；版本升级后再问一次 |
| 年满 13 岁；聊天可能要求更大 | 隐私政策“Children”写不适合 13 岁以下；生日填了的最小 13 岁（`server/src/accounts/profile.ts` 的 `MIN_AGE`）。SEN-Q-835 D4 推荐第二批公共频道上线前加首次打开年龄页、满 14 岁才能聊天（SEN-C-531） |
| 改掉不合规的昵称；暂停或关闭账号 | 昵称词表过滤（`server/src/accounts/name_filter.ts`）挡新起的名字；重置昵称、停用账号现在没有工具，由所有者执行（SEN-C-299#9 第 2 题，C-330“没做的”），所以写“may” |
| 消息发出前自动检查：屏蔽词、链接、邮箱、长串数字 | SEN-C-521：`chat_filter.ts` 复用昵称过滤的折叠和比对，另配聊天词表；命中整句不发；链接、邮箱、连续 7 位以上数字也不发（C-514 第 2.4 节“过滤”）。拦链接和数字是可配的，C-521 默认打开；如果正式服关掉，删掉“a link, an email address or a long number”这几个词 |
| 发消息有速度上限 | SEN-C-521 限流，默认值由 PM 写在卡上；条款不写具体数字 |
| 屏蔽后看不到、不能发消息、不能成为好友 | SEN-C-330 屏蔽；SEN-C-522 屏蔽时解除好友、清掉申请；SEN-C-523 屏蔽后私聊对两人都隐藏、不能再发（C-514 第 2.4 节“和现有屏蔽怎么联动”） |
| 举报时保存被举报的消息；举报保密 | SEN-C-521：举报加理由“不当消息”（设计稿 SEN-C-515 写 `Offensive chat`，C-514 写 `Offensive message`，PM 定稿）和原文列，原文由服务端从自己的记录取；SEN-C-330 举报不告诉被举报人 |
| 只有对方同意才成为好友；私聊只限好友；删好友、屏蔽不通知 | SEN-C-522、SEN-C-523；设计稿 SEN-C-515 图 5：在对方看来被删和被屏蔽一样。SEN-C-717 核对：服务端给对方推 `{t:'friend', state:'removed'}`，对方好友列表里少了这个人，开着的私聊页显示 `You're no longer friends`（`social.ts`、`parcel_friends.gd`、`chat_page.gd`）；没有通知或提示条，“they aren't told”指不发通知，和代码一致 |
| 禁言：私聊和房间聊天都发不了，App 告诉你多久 | SEN-C-521 禁言表和运维命令；被禁言回 `MUTED` 并附解除时间（C-514 第 2.4 节）；设计稿文案 `You can't chat until %s` / `You can't chat right now` |
| 自动禁言 24 小时，之后有人复核 | SEN-Q-835 D3 推荐；SEN-C-521。“有人复核”现在靠所有者导出举报看（`ops.sh reports export`），没有值班 |
| 好友之间的消息保存 30 天 | SEN-Q-835 D2 推荐；SEN-C-523 `PARCEL_DM_RETENTION_DAYS` 默认 30。和隐私政策“How long we keep it”同一个数，改一处要两处一起改 |
| 金币、物品不能兑换、不能交易 | 动态农场包没有真钱购买，金币只在游戏里买卖（`scenes/dynamic_farm/parcel_counter.gd`）；没有玩家之间交易（SEN-C-513 第 1 题） |
| 联系邮箱 | `P0Legal.SUPPORT_EMAIL`（同隐私政策） |
| 语音也算第 1 节的同意范围；改版后再问一次 | 语音的入口在好友页，打开前先过同意卡（`scenes/dynamic_farm/voice_team_ui.gd`，SEN-C-542）；服务端邀请、进队、拿语音证都要求同意了当前版本，否则回 `TERMS_REQUIRED`（`voice_team.ts` 的 `eligible`）。第 2 版随 `DF_VOICE=1` 生效（上文“页面托管方案”） |
| 语音也有年龄要求 | 年龄门同时管聊天和语音（SEN-C-531 `voice_allowed()`；服务端 `DF_VOICE_AGE_GATE` 默认开，回 `AGE_GATE`） |
| 不录别人的语音、不用声音干扰 | 行为规则，没有技术手段拦；靠举报理由 `offensive_voice`（界面 `Offensive voice chat`）和禁语音处理 |
| 进队麦克风关，自己决定开；不录音、不存 | SEN-C-542 每次进队、重连都是麦克风关；LiveKit 只转发不录制（SEN-C-539，隐私政策对照表同一行） |
| 屏蔽队友：队长移出对方，不是队长自己退出 | SEN-C-541 `POST /v1/parcels/voice/team/block` 和房间里的屏蔽，规则同隐私政策 |
| 语音举报：没有录音，存是否同队、哪个队、对方在队里待了多久 | SEN-C-541：`parcel_reports.context`，place 写 `df-voice:<队伍编号>`，不收客户端的文字或音频 |
| 语音队最多 8 人，只有队长邀请、只能邀请队长的好友；队长能移出，人人能退出 | SEN-C-541 `VOICE_TEAM_DEFAULTS.team_max` 8（LOCK-30）、invite / kick / leave 接口 |
| 禁语音：不能说话、邀请、进队，仍能听；App 告诉你多久 | SEN-C-541 `eligible`（邀请、进队回 `VOICE_BANNED` 带 `until`）；SEN-C-638 被禁的队员只拿收听证；客户端 `Voice chat is off for you until %s.`（`modules/dynamic_farm/parcel_voice_team.gd`）和麦克风键上锁 |
| 自动禁语音 24 小时，之后有人复核 | SEN-C-541 `auto_ban`（`offensive_voice` 或 `harassment`，3 人、24 小时，`DF_VOICE_AUTO_BAN_REPORTERS`）；复核同文字禁言，靠所有者导出举报看 |
| 语音只在开麦时实时转给同队，不录不存 | 同上“进队麦克风关”一行 |

## 核对时发现的问题（不在本卡改）

- 法律主体只写了“Gensen”，仓库里没有公司全称，也没有约定适用法律和争议解决地。条款里没写“适用法律”一节；要写，先由所有者给出主体全称和所在地。
- P0 条款页的正文不在仓库，本卡没有对照；如果所有者希望两份条款口径一致，定稿时拿 P0 那一份对一遍。
- 第 7 节写了“暂停或关闭账号”“改掉昵称”，现在这两件只能由所有者手动做，没有工具和流程；“A person then reviews the reports”现在也靠所有者导出举报看。上线后举报量大时要另定谁来看。
- 本文件的同意卡规则行和条款版本号给 SEN-C-526 用；C-526 合入时核对版本号和地址一致。
- 第 7 节两句自动禁言、自动禁语音都按服务端默认写（`CHAT_AUTO_MUTE_REPORTERS`、`DF_VOICE_AUTO_BAN_REPORTERS` 默认 3）。正式服 `.env` 现在写着 `CHAT_AUTO_MUTE_REPORTERS=0`（SEN-C-651 第 2.6 节），自动禁言没开；页面发布前要么删掉第 7 节自动禁言那句（隐私政策同句同删），要么改回默认。语音上线时同样核对 `DF_VOICE_AUTO_BAN_REPORTERS`。SEN-C-717：自动禁言是所有者 SEN-Q-835 D3 批的，正文保留；0.4.13 开聊天的部署要删掉 `.env` 里 `CHAT_AUTO_MUTE_REPORTERS=0` 这一行（SEN-C-651 第 2.5 节原定“聊天上线部署时再删掉”），写进 `docs/plans/C-717.md` 的开关表。

## 第 2 版改动（改前改后原文）

SEN-C-559，条款版本 1→2。只列玩家看得到的正文；“—”表示改前没有这句。中文和英文逐条对应。

| # | 位置 | 改前（第 1 版） | 改后（第 2 版） |
|---|---|---|---|
| 1 | 1. Agreeing | By using chat or friends in Gensen, you agree to these terms. | By using chat, voice chat or friends in Gensen, you agree to these terms. |
| 2 | 2. Who can use | Some features, like chat, may need you to be older; the app tells you when they do. | Some features, like chat and voice chat, may need you to be older; the app tells you when they do. |
| 3 | 4. Community rules 引导句 | In chat, your nickname and anywhere else in the game, don't: | In chat, voice chat, your nickname and anywhere else in the game, don't: |
| 4 | 4. 规则列表（新加） | — | record other players in voice chat, or share a recording, without their permission |
| 5 | 4. 规则列表（新加） | — | disrupt voice chat with loud noise, music or other sounds |
| 6 | 4. 列表后（新加） | — | These rules apply to what you say in voice chat just as to what you write. |
| 7 | 5. 小标题 | How we keep chat safe | How we keep chat and voice chat safe |
| 8 | 5.（新加一条） | — | Your microphone is off when you join a voice team; you choose when to turn it on. We don't record voice chat, and we don't store what anyone says. |
| 9 | 5. 屏蔽（句末加一句） | You can block any player. A player you block can't see you, message you or be your friend. | You can block any player. A player you block can't see you, message you or be your friend. If you block a player who's in your voice team, they're removed from the team if you lead it; otherwise you leave the team. |
| 10 | 5. 举报（中间加一句） | You can report a player. When you report a player for something they wrote, we save the reported messages with the report so we can check what happened. Reports are private: the player isn't told who reported them. | You can report a player. When you report a player for something they wrote, we save the reported messages with the report so we can check what happened. When you report a player for voice chat, there's no recording, so we save whether you were both in the same voice team, which team it was, and how long that player had been in it. Reports are private: the player isn't told who reported them. |
| 11 | 6. 小标题 | Friends | Friends and voice teams |
| 12 | 6.（新加一段） | — | You can start a voice team with your friends, up to 8 players. Only the team leader can invite players, and only their own friends. The leader can remove a player from the team, and anyone can leave at any time. |
| 13 | 7. 处理列表（新加） | — | ban you from voice chat: while you're banned, you can't talk in voice chat, invite players or join a voice team, but you can still hear a team you're already in. The app tells you how long. |
| 14 | 7.（新加一段） | — | If 3 different players report someone for harassment or offensive voice chat within 24 hours, that player is automatically banned from voice chat for 24 hours, and we then review it. |
| 15 | 8. 第一句 | You're responsible for the messages you send and the nickname you choose. | You're responsible for the messages you send, what you say in voice chat and the nickname you choose. |
| 16 | 8. 第二句 | You let us store, pass on and show them to other players as needed to run the game, … | You let us store, pass on and show your messages and nickname to other players as needed to run the game, …（后半句不变） |
| 17 | 8.（句末新加） | — | What you say in voice chat is passed to your team as you say it, only while your microphone is on; we don't record or store it. |
| 18 | 页头 | Last updated: [第 1 版上线日期] | Last updated: [语音上线日期] |

中文对应：

| # | 改前 | 改后 |
|---|---|---|
| 1 | 在 Gensen 里使用聊天或好友功能，即表示你同意本条款。 | 在 Gensen 里使用聊天、语音聊天或好友功能，即表示你同意本条款。 |
| 2 | 有些功能（例如聊天）可能要求更大的年龄，App 会告诉你。 | 有些功能（例如聊天和语音聊天）可能要求更大的年龄，App 会告诉你。 |
| 3 | 在聊天、昵称和游戏里任何地方，都不要： | 在聊天、语音聊天、昵称和游戏里任何地方，都不要： |
| 4 | — | 未经对方同意录下其他玩家的语音，或者传播录音 |
| 5 | — | 在语音里用很大的噪音、音乐或其他声音干扰别人 |
| 6 | — | 你在语音里说的话，和写下的文字适用同样的规则。 |
| 7 | 我们怎么保护聊天 | 我们怎么保护聊天和语音聊天 |
| 8 | — | 加入语音队时麦克风是关着的，由你决定什么时候打开。我们不录音，也不保存任何人说的话。 |
| 9 | 你可以屏蔽任何玩家。被你屏蔽的玩家看不到你，不能给你发消息，也不能成为你的好友。 | 同左，句末加：如果你屏蔽的玩家和你在同一个语音队里：你是队长，就把对方移出队伍；不是，就由你退出。 |
| 10 | 你可以举报玩家。因为对方写的内容举报时，……核实发生了什么。举报是保密的：…… | 中间加：因为语音举报时，没有录音可存，我们保存你们当时是否在同一个语音队、是哪个队，以及对方在队里待了多久。 |
| 11 | 好友 | 好友和语音队 |
| 12 | — | 你可以和好友组一个语音队，最多 8 人。只有队长能邀请，而且只能邀请队长自己的好友。队长可以把人移出队伍，任何人都可以随时退出。 |
| 13 | — | 禁语音：禁语音期间不能在语音里说话，也不能邀请别人或加入语音队，已经在队里的仍能听到队友说话。App 会告诉你禁语音多久。 |
| 14 | — | 24 小时内有 3 位不同的玩家因骚扰或不当语音举报同一位玩家，该玩家会被自动禁语音 24 小时，之后由我们复核。 |
| 15 | 你发的消息和你取的昵称由你负责。 | 你发的消息、你在语音里说的话和你取的昵称由你负责。 |
| 16 | 你允许我们为运行游戏保存、转发这些内容并展示给其他玩家，…… | 你允许我们为运行游戏保存、转发你的消息和昵称并展示给其他玩家，……（后半句不变） |
| 17 | — | 你在语音里说的话只在你开着麦克风时实时转给同队的人，我们不录音、不保存。 |
| 18 | 更新日期：[第 1 版上线日期] | 更新日期：[语音上线日期] |

没改的：第 3、9、10、11、12 节，第 4 节原有各条，第 7 节禁言那一条（文字禁言不影响语音），第 10 节“下次聊天前请你重新同意”（同意卡在好友页、私聊、频道前弹，语音的入口在好友页，已覆盖）。同意卡上那一行聊天规则（SEN-C-526 已定稿的客户端文案）本卡不改，要不要加“禁语音”由 PM 定。
- SEN-C-717：在 integration/dynamicfarm `e27ee4da4` 上逐句对照已合并的代码（SEN-C-521、522、523、526、529、541、542、557、559、638、642、654），条款正文和代码一致，第 1、2 版正文都没改。要注意的两处不在正文：同意卡上 `Terms of Service` 的链接来自服务端 `CHAT_TERMS_URL`（默认空，正式服没写，日志 `chat_terms=v1/no-url`），不写就没有链接；设置 › Legal 没有 `Terms of Service ›` 一行（`parcel_profile.gd` 传空的 `terms_url`）。见 `docs/plans/C-717.md`。

# 动态农场 Google Play 审核说明（App access）

SEN-C-284。适用动态农场 App（`com.gensen.mapfarm`）连正式服 `https://farm.sensenjoy.cn/dynamicfarm/v1`。所有者在 Play Console 的 App content › App access 里，选“部分或全部功能受限”，加一组 Sign in details：

- **Username / Password**：填审核专用账号的邮箱和密码。账号由主机操作员在正式服用 `ops.sh invites create --batch play-review` 建，邮箱和密码只在受控文件里（见 [docs/plans/C-284.md](../plans/C-284.md) 第 2 节），本文件和卡片都不写。
- **Any other information required to access your app**：原样粘贴下面“英文说明”方框里的文字。

本说明按 74c8e0221a86d26aa0f4daa99418a35b6fc2013f 的客户端写：没登录时一打开就是登录面板；邀请账号已标记邮箱已验证，登录后不要验证码；第一次登录没昵称时先到“Your profile”；首块地要在起步区内认领。正式服按所有者 Q-243 关了 Google 登录，装有 Google Play 服务的手机上仍会显示 Google 按钮，点了提示“Google sign-in isn't available yet. Sign in with email instead.”。正式服重新开 Google 登录、改了登录或认领流程时，更新本说明。

## 英文说明（粘贴到 Play）

共 485 个字符（含换行）。

```text
Sign in with email and password. Google sign-in is temporarily unavailable; please do not use the Google button.

1. Open the app; the Sign in screen appears.
2. Enter the email and password from Sign in details, then tap "Sign in".
3. If "Your profile" appears, enter any nickname and tap "Save".
4. On the map, tap a building in the starter area, then "Make this my first home" and "Claim". Skip this if the account already has a home.
5. Tap your green parcel, then "Enter my farm".
```

## 给所有者的备注（不用粘贴）

- 审核员可能会试“Settings › Delete account”。删号会永久删掉这个账号和它的地块，之后再用同一组账号密码就登不上。删掉以后请主机操作员按 [docs/plans/C-284.md](../plans/C-284.md) 第 4 节重建一个，再把 Play 里的 Sign in details 换成新的。
- 审核员改了密码时同样处理：主机操作员可以重置密码（新密码同样只写进受控文件），再更新 Play。
- 同一账号最多同时登录 5 台设备，第 6 台登录时最早那台会被登出，重新登录即可；一台设备 90 天不用，登录会失效，账号本身不受影响。

## 好友和私聊：第二组 Sign in details（SEN-C-527）

审核员要看好友、私聊和房间聊天，得有两个账号（`docs/plans/C-514.md` 第 4.5 节）。上面第一组不改；在 App access 里再加一组 Sign in details（Play 允许加多组）：

- **Username / Password**：第二个审核专用账号。由主机操作员照第一个账号的办法建（`ops.sh invites create --batch play-review`），邮箱和密码同样只写进受控文件，本文件和卡片都不写。第一次登录时给它起个昵称，例如 `Reviewer B`，第一个账号也起好昵称（例如 `Reviewer A`），审核员在好友列表里认得出。
- **Any other information required to access your app**：第一批（好友和私聊）上线时粘贴“第一批”方框；第二批（房间聊天）上线时换成“第二批”方框。

上线前，主机操作员让两个审核账号互为好友（一个发申请、另一个同意；用什么工具或接口由 SEN-C-522 定，合入后在这里补做法）。这样审核员一台手机也能测：用一个账号发消息，退出后用另一个账号登录就能看到（私聊存在服务器上，对方离线也收得到）。房间聊天不保存，必须两台手机同时在线。

本节按 C-514 方案、设计稿 SEN-C-515 和 SEN-Q-835 的推荐写，写的时候客户端卡还没合并：好友入口 SEN-C-524、私聊 SEN-C-525、同意条款 SEN-C-526、房间聊天条 SEN-C-530。合并后按实际界面核对按钮名和路径。

### 第一批（粘贴到 Play，共 389 个字符，含换行）

```text
This account is already friends with the other review account.

1. Sign in as in steps 1-3 of the other instructions.
2. Tap your profile picture (map: bottom left; farm: top), then "Friends".
3. Agree to the Terms of Service when asked.
4. Open the other account and send a message.
5. Sign out (Profile > Settings > Sign out), sign in with the other account and open "Friends" to see it.
```

### 第二批（粘贴到 Play，共 483 个字符，含换行）

```text
This account is already friends with the other review account.

1. Sign in as in steps 1-3 of the other instructions.
2. Tap your profile picture (map: bottom left; farm: top), then "Friends". Agree to the Terms of Service when asked.
3. Message the other account. Sign out (Profile > Settings > Sign out) and sign in with it to see the message.

Room chat: use two phones, one per account. On both, tap the "Aquatic Park" pin on the map, then "Go". Send a message from the chat bar.
```

### 给所有者的备注（不用粘贴）

- 好友入口按 SEN-Q-835 R2 的推荐写（个人页加一行 `Friends ›`）。如果选了退路（入口在 `Settings › Friends ›`），两个方框的第 2 步改成 `Tap your profile picture (map: bottom left; farm: top), then Settings > Friends.`。
- 房间聊天按 SEN-Q-835 R5 的推荐写（快捷栏上方的聊天条）。如果选了退路（聊天在“这一层的人”抽屉的 `Chat` 页签），“第二批”的最后一句改成 `Tap the player count at the top, then "Chat", and send a message.`。
- 审核员删了好友或屏蔽了另一个账号，两个账号就不再是好友，审核员也看不出原因。看到审核员这样操作过（或审核被拒说看不到好友），请主机操作员解除屏蔽、重新让两个账号互加好友，再在 Play 里回复审核。
- 审核员如果举报了另一个审核账号，或两个账号被禁言，同样请主机操作员处理（解除禁言用 `ops.sh chat unmute`，SEN-C-521）。
- 第二个账号删号、改密码时，处理办法同上面第一组的备注。

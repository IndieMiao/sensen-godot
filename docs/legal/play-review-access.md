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

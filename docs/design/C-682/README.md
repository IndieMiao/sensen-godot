# SEN-C-682 柜台（商店）改成模态面板：设计稿

| 项 | 内容 |
|---|---|
| 卡片 | SEN-C-682，工作项 W-2342 |
| 作者 | 顾恺之·森（UI/UX 设计师） |
| 版本 | 2（2026-12-10）：按设计审核 V-2452 的建议和 PM（C-682#31）修改，见第 9 节 |
| 依据 | SEN-C-85 第 ⑥ 项（所有者 SEN-Q-124 验收，模态面板＝头图物件 + 名牌 + ✕，C-85 README 第 2 节第 1 条）；C-84 设计令牌 v3；现状代码 `integration/dynamicfarm` @ `fce2b4ea9ebd9c7343c69e8237db5b906b930ac2` |
| 现状来源 | `scenes/dynamic_farm/parcel_town.gd`、`parcel_counter.gd`、`animals_sheet.gd`、`kitchen_upgrades.gd`；`modules/dynamic_farm/parcel_coffee.gd`、`kitchen_copy.gd`；`server/src/parcels/farm.ts`（sell / buy / buy_animal）；`docs/governance/locked-components.md`（LOCK-15、LOCK-16） |
| 怎么做的图 | 图里的面板、行、文字、状态都由现有代码在本地替身存档上画出来（不连服务器、不进地图）；原型脚本只把抽屉里的部件挪进 336 宽的 `UiModalPanel` 再截图。背景是 `assets/ui/backgrounds/city-garden.png` 示意，不是驿站房间实景 |

## 0. 怎么看

- 屏幕 360×780（逻辑像素，手机竖屏 360 宽）；K 帧是 360×640 短屏。
- 红点编号对应第 2 节对照表的 `#`。
- 类型标签只用四种（同 C-85）：**只换样式**＝功能不变只改外观；**新功能**＝现在没有、需要开发；**不动**＝本稿不改；**另卡**＝归其它卡。

| 附件 | 内容 |
|---|---|
| `b1-counter-main.png` | 柜台主稿：现状抽屉（对照）、A 问候卡入口、B 主稿、C 卖出、D 货架渔具；面板规格、状态与保存、锁定组件适用范围 |
| `b2-counter-states.png` | 柜台各状态：E 空、F 钱不够 / 等级不够、G 今日售罄（冷却中）、H 买到、I 存档已变、J 失败、K 短屏、L 读不到存档、A′ / A″ Coffee 冷却与已在背包 |
| `b3-scott-buy-panels.png` | Scott 后加的买入面板：现状 Animals、M 问候卡、N Animals、O 满 / 没建、P 购买中、Q 买到、R 失败、现状 Kitchen、S Kitchen Upgrades |
| `b4-comparison.png` | 对照现有功能表（同第 2 节） |
| `c682_counter_modal_shots.gd`、`c682_boards.gd` | 原型截图脚本和拼板脚本（仅作复现，不进主干） |

## 1. 面板规格

柜台和 Scott 的两张买入面板用同一种面板：

| 项 | 规格 |
|---|---|
| 外壳 | `UiModalPanel`（C-85 ⑥ / C-84 模态面板），宽 **336**（屏宽 360 左右各 12），其余照组件：顶带 40 `surface/header`、头图 80 超出顶带 32、名牌 `UiTagPill`、✕（点击区 44）、圆角 20、e2 阴影；竖直位置按组件（中线上移 4%，放不下时贴安全区） |
| 为什么 336 | 货架行有名称、价格、步进器和 Buy，288 宽放不下；Animals / Kitchen 的卡片原本就是 328 宽 |
| 内边距 | 上 28（给头图让位）/ 左右 12 / 下 16；区块间距 8 |
| 遮罩 | 柜台沿用柜台的 `scrim/counter`（0.18）；Scott 面板用模态面板默认的 `scrim/modal` |
| 柜台从上到下 | 掌柜栏（近景、`Market · Jasmine`、气泡）→ `Coins` → 货架 → 分隔线 → `Bag` → 格子 → 选中物品卡（固定在底部，作为操作区） |
| 货架高度 | ≤3 行全开；>3 行时 3½ 行高、可滚动（C-238，LOCK-15 不超过 4 行）；屏高 <700 时 2½ 行高 |
| 格子区 | 在面板里滚动（`UiModalPanel.scrolling`），屏矮时最少 1½ 行，操作区始终露出 |
| 顶边固定 | 面板打开后顶边固定，高度变化（选中卡出现、卖空收起、货架行增减）只动底边，手指下的格子和货架不跳；图里各帧面板高度不同、位置不同是原型按内容居中的结果，不作规格 |
| Toast | 有选中卡时在它上方 8；没有选中卡时（含 Scott 两张面板）放在面板下沿外 8，不压在可点的键和格子上 |
| 头图 | 柜台 `hero_market`（现有）；Animals 暂用 `hero_parcel`、Kitchen 暂用 `hero_home`，专用头图另卡 |
| Scott 面板 | 名牌写原标题 `Animals` / `Kitchen Upgrades`，✕ 代替底部 `Close`；卡片列表原样放进面板，多了在面板里滚动；Kitchen 的购买中、买到（`Spice Rack added`）、失败和 Animals 的 P、Q、R 帧同样子 |
| 范围外 | 换装店（买服装部件，SEN-C-508）、`Upgrade Farm` 升级页、Request Board 委托板不是据点的买卖柜台，本稿不改，实现卡也不要一起改 |

## 2. 对照现有功能

### Jasmine 柜台

| # | 现有功能（现在的代码） | 本稿处理 | 类型 |
|---|---|---|---|
| 1 | 打开：点 Jasmine 或柜台 → 问候卡（LOCK-16），`Trade` 打开柜台；问候卡退出后抽屉升起（MS-14） | 问候卡不变；`Trade` 打开模态面板（代替底部抽屉），问候卡按 M-05 退出，面板晚 80 按 M-04 进入 | 只换样式 |
| 2 | 抽屉顶部掌柜栏：近景、`Jasmine's Market`、`Market · Jasmine`、气泡 `Got something to sell?` / `Thanks! +%d coins`、Close | 店名移到面板名牌，Close 并入顶带 ✕；掌柜栏保留近景、岗位 · 名字、随操作变化的气泡和岗位配色 | 只换样式 |
| 3 | `Coins` 行：卖出时金币飞来、数字滚动，买入时滚减，`Need N more coins` 被点时闪红 | 留在面板里，紧跟掌柜栏（房间金币胶囊在遮罩下面，看不到） | 只换样式 |
| 4 | 货架行：图标、名称、`Bag ×N`、价格 `9 coins`（随数量变）、步进器 + `Buy` | 同一行组件放进面板，行宽 312 | 只换样式 |
| 5 | 种子 10 行，超过 3 行时货架 3½ 行高、露半行表示可滚动（C-238） | 不变；屏高不足 700 时货架 2½ 行高（K 帧） | 只换样式 |
| 6 | 等级不够：`Farm Lv2 needed` … `Farm Lv7 needed`，点了只抖动 | F 帧 | 只换样式 |
| 7 | 钱不够：`Need %d more coins`，点了抖动、Coins 数字闪红 | F 帧 | 只换样式 |
| 8 | 渔具（去过码头才出现）：鱼竿只卖一根、无步进器，有了这一行就消失；鱼饵有步进器；效果行 `Short / Longer / Longest bite window`、`Faster bites`、`More Rare fish`；`Farm Lv4 needed` | D 帧 | 只换样式 |
| 9 | 鱼饵每天限量，买满写 `Sold out today`，第二天恢复；点了只抖动 | G 帧（冷却中） | 只换样式 |
| 10 | 背包区：`Bag` 标题，5 列格子，只列 Jasmine 收的东西（LOCK-15），格子多了滚动 | 不变；格子区在面板里滚动，屏矮时最少留 1½ 行 | 只换样式 |
| 11 | 选中物品卡在格子上方：`12 each`、`Sell`、`Sell All · %d coins` | 挪到面板底部，作为固定的操作区（C-85 ⑥-B 的位置） | 只换样式 |
| 12 | 背包里没有可卖的：`Nothing to sell`，不出物品卡 | E 帧 | 只换样式 |
| 13 | 卖出动效：`+N` 飘字、金币飞向 Coins、卖空的卡片收起、格子图标淡出；减少动效时直接变 | 不变，终点仍是面板里的 Coins | 只换样式 |
| 14 | 买到：Toast `Received %s ×%d`（带图标），该行 `Bag ×N` 滚动，Coins 滚减 | H 帧（动效结束后）；没有选中卡时 Toast 放在面板下沿外 8，不压在键和格子上 | 只换样式 |
| 15 | 失败：存档已变 `Your farm was updated. Try again.`（信息），其它 `That didn't work.`（失败），Toast 在操作区上方 | I、J 帧，文案和位置不变 | 只换样式 |
| 16 | 背包满：动态农场背包没有格数上限，买卖都不会因背包满被拒；相关的只有金币上限（10 亿），卖出被拒时落到 `That didn't work.` | 不画“背包满”；金币上限沿用 J 帧 | 不动 |
| 17 | 请求未回时柜台没有可见的忙碌态，重复点击被忽略 | 建议：`Sell` / `Sell All` / `Buy` 在请求未回时显示三点、同组键静止（同 Animals 的 P 帧和 C-85 共同规则 4） | 新功能 |
| 18 | 读存档：慢于 300 ms 问候卡先出三点；读不到 `Could not reach your farm.` + `Retry` | 问候卡不变（L 帧） | 不动 |
| 19 | 问候卡 Coffee 次键（LOCK-16 复议 Q-976）：`Take Coffee` / `Next Coffee in 3h 12m` / `Coffee in bag`；领到 `Received Coffee ×1`；失败 `Couldn't take it. Try again.` | 问候卡不变（A、A′、A″ 帧） | 不动 |
| 20 | 送种子（C-197）：问候句 `Out of coins and seeds? Here are %d %s, on me.` + Toast | 不变 | 不动 |
| 21 | 关闭：Close、返回键、点遮罩 → 回到问候卡 | ✕、返回键、点遮罩 → 回到问候卡 | 只换样式 |
| 22 | 菜：服务端按菜谱价收菜，但柜台格子只列 `sell_prices` 里的物品，菜不出现 | 本稿不加 | 不动 |

### Scott 的买入面板（后加的货架行）

| # | 现有功能（现在的代码） | 本稿处理 | 类型 |
|---|---|---|---|
| 23 | 问候卡（LOCK-16）：`Take Blueprint`、`Buy Barn Blueprint · 600 coins`（缺口灰键 `Need 15 more requests` 等）、`Upgrade Farm`、`Kitchen`、`Animals` | 不变（M 帧） | 不动 |
| 24 | Animals 抽屉：标题 `Animals`，鸡、牛、羊三张卡，`2/6`，饲料和金币需求格，`Buy` 或灰键 `Coop needed` / `Coop full` / `Need 3 more Carrot` / `Need 120 more coins`；底部 `Close` | 放进 336 宽模态面板：标题进名牌，`Close` 并入 ✕；卡片不变（N、O 帧） | 只换样式 |
| 25 | Animals 请求未回：所有 Buy 静止，按下的显示三点 | P 帧 | 只换样式 |
| 26 | Animals 买到 `Chicken added`（带动物图）；失败 `Couldn't buy. Try again.`；因存档变化被拒不弹 Toast，灰键写原因 | Q、R 帧；Toast 放在面板下沿外 8，不压在键上 | 只换样式 |
| 27 | Kitchen Upgrades 抽屉：三张卡、效果行、材料和金币需求格，`Buy` / `Built` / `Cottage needed` / `Farm Lv4 needed` / `Need 4 more Stone` / `Need %d more coins`；买到 `Spice Rack added`；底部 `Close` | 同 24（S 帧）；Built、购买中、买到、失败的样子同 Animals 的 P、Q、R 帧 | 只换样式 |
| 28 | 头图物件：Jasmine 用现有 `hero_market`；Animals、Kitchen 没有专用头图 | Animals 暂用 `hero_parcel`、Kitchen 暂用 `hero_home`；要专用头图（鸡舍、灶台）另开素材卡 | 另卡 |
| 29 | `Upgrade Farm` 升级页、Request Board 委托板、换装店（买服装部件，SEN-C-508） | 不是据点的买卖柜台，本稿不改，实现卡也不要一起改 | 另卡 |

合计：只换样式 20 项、新功能 1 项（第 17 项，可选）、不动 6 项、另卡 2 项。没有新玩法，价格、数值和规则都不改。

**需要说明的发现**

1. **没有“背包满”**：动态农场的背包没有格数上限（客户端 `parcel_counter.gd`、服务端 `farm.ts` 的 sell / buy 都不检查格数），所以不画背包满状态。和它最接近的是金币上限 10 亿（`COINS_CAP`），卖出被拒时现在落到通用失败 `That didn't work.`（J 帧）。
2. **冷却中**：柜台本身的冷却是鱼饵的每日限量 `Sold out today`（G 帧）；问候卡上的 Coffee 有 4 小时冷却 `Next Coffee in 3h 12m`（A′ 帧）。
3. **Coins 留在面板里**：C-85 ⑥ 第 3 项把 Coins 改看 HUD 金币胶囊；但驿站房间的金币胶囊（SEN-C-623）画在柜台遮罩下面，打开面板后看不清，所以本稿把 `Coins` 行留在面板里。如果实现时把胶囊提到遮罩上面，可以再去掉这一行。
4. **菜卖不了**：服务端按菜谱价收菜，但柜台格子只列 `sell_prices` 里的物品，菜不出现在柜台。本稿不改，只记录。

## 3. 玩家可见文字（原文，供 PM 按 SEN-C-45 定稿）

全部沿用代码里现有的英文原文；本稿不新增文字。删掉的只有 Scott 两张抽屉底部的 `Close`（改用 ✕）和柜台掌柜栏里的店名行（店名移到名牌，文字不变）。

**Jasmine 问候卡**（不变）：`Market · Jasmine`；`Hi, I'm Jasmine! Bring me crops and wild finds, and I'll pay you in coins.`；`Got something to sell?`；`Out of coins and seeds? Here are %d %s, on me.`；`Could not reach your farm.`；`Retry`；`Trade`；`Take Coffee`；`Next Coffee in %s`（如 `3h 12m`）；`Coffee in bag`；`Received Coffee ×1`；`Couldn't take it. Try again.`；`Received %s ×%d`（送种子）

**柜台面板**：名牌 `Jasmine's Market`；掌柜栏 `Market · Jasmine`、气泡 `Got something to sell?` / `Thanks! +%d coins`；`Coins`；货架行名称 `Carrot Seeds`、`Wheat Seeds`、`Potato Seeds`、`Cabbage Seeds`、`Corn Seeds`、`Pumpkin Seeds`、`Pineapple Seeds`、`Sweet Potato Seeds`、`Strawberry Seeds`、`Melon Seeds`、`Reed Rod`、`Carbon Rod`、`Worm Bait`、`Spinner Lure`；`Bag ×%d`；`%d coins`；`Buy`；`Need %d more coins`；`Farm Lv%d needed`；`Sold out today`；`Short bite window` / `Longer bite window` / `Longest bite window`；`Faster bites`；`More Rare fish`；`Bag`；`Nothing to sell`；物品卡 `%d each`、`Sell`、`Sell All · %d coins`、`×%d`；飘字 `+%d`；Toast `Received %s ×%d`、`Your farm was updated. Try again.`、`That didn't work.`。背包里木头显示为 `Timber`（P0 名称，现状如此）。

**Scott 问候卡**（不变）：`Carpenter · Scott`；`Sell something to Jasmine first.`；`Here's a coop blueprint for your first sale.`；`Hope the coop plans come in handy.`；`Come back later.`；`Take Blueprint`；`Buy %s · %d coins`（如 `Buy Barn Blueprint · 600 coins`）；`Need %d more request(s)`；`Need %d more requests · Farm Lv%d`；`Farm Lv%d needed`；`Need %d more coins`；`Upgrade Farm`；`Kitchen`；`Animals`

**Animals 面板**：名牌 `Animals`；`Chicken`、`Cow`、`Sheep`；`%d/%d`；需求格 `<物品> 12/5`、`Coins 640/80`；`Buy`；`Coop needed` / `Barn needed` / `Sheep Pen needed`；`Coop full`（`%s full`）；`Need %d more %s`；`Need %d more coins`；`Chicken added`（`%s added`）；`Couldn't buy. Try again.`

**Kitchen Upgrades 面板**：名牌 `Kitchen Upgrades`；`Spice Rack`、`Warming Cabinet`、`Kitchen Wing`；`+3 recipes · better dishes`、`Stores %d dishes`、`2nd stove · +3 recipes`；需求格 `Timber`、`Stone`、`Coins`；`Buy`；`Built`；`Cottage needed`；`Farm Lv%d needed`；`Need %d more %s`；`Need %d more coins`；`%s added`

## 4. 状态与保存

| 项 | 设计 |
|---|---|
| 保存时机 | 每次点 `Sell` / `Sell All` / `Buy` 立即提交，沿用现在的 `sell` / `buy` / `buy_animal` / `buy_kitchen_upgrade` 命令；价格只看服务端规则，请求里不带价格 |
| 离开 | ✕、安卓返回键、点遮罩关闭面板，回到问候卡；已提交的买卖不受影响；步进器数量和选中格不保留 |
| 失败提示 | 沿用现在的文案和位置：`Your farm was updated. Try again.`（信息）、`That didn't work.`（失败）在操作区上方（I、J 帧）；Animals `Couldn't buy. Try again.` 在面板底边上方（R 帧）；钱不够、等级不够、售罄写在键上，点了抖动 |
| 读写一致 | Coins 和背包以服务端回答为准，提交成功后刷新；请求未回时重复点击无效（柜台现在没有可见的忙碌态，见第 17 项） |

## 5. 动效

全部引用 C-84 / C-185 已有动效，不新增：

- 问候卡 → 面板：问候卡 M-05 退出，面板晚 80（`motion/delay/handoff`）按 M-04 进入（遮罩 200 线性，面板 ×0.88→1、260、回弹）；关闭 M-05。
- 头图、名牌、格子按 M-06 依次淡入（`UiModalPanel.stagger`）。
- 卖出 MS-15：`+N` 飘字、金币飞向 Coins、数字滚动 400；卖空的物品卡 200 收起、格子图标 120 淡出。买入：Coins 滚减、该行 `Bag ×N` 滚动。
- 灰键 M-02 抖动；`Need N more coins` 同时让 Coins 数字闪 `action/danger` 120。
- 减少动效：位移、缩放、循环都换成直接变化或 120 淡入淡出（C-84 第 5 节）。

## 6. 锁定组件适用范围（请所有者验收设计稿时一并确认）

- **LOCK-15 柜台 + 背包同屏**：同屏、货架不超过 4 行（3½）、点格后 `Sell` / `Sell All`、没有 Sell Tab，全部保留。只把外壳从底部抽屉换成模态面板，并把选中物品卡挪到底部。
- **LOCK-16 先问候、柜台顶部掌柜栏**：问候卡（含 Q-976 的 Coffee 次键、Q-959 的 Animals 次键）和 `Trade` 流程不变；柜台顶部掌柜栏保留近景、岗位 · 名字、随操作变化的气泡和岗位配色；店名从掌柜栏移到面板名牌，掌柜栏的 Close 并入顶带 ✕。
- **范围**：只限动态农场包驿站 Jasmine 的柜台和 Scott 的 Animals / Kitchen Upgrades 面板；P0 主农场包不变。

## 7. 未做与限制

1. 图由本机 Godot 4.7.2 在虚拟显示里渲染，没在安卓真机上看过；手机上的安全区（刘海、手势条）按 `UiModalPanel` 现有逻辑处理，图里没有画。
2. 背景是示意图，不是驿站房间；房间里的金币胶囊、手机键等常驻 UI 没画进背景。
3. C 帧特意截在卖出动效进行中（金币在飞，数字从 214 滚到 286）。原型里金币从原抽屉的按钮位置起飞，实现时起点应是面板底部的 `Sell All`。H 帧是动效结束后的一帧（`Bag ×6`、Coins 187）。
4. Animals、Kitchen 的头图是现有素材占位。
5. 第 17 项（请求未回时按钮显示三点）是建议，做不做由 PM / 所有者定，不影响其它项。

## 8. 复现

```
godot --headless --path . --import
xvfb-run godot --path . --resolution 360x780 --script res://tools/dev/dynamic_farm/c682_counter_modal_shots.gd -- <空目录>
xvfb-run godot --path . --script res://tools/dev/dynamic_farm/c682_boards.gd -- <截图目录> <table.json> <输出目录>
```

## 9. 第 2 版修改（设计审核 V-2452 的 5 条建议，PM C-682#31）

| 建议 | 处理 |
|---|---|
| 1. 面板居中，高度一变整块跳约 33 | 第 1 节加“顶边固定”：打开后顶边不动，只动底边；实现卡落实 |
| 2. Q、R 帧 Toast 压在灰键上，H 帧压在格子上 | 规则改为：没有选中卡时 Toast 放在面板下沿外 8；H、Q、R 三帧重截 |
| 3. H 帧截在动效中途，数字对不上 | 换成动效结束后的一帧：`Bag ×6`、Coins 187 |
| 4. Kitchen 只有 S 帧 | 第 1 节、对照表第 27 项、S 帧图注写明“同 Animals 的 P、Q、R” |
| 5. 换装店是否在范围 | 第 1 节“范围外”、对照表第 29 项写明不在本稿 |

其余帧、对照表的类型统计（只换样式 20、新功能 1、不动 6、另卡 2）和文字原文都没有变。

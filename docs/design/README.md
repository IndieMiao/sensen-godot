# 设计稿与素材索引

玩法、数值、文案和分期以 [玩法方案 v2](../product/gameplay-plan-v2-2026-10-02.md) 为准。当前游戏 UI 设计稿为 [Figma 页面 14 · UI semantic refactor](https://www.figma.com/design/5SVgfevrLzZXqD83uyPgmV/Gensen_US_2026?node-id=5-4)，file key `5SVgfevrLzZXqD83uyPgmV`，page `5:4`（R1 修订中，锁定项以 [锁定组件清单](../governance/locked-components.md) 为准）；旧 [Figma · Prototype](https://www.figma.com/design/5SVgfevrLzZXqD83uyPgmV/Gensen_US_2026?node-id=5-3)（page `5:3`）为 Archive，截至 2026-10-06。

玩法方向以 [V4.2 第一步](../product/gameplay-v4.2-step1-2026-11-15.md) 为准，[V4.1](../product/gameplay-v4.1-2026-11-10.md) 保留作历史（依据 [v4q(14)](../product/gameplay-v4-q-2026-11-02.md)：按其第三节分组覆盖，未受影响的已批规则继续有效）。

## 当前 UI 与 P0 美术

- [Art environment setup](art-environment-setup.md): start here on a fresh host; toolchain, Git access, Figma MCP, Windows/remote OAuth callbacks, Lark CLI application/user authorization and readiness checks.
- [Mobile 3D asset workflow](mobile-3d-asset-workflow.md): English production guide for agents, based on the accepted Basic Room; reference analysis, reusable modeling, atlases, mobile budgets, Godot/Android checks and verified delivery.
- [Basic Room (2026-10-06)](basic-room-2026-10-06/README.md): user-accepted Blender assets, reusable Godot room, offline movement benchmark and Android checks; includes committed review images and an evidence summary. Not a production release.
- [UI 有效稿索引](ui-anchors-2026-10-03/REPORT.md)：当前源页、基础锚定图、批次1/2与最新修订说明。
- [最新基础锚定图](ui-anchors-2026-10-03/out/current/)：FARM-1、FISH-1、COOK-1、BAG-1；从旧版本目录归一，图片内容未修改。Bag 的新 Gear 页以 batch2/BAG-2 为准。
- [P0 道具与室内候选](p0-props-2026-10-05/)：厨房、灶台、渔具铺、摊位/长椅、Kai 与入口图标。候选 A/B 尚不能因清理被自动视为已选定。
- [SEN-C-682 柜台模态面板设计稿](C-682/README.md)：动态农场驿站柜台和 Scott 的 Animals / Kitchen Upgrades 改成 336 宽模态面板（所有者 SEN-Q-1079 验收，SEN-C-684 实现）；README 和 4 张设计图，原型脚本不入库。
- [SEN-C-784 动物进出背包设计稿](C-784/README.md)：动态农场买到的动物先进背包，背包 Items 页加 Animals（背包里的动物和这块地的棚两块圆格，拖放放进棚、收回背包）（所有者 SEN-Q-1283 验收，SEN-C-816 实现）；README（v5，修正第 2 节翻页一行多出的空单元格）和 3 张设计图，原型脚本不入库。
- [用户美术参考](art-style-reference-2026-09-23/README.md) 及 [农场资产来源](farm-art-2026-09-10/README.md)、[矿洞美术](mine-art-2026-09-24/README.md) 保留。

最新交互采用无人 Homestead Stall、Profile 主入口、Bag | Gear、奖励进入 Inbox Parcels、场景里的3D灶台和 Cookbook/Experiment、仅引导的 Energy Card。独立 EQUIP-1、Bao 问候卡、Keep which?、旧 Recipes 列表/抽屉内2D锅已作废。

## 地图与水体

- 地图/地标制作与来源：la-map 系列、landmark-scenes、landmark-3d-griffith、griffith-rebuild、shanghai-landmarks、maki-icons。它们用于保留的地图交互与美术管线，不重新定义岗位据点或当前 HUD。
- `la-map-round9-2026-09-23/mockups/farm-restyle-mockup-v1.png` 保留为当前农场/池塘生图的美术参考，旧 UI 不作为验收稿。
- 水体现行技术：[泡沫](pond-foam-2026-09-30.md)、[焦散动态修订](pond-caustics-motion-2026-09-30.md)、[纹理阈值高光](pond-water-breakdown-2026-09-30/README.md)。更早 pond 目录保留参考、制作来源与对照证据，参数被后续文档取代时以修订记录为准。
- `tools/p0/extract_icons.py` 仍读取 `ui-anchors-2026-10-03/ui/icons*.svg`；水体比对与地标预览工具仍读取部分 docs 图像，均保留。

## 历史材料

farm-ui-2026-09-05 和 game-ui-2026-09-21 只保留生产素材来源与实际 QA，旧概念图已清理。各历史目录中的 QA 不是 v2 完成证据。清理不影响 Figma 云端画板、运行代码、生成脚本或运行资产；逐文件处理与恢复方式见 [清理记录](../design-cleanup-2026-10-05.md)。

# 美术来源和授权登记

SEN-C-423（需求 SEN-C-416，方案 [SEN-C-419](../plans/C-419.md) 第 5.1 节、第 7 节第 3 张）。作者 哪吒·森。

本登记只记账：逐条写已有美术的来源、授权依据和所有者拍板编号，以及以后新增美术怎么登记。登记本身不删除、不移动、不改写任何美术文件，也不改历史提交。

- 文件大小和 SHA-256 按 `a07ef248e3eb97934f115f4d22308cec854313cb`（integration/dynamicfarm）上的文件计算。以后文件改了，在同一提交里更新对应行的哈希（第 6 节）。
- 本登记覆盖三类已有文件：Pandazole 模型（第 3 节）、Mixamo 原始动作（第 4 节）、角色部件源文件（第 5 节）。其它美术的情况见第 8 节。

## 1. 依据：所有者拍板

| 编号 | 所有者的选择 | 对本登记的影响 |
|---|---|---|
| SEN-Q-687 | 选“维持现状，新美术也照旧进公开仓库”（`keep`，C-416#23）。选项原文写明的影响：“最省事，但第三方素材会被公开，有违约风险。” | 三类已有文件都留在原处，不建私有美术存储；以后新增美术照旧进公开仓库 |
| SEN-Q-688 | 选“版权已转给我们，可以公开源文件”（`public_ok`，C-417#14） | sensen-unity 里外包或委托交付的角色模型版权归我们，源文件可以进公开仓库；仓库里已有的角色部件源文件同样适用 |
| SEN-Q-684 | 选“都能用：skin30 那款特效包买过授权，其余是自制或免费素材”（`all_ok`，C-417#10）。选项原文写明：“照常迁；付费素材的原文件不进公开仓库” | skin30 付费特效包的原文件是唯一例外，不进公开仓库（第 7 节） |
| SEN-Q-685 | PM 按花钱类授权代定：下载包放现有美国下载机 `download-us.sensenjoy.cn`（C-416#17） | 第 7 节的例外：只有导出后的资源包放到这台下载机上 |

PM 落实记录：C-416#24、C-416#26（Q-687 和 Q-684 的存放口径），C-417#15、C-417#17（Q-688 的迁移口径）。

## 2. 总表

| 类别 | 位置 | 件数 | 来源 | 授权依据 | 拍板 | 处理 |
|---|---|---:|---|---|---|---|
| Pandazole 模型 | `assets/farm/art/wild_pz_*.glb` | 36 | Unity Asset Store 付费素材包 “Pandazole - Nature Environment Low poly Pack 1.0.0” | 所有者 11-08 说明两个资源包“都是asset store购买有授权的”，11-09 批准入库 | Q-687；批准索引第 276、304 条 | 原样保留 |
| Mixamo 原始动作 | `assets/avatar/source/mixamo/*.fbx` | 12 | Adobe Mixamo，Y Bot 骨架、不带蒙皮下载 | Mixamo 动作可免版税用在商业游戏里；不能把原始文件当素材单独对外分发 | Q-687 | 原样保留 |
| 角色部件源文件 | `assets/avatar/source/<部件>/` 下的 FBX、PNG | 57 个 FBX、56 张 PNG | sensen-unity 工程（`tools/unity_export` 迁入）；NPC 专用件在此基础上由本项目改色、改形 | 自制，或外包、委托交付且版权已归我们 | Q-688、Q-687 | 原样保留 |
| 例外：skin30 付费特效原文件 | 不在仓库里 | 2 | Unity Asset Store 付费特效包（Cartoon FX Remaster） | 所有者确认买过授权 | Q-684、Q-685 | 原文件不进公开仓库，只放下载机（第 7 节） |

## 3. Pandazole 模型（36 个）

- **来源**：Unity Asset Store 付费素材包 “Pandazole - Nature Environment Low poly Pack 1.0.0”。第三列是素材包里的原件名，取自 `assets/farm/art/manifest.json` 各条的 `source`。`_dk`、`_g`、`_lt` 结尾的是同一个原件的调色版本。
- **入库**：2026-11-09，提交 `1770dffcf`（盘古，野外 v7 正式版，SGODOT-422）。
- **授权依据**：
  - 所有者 2026-11-08 20:2x 在奕星终端说：「这两个资源包都是asset store购买有授权的」（LMHPOLY、Pandazole），见 [批准索引](../governance/approvals-index.md) 第 276 条。
  - 所有者 2026-11-09 14:39 在飞书 bot 单聊 position 579 回复：「野外素材入库 ok」（野外素材入库，36 个 glb），见批准索引第 304 条。
  - `assets/farm/art/manifest.json` 的 `license` 字段和 `assets/dynamic_farm/499-art-inventory.json` 的 `approval_record_in_manifest` 字段，记的都是同一条：“Unity Asset Store（Pandazole - Nature Environment Low poly Pack 1.0.0），用户 11-09 14:38 bot 579 确认入库”。
- **公开仓库**：Q-687 选维持现状，36 个文件留在原处。Unity Asset Store 的标准授权一般不允许把素材源文件公开分发（SEN-C-419 第 5.1 节），所有者选这一项时，选项原文已经写明有违约风险。
- **改动记录**：表里 6 个文件在 2026-12-01 被提交 `43b89c456`（采集用网格调整）改过，所以和 manifest 里 11-09 记的哈希不一样。本表记的是当前文件的哈希。

| # | 文件 | 素材包原件 | 字节 | SHA-256 | 备注 |
|---:|---|---|---:|---|---|
| 1 | `wild_pz_bush_05.glb` | Bush_05 | 6892 | `29fbc12b7fa4b0712f79f19aa984cb99de372d80c4184ed93c99cc6c8a7a566f` | 12-01 改过（`43b89c456`），manifest 里的哈希是 11-09 原值 |
| 2 | `wild_pz_bush_07.glb` | Bush_07 | 8072 | `f72cb451dafbd5c722ad32f0dde34c6bc9dcb93478ac9fc9d30e7892b9efd676` | 12-01 改过（`43b89c456`），manifest 里的哈希是 11-09 原值 |
| 3 | `wild_pz_bush_11.glb` | Bush_11 | 11096 | `815a40c20d120d5c4f1e6c056588059a064b8f5319e329b01c679a7d1ab218a6` | |
| 4 | `wild_pz_bush_15.glb` | Bush_15 | 14456 | `2ef38eaff85723a267e69ddb67272adce46f3d4bdc42f5998ece4aa590445e38` | |
| 5 | `wild_pz_flower_20.glb` | Flower_20 | 10092 | `e1a502c8d338d3c4ef693944b8c20a9c2cb7f27a9b9425dcf421af1156f4c56a` | 12-01 改过（`43b89c456`），manifest 里的哈希是 11-09 原值 |
| 6 | `wild_pz_flower_23.glb` | Flower_23 | 8220 | `dbaff391791139a360411f699b477ab69ce9ecfe05fd07264d5ed06a57580ff4` | 12-01 改过（`43b89c456`），manifest 里的哈希是 11-09 原值 |
| 7 | `wild_pz_flower_26.glb` | Flower_26 | 10628 | `6dc029662c369d76a073801fb08be65197ba80185f8200886b24a488d862b17a` | |
| 8 | `wild_pz_foot_leafy.glb` | Grass_41 | 5504 | `be9300219e7574168fe76a8ac270ee5e8af3de37a7807b27efb98d044361732d` | 12-01 改过（`43b89c456`），manifest 里的哈希是 11-09 原值 |
| 9 | `wild_pz_grass_24.glb` | Grass_24 | 9976 | `4764d7a64fc28cd8ed80c056ac38ddcee6dd978426c85635a4fd9f2585ad27f2` | 12-01 改过（`43b89c456`），manifest 里的哈希是 11-09 原值 |
| 10 | `wild_pz_grass_40.glb` | Grass_40 | 14460 | `590b02d2d7af43ca2e3923e0b2bc17ca77d4ab358dd784d4eb58ab4ce7b56379` | |
| 11 | `wild_pz_grass_41.glb` | Grass_41 | 5500 | `c6b702e80d21775434e64e585234a6fd93c0b7d789b22d3b79667825abbcf399` | |
| 12 | `wild_pz_log_01.glb` | Log_01 | 17116 | `802ed44e8c491e780294eaf024567b028cbfbf2e818d4ee16f0f7199d5a80b1a` | |
| 13 | `wild_pz_log_02.glb` | Log_02 | 18860 | `9746fc94263a9421b4fd846cadebad280c6ad0cf16e58f95eabf74f6bfa50e35` | |
| 14 | `wild_pz_log_05.glb` | Log_05 | 14468 | `2d4a270b581c32a168593f23f74b48e596170eb72e5b9891120266d362436aaf` | |
| 15 | `wild_pz_pine_01.glb` | Tree_01 | 90556 | `f143f38380e35f9ec1bd3b044a111d017a271c0304be85d1d3e17acbf81c3af9` | |
| 16 | `wild_pz_pine_01_dk.glb` | Tree_01 | 90564 | `9b606e7ecdae93be24e5f5908338d5f8e1c7491518090ab2187c8e1ffe7cd1bf` | |
| 17 | `wild_pz_pine_01_g.glb` | Tree_01 | 90560 | `3d18b58cf4679ceb726c938dcf5a4ad57060e7cd87506e41d50ca1ccfc9e9576` | |
| 18 | `wild_pz_pine_03.glb` | Tree_03 | 35916 | `f5e8ac236021137aa6a2da7128ae449fd3f96ef1d7ffb3c70614ef88a99cf52e` | |
| 19 | `wild_pz_pine_03_dk.glb` | Tree_03 | 35924 | `235a0d1cb33c6730f604006377234f124a1462c78d2596c3e990cff3ecdc9460` | |
| 20 | `wild_pz_pine_03_lt.glb` | Tree_03 | 35924 | `271ef54126209aa0e308e76e5f4f176455031581dffb5082312ecbd92dc9b4fc` | |
| 21 | `wild_pz_pine_04.glb` | Tree_04 | 44116 | `f1600816d20d7fe966c46e3b16bbbee699e1be4fd3f176a6741901527aa8296a` | |
| 22 | `wild_pz_rock_08.glb` | HardRock_08 | 6072 | `348588e4b748736aa8bdf5a82309110a941791172d80849f71454b7ba5b39bcc` | |
| 23 | `wild_pz_rock_13.glb` | HardRock_13 | 4876 | `08ef039456e137bd8c24e8ac3259e4fb32443e15898104965f0de0de421688f2` | |
| 24 | `wild_pz_rock_16.glb` | HardRock_16 | 6876 | `209443794f4b75688246f5eee7fac60abfe4ec4664001ff87489f3e78b67224d` | |
| 25 | `wild_pz_rock_19.glb` | HardRock_19 | 4012 | `8439357db9568b337b00eac97c0b8b52b0277748b29914ca0cb72087ac9165e0` | |
| 26 | `wild_pz_rock_21.glb` | HardRock_21 | 4228 | `145b3273d8ef0d1283b3ef7526d90d2dff9b10da21ed47495703d7e5539b37eb` | |
| 27 | `wild_pz_rock_22.glb` | HardRock_22 | 5096 | `ec314507faed46e7636b36b84d40734f709d7669c4112225971f5f50c6b8acbe` | |
| 28 | `wild_pz_rock_27.glb` | HardRock_27 | 3764 | `83dfb4f2d247600ef737f382e92b1d487e41c04740083d81349d8a1be40c8d85` | |
| 29 | `wild_pz_rock_29.glb` | HardRock_29 | 6608 | `1fa1df64f0775e89b603fb9e9aa44a7c91e7b624167fbb51c880a0fd1d3d2b77` | |
| 30 | `wild_pz_rock_30.glb` | HardRock_30 | 6176 | `9f62ccb7f6c06f233ec440de68a942c789ec9c479053f24c51833049337b4c02` | |
| 31 | `wild_pz_rosette.glb` | Foliage_07 | 4372 | `dde6fec4e749a6f33df042ce2f4bfec858220538e4a27268b86698d4cb3e442c` | |
| 32 | `wild_pz_softrock_10.glb` | SoftRock_10 | 10964 | `fa3819e63d3c7d841f24675822864fd98abcdf60b0959ec2abfe2e6f8df87035` | |
| 33 | `wild_pz_tree_20.glb` | Tree_20 | 32456 | `a30af983454d6163612d3de167ee9ac234eb004ed64a04a234134aff6ba9d88f` | |
| 34 | `wild_pz_tree_20_dk.glb` | Tree_20 | 32464 | `c027f4101b3ea0f381d0cb6b9c11367318d168da3739edb2fb3114b16823aed8` | |
| 35 | `wild_pz_tree_20_g.glb` | Tree_20 | 32460 | `1438c49507379eea567ed8df30558069c71ddc6f3567cc8ae428b36a35378be5` | |
| 36 | `wild_pz_tree_20_lt.glb` | Tree_20 | 32464 | `7b4bf1ce8541e8d2c677934a8b6cec5949c516f20c82e41a16db213f6b91b638` | |

## 4. Mixamo 原始动作（12 个）

- **来源**：Adobe Mixamo（<https://www.mixamo.com/>），Y Bot 版动作，按 `assets/avatar/source/mixamo/README.md` 第一节的方式下载：FBX Binary、Without Skin、30 fps。`clips.json` 把它们重定向到本项目的 dt 骨架，结果写进 `assets/avatar/base/animations.res`。第二列是 `clips.json` 里用到这个文件的动作编号。
- **入库**：2026-09-09 提交 `def104c00` 5 个；2026-10-08 提交 `63d90c581` 5 个（`clips.json` 记为“2026-10-08 用户上传，SGODOT-230”）；2026-10-10 提交 `794545031` 2 个（记为“用户 10-10 上传的 Mixamo 剑盾挥砍”，SGODOT-291）。仓库里的批准索引没有找到这 12 个文件单独的入库批准。
- **授权依据**：同目录 README 写明：“Mixamo 动作可免版税用于商业游戏，无需署名；不能把原始动画文件当资产包对外分发，团队内部共享（含入库）允许。”本卡没有对照 Adobe 当前条款原文再核一次。
- **公开仓库**：仓库公开后，原始文件在仓库里就等于对外分发（SEN-C-419 第 5.1 节第 2 条）。Q-687 选维持现状，12 个文件留在原处，所有者选这一项时，选项原文已经写明有违约风险。

| 文件 | 用到它的动作 | 字节 | SHA-256 | 入库提交 |
|---|---|---:|---|---|
| `crouching_idle.fbx` | `labour_water` | 514928 | `8713d6de4a3baa5ff40dcdfced92ad41cccd238cd6cfd099dd23988eac4068bb` | `def104c00` 2026-09-09 |
| `digging.fbx` | `labour_till`, `labour_clear` | 574768 | `491d4f2fa5b9b4dcd03a9957186fdfed41747e450dcc308b80a5825e9dda86f2` | `def104c00` 2026-09-09 |
| `drinking.fbx` | `drink_stand` | 742576 | `513ee4563b9b60fab1aef580e8ab88bb51078a074bdcb3fed00313730138d69c` | `63d90c581` 2026-10-08 |
| `picking_up.fbx` | `labour_drain`, `labour_shelter`, `labour_harvest` | 1035200 | `eef738f7e9ba79bcae438ffc304cbc791aa41908a68c6c0232a7c0427c126830` | `def104c00` 2026-09-09 |
| `plant_a_plant.fbx` | `labour_sow` | 932080 | `fd09ccb4eed0e5ef71698f790bf49543b48c479cf1974a178caba807b85637ff` | `def104c00` 2026-09-09 |
| `sit_to_stand.fbx` | `sit_up` | 518176 | `f6913a3d00fc02cecaa8ecc57a525a11ad9aa8a6112f663866cfbb0d73e10896` | `63d90c581` 2026-10-08 |
| `sitting_idle.fbx` | `sit_idle` | 532256 | `9caa024758a321e45ad955afa999ee63ca124ac528368056740766ae4ac9b1c6` | `63d90c581` 2026-10-08 |
| `sitting_talking.fbx` | `sit_talk` | 3858272 | `ed5f3c2c474ab66a4e6aa84cfaacac181afb85a0bdebe7423a5f1c2159c10532` | `63d90c581` 2026-10-08 |
| `stand_to_sit.fbx` | `sit_down` | 511984 | `fa913fa702e054abbe541fda7e1485132f554740bf3b8736912b5024652f7d66` | `63d90c581` 2026-10-08 |
| `sword_and_shield_slash.fbx` | `attack_slash_b` | 396128 | `40e36e5d00816e1084590f997023d12ca2c2fc4032f9a47070d3b1303def2c98` | `794545031` 2026-10-10 |
| `sword_and_shield_slash_2.fbx` | `attack_slash` | 386384 | `85d148e53d44e3b3dd87063fbf986ac05ec8261158fb184abe9f94275d9dbfeb` | `794545031` 2026-10-10 |
| `waving.fbx` | `emote_wave` | 303760 | `a294c65bda68f0044529eb35aed9c37bdb49c64823bec3710a769cb86cf678a9` | `def104c00` 2026-09-09 |

## 5. 角色部件源文件（`assets/avatar/source/`）

- **来源**：sensen-unity 工程（Perforce 工作区，团结引擎 2022.3.55t1），用 `tools/unity_export` 导出后迁入。SEN-C-420 用只读快照 `mac-mini:/Users/Shared/sensen-unity-ro/20261204/`（SEN-C-417#3）核对过：57 个 FBX 里 46 个和快照逐字节相同，11 个是改过的 NPC 版本。下表“快照对照”一列是本卡按 SHA-256 重新逐个核对的结果，数字和 SEN-C-420 一致。
- **原始制作路径**：从 FBX 里记录的原始文件路径看，分三类：
  - “内部工程”：`sensen_dcc001`、`DccMainNew` 等内部 DCC 工程目录；
  - “美术交付目录”：美术个人电脑上的“整理提交”“贴图提交”或 `waibao` 等目录，像是外包或委托分批交付的；
  - “其它”：只有 `shoes2` 一件，路径是 `D:\fbx`。

  SEN-C-420 第 6 节没有发现商店素材的痕迹，所以模型都按自制登记。
- **授权依据**：内部工程的是自制。外包或委托交付的，所有者在 Q-688 确认版权已归我们、可以公开源文件。NPC 专用件的贴图改色、模型改形是本项目美术做的，做法和审批写在各批 README 里（`README_229.md`、`README_batch2.md`、`README_284.md`、`README_284b.md`、`README_batch3.md`），Gabriel 三件见提交 `2c49035b6`、`90f38ca28`。
- **公开仓库**：Q-687 维持现状，Q-688 可以公开。全部留在原处。
- `mixamo/` 子目录不在本节，见第 4 节。`.import` 是 Godot 导入设置，不单独登记。

### 5.1 按部件目录

| 目录 | sensen-unity 原件所在包 | 原始制作路径 | 快照对照（文件数） | 迁入和改动记录 |
|---|---|---|---|---|
| `base` | BaseCharacter | 内部工程 | 逐字节相同 4 | `README.md`（`tools/unity_export` 迁入） |
| `body00` | BaseCharacter | 内部工程 | 逐字节相同 3 | `README.md`（`tools/unity_export` 迁入） |
| `cloth0` | BaseCharacter | 内部工程 | 逐字节相同 3 | `README.md`（`tools/unity_export` 迁入） |
| `cloth1` | skin01 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `cloth11` | skin11 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `cloth11_npc_mei` | skin11 | 内部工程 | 逐字节相同 1；同名但改过 1 | `README_229.md`（SGODOT-229） |
| `cloth12_npc_finn` | skin12 | 内部工程 | 逐字节相同 1；同名但改过 1 | `README_batch2.md`（SGODOT-227） |
| `cloth1_1` | skin01 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `cloth1_1_npc_nadia` | skin01 | 内部工程 | 同名但改过 1；快照里没有（本项目新做） 1 | `README_batch3.md`（SGODOT-362 等） |
| `cloth1_1_npc_rafa` | skin01 | 内部工程 | 同名但改过 1；快照里没有（本项目新做） 1 | `README_batch3.md`（SGODOT-362 等） |
| `cloth1_npc_ivo` | skin01 | 内部工程 | 逐字节相同 1；快照里没有（本项目新做） 1 | `README_284.md`（SGODOT-284） |
| `cloth1_npc_lou` | skin01 | 内部工程 | 同名但改过 1；快照里没有（本项目新做） 1 | `README_batch3.md`（SGODOT-362 等） |
| `cloth28` | skin28 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `cloth36_npc_gabriel` | skin36 | 内部工程 | 同名但改过 1；快照里没有（本项目新做） 1 | 提交 `2c49035b6`、`90f38ca28`（Gabriel） |
| `cloth36_npc_sigrid` | skin36 | 内部工程 | 逐字节相同 1；同名但改过 1 | `README_batch2.md`（SGODOT-227） |
| `cloth42` | skin42 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `eyes00` | BaseCharacter | 内部工程 | 逐字节相同 1 | `README.md`（`tools/unity_export` 迁入） |
| `glass0` | BaseCharacter | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `glass1` | skin01 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `glass3` | skin05 | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `glass5` | skin10 | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `glass8` | skin16 | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `hairhat0` | BaseCharacter | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `hairhat0_npc_gabriel` | BaseCharacter | 只有贴图，没有 FBX | 快照里没有（本项目新做） 1 | 提交 `2c49035b6`、`90f38ca28`（Gabriel）；模型用 `hairhat0` 的 |
| `hairhat0_npc_tomo` | BaseCharacter | 美术交付目录 | 逐字节相同 1；快照里没有（本项目新做） 1 | `README_284.md`（SGODOT-284） |
| `hairhat12_npc_mei` | skin11 | 美术交付目录 | 逐字节相同 1；快照里没有（本项目新做） 1 | `README_229.md`（SGODOT-229） |
| `hairhat20` | hairHat | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `hairhat36_npc_pip` | skin28 | 改过的 FBX 没留原路径，原件在交付目录 | 同名但改过 2 | `README_batch2.md`（SGODOT-227） |
| `hairhat36_npc_rafa` | skin28 | 改过的 FBX 没留原路径，原件在交付目录 | 同名但改过 1；快照里没有（本项目新做） 1 | `README_batch3.md`（SGODOT-362 等） |
| `hairhat36_npc_sigrid` | skin28 | 美术交付目录 | 逐字节相同 1；同名但改过 1 | `README_batch2.md`（SGODOT-227） |
| `hairhat41` | skin33 | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `hairhat41_npc_auburn` | skin33 | 美术交付目录 | 逐字节相同 1；快照里没有（本项目新做） 1 | `README_284b.md`（SGODOT-284） |
| `hairhat41_npc_nadia_baker` | skin33 | 美术交付目录 | 同名但改过 1；快照里没有（本项目新做） 1 | `README_batch3.md`（SGODOT-362 等） |
| `hairhat43` | skin35 | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `hairhat43_npc_black` | skin35 | 美术交付目录 | 逐字节相同 1；快照里没有（本项目新做） 1 | `README_284b.md`（SGODOT-284） |
| `hairhat51` | skin40 | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `hairhat51_npc_lena` | skin40 | 美术交付目录 | 逐字节相同 1；快照里没有（本项目新做） 1 | `README_batch3.md`（SGODOT-362 等） |
| `hairhat70` | skin58 | 美术交付目录 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `hairhat71_npc_kai` | skin59 | 改过的 FBX 没留原路径，原件在交付目录 | 同名但改过 2 | `README_229.md`（SGODOT-229） |
| `hairhat80_npc_ama` | skin68 | 美术交付目录 | 逐字节相同 1；同名但改过 1 | `README_229.md`（SGODOT-229） |
| `hairhat80_npc_granny_wu` | skin68 | 美术交付目录 | 逐字节相同 1；快照里没有（本项目新做） 1 | `README_284.md`（SGODOT-284） |
| `hairhat_npc_ivo` | skin40 | 美术交付目录 | 同名但改过 1；快照里没有（本项目新做） 1 | `README_284.md`（SGODOT-284） |
| `mask16_npc_ivo` | skin34 | 美术交付目录 | 同名但改过 1；快照里没有（本项目新做） 1 | `README_284.md`（SGODOT-284） |
| `mask16_npc_kai` | skin34 | 美术交付目录 | 逐字节相同 1；同名但改过 1 | `README_229.md`（SGODOT-229） |
| `messengerbag1` | skin01 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `messengerbag2` | skin06 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `messengerbag3` | skin40 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `messengerbag4` | skin47 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `shoes0` | BaseCharacter | 内部工程 | 逐字节相同 3 | `README.md`（`tools/unity_export` 迁入） |
| `shoes1` | skin01 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `shoes2` | skin02 | 其它（`D:\fbx`） | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `shoes3` | skin03 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `shoes3_npc_gabriel` | skin03 | 内部工程 | 同名但改过 2 | 提交 `2c49035b6`、`90f38ca28`（Gabriel） |
| `shoes4` | skin04 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |
| `shoes5` | skin05 | 内部工程 | 逐字节相同 2 | `README.md`（`tools/unity_export` 迁入） |

### 5.2 逐个文件

快照对照：“相同”是和快照里同名文件逐字节相同；“改过”是快照里有同名原件，但本项目改过；“新做”是快照里没有，由本项目新做（多为 NPC 改色贴图）。

| 文件 | 字节 | SHA-256 | 快照对照 | 快照原件（`Assets/_Gensen/Characters/` 下） |
|---|---:|---|---|---|
| `base/SK_DtBase.fbx` | 1012256 | `86ec0836cfb0d62b946c7bdf505c596362cb3e8b497b51746f3aec0c7e3def3a` | 相同 | `BaseCharacter/Models/SK_DtBase.fbx` |
| `base/dt@idle02.fbx` | 1424608 | `d14240e1bca3bf70d7874721217ba57fec337ad4baccb134e463f553c5defc18` | 相同 | `BaseCharacter/Animations/dt@idle02.fbx` |
| `base/dt@run01.fbx` | 673312 | `2af94962d4b0438908c7add682e82c0f1bcedebc97b97057ec0dc9ce15f53c4b` | 相同 | `BaseCharacter/Animations/dt@run01.fbx` |
| `base/dt@walk01.fbx` | 847552 | `eee83b1523b16cdeb6932b89e067034fce7980aa89b9efc78e264cbfe4f6007c` | 相同 | `BaseCharacter/Animations/dt@walk01.fbx` |
| `body00/SK_DtBase.fbx` | 1012256 | `86ec0836cfb0d62b946c7bdf505c596362cb3e8b497b51746f3aec0c7e3def3a` | 相同 | `BaseCharacter/Models/SK_DtBase.fbx` |
| `body00/T_base_boy_body_AO.png` | 413951 | `03da3d31c1320dc95e5f2d9d6c2a7252ac779d188d5c4e1ba1e15dcc329f2520` | 相同 | `BaseCharacter/Texture/T_base_boy_body_AO.png` |
| `body00/T_base_boy_body_D.png` | 524607 | `6310690c90ad8970055d093be8ba1a47418d5ad9ae90f483d3717c885aae0573` | 相同 | `BaseCharacter/Texture/T_base_boy_body_D.png` |
| `cloth0/SK_DtBase.fbx` | 1012256 | `86ec0836cfb0d62b946c7bdf505c596362cb3e8b497b51746f3aec0c7e3def3a` | 相同 | `BaseCharacter/Models/SK_DtBase.fbx` |
| `cloth0/T_base_boy_cloth_AO.png` | 217287 | `2378193698c5d71d21a75edef6360913256d07bc0c9fb1bed11a29faca669c41` | 相同 | `BaseCharacter/Texture/T_base_boy_cloth_AO.png` |
| `cloth0/T_base_boy_cloth_D.png` | 39485 | `6b7167dcd7ff2e99e15999f57678c64e4bfe5a163164b4c2395923fcb7ca7146` | 相同 | `BaseCharacter/Texture/T_base_boy_cloth_D.png` |
| `cloth1/SK_dt_skin01.fbx` | 1522816 | `2ced73fa4cb64e73bc459a6339cb68625a235add2d9f72b612fd1933b8d36f02` | 相同 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `cloth1/T_skin01_cloth_D 1.png` | 49023 | `7a3053200320feefe2927234849a96f50fcea1efe72edbbfbd04e27c7d2a95d3` | 相同 | `AvatarPaks/skin01/skin01/T_skin01_cloth_D 1.png` |
| `cloth11/SK_dt_skin11.fbx` | 1211408 | `fd31c841f1de69cfb252e53d0b312001ae5421499ebf98dbb37f168e5a5ae3cf` | 相同 | `AvatarPaks/skin11/skin11/SK_dt_skin11.fbx` |
| `cloth11/T_skin11_cloth_D.png` | 895096 | `393db58677a96cc0e5708373c2a07b51d80d9522a413af487ca3635a17a48cf5` | 相同 | `AvatarPaks/skin11/skin11/T_skin11_cloth_D.png` |
| `cloth11_npc_mei/SK_dt_skin11.fbx` | 1211408 | `fd31c841f1de69cfb252e53d0b312001ae5421499ebf98dbb37f168e5a5ae3cf` | 相同 | `AvatarPaks/skin11/skin11/SK_dt_skin11.fbx` |
| `cloth11_npc_mei/T_skin11_cloth_D.png` | 466856 | `40c2d69616102b7badabe7c6dc57002bd4ea2ee4b9e45def9f2db703b626d333` | 改过 | `AvatarPaks/skin11/skin11/T_skin11_cloth_D.png` |
| `cloth12_npc_finn/SK_dt_skin12.fbx` | 1233344 | `6aa9e2cb04124703e14a1d339fdb3c511e54cbcd59bae90eecc657a260a684fe` | 相同 | `AvatarPaks/skin12/skin12/SK_dt_skin12.fbx` |
| `cloth12_npc_finn/T_skin12_cloth_D.png` | 303644 | `63710632b6293f644eb7c69450aa58537d04152656e2670930db4fd9b427a15d` | 改过 | `AvatarPaks/skin12/skin12/T_skin12_cloth_D.png` |
| `cloth1_1/SK_dt_skin01.fbx` | 1522816 | `2ced73fa4cb64e73bc459a6339cb68625a235add2d9f72b612fd1933b8d36f02` | 相同 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `cloth1_1/T_skin01_1_cloth_D 1.png` | 259814 | `8a7267c7c70bbb4c20275ffdc22a18e8444f0085f7078bd276edf9af709da211` | 相同 | `AvatarPaks/skin01/skin01_1/T_skin01_1_cloth_D 1.png` |
| `cloth1_1_npc_nadia/SK_dt_skin01.fbx` | 1470576 | `06a741350b9d9e1dc5db22eac902f7f3df0e6dfff4db74d71a7bd8cfe463a81a` | 改过 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `cloth1_1_npc_nadia/T_nadia_apron_cloth01_D.png` | 329527 | `34a5ca1a75264f331b3fff0d6fb4407108016eff3f26b67a8a46a6d1cdc2934f` | 新做 | — |
| `cloth1_1_npc_rafa/SK_dt_skin01.fbx` | 1520692 | `38533ac85525b84daf0945e8f879783f9192295c80755b0ea0b127713e122820` | 改过 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `cloth1_1_npc_rafa/T_rafa_cloth01_D.png` | 260520 | `9967f7926335aaf8b68c6e1ca102fe94d6ef3fa916295918276db714be14aad5` | 新做 | — |
| `cloth1_npc_ivo/SK_dt_skin01.fbx` | 1522816 | `2ced73fa4cb64e73bc459a6339cb68625a235add2d9f72b612fd1933b8d36f02` | 相同 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `cloth1_npc_ivo/T_ivo_cloth_D.png` | 51977 | `c6f8956a38a5d6389c2ca92de8efba91b07b47c281484d4061ae85fa6ef918b4` | 新做 | — |
| `cloth1_npc_lou/SK_dt_skin01.fbx` | 1494128 | `e5e9364529be8560a960b1bf23df649f04f6230e04e5ca853fcb5a73f8b58a9e` | 改过 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `cloth1_npc_lou/T_lou_cloth01_D.png` | 163578 | `e7428e77acb733592bca8db0c242ad72aca345c74a235708c63ce03e24b70e9d` | 新做 | — |
| `cloth28/SK_dt_skin28.fbx` | 1196640 | `43f573a02078c1832055ae421791371a395b72aed3de5fc35ddb8e3fbe863ef2` | 相同 | `AvatarPaks/skin28/skin28/SK_dt_skin28.fbx` |
| `cloth28/T_skin28_cloth_D.png` | 950829 | `c762c38afdd6a7ec8cb7887124065c20515eca3a6395dc1f2f4029242593811c` | 相同 | `AvatarPaks/skin28/skin28/T_skin28_cloth_D.png` |
| `cloth36_npc_gabriel/SK_dt_skin36.fbx` | 1232476 | `145d75b1afcf21b81ce0cc941f2076155786fc7f746d3a12c3a6128bdc7f07e0` | 改过 | `AvatarPaks/skin36/skin36/SK_dt_skin36.fbx` |
| `cloth36_npc_gabriel/T_gabriel_cloth_D.png` | 201006 | `a06ee4ed569813b471091c9a6b4280dbc678337c940079b650eaa11e30ea2716` | 新做 | — |
| `cloth36_npc_sigrid/SK_dt_skin36.fbx` | 1232928 | `a6eb2b2b8ff143be3ca1d189da16312388d7a9b25d4fb8ae944c40c35fbc9901` | 相同 | `AvatarPaks/skin36/skin36/SK_dt_skin36.fbx` |
| `cloth36_npc_sigrid/T_skin36_cloth_D.png` | 398671 | `faf04375b0161c33eb3440af3164795429099c5473cd2702c69725505d3cc8e1` | 改过 | `AvatarPaks/skin36/skin36/T_skin36_cloth_D.png` |
| `cloth42/SK_dt_skin42.fbx` | 1031296 | `efd4cec62c4012b770d0d6013a390707d836a866cdffc3b01ca3ccaabff575db` | 相同 | `AvatarPaks/skin42/skin42/SK_dt_skin42.fbx` |
| `cloth42/T_skin42_cloth_D.png` | 688243 | `bf33b9ad32118ed182c260c37357c6aea8af6adffdd505cdb76e956e4641c866` | 相同 | `AvatarPaks/skin42/skin42/T_skin42_cloth_D.png` |
| `eyes00/SK_DtBase.fbx` | 1012256 | `86ec0836cfb0d62b946c7bdf505c596362cb3e8b497b51746f3aec0c7e3def3a` | 相同 | `BaseCharacter/Models/SK_DtBase.fbx` |
| `glass0/SM_glass1.fbx` | 57696 | `a74ddaa0a5383b4230d4199b2fdf8fae9f8561c65ef19c77c356d03f201352d2` | 相同 | `BaseCharacter/Models/SM_glass1.fbx` |
| `glass0/T_base_boy_glass_D.png` | 228 | `c85af99a990dbfab23d7df6067fd317b37db96c688ba83c4972018ac03915fe5` | 相同 | `BaseCharacter/Texture/T_base_boy_glass_D.png` |
| `glass1/SK_dt_skin01.fbx` | 1522816 | `2ced73fa4cb64e73bc459a6339cb68625a235add2d9f72b612fd1933b8d36f02` | 相同 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `glass1/T_skin01_glasses_D.png` | 228 | `c85af99a990dbfab23d7df6067fd317b37db96c688ba83c4972018ac03915fe5` | 相同 | `AvatarPaks/skin01/skin01/T_skin01_glasses_D.png` |
| `glass3/SM_glass3.fbx` | 48832 | `5976c2791f2768d31ff4f5bcf772a9dbc389b74a9c5165fe4c8156be267f80f2` | 相同 | `AvatarPaks/skin05/skin05/SM_glass3.fbx` |
| `glass3/T_skin05_glass_D 1.png` | 35953 | `d554be859f93f0f9c43022314fd47e9c707f6cfb8a97ac28faa2c5215dc2b3ab` | 相同 | `AvatarPaks/skin05/skin05/T_skin05_glass_D 1.png` |
| `glass5/SM_glass5.fbx` | 36048 | `0039fce74eb3a9f4f46e49f086e2b634cc99a3993dc15afe306bcf1996f0dd14` | 相同 | `AvatarPaks/skin10/skin10/SM_glass5.fbx` |
| `glass5/T_skin10_glass_D.png` | 25051 | `1d9d8925d97335190a20f020ecd750eed298275374f35015c21a9548045754f2` | 相同 | `AvatarPaks/skin10/skin10/T_skin10_glass_D.png` |
| `glass8/SM_glass8.fbx` | 30624 | `a8890387fb4d61bb3c6176bc6bda4f307209632227d39803c2c0b001e0781816` | 相同 | `AvatarPaks/skin16/skin16/SM_glass8.fbx` |
| `glass8/T_skin16_glass_D.png` | 75381 | `c297fc087ffe05b9100afddb17a3d32cb5e791292cd5e36dfa587896777327ff` | 相同 | `AvatarPaks/skin16/skin16/T_skin16_glass_D.png` |
| `hairhat0/SM_hairHat0.fbx` | 80528 | `f0ace8d1c9c7412fcc8d74a10d82a413fce5875c1544bd217954aa60aeefd29d` | 相同 | `BaseCharacter/Models/SM_hairHat0.fbx` |
| `hairhat0/T_base_boy_hairHat_D.png` | 334078 | `83eb3e76199182afacd8aa4a2e0244c1a4ec285fb946c2876b6930ccc03f84c5` | 相同 | `BaseCharacter/Texture/T_base_boy_hairHat_D.png` |
| `hairhat0_npc_gabriel/T_gabriel_hairHat_D.png` | 156577 | `7cc4404bec33a7c8753cad4a3f31dbede30eb049351574d0a4b2ffb8377d672d` | 新做 | — |
| `hairhat0_npc_tomo/SM_hairHat0.fbx` | 80528 | `f0ace8d1c9c7412fcc8d74a10d82a413fce5875c1544bd217954aa60aeefd29d` | 相同 | `BaseCharacter/Models/SM_hairHat0.fbx` |
| `hairhat0_npc_tomo/T_tomo_hairHat_D.png` | 368796 | `4bd8dff9f9a171a73c61735e399bda4e73fdc2474841b50f7e2ed183e17341f3` | 新做 | — |
| `hairhat12_npc_mei/SM_hairHat12.fbx` | 115056 | `4ecdbc50ed36e2495064dd622b316125d60cb91d1bd2c14f1565c5b66ceb89d6` | 相同 | `AvatarPaks/skin11/skin11/SM_hairHat12.fbx` |
| `hairhat12_npc_mei/T_skin11_hairHat_2_D.png` | 570071 | `a5bf6d94e4d1a3e4b5ea03e6703fe4520357caff9480b304bdfce701ff46e00a` | 新做 | — |
| `hairhat20/SM_hairHat20.fbx` | 44752 | `6ed2af10e30983461fba3dace2c3a4fde7aa04ab341a858d40fae92c0611d133` | 相同 | `AvatarPaks/hairHat/hairHat20/SM_hairHat20.fbx` |
| `hairhat20/T_hairHat20_D.png` | 67439 | `e9adacffb30e8784db3657900ac18ecd82cb70b8fa9cdb2c54c751974fe7a00a` | 相同 | `AvatarPaks/hairHat/hairHat20/T_hairHat20_D.png` |
| `hairhat36_npc_pip/SM_hairHat36.fbx` | 56732 | `4d9f753eefbd69c80060b0b2d4fd352d9e7dccfd8d4308afc20f315e069fce4a` | 改过 | `AvatarPaks/skin28/skin28/SM_hairHat36.fbx` |
| `hairhat36_npc_pip/T_skin28_hairHat_D.png` | 800761 | `6a64d96ea08f227ba2d66b89ff23427928dc92c5e9eccc7ee580701b919d99aa` | 改过 | `AvatarPaks/skin28/skin28/T_skin28_hairHat_D.png` |
| `hairhat36_npc_rafa/SM_hairHat36.fbx` | 56732 | `4d9f753eefbd69c80060b0b2d4fd352d9e7dccfd8d4308afc20f315e069fce4a` | 改过 | `AvatarPaks/skin28/skin28/SM_hairHat36.fbx` |
| `hairhat36_npc_rafa/T_rafa_hairHat36_D.png` | 789457 | `78e7feea9b1c42970d341924a352f61e74cfbfdf88d40e9f3735dad4d1abcbe5` | 新做 | — |
| `hairhat36_npc_sigrid/SM_hairHat36.fbx` | 71120 | `c224b4dc56b8522ebc5d26e149d96ee0e12ccf17213b9466dc6f4a11c6c9a4c8` | 相同 | `AvatarPaks/skin28/skin28/SM_hairHat36.fbx` |
| `hairhat36_npc_sigrid/T_skin28_hairHat_D.png` | 848413 | `9f22937de046fb7006b071ed172e9bde5a55c1b8405a86f5203cbe687f7190eb` | 改过 | `AvatarPaks/skin28/skin28/T_skin28_hairHat_D.png` |
| `hairhat41/SM_hairHat41.fbx` | 81520 | `ad74fdd4bdf1482853bc4349434ff86d1a765f57024d918d5531f86f5e7dfb3d` | 相同 | `AvatarPaks/skin33/skin33/SM_hairHat41.fbx` |
| `hairhat41/T_skin33_hairHat_D.png` | 479163 | `b5233412e931634e453151595d1f04be0ab204f4d064f0cbe7c4f28dde42e7d5` | 相同 | `AvatarPaks/skin33/skin33/T_skin33_hairHat_D.png` |
| `hairhat41_npc_auburn/SM_hairHat41.fbx` | 81520 | `ad74fdd4bdf1482853bc4349434ff86d1a765f57024d918d5531f86f5e7dfb3d` | 相同 | `AvatarPaks/skin33/skin33/SM_hairHat41.fbx` |
| `hairhat41_npc_auburn/T_auburn_hairHat41_D.png` | 427761 | `04878e601e5e7bacf62570f871235846fbcbdadc88943253010f5533312b3929` | 新做 | — |
| `hairhat41_npc_nadia_baker/SM_hairHat41.fbx` | 58956 | `48794143777e278174b09e056d92f22873b167c23320bf7ecf0d4eaba0fab580` | 改过 | `AvatarPaks/skin33/skin33/SM_hairHat41.fbx` |
| `hairhat41_npc_nadia_baker/T_nadia_baker_hairHat41_D.png` | 424307 | `1e39844d0751d6b981cf7156887ca63d8b792f1155845285051520339e25782c` | 新做 | — |
| `hairhat43/SM_hairHat43.fbx` | 55952 | `0dea6d028d61b45bfb8332ce835c9ce730b53f2d1ecc0458b4005e6442748e7a` | 相同 | `AvatarPaks/skin35/skin35/SM_hairHat43.fbx` |
| `hairhat43/T_skin35_hairHat_D.png` | 282417 | `dfc9c323c68e0454875e0ca581dccd2de18df9628aaaa236b7715db6ea596733` | 相同 | `AvatarPaks/skin35/skin35/T_skin35_hairHat_D.png` |
| `hairhat43_npc_black/SM_hairHat43.fbx` | 55952 | `0dea6d028d61b45bfb8332ce835c9ce730b53f2d1ecc0458b4005e6442748e7a` | 相同 | `AvatarPaks/skin35/skin35/SM_hairHat43.fbx` |
| `hairhat43_npc_black/T_black_hairHat43_D.png` | 285214 | `139d8089f30bc6ac1ec5f3bd03d4faee693aabee29528cbdfbb2e2b50dc6841b` | 新做 | — |
| `hairhat51/SM_hairHat51.fbx` | 60912 | `8119356d6c891b6ab295051ed7f9f9a62d380103da0020459d3a57b9352afb64` | 相同 | `AvatarPaks/skin40/skin40/SM_hairHat51.fbx` |
| `hairhat51/T_skin40_hairHat_D.png` | 1999489 | `cf2acf9b46c7b3a74945ec0d9d556bd37c5672f0538c757d0d553cfc89acb39d` | 相同 | `AvatarPaks/skin40/skin40/T_skin40_hairHat_D.png` |
| `hairhat51_npc_lena/SM_hairHat51.fbx` | 60912 | `8119356d6c891b6ab295051ed7f9f9a62d380103da0020459d3a57b9352afb64` | 相同 | `AvatarPaks/skin40/skin40/SM_hairHat51.fbx` |
| `hairhat51_npc_lena/T_lena_hairHat51_D.png` | 2055555 | `6604d2b9b9c301397d9c43f6b27d72cc3f4a2b25fb6cc93362ec4024d3096fc4` | 新做 | — |
| `hairhat70/SM_hairHat70.fbx` | 45888 | `7d77d5d0841dce8c71435d67b247bd84d856441e45252dbaf6e4b265e862af48` | 相同 | `AvatarPaks/skin58/skin58/SM_hairHat70.fbx` |
| `hairhat70/T_skin58_hairHat_D.png` | 114384 | `3fc4e397a3912b96303d4a61da7e9f8abbb7828b6b2ccbbc51bc4d9b50fc5581` | 相同 | `AvatarPaks/skin58/skin58/T_skin58_hairHat_D.png` |
| `hairhat71_npc_kai/SM_hairHat71.fbx` | 36204 | `0440fae01b3b4cbce7b8ca910524a9f7415b3702ac31d2f4c5dffe74a572b938` | 改过 | `AvatarPaks/skin59/skin59/SM_hairHat71.fbx` |
| `hairhat71_npc_kai/T_skin59_hairHat_D.png` | 89005 | `7eac3758772f43114fe5ce7508b714e630ae0e66aa4b29e61ecae07237691866` | 改过 | `AvatarPaks/skin59/skin59/T_skin59_hairHat_D.png` |
| `hairhat80_npc_ama/SM_hairHat80.fbx` | 49328 | `a4ea181a135b502a8ddea40d4244172d198c440b41ac2dad2ca1a31179ab0889` | 相同 | `AvatarPaks/skin68/skin68/SM_hairHat80.fbx` |
| `hairhat80_npc_ama/T_skin68_hairHat_D.png` | 92777 | `ef4152b88737528b6d7bda09a987b306a0eeaaab604cfb0aa9cd5efd9cfb3478` | 改过 | `AvatarPaks/skin68/skin68/T_skin68_hairHat_D.png` |
| `hairhat80_npc_granny_wu/SM_hairHat80.fbx` | 49328 | `a4ea181a135b502a8ddea40d4244172d198c440b41ac2dad2ca1a31179ab0889` | 相同 | `AvatarPaks/skin68/skin68/SM_hairHat80.fbx` |
| `hairhat80_npc_granny_wu/T_granny_wu_hairHat_D.png` | 89976 | `e24deaa57d3a38a78e56b5ca71d2c4045c4162c7b3094a9ed904e02a9e368080` | 新做 | — |
| `hairhat_npc_ivo/SM_hairHat51.fbx` | 57116 | `0d329ca1a7cb4122300e4286ebfe8a226826908e6b806c38dd4f4fc244f00d45` | 改过 | `AvatarPaks/skin40/skin40/SM_hairHat51.fbx` |
| `hairhat_npc_ivo/T_ivo_hairHat_D.png` | 276252 | `f0624664f9986206f99b397bbaf90408db0ac08db285dd00304545ede9fa2d00` | 新做 | — |
| `mask16_npc_ivo/SM_mask16.fbx` | 34780 | `4c476d2733d348441983c44cefcd3477472d4f42dd4e4c9446f996be3da200d7` | 改过 | `AvatarPaks/skin34/skin34/SM_mask16.fbx` |
| `mask16_npc_ivo/T_ivo_mask_D.png` | 108604 | `b66832fb453e6b55c6a5c1120c12eec377665b52463f70f8c774fa542118f7b6` | 新做 | — |
| `mask16_npc_kai/SM_mask16.fbx` | 34064 | `9962cdb14c2ae5b2cbc3ca9fe3f1f69d7667c7352dadb1520a6dbe27e13cda5c` | 相同 | `AvatarPaks/skin34/skin34/SM_mask16.fbx` |
| `mask16_npc_kai/T_skin34_mask_2_D.png` | 133983 | `c15135082556e53780de81645a4d4c18653a313f89b0723dfd1b405fbd13f7e2` | 改过 | `AvatarPaks/skin34/skin34_2/T_skin34_mask_2_D.png` |
| `messengerbag1/SK_dt_skin01.fbx` | 1522816 | `2ced73fa4cb64e73bc459a6339cb68625a235add2d9f72b612fd1933b8d36f02` | 相同 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `messengerbag1/T_skin01_bag_D.png` | 144576 | `88e828c1dd75304ad0c53fb5f999bba4ed10585c9a1ad3fa40d1e1a1215ade88` | 相同 | `AvatarPaks/skin01/skin01/T_skin01_bag_D.png` |
| `messengerbag2/SK_dt_skin06.fbx` | 1428704 | `a841c43b99f2285ca9029bece19bf25366cb5b025ab7c2a5e699d11eee59cff5` | 相同 | `AvatarPaks/skin06/skin06/SK_dt_skin06.fbx` |
| `messengerbag2/T_skin06_messengerBag_D.png` | 123677 | `85787d1103f4f76b167e1e19b3df6d4f963c7a1bcd4f17a92d6e8350f115ab75` | 相同 | `AvatarPaks/skin06/skin06/T_skin06_messengerBag_D.png` |
| `messengerbag3/SK_dt_skin40.fbx` | 1271472 | `ec610151e6e30459523338d72c359245ec0de50c08d779c137479a1c20e3abab` | 相同 | `AvatarPaks/skin40/skin40/SK_dt_skin40.fbx` |
| `messengerbag3/T_skin40_messengerBag_D.png` | 2600807 | `f1a4531b3af5c1083f228902328a282829b58057077f8003d45dedc8f5698ea8` | 相同 | `AvatarPaks/skin40/skin40/T_skin40_messengerBag_D.png` |
| `messengerbag4/SK_dt_skin47.fbx` | 1209216 | `e143bcace037730e34ccc5e4bd9dc6e1a0bd9851db8dec4fba76e8b1eef46c23` | 相同 | `AvatarPaks/skin47/skin47/SK_dt_skin47.fbx` |
| `messengerbag4/T_skin47_messengerBag_D.png` | 89770 | `2a6bdae38551101ced4dac4a247b43cd08f80087bd2e9f87e4b4430e7a59294d` | 相同 | `AvatarPaks/skin47/skin47/T_skin47_messengerBag_D.png` |
| `shoes0/SK_DtBase.fbx` | 1012256 | `86ec0836cfb0d62b946c7bdf505c596362cb3e8b497b51746f3aec0c7e3def3a` | 相同 | `BaseCharacter/Models/SK_DtBase.fbx` |
| `shoes0/T_base_boy_shoes_AO.png` | 68373 | `138816b6b5daf7908a7c0fe7984911f63f8f1e2eea4fa0d5733236d53b8f580d` | 相同 | `BaseCharacter/Texture/T_base_boy_shoes_AO.png` |
| `shoes0/T_base_boy_shoes_D.png` | 63881 | `e6a4ce729f1056a921f6dfb06eb8a88adc5024b8bd19004af02ccbe6c4440a4d` | 相同 | `BaseCharacter/Texture/T_base_boy_shoes_D.png` |
| `shoes1/SK_dt_skin01.fbx` | 1522816 | `2ced73fa4cb64e73bc459a6339cb68625a235add2d9f72b612fd1933b8d36f02` | 相同 | `AvatarPaks/skin01/skin01/SK_dt_skin01.fbx` |
| `shoes1/T_skin01_shoes_D.png` | 88400 | `c8d4bd76d6f75c664511c09cdb4742ea7013c41b7fd447ef71a522997ec18a94` | 相同 | `AvatarPaks/skin01/skin01/T_skin01_shoes_D.png` |
| `shoes2/SK_dt_skin02.fbx` | 1250208 | `211daf8e35ab2def2e2fe4bc39f11cc7b57e04871fb2835337e72a1e1db6dd10` | 相同 | `AvatarPaks/skin02/skin02/SK_dt_skin02.fbx` |
| `shoes2/T_skin02_shoes_D.png` | 268676 | `b1b4cee582a3c0ded258271dd4c3f0f462f2bce361472f00c9b0a8af6082b15e` | 相同 | `AvatarPaks/skin02/skin02/T_skin02_shoes_D.png` |
| `shoes3/SK_dt_skin03.fbx` | 1127424 | `fc8ea72a89c6f0d9b53842c066963af64fd0a3c617c3ed43f5c282ca596c5310` | 相同 | `AvatarPaks/skin03/Skin03/SK_dt_skin03.fbx` |
| `shoes3/T_skin03_shoes_D.png` | 37923 | `06972c7947a70222d74f50eaba22f9a8f571ea636e4ac0e12c5e82c61cf4dc1d` | 相同 | `AvatarPaks/skin03/Skin03/T_skin03_shoes_D.png` |
| `shoes3_npc_gabriel/SK_dt_skin03.fbx` | 1116240 | `42afc8efdd1909af71cbebfc555085b2f87be36a668a01814c18a36681f55164` | 改过 | `AvatarPaks/skin03/Skin03/SK_dt_skin03.fbx` |
| `shoes3_npc_gabriel/T_skin03_shoes_D.png` | 32085 | `7b831c7b61497c4b4439d433e51acba1de370dc3ddfdaf4c8e4c89eb649a4504` | 改过 | `AvatarPaks/skin03/Skin03/T_skin03_shoes_D.png` |
| `shoes4/SK_dt_skin04.fbx` | 1189376 | `a54b7961167a7f601cb23295930e7c602c05ec72286618bd38b594bd16d30a4e` | 相同 | `AvatarPaks/skin04/skin04/SK_dt_skin04.fbx` |
| `shoes4/T_skin04_shoes_D.png` | 139083 | `9270e3bad9df0bf50ea1f3de2e569b6a41c2073b5b3371ccb7fd8cc2f702a77e` | 相同 | `AvatarPaks/skin04/skin04/T_skin04_shoes_D.png` |
| `shoes5/SK_dt_skin05.fbx` | 1260112 | `23c227935c410c56229b040d6559086cc36d34c16d8dabf350a31fea9e2df10a` | 相同 | `AvatarPaks/skin05/skin05/SK_dt_skin05.fbx` |
| `shoes5/T_skin05_shoes_D.png` | 63404 | `bb40b1f4884031f5bd7d6ba8d425b9621bfda6088a0358771dc95b1a3e647980` | 相同 | `AvatarPaks/skin05/skin05/T_skin05_shoes_D.png` |

## 6. 以后新增美术怎么登记

按 Q-687，新增美术照旧进公开仓库，唯一例外见第 7 节。每次新增或替换美术文件（模型、贴图、动作、特效，以及 sensen-unity 迁入的角色部件）都要登记：

1. **和美术文件同一个提交里登记**。在本文件末尾“新增登记”里加一节，标题写卡号，每个文件一行：

   | 文件 | 来源类别 | 作者或供应方 | 原件出处 | 授权依据 | 拍板或批准出处 | SHA-256 |
   |---|---|---|---|---|---|---|

   - **来源类别**只填一种：自制；外包或委托（版权已归我们）；第三方免费（写授权名，例如 CC0、CC BY 4.0）；第三方付费（写商店和素材包名、版本）；平台素材（例如 Mixamo）。
   - **原件出处**：自制的写工程或源文件位置；sensen-unity 迁入的写快照里的原路径；第三方写素材包里的原件名。
   - **授权依据**：写出授权条款名称或链接，以及所有者的原话或拍板编号。
   - **拍板或批准出处**：写所有者拍板编号（例如 SEN-Q-688）或批准记录的位置。自制美术写验收的卡号。
2. **已有的逐件记录照常写**。农场模型在 `assets/farm/art/manifest.json` 写 `source`、`license`；角色部件按批写 `README_<批次>.md`。登记行可以直接引用这些记录，但不能省掉登记行。
3. **说不清来源或授权的，不提交**。在卡上写明缺什么，交 PM，需要时由 PM 问所有者。第三方付费素材在所有者确认买过授权之前不提交。
4. **要署名的，同时写进设置 › Licenses**（和 OpenStreetMap 数据的做法一样），并在登记行里注明。
5. **已登记的文件改了**，在同一提交里更新那一行的 SHA-256，备注写改动的提交和原因。删除或移走已登记的文件时，登记行保留，备注写删除或移走的提交和原因。
6. **审核时对照**：代码审核看到新增或替换的美术文件，要核对本文件里有对应的登记行，哈希一致。

## 7. 唯一例外：skin30 付费特效包的原文件

依据 SEN-Q-684（所有者确认 skin30 那款特效包买过授权，付费素材的原文件不进公开仓库）和 SEN-Q-685（下载包放现有美国下载机）。

| sensen-unity 快照里的原件 | 字节 | SHA-256 | 来源 |
|---|---:|---|---|
| `Assets/_Gensen/Characters/AvatarPaks/skin30/art/cfxr bubble.png` | 77519 | `1cfa56244dc8f1cb23cdeaf994c0787ffeeb34304d1eab1bedf7a8c6b9768ac4` | Unity Asset Store 付费特效包 Cartoon FX Remaster（`cfxr` 前缀，SEN-C-420 第 6 节） |
| `Assets/_Gensen/Characters/AvatarPaks/skin30/art/cfxr stretch trait blur.png` | 8729 | `f2cdd6d20e666598f4253b0cce6fc563be657223e1770eeeadc3dacc89b12258` | 同上 |

规则：

1. 这两个原文件，以及以后从同一个付费特效包取用的其它原文件，都不提交进公开仓库。由它们直接改出来的贴图同样不提交，包括改名、改格式、缩放和 Godot 的 `.import` 设置。
2. 迁移 skin30 时（SEN-C-417 的后续批次），出包机从只读快照读取原文件，在临时目录里导入、导出成资源包。资源包按需下载方案（SEN-C-424、SEN-C-426）放到 `download-us.sensenjoy.cn`，不进仓库，也不进基础包。
3. 公开仓库里只留登记：快照路径、SHA-256、授权依据（本节表格）。出包时先核对原文件的 SHA-256 和本表一致，不一致就不出包。
4. 同在 skin30 的 `art/T_FX_Tile_0032.TGA`，按 Q-684 的选择算“自制或免费素材”，不属于这个例外，迁移时按第 6 节正常登记。以后如果查明它也来自这个付费包，就按本节处理。
5. 截至 `a07ef248e3eb97934f115f4d22308cec854313cb`，仓库里没有这两个文件（`git ls-files` 里没有 `cfxr` 开头的文件）。

## 8. 没覆盖到的

- 批准索引第 276 条同时提到 LMHPOLY 资源包。本卡按文件名和记录搜索，没有在仓库里找到标为 LMHPOLY 的文件，所以没有登记。以后找到了，按第 6 节补登记。
- 其它已有美术（棚圈、作物、小屋、房间、地标岛等）不在本卡范围。SEN-C-419 第 5.1 节第 4 条抽查过，它们是自建模型或来自内部美术流程，但没有逐个核对来源。需要时另开卡逐项补登记。
- Pandazole 的授权依据是所有者的说明。Mixamo 的依据是仓库 README 的摘要。本卡没有看到购买记录，也没有对照两家当前的条款原文。

## 新增登记

### SEN-C-441 · 北滩披萨制作竖屏美术

本节记录 SEN-C-441 的原始制作方式；后续替换的四张背景和火焰图集以表内 SEN-C-484 行及文末记录为准，其余物件沿用原来源。张择端·森用 Blender 分件建模并固定相机渲染；柜台/炉台复用同项目 SEN-C-436 的自制布景（attachment-4180），不使用概念图或界面稿像素。工程、渲染原图、打包方式和导入元数据见 SEN-C-441 attachment-4272 的 `source-map.tsv`（按完整路径逐件可查）。Q-687 允许自制成品入库；本条不替代所有者看图验收或发布授权。

炉口及配料修订源包：attachment-4319（当时 106 件）。

Q-705 去手修订：attachment-4337 含无手源工程、原图和当时全部 104 项 `source-map.tsv`。同机位渲染单独滚刀和无手递盒小图；移除烤炉手套、原握刀图和托盒手臂的资源及引用。两张共用图集保留其余区域位置，未改的成品沿用原附件及哈希。

| 文件 | 来源类别 | 作者或供应方 | 原件出处 | 授权依据 | 拍板或批准出处 | SHA-256 |
|---|---|---|---|---|---|---|
| `assets/pizzeria/service/effects/cheese_sprinkle.tscn` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `89268c32c115ab26c81c13bec1098c34c48219dc6e4a76597d5b139bf84d077e` |
| `assets/pizzeria/service/effects/curd_bubble.gdshader` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `3410cd05c0f967c8f38118ef0e11496484d7136c3e45c2f0beed45a1eed734e4` |
| `assets/pizzeria/service/effects/curd_bubble.tscn` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `0f16e4c7a03bddf9b93ffe01f00c8da9617c72db9989741d15e0d85c561950e3` |
| `assets/pizzeria/service/effects/fold_frames.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `f0121a5641ace9df3c56e3fd1589d85feae9e8a3aac5e1a90e10ef03b78d86ed` |
| `assets/pizzeria/service/effects/hearth_frames.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `8dd5635dfd282740c28eae0aeb7008f6f398a957dddbbd9a3bd8774fc23d7918` |
| `assets/pizzeria/service/effects/oven_air.gdshader` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `893b817bd2d7268f720e6f0194d3d4e6d5710adcb98e614ef38c768244a55aba` |
| `assets/pizzeria/service/effects/oven_air.tscn` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `6a20b2b5e7c0887193e1d4e311877b8c79299735e6834c0695f8cad5e8efe16f` |
| `assets/pizzeria/service/pieces/bell.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `d41c440da8ae2a4d97f0c9c62c932e0f31ba25e7edb91bc05ce6809ee61e8296` |
| `assets/pizzeria/service/pieces/box_base.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `48a3eff7d75da863eee61aeda3da3f1c437dd639b45c95ffb8d8098b8ef004f0` |
| `assets/pizzeria/service/pieces/box_fold_1.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `ef24e7f8e71ddf938068726dafded07c8a87c686f17569b727787318f34462a5` |
| `assets/pizzeria/service/pieces/box_fold_2.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `f3d5824c99ba5eb3f9802ebb99bb52dfda4b8676078140914646ad43239c60e5` |
| `assets/pizzeria/service/pieces/box_fold_3.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `01c58d831c8ed831645f71f8d77ad81522dfb8cb75823e1d14f3d97efd9c61be` |
| `assets/pizzeria/service/pieces/box_fold_4.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `32e283a73e6622372a913450d3c59dceb654f198353c3fb0a46a6dc060edff9e` |
| `assets/pizzeria/service/pieces/box_fold_5.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `2f5386a02846aadf7eb526c3ee1a79274daef9e9dac0e48d2dacb3b0c072b37d` |
| `assets/pizzeria/service/pieces/box_lid_closed.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `7f9861bd8db55d0fd49ba6969c8a5ac387bb57ee9f48136c58c8217b4efff005` |
| `assets/pizzeria/service/pieces/box_lid_open.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `b6b60e3ecd6e617c461ec554c72a69762b897cf345e4d4983a2ccee6d31268c3` |
| `assets/pizzeria/service/pieces/box_open_button.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `97be53dfa6685c02463f6d1128b8395d36d3972edd5bc0d71e8689cce26b75ef` |
| `assets/pizzeria/service/pieces/cheese_baked.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `be14739dbfa16e133e77cee38e65a356372573b291acd0b2b291f916f2c0e9c3` |
| `assets/pizzeria/service/pieces/cheese_burnt.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `cbf83d235e4a6d0b361900cf21806547baf114b786637f80144a4e0d6653aebc` |
| `assets/pizzeria/service/pieces/cheese_button.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `28e3dbe790fa790c60ff2c91b29989fa5eb5f63945e5e3160c6577442f019245` |
| `assets/pizzeria/service/pieces/cheese_raw.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `88984ed4f57df376e4eb94719b2639e5bf4d4eda7a9ad64b222a9dcdadb5b34c` |
| `assets/pizzeria/service/pieces/corn.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `2359c9b6889254f2a0d6c86682fb6054b9658d733f0cc163c792375649cec6de` |
| `assets/pizzeria/service/pieces/cream_brush.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `e298d02b5391780411f5fc9c95729e4ac695842f4dcb9f057754e76fd77b03df` |
| `assets/pizzeria/service/pieces/cream_layer.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `8cea70aef41d5c780ffad34fe73eb84300b913d16e7ce5394ee96d03be371511` |
| `assets/pizzeria/service/pieces/cream_spoon.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `976d9662997bee7fca1068854092b4dfb8a044906997e9fd46db1c6bd89b89d0` |
| `assets/pizzeria/service/pieces/cutter.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `56a948027ae34c552434c233903290e5ff7c11393d55bbfbc627a5697322200c` |
| `assets/pizzeria/service/pieces/working_cutter.tres` | 自制 | 张择端·森 | attachment-4337 · `source-map.tsv` | Q-687 | SEN-C-441 | `39f6872ddd9be9a1d9542d935795c3a3cfa407dae7a8f9d093fbcb184bb08c06` |
| `assets/pizzeria/service/pieces/dough_baked.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `5f87188c9f1bf04d9d4014a4ddffc1d57b669b9caeadc352787c695ccd422306` |
| `assets/pizzeria/service/pieces/dough_burnt.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `d7e3becb8edd7559495730832d17a04a213dc7a0526ce94e1ce9bc2b6575ed99` |
| `assets/pizzeria/service/pieces/dough_raw.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `d6147c3268ae1adca2cb02efaaa88df685c881d8e041cab432c6423dee1003fb` |
| `assets/pizzeria/service/pieces/ember_0.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `24a9df2891b68244962f02b0b5ae13bad3aab42accc49f4d3d461d82ab8e2e22` |
| `assets/pizzeria/service/pieces/ember_1.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `8ff8ba962238ba4b74351159e621516e06d5ac572a70199764c7ef7713748b42` |
| `assets/pizzeria/service/pieces/ember_2.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `40f095180fef02b158969440ec182ac4f9587b739216ed2631b072cb419e9211` |
| `assets/pizzeria/service/pieces/ember_3.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `28636f63e151c4b54d4747f2353747d47d5b1d98375b21f72ea177a14c88d4a4` |
| `assets/pizzeria/service/pieces/ember_4.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `bfbfd5e424f7bd767126d6041ebca54aa163fa33f52f92c60e5a00837bd0d26b` |
| `assets/pizzeria/service/pieces/ember_5.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `ad776652e6d55458ab83580732507fd72c80093d21179c619719072b3452a2a6` |
| `assets/pizzeria/service/pieces/ember_6.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `64a09042dab9786648a8ba18db72fb120afb785dbcf078139cdcf57a2c76b497` |
| `assets/pizzeria/service/pieces/ember_7.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `e636a19151329c582f5ba18c6379c58c39b510687815cbf8326a90f901c1590a` |
| `assets/pizzeria/service/pieces/fire_button.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `4d05e13089fa5746d68ce78ab74c80ea435d19f3de44216c402bc175d5d900b8` |
| `assets/pizzeria/service/pieces/handoff_box.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `2809ee6b0a19f88bdb134ec9b1d5143b50d46533ecdedeb87fe22c30210f6d4b` |
| `assets/pizzeria/service/pieces/handoff_button.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `7559dc60989d6e3ae9aa6565030fc37a171a0a07a776d875f21afc131fb751c8` |
| `assets/pizzeria/service/pieces/mozzarella.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `cdcb18ef161e787c83229d3f0fb8760c4d3b8189f7c76ad9adec54e3aee63fb7` |
| `assets/pizzeria/service/pieces/mushroom.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `8b2069c4099e8efe8738e946a0780a8643cc57422d1c1f311a8daa7d807c1c9a` |
| `assets/pizzeria/service/pieces/olive.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `dd32e642b209f803de4fa71658c12c4a74217b4400473c8be8ee64c5839d8a18` |
| `assets/pizzeria/service/pieces/onion.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `dbc922738cf39205e657b399cdb22adb5449cffb076bfa403e350aadb2a10ab6` |
| `assets/pizzeria/service/pieces/order_stamp.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `f3fdbfcebb6319ec32b70a054d01668bebc82d19df184130d00ecd0cbc3d9274` |
| `assets/pizzeria/service/pieces/oven_peel.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `bed52f027b1f3036d4dc8798e337e5026e5a1d84b6bf8cf7f5013323b6ebac9a` |
| `assets/pizzeria/service/pieces/peel_button.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `c35d11150732659304c9815c041b8e7ead5955e0be302f3d1a4fd7b48fef18b5` |
| `assets/pizzeria/service/pieces/pepper.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `819e2324b6312cf4fc9d5d03e188fdd7ba866ddb94ae001a9b9f86e7871f0460` |
| `assets/pizzeria/service/pieces/pepperoni.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `a58f77f14ebd59fd5ef54cea65dc3bfc141e3163ce5e70e1d0bb6ac9f1f0d7c7` |
| `assets/pizzeria/service/pieces/pineapple.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `b163dde2d3d408b6fb7519ca5d8523554dcedd0a8cd55fbdafe8121080d21a1b` |
| `assets/pizzeria/service/pieces/round_board.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `4c1ee571f4def96b2a80b2ba04f32ac5457f07cbbc477ae789ee3ca82c2e7bb2` |
| `assets/pizzeria/service/pieces/sauce_spoon.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `45ff9a8bbc6cb1aede866d802be8f5602ffd751d4c5af8bf7420d9c372afae4b` |
| `assets/pizzeria/service/pieces/tomato_brush.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `bff9004d61f30e10473e2cd0fd61c1ba9f3875d773cd4645e4bf0d6df0bb62cc` |
| `assets/pizzeria/service/pieces/tomato_layer.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `7e77fbac2fc841854cd9304756a4ff4bea1428043934ee481dfb61257d1b9551` |
| `assets/pizzeria/service/pieces/tomato_slice.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `5d0cbb3f463c2c829546bbd05298ac7c81af65093054e8cfac3859750c213442` |
| `assets/pizzeria/service/pieces/tray.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `2322a782956978652dbdcdc0321203f676a246b983bd51f675fedc89862f9e68` |
| `assets/pizzeria/service/pieces/wax.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `1a8b9662c7ae1eaa759156d6bc504a4c056fd0af749d8608f0dcc3ec68c2302a` |
| `assets/pizzeria/service/pieces/wax_stamp.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `05d6c3623d461099d74024c8b9c76a747d8b2db5d9676dc71b5932a16b81fbe1` |
| `assets/pizzeria/service/pieces/well_corn.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `594a5b0d4fa5a91607dfecac52555356ac2f02268387c788e7602abe1fd3bdbb` |
| `assets/pizzeria/service/pieces/well_cream.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `57d306a50e11f57cfcc3713f3ecf51a3e55dcd88ed66b1cdf9390d57913ddaa2` |
| `assets/pizzeria/service/pieces/well_mozzarella.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `264d2c8ec779ee103d00b9e660039eb8aaa8f5a8a200c68e378b070074cae9e8` |
| `assets/pizzeria/service/pieces/well_mushroom.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `a983ec0e1afad49381e757ecd725be9d77d8b927e600fba069b66a81f3068956` |
| `assets/pizzeria/service/pieces/well_olive.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `806f410d16fb8797698433368fee7d832af65bec2ccf98d009d2f5321b6cdc14` |
| `assets/pizzeria/service/pieces/well_onion.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `633ee04b70f003bae5f916b76a611b713e603c0be02b427b3c60fc0399a79371` |
| `assets/pizzeria/service/pieces/well_pepper.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `62f53a862708192c65fe9eb1000a219f9bb285cc2362c94961a0c93138ce11b0` |
| `assets/pizzeria/service/pieces/well_pepperoni.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `0e81427ecef11bb3b4a96661a5a4e5f6b2992cb8c754925189c0ceaec866448d` |
| `assets/pizzeria/service/pieces/well_pineapple.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `a87ef4822cffef88593c5c024737f7770872f54816c0fe6fae4f000f946d7dbb` |
| `assets/pizzeria/service/pieces/well_tomato.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `fb578a1176e6a5135d62a5e490a6e111c1e811e36afdb1136367e623b75d0382` |
| `assets/pizzeria/service/pieces/well_tomato_slice.tres` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `a30e19c9f7e64fd00ed73a793b2cf765c727f4bb1f7e94d77e91a8bc9bb4af8c` |
| `assets/pizzeria/service/stations/bake.tscn` | 自制 | 张择端·森 | attachment-4337 · `source-map.tsv` | Q-687 | SEN-C-441 | `c0916ec553758571672630be3d57934d015c4f49d06131594055a5101b6bf987` |
| `assets/pizzeria/service/stations/counter.tscn` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `ae9810dbf0c5d00213d19a9a473af109bd5179b11cff6e8ac140105c30c8d890` |
| `assets/pizzeria/service/stations/cut.tscn` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `5aec3650faad1d24227face785fa34d5e531946a1f5573b1a05d8819c8280077` |
| `assets/pizzeria/service/stations/handoff.tscn` | 自制 | 张择端·森 | attachment-4337 · `source-map.tsv` | Q-687 | SEN-C-441 | `b12b511bb4ba79b027cc449a208b3ff3721e0497371fc09399809c381d09252e` |
| `assets/pizzeria/service/stations/pack.tscn` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `32e7a944e5d4feca561948542fb2c5bf8bc7de3c64096c6f3c8740cf53ced991` |
| `assets/pizzeria/service/stations/prep.tscn` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `3b41348e49589429260e4fb7d55582dd4741de13046fb84fdf0103963bff8c82` |
| `assets/pizzeria/service/textures/bases_1.webp` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `9d31ec6f06ac18ab34c8a8a4f91af4cd716c7a5cf2d2b23c6716ad73e2d2e037` |
| `assets/pizzeria/service/textures/counterware_1.webp` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `a583a4c2686cc48f97385e7147ef0bb9678f6244dbba9df787378eccb515037d` |
| `assets/pizzeria/service/textures/counterware_2.webp` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `68787c17c1f1448eba7bfbc9fa732839c6fb140a236eadef13761b2de361056a` |
| `assets/pizzeria/service/textures/counterware_3.webp` | 自制 | 张择端·森 | attachment-4337 · `source-map.tsv` | Q-687 | SEN-C-441 | `d9479d09a1b523c6a47f2c3a472a81f3a866d050fcaf37c6fa34e12bf027da7d` |
| `assets/pizzeria/service/textures/curd_flake.png` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `a160c34d5bb39cf07b3d59b0b8a045100f28223aa72c9b68dcef2c9b3abb86a4` |
| `assets/pizzeria/service/textures/embers_1.webp` | 自制 | 张择端·森 | attachment-4856（透明火焰源包，沿用 C-441 attachment-4337 中的火焰网格） | Q-687 | SEN-C-484#97 | `679dc40cfa534c149f039ad30cf029392f10e56e06c1556ceb1b145ebd0a2dac` |
| `assets/pizzeria/service/textures/food_1.webp` | 自制 | 张择端·森 | attachment-4319 · `source-map.tsv` | Q-687 | SEN-C-441 | `e9b22f004b56262af85e9eb0b3e5af5f9f527318aeb9be23356ffaf1bec8fbd4` |
| `assets/pizzeria/service/textures/food_2.webp` | 自制 | 张择端·森 | attachment-4272 · `source-map.tsv` | Q-687 | SEN-C-441 | `e9bb93ac7c300badc015f84815975a85945661f1ad5e2a88a049ac1ac9f7ed0a` |
| `assets/pizzeria/service/textures/hearth.webp` | 自制 | 张良（项目生图） | attachment-4824（原图兼导入源） | Q-687 | SEN-C-484（需求 SEN-C-473#6） | `f2a3a27d191b389e1254072a0443cb71b879ddfa8a7570a30782bce3e279610b` |
| `assets/pizzeria/service/textures/mise_1.webp` | 自制 | 张择端·森 | attachment-4337 · `source-map.tsv` | Q-687 | SEN-C-441 | `fe5ecdb5619c150b11d83ac2ab754efd0553d3c6bdf3d5f04cf80c2916bef6b6` |
| `assets/pizzeria/service/textures/service_front.webp` | 自制 | 张良（项目生图） | attachment-4799（原图）→ attachment-4831（导入源） | Q-687 | SEN-C-484（需求 SEN-C-473#6） | `cc7f9c4f08b6cc95aa71b2a67c5f2b767ea88d110ce0e9f6a247a8f312b90035` |
| `assets/pizzeria/service/textures/service_rear.webp` | 自制 | 张良（项目生图） | attachment-4788（原图）→ attachment-4830（导入源） | Q-687 | SEN-C-484（需求 SEN-C-473#6） | `21b8bcca6aa47b7f2b1319ff535b97f2f3c757d71af796a787b414118af81678` |
| `assets/pizzeria/service/textures/worktop.webp` | 自制 | 张良（项目生图） | attachment-4809（原图兼导入源） | Q-687 | SEN-C-484（需求 SEN-C-473#6） | `90bd3066fd71a7a7e05f7f0727dd32b7891ec8cb6852adfc588e286d2507c243` |

### SEN-C-445 · 北滩披萨辣椒与香草

张择端·森用 Blender 分件建模、按 SEN-C-441 的固定机位预渲染。可编辑源件和逐件映射见本卡 attachment-4406 的 `source-map.tsv`。

| 文件 | 来源类别 | 作者或供应方 | 原件出处 | 授权依据 | 拍板或批准出处 | SHA-256 |
|---|---|---|---|---|---|---|
| `assets/pizzeria/service/pieces/chili.tres` | 自制 | 张择端·森 | attachment-4406 · `source-map.tsv` | Q-687 | SEN-C-445 | `450e2e1f2dc75795e438f8a959c6155007a62f40558e1feeda5b4722ad743283` |
| `assets/pizzeria/service/pieces/herbs.tres` | 自制 | 张择端·森 | attachment-4406 · `source-map.tsv` | Q-687 | SEN-C-445 | `b7ad8bf53b3ccbd6af28d75811b92975bff0f3a73ac335579ef3b57ed7758f6f` |
| `assets/pizzeria/service/pieces/well_chili.tres` | 自制 | 张择端·森 | attachment-4406 · `source-map.tsv` | Q-687 | SEN-C-445 | `98e072f4adff09ff3e99a1ccabec8cde5f0349fcc88231dc57256a59ee0119a6` |
| `assets/pizzeria/service/pieces/well_herbs.tres` | 自制 | 张择端·森 | attachment-4406 · `source-map.tsv` | Q-687 | SEN-C-445 | `54a900f966443070faf041b2a34d103aec49577005a5c97edad2f985a6269733` |
| `assets/pizzeria/service/textures/seasonings.webp` | 自制 | 张择端·森 | attachment-4406 · `source-map.tsv` | Q-687 | SEN-C-445 | `499b2f919def494e74b214d4b8263bcbebed6e2e2ed7ac10399756ee263b3b73` |
| `assets/pizzeria/service/textures/seasonings.webp.import` | 自制 | 张择端·森 | attachment-4406 · `source-map.tsv` | Q-687 | SEN-C-445 | `8bfea38819481ffe3bcb99235cbc5652dfe66c0104837aeb87d66cf4233203fc` |

### SEN-C-484 · 披萨制作页四张背景（生图）

**替换备注：** 所有者在 SEN-C-473#6 指出旧背景像粗糙的美术截图，要求按原设计风格重新生图。提交 `1c085b494e4895bc85810f41bbbfe57583c4102f` 只替换上表四个同名 WebP，未替换物件图集或炉火动画。按 SEN-Q-687 登记项目自制成品入库；该决定不代替所有者看图验收或发布授权。

**实际生成：** 张良使用 `sensenjoy-imagegen` 的 `/images/edits`，模型 `gpt-image-2`，`quality=high`、`background=opaque`，请求尺寸 960×2080。每次输入两张项目参考：attachment-4278 中对应的无文字工位裁图（构图），以及 attachment-4182 的披萨店房间（风格）。按 SEN-C-484#61 采用同一套四张；下表记录实际提示词原文和每次调用的参数、哈希，不是初拟提示词。

| 成品 | 提示词要点 | 生成原图 | 提示词原文 | 参数与哈希（provenance.json） |
|---|---|---|---|---|
| `service_rear.webp` | 正面柜台后墙：左木架、中间青绿门、右侧砖炉；不画前景柜台 | attachment-4788 | attachment-4789 | attachment-4790 |
| `service_front.webp` | 同机位空木柜台；台沿水平且上方可抠除，不画铃或纸盒 | attachment-4799 | attachment-4800 | attachment-4801 |
| `worktop.webp` | 垂直俯视空拼板；上沿窄瓷砖，料格带与中央砧板位留空 | attachment-4809 | attachment-4810 | attachment-4811 |
| `hearth.webp` | 红砖拱炉；炉膛只留琥珀色余烬辉光，不画火舌（第二版） | attachment-4824 | attachment-4825 | attachment-4826 |

**整备与导入：** 顾恺之·森在 D-1280 / attachment-4837 登记四张 852×1846 PNG：后景缩放为 attachment-4830；前景抠除台沿以上的背景，保留 alpha，为 attachment-4831；台面及第二版炉膛直接沿用原图。张择端·森将各导入源等比缩至 468×1014，不再裁切：

```sh
cwebp -m 6 -sharp_yuv -q 85 -resize 468 1014 "$input_png" -o "$output_webp"
```

**火焰图集替换（SEN-C-484#97）：** 原八帧是旧炉景的矩形裁片，会把旧砖拱和炉底盖在新背景上。本次提交 `Isolate the eight hearth flame poses on transparent film` 从 SEN-C-441 的可编辑场景单独渲染火舌和焰心，复用原相机、材质与八个形变相位；不是重新生图。每帧保留原 248×185 裁区，按原位置打包为 1024×968 的无损 RGBA WebP。原有帧顺序、5.33 帧/秒循环、Fire 节点和取帧资源均不变。源工程、渲染脚本、八张透明原图及打包脚本见 attachment-4856（SHA-256 `40954b7a9bda617fc73c7e5aebadc62fd3353f12bc455fb4257e8d054842e949`）。

### SEN-C-485 · 柜台顾客快步进场、收步与转身离场

| 文件 | 来源类别 | 作者或供应方 | 原件出处 | 授权依据 | 拍板或批准出处 | SHA-256 |
|---|---|---|---|---|---|---|
| `assets/pizzeria/service/animation/guest_crossing.res` | 自制 | 张择端·森 | attachment-4927 · `bake_guest.gd`（沿用 attachment-4913 的脚步、转向和待机姿态，仅调整入场与离场时码；复用项目骨架，不含第三方动作） | SEN-Q-687 | SEN-Q-779 / SEN-C-485#304、#311：恢复第一版步速，保留 SEN-Q-777 的走路姿态；非本版成片验收 | `93b19c6dd6413c912e08a985645e82775408aa7ec2ef16ff5744a10fb7d8d949` |

### SEN-C-808 · 北滩披萨店第二批食材和店面奖励

张择端·森自制。料盒和勺子复用第一批的 `assets/pizzeria/service/textures/mise_1.webp`（SEN-C-441）。店面图标由同批模型渲染。原件和逐件映射见 SEN-C-808 附件 attachment-9301。SEN-Q-1233 第 ⑥ 条要求的看图确认由该卡合并前核对。

| 文件 | 来源类别 | 作者或供应方 | 原件出处 | 授权依据 | 拍板或批准出处 | SHA-256 |
|---|---|---|---|---|---|---|
| `assets/pizzeria/service/pieces/arugula.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `ccc7329ab020130edb55323657ac8a0c4b9ea5b10d3caccbc42bf6e2d4b7e368` |
| `assets/pizzeria/service/pieces/bacon.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `fc821499098ab39f80e766be7d0185e3ef974ae31ddb701bd29511fbbd644936` |
| `assets/pizzeria/service/pieces/balsamic.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `a65683e8f1d89805d6c8130d7afe54c814b57cf0281b1e6595c5d4c1daac05eb` |
| `assets/pizzeria/service/pieces/basil.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `638d468af2cb1a068fd9fac253ad451ac4b1284cdb4c19e32ef43a5f85de27f6` |
| `assets/pizzeria/service/pieces/burrata.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `be0bd6e2c9ad26a21ee8b6ed445bd7672128fffb090ada59c76ed15254d3bc51` |
| `assets/pizzeria/service/pieces/cheese_crust.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `c00ea1aadbc149eef562c3270271876d3f0f70d368f13fed2dfde099b8f1da59` |
| `assets/pizzeria/service/pieces/look_critic_award.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `869a5366c577d50a740c53156359ef20699558fd1fda2d80ca732802fbeefa2e` |
| `assets/pizzeria/service/pieces/look_menu_board.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `7931a4431c4ba2a1ed2ba7c0da37aaa281750b30f7abda30370e6577b1915ba9` |
| `assets/pizzeria/service/pieces/look_neon_sign.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `7649c53dd1626fb36867d2d89c5274f93d05b4482103cb8e9d7be7ecd726f182` |
| `assets/pizzeria/service/pieces/look_patio.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `d5b07d64753b1a5bc08a1f8a5a7c7ece8090a0a6d2103e3270f1bd1e902edd6d` |
| `assets/pizzeria/service/pieces/look_stone_oven.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `9d3d16a058e052a1e99c91ca26b5b4830375a5e0d29c6553b5248b74deb3a3e2` |
| `assets/pizzeria/service/pieces/parmesan.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `813b1636ada47ed47a5a17cc79ed3087323ee8c15dc5b100ff666d735f846485` |
| `assets/pizzeria/service/pieces/pesto.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `52aaa18d9237a3631dc50f6b1bde81b69d162a6193c60dc6f4b55425d6984e15` |
| `assets/pizzeria/service/pieces/pesto_brush.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `336df3aa0458209f4fa5cc84eb4e8021baa6597092545b2b12040e7f6f485666` |
| `assets/pizzeria/service/pieces/pesto_spoon.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `0f6d64589f66d3c7e6a9212ea9b7b18a94fc3d1ff56ada07f97f83bd9b2eaa31` |
| `assets/pizzeria/service/pieces/shrimp.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `72bbd91f8190b8b36b599a24c08ecbe739cc644d90f70d84598448d0b36cb5b2` |
| `assets/pizzeria/service/pieces/truffle.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `b2b451eb022c71b45d8f3058056fe45766bf5be6f781fd03f08921b9cde0048c` |
| `assets/pizzeria/service/pieces/well_arugula.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `087a7723a30db1df909f4ac5bd0df53d287a580b685237bff301d1e97449a401` |
| `assets/pizzeria/service/pieces/well_bacon.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `1f7be338d1ace2935bd6351d0752a77133f4847ac61447537c38b06947efad2c` |
| `assets/pizzeria/service/pieces/well_balsamic.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `ae059abb0e0bb0ad0786e4b22fafde0cf91058db1f88262df68e2ae30737e4c8` |
| `assets/pizzeria/service/pieces/well_basil.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `ee1e6b57328bc32a6e8f9f1aba442d3044115ce05db61b254836c182c60156b2` |
| `assets/pizzeria/service/pieces/well_burrata.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `f978b859c92c857e350f151c479e6c2ddcce30ddc1e4708fccf6ebba06e8a0eb` |
| `assets/pizzeria/service/pieces/well_cheese_crust.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `240f9dfa034f4b37676a63f57a4b960672c5c70b24cd2f89ed41f2b244454a35` |
| `assets/pizzeria/service/pieces/well_parmesan.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `491fe927a804775e912e8f22b78e03efafa3ab8ca9c1557fbdaa6620345d4c72` |
| `assets/pizzeria/service/pieces/well_pesto.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `e93cbbfe871c6f40c06cc07583b0fe3dc3f61ed6c7b5900d11f28d53002367d0` |
| `assets/pizzeria/service/pieces/well_shrimp.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `53d837c21ced440d43c570ad3c622abe255b38acd08a791973b937f0f2889dd6` |
| `assets/pizzeria/service/pieces/well_truffle.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `50240f07ff060c3dacb8bc5ae6df38e50d6e184932b4683874e3b71a08d3cb9a` |
| `assets/pizzeria/service/textures/finishes.webp` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `66f1d53b9349a061851857168366f2a5e6867cc3af84e816d122832ae80374bf` |
| `assets/pizzeria/service/textures/finishes.webp.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `5d26850c500f4b14f05b3225adef587f65be30ce820e74fbaa49344072379157` |
| `assets/pizzeria/service/textures/specials.webp` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `1edf1b5c48bb4ad3ecd2476aa30eef81228ac1d807c9c430dc437733937fed0b` |
| `assets/pizzeria/service/textures/specials.webp.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `9b06c186f73522c0ca0e6bc2a4238cb8b22374c5f972b4ce9c80cd746285e9c9` |
| `assets/pizzeria/service/textures/wells.webp` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `8f5896608eef2f90dc85f000b3057704f5185411e5b3b25dcd27bd5e2ff05aa5` |
| `assets/pizzeria/service/textures/wells.webp.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `933264df40911074674c06fafa0b59a57896e7affbc5dbf9f54fade5d196fb4e` |
| `assets/rooms/north_beach_pizzeria/looks/critic_award.glb` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `9657d0aeaca805b9f0658effef2687c7ce42ee250463f52f69686e3c9ce7cdf1` |
| `assets/rooms/north_beach_pizzeria/looks/critic_award.glb.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `09b943239781bb026b46de5157ad68cc4644f96b6dadbce0d3d50d5bf1f19595` |
| `assets/rooms/north_beach_pizzeria/looks/gelato.tres` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `b381997ea439ccb6840ee27de4abdefb180ef93be503db80d884f85b5e4890f1` |
| `assets/rooms/north_beach_pizzeria/looks/menu_board.glb` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `9a58cc15f7713e27f862cb49670792db1cf830a6e83f743cabafb712c11b2e8b` |
| `assets/rooms/north_beach_pizzeria/looks/menu_board.glb.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `83c7f26247b1f470d5948fad1740d937a696eacb84784dfaba163660523849a6` |
| `assets/rooms/north_beach_pizzeria/looks/neon_sign.glb` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `8cedbbd90e6ad65de4c60905542676f6d5b22bd65c57e622cdec5ef88243bed9` |
| `assets/rooms/north_beach_pizzeria/looks/neon_sign.glb.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `6ea29f517e5f34c44525781f00de94fd5b6cac4c1c224423d3b08eb371e68d3d` |
| `assets/rooms/north_beach_pizzeria/looks/patio.glb` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `83afb2b0a5861b4f966b09e0f70268abe13472f300a30299fb80cca892d587cc` |
| `assets/rooms/north_beach_pizzeria/looks/patio.glb.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `c775da62035df01564c535032eaabd47507fda43a515e3e50eddbc03f11c3bfe` |
| `assets/rooms/north_beach_pizzeria/looks/stone_oven.glb` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `9e28a5d5abdd994cc0573c32718bdb36ebae3304acb0719302145d70bb8b6586` |
| `assets/rooms/north_beach_pizzeria/looks/stone_oven.glb.import` | 自制 | 张择端·森 | attachment-9301 · `source-map.tsv` | SEN-Q-687 | SEN-C-808 | `a291e2042c641bfaac5b121294309010955ea3f418807ec4a8e98371c437e655` |

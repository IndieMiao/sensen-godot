# 3D 美术风格参考（2026-09-23 用户指定）

> **部分作废（2026-12-14，SEN-C-840）**
>
> - **作废**：「美术风格」一节中的材质与光影要求，以及「可复用提示词」里对应的风格描述：哑光黏土或软塑料质感、手绘柔和渐变贴图、轻柔 AO / 缝隙 AO、粉彩色板（奶白 #F7F5EE 等整套色值）、柔和全局光与强补光、短而虚的接触阴影、发光物轻微 bloom、靠倒角高光和 AO 做明暗分离。
> - **照旧**：「视角」一节，归 [LOCK-34](../../governance/locked-components.md) 管；「不用黑色描边」与新约束一致。
> - **改按**：flat toon 卡通平涂——每个表面 2～3 个色阶、完全哑光、硬物棱上明暗一刀切、投影同向且带颜色、蓝绿为底暖土为辅；贴地处用窄暗边，不用大面积 AO。
> - 依据：所有者 SEN-C-764#40（3D 美术统一改为 flat toon 卡通平涂，和现有 3D 美术约束冲突时以这次测试为准）和项目记忆 `art/flat-toon-style`。新风格细则见风格文档 v2（SEN-C-786 attachment-9091）；SEN-C-833 把着色器接进游戏后，以仓库里的正式实现为准。
>
> 下文保留为 2026-09-23 的历史记录。

原图（postimg，国内需代理；本机直连不通，由 Sensenjoy gpt-5.5 视觉模型服务端读取分析）：
1. 地图社交 UI 展板（洛杉矶/圣地亚哥/旧金山手机截图、地标图标表、旧金山湾区主视觉）— https://i.postimg.cc/sxBfgKNH/img-v3-0215p-c0cea5e3-3d90-4648-b58e-653def8e2beg.png
2. 五个地牢/洞穴竞技场房间（石墙、矿车、火把、史莱姆）— https://i.postimg.cc/Z5zYJ8Fy/img-v3-0215p-34852ced-2101-40bf-9552-de3e0ed49c9g.jpg
3. 农场房屋主题/升级阶段横排概念图 — https://i.postimg.cc/Y2gqZDYy/img-v3-0215d-e4901bc9-e426-46c6-98a8-e5d2639cb78g.jpg

## 视角
| 图 | 投影 | 俯角 | 偏航 | 取景 |
|---|---|---|---|---|
| 1 地图 | 正交/近正交 | 地图 45–60°，地标图标 35–45° 等距 | 20–45° 斜向构图 | 竖屏手机全幅，主视觉人物压左下 |
| 2 地牢 | 正交等距 | 35–40° | 35–45° | 单体房间资产、四周留白 |
| 3 农场 | 正交/近正交 | 45–55° | 35–45° 统一 | 竖屏卡片，房子上半、田地下半 |

共同点：几乎无透视畸变，桌面微缩模型（diorama）感。

## 美术风格
- 造型：圆润、厚实、玩具感；倒角大、几何简化；角色 Q 版大头；物件相对地形略放大保证小屏可读；元素间距清晰不拥挤。
- 材质：哑光/半哑光软塑料或黏土质感，低-中细节手绘/渐变贴图，倒角吃高光；水面干净粉蓝半透明；图标像带白边投影的 3D 贴纸。
- 配色（明亮、暖、低饱和粉彩）：奶白 #F7F5EE / 地图米色 #EADFCB #D9CDB8 / 草绿 #A9D982 #7FC66A #DDF4C8 / 水蓝 #9EDBEF #74C7E5 #C8F3FF / 沙土 #DDA36F #E8BE82 / 暖石 #B98565 #C59A76 / 冷石 #8796BF #9B87B5 / 屋顶橙红 #D96E3F #E88A4B / 金色点缀 #FFB13B #FFD36A。
- 光影：柔和全局光、强补光、左上暖主光；短而虚的接触阴影；缝隙 AO；只有发光物有轻微 bloom。
- 描边/后期：不用黑色描边，靠倒角高光、AO、轮廓明暗分离；高亮度、低对比、柔和饱和。

## 可复用提示词（只含视角 + 风格）

**English**
Cute stylized 3D mobile game scene in a soft isometric diorama style. Orthographic or near-orthographic camera, 45-degree top-down elevation, 35–45-degree yaw, low distortion, compact tabletop framing, clear readable silhouettes. Rounded chunky shapes, bevelled edges, toy-like proportions, simplified geometry, soft hand-painted textures. Matte clay/plastic materials with subtle gradients, gentle ambient occlusion, clean color blocking. Bright pastel palette: soft greens, cream beige, sky blue, warm sand, muted stone, orange roof accents, small saturated highlights. Soft daylight from the upper-left with strong fill light, blurred contact shadows, low contrast, slight bloom only on glowing elements. No realism, no gritty texture, no sharp edges, no dramatic shadows, no fisheye distortion, no black outlines; polished casual mobile game readability.

**中文**
可爱风格化的 3D 手游场景，柔和等距微缩模型风格。正交或近正交相机，俯角约 45°，偏航 35–45°，几乎无畸变，桌面模型式取景，轮廓清晰易读。造型圆润厚实、大倒角、玩具比例、几何简化，手绘柔和贴图。哑光黏土/软塑料材质，细腻渐变，轻柔 AO，干净的色块。明亮粉彩配色：柔绿、奶油米色、天蓝、暖沙、低饱和石色、橙色屋顶点缀、少量高饱和亮点。左上方柔和日光、强补光、短而虚的接触阴影、低对比，仅发光物轻微泛光。避免写实、粗糙肌理、锐利边缘、强烈阴影、鱼眼畸变和黑色描边；追求精致的休闲手游可读性。

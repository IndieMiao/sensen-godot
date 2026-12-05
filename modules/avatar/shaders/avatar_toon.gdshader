// 统一 avatar 材质（主着色器 DonutAvatar）：不透明、单面。全部已迁部件都用它。
// 着色逻辑和参数在 avatar_toon.gdshaderinc（SEN-C-454），这里只定正反面和混合方式。
shader_type spatial;
render_mode cull_back, depth_draw_opaque;
#include "res://modules/avatar/shaders/avatar_toon.gdshaderinc"

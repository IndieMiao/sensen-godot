// 第四批各包自带着色器（SEN-C-460）：透明、双面。
// 着色逻辑和参数在 avatar_toon.gdshaderinc 的 AVATAR_FX 一段，这里只定正反面和混合方式。
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque;
#define AVATAR_ALPHA
#define AVATAR_FX
#include "res://modules/avatar/shaders/avatar_toon.gdshaderinc"

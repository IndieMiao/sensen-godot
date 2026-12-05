// DonutAvatar_Alpha_Twoside：透明、双面。
// 着色逻辑和参数在 avatar_toon.gdshaderinc（SEN-C-454），这里只定正反面和混合方式。
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque;
#define AVATAR_ALPHA
#include "res://modules/avatar/shaders/avatar_toon.gdshaderinc"

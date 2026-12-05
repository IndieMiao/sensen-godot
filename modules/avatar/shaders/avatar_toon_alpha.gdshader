// DonutAvatar_Alpha：透明、单面（镜片、薄纱）。和 URP 透明一样不写深度。
// 着色逻辑和参数在 avatar_toon.gdshaderinc（SEN-C-454），这里只定正反面和混合方式。
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque;
#define AVATAR_ALPHA
#include "res://modules/avatar/shaders/avatar_toon.gdshaderinc"

// DonutAvatar_Mask、*Mask*：镂空（底色贴图 A 低于阈值的地方不画）、单面。
// 着色逻辑和参数在 avatar_toon.gdshaderinc（SEN-C-454），这里只定正反面和混合方式。
shader_type spatial;
render_mode cull_back, depth_draw_opaque;
#define AVATAR_CLIP
#include "res://modules/avatar/shaders/avatar_toon.gdshaderinc"

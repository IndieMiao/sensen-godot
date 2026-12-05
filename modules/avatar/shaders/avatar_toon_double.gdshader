// DonutAvatar_TwoSide：不透明、双面（薄布料、披风、帽檐）。
// 着色逻辑和参数在 avatar_toon.gdshaderinc（SEN-C-454），这里只定正反面和混合方式。
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
#include "res://modules/avatar/shaders/avatar_toon.gdshaderinc"

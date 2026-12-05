// 第四批各包自带着色器（顶点飘动、自发光贴图、星星、正反面不同底色等，SEN-C-460）：不透明、单面。
// 着色逻辑和参数在 avatar_toon.gdshaderinc 的 AVATAR_FX 一段，这里只定正反面和混合方式。
shader_type spatial;
render_mode cull_back, depth_draw_opaque;
#define AVATAR_FX
#include "res://modules/avatar/shaders/avatar_toon.gdshaderinc"

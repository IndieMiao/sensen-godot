// 角色挂件粒子特效（SEN-C-460）：半透明、不受光、两面都画、不写深度。逻辑在 avatar_fx_particle.gdshaderinc。
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://modules/avatar/shaders/avatar_fx_particle.gdshaderinc"

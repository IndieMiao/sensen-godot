shader_type spatial;
render_mode cull_back, world_vertex_coords, diffuse_burley, specular_schlick_ggx;
#include "res://modules/render/gles_colour.gdshaderinc"

uniform sampler2D grain : source_color, filter_linear_mipmap, repeat_enable;

// Only the under-water camera folds the foot of each piling to its
// waterline. The visible/shadow passes need no per-fragment discard.
instance uniform float bay_level = -1.45;
void vertex() {
	if (CAMERA_VISIBLE_LAYERS == (1u << 18u)) VERTEX.y = max(VERTEX.y, bay_level);
}

void fragment() {
	ALBEDO = albedo_out(src_linear(texture(grain, UV).rgb) * COLOR.rgb);
	ROUGHNESS = 0.89;
	SPECULAR = 0.27;
}

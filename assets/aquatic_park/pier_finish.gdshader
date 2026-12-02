shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
#include "res://modules/render/gles_colour.gdshaderinc"

uniform sampler2D grain : source_color, filter_linear_mipmap, repeat_enable;

// The mirrored camera is under the bay. Exclude the submerged halves from its
// image; otherwise flat end caps masquerade as a second row of pilings.
instance uniform float bay_level = -1.45;
varying float above_bay;
void vertex() {
	above_bay = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y - bay_level;
}

void fragment() {
	if (CAMERA_VISIBLE_LAYERS == (1u << 18u) && above_bay < 0.0) discard;
	ALBEDO = albedo_out(src_linear(texture(grain, UV).rgb) * COLOR.rgb);
	ROUGHNESS = 0.89;
	SPECULAR = 0.27;
}

shader_type spatial;
render_mode cull_disabled, specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec4 signs = texture(atlas, UV);
	ALPHA = signs.a;
	ALPHA_SCISSOR_THRESHOLD = 0.37;
	sun_paint = signs.rgb;
	shade_paint = signs.rgb * vec3(0.40, 0.45, 0.58);
	roundness = 0.0;
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

// Travel Post. Retain the existing atlas, baked contact and UV layout.
// One level of low-pass filtering takes out the small-scale wood grain.
shader_type spatial;
render_mode specular_disabled, ambient_light_disabled;
#include "res://modules/render/gles_colour.gdshaderinc"
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool leaves = false;

void fragment() {
	vec3 c = src_linear(texture(atlas, UV, 0.8).rgb) * src_linear(tint.rgb);
	sun_paint = c * vec3(1.19, 1.13, 1.05);
	shade_paint = c * vec3(0.47, 0.63, 0.72);
	roundness = leaves ? 1.0 : 0.0;
	if (!leaves) { NORMAL = facet(VERTEX, VIEW); }
	ALBEDO = vec3(1.0);
	SPECULAR = 0.0;
	ROUGHNESS = 1.0;
}

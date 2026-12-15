shader_type spatial;
render_mode cull_back, specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

// Original coat colours, with folded-in lighting and normal maps removed.
// The egg and fleece are dyed with the meshes' linear vertex colours.
uniform int finish : hint_enum("Feather", "Egg", "Cow", "Milk", "Fleece");
uniform sampler2D coat : source_color, filter_linear_mipmap, repeat_disable;
varying float height;

void vertex() {
	height = VERTEX.y;
	if (finish == 2) {
		UV.y = 0.5 + UV.y * 0.5;
	} else if (finish == 3) {
		UV = vec2(0.5078125, 0.37890625) + UV * vec2(0.484375, 0.1171875);
	}
}

void fragment() {
	vec3 day;
	if (finish == 1) {
		day = mix(COLOR.rgb, paint(0xfff5da), 0.75);
	} else {
		day = texture(coat, UV).rgb;
	}
	if (finish == 4) {
		// The wool roll shares its dye with the sheep. Keep the spiral on the cut end.
		day = COLOR.rgb * mix(0.71, 1.0, day.r);
	}
	float contact = 1.0 - smoothstep(0.004, 0.021, height);
	vec3 shade = day * vec3(0.51, 0.62, 0.74) + vec3(0.009, 0.012, 0.018);
	vec3 ink = paint(0x3d3237);
	sun_paint = max(ink, mix(day, shade, contact));
	shade_paint = max(ink, shade * (1.0 - 0.25 * contact));
	roundness = 1.0;
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

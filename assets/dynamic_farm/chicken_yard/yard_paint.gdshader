shader_type spatial;
render_mode cull_disabled, specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

// All three atlases keep their original UV islands. Each pigment is a flat chip.
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform int part : hint_enum("Wood", "Ground", "Shrub", "Bowl", "Barn", "Shed", "Pen", "Trough");
uniform float lip_height = 0.0;
varying float height;

void vertex() {
	height = VERTEX.y;
	// The barn lawn now occupies one chip. Leave the lower half for the herd.
	if (part == 4 && UV.y > 0.5) {
		UV = vec2(0.375, 0.3125);
	}
}

void fragment() {
	vec3 plane = facet(VERTEX, VIEW);
	vec3 day = texture(atlas, UV).rgb;
	float foot = 1.0 - smoothstep(0.014, 0.036, height);
	// Three shelters store the face-normal weight in vertex alpha.
	// Unpainted props default to opaque vertex white.
	float soft = 1.0 - COLOR.a;
	if (part == 1) {
		foot = 0.0;
	} else if (part == 2) {
		float crown = smoothstep(0.06, 0.65, height);
		day *= mix(vec3(0.57, 0.80, 0.93), vec3(1.24, 1.11, 0.91), crown);
		soft = 1.0;
		foot = 0.0;
	} else if (part == 3) {
		soft = 1.0;
		if (UV.x < 0.25 && height > lip_height) { day = paint(0xffdb76); }
	} else if (part == 4) {
		if (day.g > day.r) { foot = 0.0; }
		if (UV.y < 0.125 && day.r > 0.34) { day *= vec3(0.85, 0.83, 0.78); }
	} else if (part == 5) {
		// The same boards make the barn fence and its canopy.
		if (UV.y < 0.125 && height > 1.35) {
			day = paint(0x28837a);
		}
	} else if (part == 6) {
		if (UV.x < 0.5 && UV.y < 0.5) { foot = 0.0; }
		if (UV.x > 0.5 && UV.y < 0.375) {
			day = height > 1.31 ? paint(0xf7a500) : day * vec3(0.75, 0.67, 0.65);
		}
	} else if (part == 7 && height > lip_height) {
		day = paint(0xffdf92);
	}

	vec3 shade = day * vec3(0.34, 0.45, 0.52) + vec3(0.008, 0.008, 0.013);
	if (day.g > day.r && day.g > day.b) {
		shade = day * vec3(0.19, 0.41, 0.75) + vec3(0.004, 0.018, 0.040);
	} else if (day.b > day.r && day.g > day.r) {
		shade = day * vec3(0.36, 0.44, 0.59) + vec3(0.003, 0.011, 0.019);
	} else if (day.r > 0.7 && day.b < 0.15) {
		shade = day * vec3(0.50, 0.40, 0.38) + vec3(0.0, 0.015, 0.023);
	}
	roundness = soft;
	NORMAL = normalize(mix(plane, NORMAL, soft));
	sun_paint = mix(day, shade, foot);
	shade_paint = max(mix(shade, shade * 0.66, foot), paint(0x403239));
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

shader_type spatial;
render_mode cull_disabled, specular_disabled, ambient_light_disabled;
#include "res://modules/render/gles_colour.gdshaderinc"
#include "res://modules/dynamic_farm/daylight.gdshaderinc"
#include "res://assets/dynamic_farm/gathering/woodland.gdshaderinc"

uniform float coverage : hint_range(0, 1) = 1.0;
uniform int fracture_stage : hint_range(0, 2) = 0;
uniform float flash : hint_range(0, 1) = 0.0;
uniform float rock_height = 1.0;
uniform vec4 pigment : source_color = vec4(1.0);
uniform int subject : hint_enum("Herb", "Hardwood", "Pine", "Rock");
uniform float height_m = 1.0;
varying vec3 model;

void vertex() {
	model = VERTEX;
}

void fragment() {
	vec3 plane = facet(VERTEX, VIEW);
	// Retain the animated opaque cutout and the two original crack paths.
	if (coverage < 1.0 && fract(dot(floor(FRAGCOORD.xy), vec2(0.75487766, 0.56984029))) >= coverage) discard;
	vec3 c = COLOR.rgb;
	vec3 day = paint(0xacc93f);
	vec3 shade = paint(0x387745);
	float soft = 1.0;
	if (subject == 3) {
		soft = 0.0;
		day = paint(0xb6a6a3);
		shade = paint(0x64776f);
	} else if (subject != 0) {
		woodland(c, src_linear(pigment.rgb), model.y / height_m, subject == 2, day, shade, soft);
	} else if (c.b > c.g && c.r > c.g) {
		day = paint(0x7a56fe);
		shade = paint(0x6039bc);
	} else if (c.r > c.g && c.b > 0.32) {
		day = paint(0xffebc9);
		shade = paint(0xfb90ba);
	} else if (c.r > 0.58 && c.r > c.g) {
		day = paint(0xffc638);
		shade = paint(0xe67c21);
	} else if (c.r > c.g * 1.32) {
		day = paint(0xba7042);
		shade = paint(0x693925);
	}

	if (fracture_stage > 0) {
		float h = model.y / rock_height;
		float seam = abs(model.x - 0.095 + 0.125*h + 0.25*abs(h-0.57) - 0.28*abs(h-0.82) - 0.24*model.z);
		float secondary = abs(model.z + 0.06 - 0.12*h + 0.30*abs(h-0.38) - 0.19*model.x);
		float width = fracture_stage == 1 ? 0.015 : 0.029;
		float d = fracture_stage == 2 ? min(seam, secondary) : seam;
		float fissure = (1.0 - smoothstep(width * 0.60, width + fwidth(d), d))
			* smoothstep(fracture_stage == 1 ? 0.38 : 0.09, fracture_stage == 1 ? 0.62 : 0.30, h);
		day = mix(day, paint(0x65444a), fissure);
		shade = mix(shade, paint(0x44343d), fissure);
	}
	float foot = 1.0 - smoothstep(0.007, 0.024, model.y);
	NORMAL = normalize(mix(plane, NORMAL, soft));
	sun_paint = mix(mix(day, shade, foot), paint(0xfff2bc), flash);
	shade_paint = mix(shade * (1.0 - foot * 0.25), paint(0xffda87), flash);
	roundness = soft;
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

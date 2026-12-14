shader_type spatial;
render_mode cull_back, specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

varying float elevation;
void vertex() {
	elevation = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	// The pier uses one vertex palette. Reuse it as pigment IDs, without
	// the grain texture, baked-in gradients or a second (mirror) camera.
	vec3 c = COLOR.rgb * 255.0;
	vec3 plane = facet(VERTEX, VIEW);
	roundness = 0.0;
	sun_paint = paint(0xd3ae65);
	shade_paint = paint(0xa07142);
	if (abs(c.r - 173.0) < 1.1 && abs(c.b - 76.0) < 1.1) {
		// Meadow on the arrival bluff, pale limestone treads on top.
		sun_paint = paint(0x85b150);
		shade_paint = paint(0x3b6952);
	} else if (abs(c.r - 166.0) < 1.1 && abs(c.g - 131.0) < 1.1 ||
			   abs(c.r - 179.0) < 1.1 && abs(c.g - 151.0) < 1.1 ||
			   abs(c.r - 159.0) < 1.1 && abs(c.g - 130.0) < 1.1) {
		sun_paint = elevation > -0.04 ? paint(0xf6d490) : paint(0x9c713b);
		shade_paint = paint(0x9e7542);
	} else if (c.g > c.r * 1.14 && c.b > c.g * 0.70) {
		// Deep cypress paint on lamp standards, moorings and bench legs.
		sun_paint = c.g < 38.0 ? paint(0x235c5c) : paint(0x24736d);
		shade_paint = paint(0x263e4a);
	} else if (c.b > c.r * 0.68 && c.g > c.r * 0.89) {
		sun_paint = paint(0xb6a6a3);
		shade_paint = paint(0x687873);
	} else if (c.g >= c.r - 1.0 && c.b < c.g * 0.62) {
		roundness = 1.0;
		sun_paint = paint(0x9dc54e);
		shade_paint = paint(0x347254);
	} else if (c.g < c.r * 0.50 && c.b > c.g * 0.72) {
		roundness = 1.0;
		sun_paint = paint(0xfb90ba);
		shade_paint = paint(0xca5575);
	} else if (c.g < c.r * 0.32) {
		roundness = 1.0;
		sun_paint = paint(0xf65d55);
		shade_paint = paint(0xb63737);
	} else if (c.r > 230.0) {
		sun_paint = paint(0xfff1c2);
		shade_paint = paint(0xf7bf57);
	} else if (c.g < c.r * 0.68) {
		sun_paint = c.r > 150.0 ? paint(0xe99339) : paint(0xb45f32);
		shade_paint = paint(0x773e29);
	} else if (c.r > 208.0) {
		sun_paint = paint(0xf6da91);
		shade_paint = paint(0xbb8f53);
	} else if (elevation < -0.56) {
		sun_paint = paint(0xb67a4a);
		shade_paint = paint(0x76523f);
	} else if (c.r < 132.0) {
		sun_paint = paint(0xbb8c52);
		shade_paint = paint(0x805139);
	} else if (c.r < 184.0) {
		sun_paint = paint(0xd6ad63);
		shade_paint = paint(0x917044);
	}
	// Separate the shore rock courses from the landing and the water.
	if (elevation < -1.38) {
		sun_paint = paint(0x52634f);
		shade_paint = paint(0x354b49);
	}
	NORMAL = normalize(mix(plane, NORMAL, roundness));
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

// One opaque surface for each prop. Original linear vertex colours are part
// IDs. The pail uses its four palette columns instead of vertex colours.
shader_type spatial;
render_mode specular_disabled, ambient_light_disabled, cull_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

uniform int piece : hint_enum("Stall", "Tool", "Pail", "Wood", "Stone", "Clod", "Water");
varying vec3 local;
varying float radial;

void vertex() {
	local = VERTEX;
	radial = dot(NORMAL.xz, VERTEX.xz);
}

void fragment() {
	vec3 c = COLOR.rgb;
	vec3 day = paint(0xcb884b);
	vec3 shade = paint(0x865035);
	float soft = 0.0;
	float foot = 0.0;
	if (piece == 0) {
		// Awning, cream stripes, fish and the three timber paints.
		if (c.b > c.r) {
			bool canvas = c.g > 0.34;
			day = canvas ? paint(0x27a8a6) : paint(0x488598);
			shade = canvas ? paint(0x236a71) : paint(0x345367);
		} else if (c.b > 0.48) {
			day = paint(0xfff1d7);
			shade = paint(0x9db2a3);
		} else if (c.g > c.r) {
			day = paint(0xacc94b);
			shade = paint(0x53874a);
			soft = 1.0;
		} else if (c.r > 0.42) {
			day = paint(0xf2bb67);
			shade = paint(0xab6c3f);
		} else if (c.r < 0.27) {
			day = paint(0xab6639);
			shade = paint(0x693925);
		}
		foot = 1.0 - smoothstep(0.006, 0.019, local.y);
	} else if (piece == 1) {
		if (c.g > c.r) {
			bool edge = c.g > 0.37;
			day = edge ? paint(0xdde6cc) : paint(0x5c959e);
			shade = edge ? paint(0x8da89d) : paint(0x395466);
		} else if (c.r < 0.21) {
			day = paint(0xa36439);
			shade = paint(0x693925);
		}
	} else if (piece == 2) {
		int band = int(UV.x * 4.0);
		// A narrow warm return on the lip. The inside shares a UV
		// column with the binding, but has inward-facing radial normals.
		bool inside = radial < -0.10;
		if (inside && local.y < -0.003) {
			day = paint(0x9d5c39);
			shade = paint(0x693925);
		} else if (band == 1) {
			day = paint(0xffd478);
			shade = paint(0xb27945);
		} else if (band == 2) {
			day = paint(0x72e0f7);
			shade = paint(0x00b0be);
		} else if (band == 3) {
			day = paint(0x9d5c39);
			shade = paint(0x693925);
		}
		soft = 1.0;
	} else if (piece == 3) {
		if (c.r > 0.5) {
			day = paint(0xf2bc6b);
			shade = paint(0xb67743);
		} else if (c.g > c.r * 0.62) {
			day = paint(0xc4a254);
			shade = paint(0x8b633e);
		}
	} else if (piece == 4) {
		day = paint(0xb6a6a3);
		shade = paint(0x64776f);
	} else if (piece == 6) {
		day = paint(0x01c7c6);
		shade = paint(0x00a4b5);
	} else {
		day = paint(0xae6d3f);
		shade = paint(0x693925);
	}
	NORMAL = normalize(mix(facet(VERTEX, VIEW), NORMAL, soft));
	sun_paint = mix(day, shade, foot);
	shade_paint = shade * (1.0 - foot * 0.25);
	roundness = soft;
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

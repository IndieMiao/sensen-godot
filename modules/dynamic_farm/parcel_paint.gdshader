shader_type spatial;
render_mode specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

#include "res://assets/dynamic_farm/gathering/woodland.gdshaderinc"

// Linear glTF vertex colours still identify each part, even on multi-colour
// merged meshes. Suppress the old baked value changes within a pigment.
uniform int surface_kind : hint_enum("Meadow", "Cottage", "Well", "Conifer", "Broadleaf", "Rock", "Cliff", "Sapling", "Young pine");
uniform float height_m = 1.0;
varying vec3 local;
varying flat vec4 foliage;

void vertex() {
	local = VERTEX;
	foliage = INSTANCE_CUSTOM;
}

void fragment() {
	vec3 plane = facet(VERTEX, VIEW);
	vec3 c = COLOR.rgb;
	float h = local.y / height_m;
	vec3 day = paint(0xbb7943);
	vec3 shade = paint(0x693925);
	float soft = 0.0;
	float foot = 1.0 - smoothstep(0.024, 0.035, local.y);
	if (surface_kind == 1 || surface_kind == 2) {
		bool well = surface_kind == 2;
		if (c.b > c.g * 0.84 && c.g > c.r * 1.5) {
			day = paint(0x72e0f7);
			shade = paint(0x00a6b9);
			if (well) {
				float radius = length(local.xz);
				float lip = smoothstep(0.195, 0.204, radius);
				day = mix(paint(0x00b0be), paint(0xe6ffef), lip);
				shade = mix(paint(0x07969e), paint(0xc3f4f0), lip);
			}
		} else if (c.g > c.r * 1.40) {
			day = paint(0x24736d);
			shade = paint(0x223e4b);
		} else if (c.r > c.g * 1.33) {
			if (local.y > 1.18) {
				day = paint(0xf7a500);
				shade = paint(0xbc6729);
				// On the return plane the rolled lips catch muted ochre.
				if (local.x > 0.09) { day = paint(0xd9832a); }
			} else if (c.b < c.g * 0.24) {
				day = paint(0xffcf53);
				shade = paint(0xc18536);
			}
		} else if (well || local.y < 0.115 || c.b > c.r) {
			day = paint(0xd3bb95);
			shade = paint(0x737f75);
			if (well && local.y > 0.317) {
				day = paint(0xffe19d);
				shade = paint(0xb58959);
			}
		} else {
			day = paint(0xf7efe7);
			shade = paint(0x92a698);
		}
	} else if (surface_kind == 7 || surface_kind == 8) {
		woodland(c, vec3(1.0), h, surface_kind == 8, day, shade, soft);
	} else if (surface_kind == 4) {
		// The two fieldkit meshes store bark at linear G <= 0.151 and
		// foliage at G >= 0.221. Read this ID before applying autumn colour.
		// Non-kit regrowth has no custom tint and keeps its own vertex paint.
		bool kit = foliage.a > 0.5;
		if (!kit || c.g > 0.185) {
			vec3 leaf = kit ? foliage.rgb : c;
			float top = smoothstep(0.39, 0.94, h);
			day = leaf * mix(vec3(0.76, 0.88, 0.99), vec3(1.05, 1.02, 0.95), top);
			shade = leaf * mix(vec3(0.40, 0.54, 0.85), vec3(0.57, 0.68, 0.95), top);
			shade += vec3(0.002, 0.008, 0.021);
			soft = 1.0;
		}
	} else if (surface_kind == 3) {
		if (c.g > c.r * 0.61) {
			// Each whorl gets a broad warm crown, a cooler lower tier and
			// just a narrow dark return where the branch turns underneath.
			float top = smoothstep(0.22, 0.93, h);
			float whorl = clamp((c.r / max(0.01, c.g) - 0.55) * 4.0, 0.0, 1.0);
			top = mix(top, whorl, 0.56);
			day = mix(paint(0x2a7963), paint(0x84a248), top);
			shade = mix(paint(0x216765), paint(0x4f834d), top);
			float under = smoothstep(-0.64, -0.27, (INV_VIEW_MATRIX * vec4(NORMAL,0.0)).y);
			shade = mix(paint(0x21594c), shade, under);
			soft = 1.0;
		}
	} else if (surface_kind == 5) {
		day = paint(0xb6a6a3);
		shade = paint(0x64776f);
	} else if (surface_kind == 6) {
		day = paint(0xc88b56);
		shade = paint(0x84513b);
		foot = 0.0;
		// The island's lower edge is open to the sky, not a shadow receiver.
		if (local.y < -0.9) { day = shade; }
	} else {
		soft = 1.0;
		day = paint(0xacc93f);
		shade = paint(0x387745);
		if (c.b > c.g && c.r > c.g) {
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
		if (c.r > c.g * 1.32 && h > 0.87 && height_m < 0.30) {
			day = paint(0xffdc7c);
			shade = paint(0xdf994b);
		}
		foot = 1.0 - smoothstep(0.025, 0.065, h);
	}
	sun_paint = mix(day, shade, foot);
	shade_paint = mix(shade, max(shade * 0.64, paint(0x463338)), foot);
	roundness = soft;
	NORMAL = normalize(mix(plane, NORMAL, soft));
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

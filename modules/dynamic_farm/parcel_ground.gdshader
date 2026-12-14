shader_type spatial;
render_mode specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

// The original parcel mask still owns the paths. The open core is grass
// with broad patches of warm straw and a worn apron by doors and beds.
uniform sampler2D field_mask : repeat_disable, filter_linear;
uniform vec2 parcel_metres = vec2(1.0);
uniform vec4 clearing_color : source_color = vec4(1.0);
uniform bool grid_overlay = false;
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
}

void fragment() {
	vec2 p = ground;
	vec2 curve = vec2(sin(2.1*p.y + 0.7*p.x), cos(p.x * 1.6 - p.y));
	vec2 uv = (p + 0.145 * curve) * vec2(1.0,-1.0) / parcel_metres + 0.5;
	float field = texture(field_mask, uv).r;
	vec2 dx = vec2(0.52, 0.0) / parcel_metres;
	vec2 dy = vec2(0.0, 0.52) / parcel_metres;
	float apron = max(max(texture(field_mask, uv - dx).r, texture(field_mask, uv + dx).r),
					  max(texture(field_mask, uv - dy).r, texture(field_mask, uv + dy).r));
	float bends = 0.52*sin(p.x*0.72+p.y*0.38) + 0.33*cos(p.y*0.95 - p.x*0.24) + 0.15*curve.y;
	// Sweep ochre through the clearing in long connected banks, keeping
	// the green extents defined by the parcel mask.
	float bank = 0.58 * sin(0.67*p.x + 0.18*p.y + 0.7 * sin(0.45*p.y))
			   + 0.31 * cos(0.57*p.y - 0.28*p.x) + 0.11 * curve.y;
	float straw = smoothstep(0.13, 0.15, bank - 2.6 * max(0.54 - field, 0.0));
	float worn = smoothstep(0.63,0.66,apron);
	float path = smoothstep(0.72,0.74,field);
	float clover = smoothstep(-0.44, -0.41, bends);
	vec3 grass = mix(paint(0x85b150), paint(0x8cb64f), clover);
	vec3 light = mix(grass, paint(0xd2bc5c), max(straw, worn));
	vec3 dark = mix(paint(0x3b6952), paint(0xa47d47), max(straw, worn));
	sun_paint = mix(light, paint(0xe6c584), path);
	shade_paint = mix(dark, paint(0xb1955b), path);
	if (grid_overlay) {
		sun_paint = clearing_color.rgb;
		shade_paint = clearing_color.rgb * 0.52;
	} else if (clearing_color.r < 0.90) {
		sun_paint = paint(0x629543);
		shade_paint = paint(0x3b6952);
	}
	roundness = 0.0;
	ALBEDO = vec3(1.0);
	SPECULAR = 0.0;
	ROUGHNESS = 1.0;
}

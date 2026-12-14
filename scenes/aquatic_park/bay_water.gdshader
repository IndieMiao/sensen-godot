shader_type spatial;
render_mode cull_back, specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"

// 36 m square, origin (-10,-17) XZ. Distances measured from horizontal cuts
// of muni_pier.glb. R: piles & rock at -1.45 m, G: deck outline at -0.24 m.
uniform sampler2D contact_field : filter_linear, repeat_disable;
varying vec2 bay;

void vertex() {
	bay = VERTEX.xz;
}

vec3 scatter(vec2 cell) {
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.xxy + h.yzz) * h.zyx);
}

// A tapered, asymmetric brush stroke. The two arms of each little crest
// share a summit. Both their lengths and the lean of the crest vary.
float whitecap(vec2 p) {
	vec2 q = vec2(dot(p, vec2(0.97, -0.24)), dot(p, vec2(0.24, 0.97)));
	q.x += 0.36 * q.y;
	vec2 span = vec2(3.55, 3.24);
	vec2 cell = floor(q / span);
	vec3 seed = scatter(cell + vec2(8.4, 4.7));
	vec2 v = q - (cell + 0.20 + seed.xy * 0.60) * span;
	v.x -= 0.36 * v.y;
	v /= mix(0.65, 1.20, seed.z);
	float u = abs(v.x) / (v.x < 0.0 ? 0.39 : 0.27 + seed.y * 0.15);
	float y = -0.065 + u * (0.20 - 0.09 * seed.x) + v.x * (seed.z - 0.5) * 0.26;
	float width = 0.053 * (1.0 - smoothstep(0.08, 1.05, u));
	float d = max(abs(v.y - y) - width, (u - 1.0) * 0.3);
	float stroke = 1.0 - smoothstep(-0.007, 0.007, d);
	// The unsheltered water only gets a few scattered crests.
	float density = mix(0.37, 1.0, smoothstep(7.0, 13.0, p.y));
	return stroke * step(seed.y, density);
}

void fragment() {
	vec2 uv = (bay + vec2(10.0, 17.0)) / 36.0;
	vec2 dist = texture(contact_field, uv).rg * vec2(1.5, 1.85);
	float curl = sin(bay.x * 4.3 + bay.y * 2.6) * sin(bay.y * 3.7 - bay.x * 0.8);
	float shelf = min(dist.x, dist.y * 0.82) + 0.075 * curl;
	float shoal = 1.0 - smoothstep(1.16, 1.185, shelf);
	float shallows = 1.0 - smoothstep(0.61, 0.63, shelf);
	vec3 water = mix(paint(0x00b0be), paint(0x01c7c6), shoal);
	water = mix(water, paint(0x4bdbdc), shallows);
	float fray = sin(77.0*bay.x + 56.0*bay.y) * sin(92.0*bay.y - 38.0*bay.x);
	float line = 0.063 + 0.009 * curl + 0.006 * fray;
	float foam = 1.0 - smoothstep(line - 0.006, line + 0.006, dist.x);
	float crest = whitecap(bay) * smoothstep(0.36, 0.64, shelf);
	sun_paint = mix(mix(water, paint(0xaff5f0), crest), paint(0xfaffef), foam);
	shade_paint = mix(mix(paint(0x047984), paint(0x108f96), shoal), paint(0xc4f6f0), foam);
	roundness = 0.0;
	ALBEDO = vec3(1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

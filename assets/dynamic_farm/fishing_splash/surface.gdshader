shader_type spatial;
render_mode unshaded, blend_mix, cull_back, shadows_disabled;

// Metres, measured from the float at the actual waterline. No depth or colour copy.
uniform float age = 0.0;
uniform float power = 1.0;
uniform float interval = 1.0;
uniform float travel_time = 1.3;
uniform float reach = 0.56;
uniform float crest_width = 0.018;
uniform float froth = 0.0;
uniform float opacity = 0.6;
uniform bool looping = true;
uniform vec4 trough : source_color = vec4(0.01, 0.48, 0.52, 1.0);
uniform vec4 shallows : source_color = vec4(0.28, 0.87, 0.86, 1.0);
uniform vec4 salt : source_color = vec4(0.98, 1.0, 0.94, 1.0);
varying vec2 water_xz;

void vertex() {
	// Trim the transparent patch to this preset; WAIT shades only its own footprint.
	VERTEX.xz *= min(1.0, (reach*1.12 + 0.09) / 1.58);
	water_xz = VERTEX.xz;
}

// A shaded furrow just behind a broken bright lip; no billboard that faces the camera.
vec2 lap(float life, float r, float warp, float lacing, float aa) {
	float u = clamp(life, 0.0, 1.0);
	float radius = mix(0.095, reach * mix(0.47, 1.0, power), u * (1.55 - 0.55*u));
	float width = crest_width * (1.24 - 0.48*u);
	float dist = r - radius*(1.0 + warp);
	float tint = 1.0 - smoothstep(width*0.28, width + aa, abs(dist));
	float dip = 1.0 - smoothstep(width*0.36, width*1.55 + aa, abs(dist + 1.34*width));
	float env = smoothstep(0.0, 0.09, u) * (1.0-smoothstep(0.50, 1.0, u));
	return vec2(tint, dip)*env*lacing;
}

void fragment() {
	vec2 p = water_xz;
	float r = length(p);
	vec2 n = p / max(r, 0.001);
	float aa = max(fwidth(r), 0.002);
	// Broad uneven notches follow the same wave as it expands, not a scrolling noise layer.
	float tide = sin(5.8*n.x + 1.6*n.y + age*1.6);
	float cross_wave = sin(4.7*n.y - 2.2*n.x - age*1.1);
	float warp = (0.019 + 0.036*froth)*(tide + 0.58*cross_wave);
	float lacing = mix(0.32, 1.0, smoothstep(-0.80, 0.55, tide + 0.63*cross_wave));
	float beat = looping ? mod(age, interval) : age;
	vec2 waves = lap(beat/travel_time, r, warp, lacing, aa);
	if (looping && age >= interval) {
		waves = max(waves, lap((beat+interval)/travel_time, r, -warp, 1.18-0.6*lacing, aa));
		if (age >= 2.0*interval) {
			waves = max(waves, lap((beat+2.0*interval)/travel_time, r, warp, lacing, aa));
		}
	}
	float foam = 0.0;
	if (froth > 0.0) {
		float pulse = looping ? (0.88 + 0.12*sin(age*9.2)) : (1.0-smoothstep(0.16, 0.87, age/travel_time));
		float rim = (0.18 + 0.12*froth)*power * (1.0 + 0.21*tide + 0.16*cross_wave)*pulse;
		// Open centre leaves the float legible. The rim breaks into connected foam rafts.
		float sheet = 1.0 - smoothstep(0.022, 0.080*power + aa, abs(r-rim));
		foam = sheet * smoothstep(-0.57, 0.48, tide - 0.7*cross_wave) * pulse * froth * smoothstep(0.0, 0.08, age);
	}
	float lip = max(waves.x, foam);
	ALBEDO = mix(trough.rgb, mix(shallows.rgb, salt.rgb, smoothstep(0.18, 0.24, lip)), smoothstep(-0.025, 0.025, lip - waves.y*0.46));
	ALPHA = clamp(max(lip, waves.y*0.66)*opacity*mix(0.70, 1.0, power), 0.0, 0.94);
}

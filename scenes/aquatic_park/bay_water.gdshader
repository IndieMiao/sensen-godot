shader_type spatial;
render_mode cull_back, unshaded;
#include "res://modules/render/gles_colour.gdshaderinc"

// R: distance from timber, G: under-deck occlusion, B: coastal shelf, A: daylight reaching the water.
uniform sampler2D contact_field : filter_linear, repeat_disable;
uniform sampler2D pier_reflection : source_color, filter_linear, repeat_disable;
uniform bool have_mirror = false;
uniform vec3 mirror_eye;
uniform vec3 mirror_u;
uniform vec3 mirror_v;
uniform vec4 offshore : source_color = vec4(0.245, 0.535, 0.685, 1.0);
uniform vec4 channel : source_color = vec4(0.273, 0.660, 0.727, 1.0);
uniform vec4 shallows : source_color = vec4(0.485, 0.796, 0.757, 1.0);
uniform vec4 spindrift : source_color = vec4(0.843, 0.902, 0.852, 1.0);
varying vec2 bay;
varying vec2 mirror_uv;
varying vec2 wave_axes;
varying flat vec2 mirror_scale;
varying flat vec2 phase;
// Default pier daylight also previews in the editor. In game, use the
// actual sun and ambient colour; don't shade the whole bay a second time.
uniform vec3 sun_to = vec3(.409, .682, .606);
uniform vec3 sunlight = vec3(.97, .871, .689);
uniform vec3 sky_fill = vec3(.543, .570, .640);
uniform float use_sun_mask = 1.0;
varying flat vec2 sun_on_screen;

void vertex() {
	bay = vec2(VERTEX.x, -VERTEX.z);
	wave_axes = vec2(dot(bay, vec2(.9487,.3162)), dot(bay,vec2(-.3162,.9487)));
	float t = mod(TIME, 8.0) * .78539816;
	phase = vec2(t, sin(t));
	mirror_scale = vec2(length(mirror_u), length(mirror_v));
	sun_on_screen = (VIEW_MATRIX * vec4(sun_to.x, 0.0, sun_to.z, 0.0)).xy * vec2(1.,-1.);
	vec3 offset = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - mirror_eye;
	mirror_uv = vec2(dot(offset, mirror_u), dot(offset, mirror_v)) + 0.5;
}

// The mirror includes opaque sky, so only RGB needs filtering. A symmetric,
// rotated footprint softens stair steps without shifting the ripple projection.
vec3 soft_reflection(vec2 st) {
	vec2 texel = 1.0 / vec2(textureSize(pier_reflection, 0));
	vec2 a = texel * vec2(.35, .95);
	vec2 b = texel * vec2(.95, -.35);
	vec3 sum = texture(pier_reflection, st + a).rgb + texture(pier_reflection, st - a).rgb;
	sum += texture(pier_reflection, st + b).rgb + texture(pier_reflection, st - b).rgb;
	return src_linear(sum * .25);
}

void fragment() {
	vec2 uv = (bay + vec2(10.0, 19.0)) / 36.0;
	vec2 inner = min(uv, 1.0 - uv);
	float inside = smoothstep(0.0, 0.055, min(inner.x, inner.y));
	vec4 field = mix(vec4(1.,1.,0.,1.), texture(contact_field, uv), inside);
	float t = phase.x;
	vec2 p = wave_axes;
	float sweep = sin(p.x * .36 + p.y * .16 + .46 * phase.y);
	p.y += .32 * sin(.57*p.x + .43*p.y) + .22 * sin(1.13*p.x - .45*p.y + .45*phase.y);
	float swell = sin(p.y * 4.1 + .92 * sin(p.x * .76 + t) + 1.43 * sweep - t);
	float cap = sin(p.x * 1.98 + p.y * .82 + .9 * sin(p.y * 1.7 + t));
	float crests = smoothstep(.87, .995, swell) * smoothstep(.36, .94, cap) * (.52+.48*sin(p.x*.46+p.y*.33-t));
	float basin = smoothstep(-5.,17., bay.x*.67 + bay.y*.83 + 1.8*sweep);
	// Opaque on both renderers: read the depth gradient from the surveyed
	// shoreline/pile field, not the camera depth buffer. The shelf is shallow
	// at contact, falls off under the deck and gives way to the offshore basin.
	float shelf = max(field.b, max(.75*(1.0-smoothstep(.0,.98,field.r)), .42*(1.0-field.g)));
	vec3 water = mix(src_linear(channel.rgb), src_linear(offshore.rgb), .16+.84*basin);
	water = mix(water, src_linear(shallows.rgb), smoothstep(.0,1.0,shelf));
	water *= .97 + .032*sweep + .015*swell;
	water *= mix(.78, 1.0, field.g);
	if (have_mirror) {
		// Ripples displace the cached projection in metres, not screen pixels.
		vec2 drift = vec2(.058*cap + .030*sweep, .075*swell);
		vec2 st = mirror_uv + drift * mirror_scale;
		vec2 edge = min(st, 1.0-st);
		float valid = smoothstep(.0, .025, min(edge.x,edge.y));
		// Filter before the ink curve, which would sharpen individual capture texels.
		vec3 reflection = soft_reflection(st);
		// Sky stays a cool wash. Dark timber and silhouettes show through it.
		float ink = 1.0 - smoothstep(.08,.46,dot(reflection,vec3(.2126,.7152,.0722)));
		// Keep warm paint and the player readable even where they are sky-bright.
		ink = max(ink, .78 * smoothstep(-.10,.13,reflection.r-reflection.b));
		water = mix(water, reflection*vec3(.78,.91,.98), valid*(.10+.28*ink)*(.88+.12*swell));
	}
	float laps = 0.0;
	// Outside this band the smoothstep is identically one: open water
	// doesn't need either of the two shore-wave sines.
	if (field.r < .54) {
		float line = .33 + .06*sin(t + bay.y*.83) + .06*sweep;
		laps = (1.0-smoothstep(.022,.087,abs(field.r-line))) * smoothstep(-.75,.70,sin(bay.x*2.1 + bay.y*2.47 + .6*phase.y));
	}
	float lace = (1.0-smoothstep(.04,.19,field.r)) * (.77+.23*sweep);
	water = mix(water, src_linear(spindrift.rgb), crests*(.06+.035*field.b) + laps*.14 + lace*.20);
	// Broken, rounded pinpricks on just a few ripple shoulders, not white foam.
	// Distance to the crest within a cycle. Rounded shoulders like the old
	// sine thresholds, without two additional per-pixel trig evaluations.
	vec2 cycles = vec2(p.y*12.7 + 1.8*cap - 2.0*t, p.x*9.4 + 2.6*swell + t) * .15915494;
	vec2 peak = abs(fract(cycles + .25) - .5);
	vec2 glint = 1.0 - smoothstep(vec2(.0225,.0452), vec2(.0997,.1496), peak);
	float facet = glint.x * glint.y * smoothstep(.16,.87,swell) * smoothstep(-.25,.77,cap) * smoothstep(-.76,.16,sweep) * field.g;
	// Static pier and pilings cast the mask from their actual geometry.
	// Apply it to direct light only: shaded water still reflects the sky.
	float exposure = mix(1.0, field.a, use_sun_mask);
	float n_dot_l = max(0.0, sun_to.y + .018*cap*sun_to.x + .026*swell*sun_to.z);
	float lane = smoothstep(-.22,.32,dot(SCREEN_UV-.5, sun_on_screen));
	vec3 glint_light = vec3(1.0,.92,.71) * (.115 * PI * lane * facet);
	ALBEDO = albedo_out(water * sky_fill + sunlight * exposure * (water*n_dot_l + glint_light));
}

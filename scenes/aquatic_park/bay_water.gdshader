shader_type spatial;
render_mode cull_back, depth_draw_always, specular_disabled;
#include "res://modules/render/gles_colour.gdshaderinc"

// R: distance from timber, G: under-deck occlusion, B: coastal shelf.
uniform sampler2D contact_field : filter_linear, repeat_disable;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
uniform sampler2D opaque_depth : hint_depth_texture, repeat_disable, filter_nearest;
#endif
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
varying float facet;

void vertex() {
	bay = vec2(VERTEX.x, -VERTEX.z);
	vec3 offset = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - mirror_eye;
	mirror_uv = vec2(dot(offset, mirror_u), dot(offset, mirror_v)) + 0.5;
}

void fragment() {
	vec2 uv = (bay + vec2(10.0, 19.0)) / 36.0;
	vec2 inner = min(uv, 1.0 - uv);
	float inside = smoothstep(0.0, 0.055, min(inner.x, inner.y));
	vec3 field = mix(vec3(1.,1.,0.), texture(contact_field, uv).rgb, inside);
	float t = mod(TIME, 8.0) * 0.78539816;
	vec2 p = vec2(dot(bay, vec2(.9487,.3162)), dot(bay,vec2(-.3162,.9487)));
	float sweep = sin(p.x * .36 + p.y * .16 + .46 * sin(t));
	p.y += .32 * sin(.57*p.x + .43*p.y) + .22 * sin(1.13*p.x - .45*p.y + .45*sin(t));
	float swell = sin(p.y * 4.1 + .92 * sin(p.x * .76 + t) + 1.43 * sweep - t);
	float cap = sin(p.x * 1.98 + p.y * .82 + .9 * sin(p.y * 1.7 + t));
	float crests = smoothstep(.87, .995, swell) * smoothstep(.36, .94, cap) * (.52+.48*sin(p.x*.46+p.y*.33-t));
	float basin = smoothstep(-5.,17., bay.x*.67 + bay.y*.83 + 1.8*sweep);
	// The bay has no offshore bottom mesh. Keep its authored bathymetry even on
	// Vulkan; refine it wherever a submerged surface actually wrote depth.
	float shelf = max(field.b, max(.75*(1.0-smoothstep(.0,.98,field.r)), .42*(1.0-field.g)));
	float contact = 0.0;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	float z = texture(opaque_depth, SCREEN_UV).r;
	vec4 bottom = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float column = (VERTEX.z - bottom.z / bottom.w) * abs(INV_VIEW_MATRIX[2].y);
	contact = (1.0-smoothstep(0.0, 1.35, column)) * step(0.00001,z);
	ALPHA = 1.0 - .34*contact;
#endif
	shelf = max(shelf, contact);
	vec3 water = mix(src_linear(channel.rgb), src_linear(offshore.rgb), .16+.84*basin);
	water = mix(water, src_linear(shallows.rgb), smoothstep(.0,1.0,shelf));
	water *= .97 + .032*sweep + .015*swell;
	water *= mix(.78, 1.0, field.g);
	if (have_mirror) {
		// Ripples displace the cached projection in metres, not screen pixels.
		vec2 drift = vec2(.058*cap + .030*sweep, .075*swell);
		vec2 st = mirror_uv + vec2(drift.x*length(mirror_u), drift.y*length(mirror_v));
		vec2 edge = min(st, 1.0-st);
		float valid = smoothstep(.0, .025, min(edge.x,edge.y));
		vec2 blur = vec2(.018 * length(mirror_u), .028 * length(mirror_v));
		vec3 reflection = .5 * (src_linear(texture(pier_reflection, st-blur).rgb) + src_linear(texture(pier_reflection, st+blur).rgb));
		// Sky stays a cool wash. Dark timber and silhouettes show through it.
		float ink = 1.0 - smoothstep(.08,.46,dot(reflection,vec3(.2126,.7152,.0722)));
		// Keep warm paint and the player readable even where they are sky-bright.
		ink = max(ink, .78 * smoothstep(-.10,.13,reflection.r-reflection.b));
		water = mix(water, reflection*vec3(.78,.91,.98), valid*(.10+.28*ink)*(.88+.12*swell));
	}
	float line = .33 + .06*sin(t + bay.y*.83) + .06*sweep;
	float laps = (1.0-smoothstep(.022,.087,abs(field.r-line))) * smoothstep(-.75,.70,sin(bay.x*2.1 + bay.y*2.47 + .6*sin(t)));
	float lace = (1.0-smoothstep(.04,.19,field.r)) * (.77+.23*sweep);
	water = mix(water, src_linear(spindrift.rgb), crests*(.06+.035*field.b) + laps*.14 + lace*.20);
	// Broken, rounded pinpricks on just a few ripple shoulders, not white foam.
	float comb = sin(p.y*12.7 + 1.8*cap - 2.0*t);
	float bead = sin(p.x*9.4 + 2.6*swell + t);
	facet = smoothstep(.81,.99,comb) * smoothstep(.59,.96,bead) * smoothstep(.16,.87,swell) * smoothstep(-.25,.77,cap) * smoothstep(-.76,.16,sweep) * field.g;
	ALBEDO = albedo_out(water);
	NORMAL = normalize(NORMAL + VIEW_MATRIX[0].xyz * (.018*cap) + VIEW_MATRIX[2].xyz * (.026*swell));
	ROUGHNESS = .72;
}

void light() {
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * (max(dot(NORMAL,LIGHT), 0.0) / PI);
	if (LIGHT_IS_DIRECTIONAL) {
		// The orthographic view has parallel rays. Use the sunward half of the
		// framed bay for the broad glitter path; individual facets live in metres.
		vec3 world_sun = (INV_VIEW_MATRIX * vec4(LIGHT,0.0)).xyz;
		vec2 sun = (VIEW_MATRIX * vec4(world_sun.x,0.0,world_sun.z,0.0)).xy;
		float lane = smoothstep(-.22,.32,dot(SCREEN_UV-.5, vec2(sun.x,-sun.y)));
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * vec3(1.0,.92,.71) * (.115 * lane * facet);
	}
}

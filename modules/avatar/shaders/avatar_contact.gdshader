// Skin contact in the dressing room. Estimate distance to the edge along a
// spoke, then integrate a continuous falloff instead of counting blocked taps.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, fog_disabled;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float radius : hint_range(0.005, 0.05) = 0.019;
uniform float strength : hint_range(0.0, 1.0) = 0.46;

float view_z(vec2 uv, mat4 inv_proj) {
	float z = textureLod(scene_depth, uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	z = z * 2.0 - 1.0;
#endif
	return (z * inv_proj[2].z + inv_proj[3].z) / (z * inv_proj[2].w + inv_proj[3].w);
}

void fragment() {
	vec2 extent = 0.5 * vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1])
			/ (PROJECTION_MATRIX[3][3] + VERTEX.z * PROJECTION_MATRIX[2][3]);
	float gap = abs(view_z(SCREEN_UV, INV_PROJECTION_MATRIX) - VERTEX.z);
	vec2 dir = vec2(0.92388, 0.38268);
	float shadow = 0.0;
	for (int i = 0; i < 8; i++) {
		vec2 ray = dir * radius;
		float rise = dot(NORMAL.xy, ray);
		float dz = view_z(SCREEN_UV + ray * extent, INV_PROJECTION_MATRIX) - VERTEX.z;
		float block = smoothstep(0.002, 0.013, rise + dz * NORMAL.z)
				* (1.0 - smoothstep(0.042, 0.104, dz));
		if (block > 0.0) {
			float t = 0.5;
			float span = 0.25;
			for (int j = 0; j < 5; j++) {
				float step_z = view_z(SCREEN_UV + ray * extent * t, INV_PROJECTION_MATRIX) - VERTEX.z;
				t += span * (1.0 - 2.0 * smoothstep(0.0015, 0.003, rise * t + step_z * NORMAL.z));
				span *= 0.5;
			}
			shadow += block * (1.0 - smoothstep(0.0, 1.0, t));
		}
		dir = vec2(dir.x - dir.y, dir.x + dir.y) * 0.707107;
	}
	ALBEDO = vec3(0.29, 0.052, 0.031);
	ALPHA = strength * clamp(0.25 * shadow, 0.0, 1.0) * (1.0 - smoothstep(0.001, 0.004, gap));
}

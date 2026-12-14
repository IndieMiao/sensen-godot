shader_type sky;
uniform float drift = 0.0;

// Clear cyan high sky fading toward a pale horizon. No environment reflections.
void sky() {
	vec3 air = vec3(0.168, 0.745, 0.930);
	if (!AT_CUBEMAP_PASS) {
		air = mix(air, vec3(0.61, 0.917, 0.921), smoothstep(0.12,1.0,SCREEN_UV.y));
	}
	COLOR = air;
}

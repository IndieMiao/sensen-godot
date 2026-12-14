// Two authored swatches per surface. Decode the sRGB paint chips once, mix in
// linear light. Let Godot resolve the sun's visibility, including moving casters.
vec3 paint(int rgb) {
	vec3 c = vec3(float(rgb >> 16), float((rgb >> 8) & 255), float(rgb & 255)) / 255.0;
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

vec3 facet(vec3 position, vec3 eye) {
	vec3 n = normalize(cross(dFdx(position), dFdy(position)));
	return dot(n, eye) < 0.0 ? -n : n;
}

varying vec3 sun_paint;
varying vec3 shade_paint;
varying float roundness;

void light() {
	// Interior lamps add a soft local pool. Only the sun supplies the shadow floor.
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += sun_paint * LIGHT_COLOR * (max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION / PI);
	} else {
		float facing = dot(NORMAL, LIGHT);
		// Matte hard planes meet on the crease. Rounded shapes have a broad middle.
		float lit = mix(step(0.38, facing), smoothstep(-0.26, 0.86, facing), roundness);
		float sun = smoothstep(0.04, 0.96, ATTENUATION);
		DIFFUSE_LIGHT += mix(shade_paint, sun_paint, lit * sun);
	}
}

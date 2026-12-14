// Regrowth batches and the individual, animated gathering targets use the
// same bark/leaf split. The seasonal tint belongs only to broadleaf crowns.
void woodland(vec3 c, vec3 tint, float height, bool pine, out vec3 day, out vec3 shade, out float soft) {
	soft = 0.0;
	if (c.g < c.r * 0.68) {
		bool cut = c.r > 0.57;
		day = cut ? paint(0xffc875) : paint(0xbb7943);
		shade = cut ? paint(0xb47946) : paint(0x693925);
	} else {
		soft = 1.0;
		float top = smoothstep(0.35, 0.94, height);
		if (pine) {
			float whorl = clamp((c.r / max(0.01, c.g) - 0.55) * 4.0, 0.0, 1.0);
			top = mix(top, whorl, 0.56);
			day = mix(paint(0x2a7963), paint(0x84a248), top);
			shade = mix(paint(0x216765), paint(0x4f834d), top);
		} else {
			vec3 leaf = tint.b > 0.95 ? paint(0x85b150) : tint;
			day = leaf * mix(vec3(0.76, 0.88, 0.99), vec3(1.05, 1.02, 0.95), top);
			shade = leaf * mix(vec3(0.40, 0.54, 0.85), vec3(0.57, 0.68, 0.95), top);
			shade += vec3(0.002, 0.008, 0.021);
		}
	}
}

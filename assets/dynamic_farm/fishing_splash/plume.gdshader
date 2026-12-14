shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

// One small instanced, opaque mesh. The first few instances are curling sheets;
// the others break away on ballistic arcs. +X is the direction of the lift.
uniform float age = 0.0;
uniform float power = 1.0;
uniform float span = 0.75;
uniform float height = 0.36;
uniform float duration = 0.68;
uniform float lean = 0.0;
uniform float thickness = 1.0;
uniform int sheets = 5;
uniform bool looping = false;
uniform vec4 body : source_color = vec4(0.29, 0.86, 0.86, 1.0);
uniform vec4 tip : source_color = vec4(0.98, 1.0, 0.94, 1.0);
varying float foam_tint;

void vertex() {
	float id = float(INSTANCE_ID);
	float a = fract(id*0.618034+0.17);
	float b = fract(id*0.754878+0.43);
	float c = fract(id*0.414214+0.23);
	bool sheet = INSTANCE_ID < sheets;
	float clock = age / (duration*mix(0.78, 1.16, b));
	float t = looping ? fract(clock + a) : clamp(clock - (sheet ? 0.02*b : 0.08+0.23*c), 0.0, 1.0);
	float alive = smoothstep(0.0, 0.12, t)*(1.0-smoothstep(0.76, 1.0, t));
	if (looping) { alive *= smoothstep(0.0, 0.14, age); }
	float angle = 6.283185*(a + (looping ? 0.105*mod(floor(clock+a), 7.0) : 0.0));
	vec2 dir = vec2(cos(angle), sin(angle));
	vec2 along = vec2(-dir.y, dir.x);
	float arc = 4.0*t*(1.0-t);
	float up = VERTEX.y*0.5 + 0.5; // source sphere has radius 1
	float h = height * power * (0.55 + 0.55*c);
	vec2 xz;
	float y;
	if (sheet) {
		// Broad foot, a narrow curled tip; tallest petal leans with the pull.
		float width = thickness*(0.14+0.075*b)*power;
		float taper = mix(1.0, 0.52, up);
		xz = dir * (0.115 + power*span*(0.22*t + 0.32*up*up*arc));
		xz += (-dir*VERTEX.z*0.47 + along*VERTEX.x)*width*alive*taper;
		xz.x += lean*up*arc*power*0.39;
		// Stagger the crown: a leading tongue and lower returning lips rather than a cone.
		float rim_height = INSTANCE_ID == 1 ? 0.98 : (0.48 + 0.32*b);
		y = up*h*arc*rim_height - 0.028;
	} else {
		float bead = (0.017 + 0.039*b)*power*thickness;
		float stretch = mix(1.75, 0.91, arc);
		xz = dir * (0.10 + span*power*(0.28+0.92*a)*t);
		xz += VERTEX.xz*bead*alive + dir*VERTEX.y*bead*0.7*alive;
		xz.x += lean*t*power;
		y = arc*h + VERTEX.y*bead*stretch*alive;
	}
	// Tuck unborn, spent and resting facets below the water, not at the origin.
	VERTEX = vec3(xz.x, mix(-0.24, y, alive), xz.y);
	foam_tint = clamp(0.13 + 0.57*up + 0.18*(NORMAL.y + 0.35*NORMAL.x) + 0.13*b, 0.0, 1.0);
}

void fragment() {
	ALBEDO = mix(body.rgb, tip.rgb, smoothstep(0.39, 0.48, foam_tint));
}

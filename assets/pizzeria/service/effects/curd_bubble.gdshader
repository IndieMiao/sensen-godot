shader_type canvas_item;
render_mode unshaded;
// Small cheese-only blister. Instance over a mozzarella patch, never the sauce-only half.
uniform vec4 milk : source_color = vec4(1.0, 0.82, 0.46, 1.0);
void fragment() {
    float life = fract(TIME * 0.80);
    float r = mix(0.11, 0.40, smoothstep(0.0, 0.78, life));
    vec2 p = UV - 0.5;
    float dist = length(p * vec2(1.0, 1.2));
    float cap = 1.0 - smoothstep(r - 0.08, r, dist);
    float glint = 1.0 - smoothstep(0.01, r * 0.34, length(p + vec2(r * 0.29)));
    float fade = smoothstep(0.01, 0.2, life) * (1.0 - smoothstep(0.76, 0.98, life));
    COLOR = vec4(mix(milk.rgb * (0.86 + 0.36 * cap), vec3(1.0, 0.95, 0.78), glint), cap * fade * 0.75);
}

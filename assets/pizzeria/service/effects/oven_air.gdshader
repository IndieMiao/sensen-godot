shader_type canvas_item;
render_mode unshaded;
// One quad, no particles or screen reads. Feed heat severity only once the pizza is over.
uniform float density : hint_range(0.0, 1.0) = 0.44;
uniform vec4 smoke_tint : source_color = vec4(0.80, 0.76, 0.71, 1.0);
void fragment() {
    float up = 1.0 - UV.y;
    float t = TIME * 2.8;
    float w = mix(0.025, 0.115, up);
    float sway = (0.025 + 0.105 * up) * sin(7.5 * up - t);
    float d = (UV.x - 0.38 - sway) / w;
    float e = (UV.x - 0.65 + 0.72 * sway) / (w * 0.78);
    float fade = smoothstep(0.0, 0.13, up) * (1.0 - smoothstep(0.45, 1.0, up));
    float ribbon = exp(-d * d) + 0.65 * exp(-e * e);
    COLOR = vec4(smoke_tint.rgb, clamp(density * fade * ribbon * (0.71 + 0.23 * sin(13.0 * up - t)), 0.0, 1.0));
}

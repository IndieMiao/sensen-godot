shader_type spatial;
render_mode unshaded, cull_back;
// Local heights are in metres; keep the feet planted. One seamless two-second cycle.
uniform vec4 amber : source_color = vec4(1.0, 0.75, 0.30, 1.0);
uniform vec4 honey : source_color = vec4(1.0, 0.95, 0.66, 1.0);
uniform vec4 tip : source_color = vec4(0.96, 0.37, 0.12, 1.0);
varying float height;
void vertex() {
    float t = TIME * PI;
    float h = max(VERTEX.y, 0.0);
    height = h;
    float lag = VERTEX.x * 11.0 + h * 3.0;
    VERTEX.x += h * (0.115 * sin(t + lag) + 0.049 * sin(3.0 * t - lag));
    VERTEX.y += h * 0.085 * sin(2.0 * t + lag);
}
void fragment() {
    ALBEDO = mix(mix(honey.rgb, amber.rgb, smoothstep(0.02, 0.19, height)),
        tip.rgb, smoothstep(0.19, 0.48, height));
}

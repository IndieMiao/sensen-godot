shader_type spatial;
// C-288 (G06): the target cell's dashed frame (ParcelFarming's marker). The look of the former 64 px texture: white
// dashes 8 on 5 off round the edge, 4/64 of the cell wide, the inside white 10%. Two additions keep it readable on any
// ground and at any zoom: the frame never gets thinner on screen than `min_line_px`, and a dark rim (`rim`) runs along
// the inside of the frame and through the gaps between dashes, so it shows on light sand and pale soil as on dark soil.
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_mix;

uniform vec4 tint : source_color = vec4(1.0);
uniform float alpha = 1.0;
uniform vec4 rim : source_color = vec4(0.18, 0.12, 0.06, 0.55);
uniform float line_uv = 0.0625;
uniform float min_line_px = 2.0;
uniform float rim_px = 1.5;
uniform float dash_period = 4.923;
uniform float dash_on = 0.615;
uniform float fill = 0.10;

void fragment() {
	vec2 uv = UV;
	vec2 per_px = max(fwidth(uv), vec2(1e-5));
	vec2 edge = min(uv, 1.0 - uv);
	vec2 edge_px = edge / per_px;
	// The frame's width in UV per axis: the drawn width, or min_line_px when that is wider on screen.
	vec2 line = max(vec2(line_uv), per_px * min_line_px);
	bool on_x = edge.x < line.x;
	bool on_y = edge.y < line.y;
	// Dashes run along the side the pixel is on (x edges run along v, y edges along u).
	float along = (on_x && (!on_y || edge_px.x < edge_px.y)) ? uv.y : uv.x;
	bool dash = fract(along * dash_period) < dash_on;
	vec4 colour = vec4(tint.rgb, fill * tint.a);
	if (on_x || on_y) {
		colour = dash ? vec4(tint.rgb, 0.92 * tint.a) : rim;
	} else if (edge.x < line.x + per_px.x * rim_px || edge.y < line.y + per_px.y * rim_px) {
		colour = rim;
	}
	ALBEDO = colour.rgb;
	ALPHA = colour.a * alpha;
}

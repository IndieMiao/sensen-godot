shader_type spatial;
render_mode specular_disabled, ambient_light_disabled;
#include "res://modules/dynamic_farm/daylight.gdshaderinc"
#include "res://modules/render/gles_colour.gdshaderinc"

// ParcelGroundPaint supplies linear L8 coverage: grass 0, core earth 0.54,
// worn paths 1. Keep the sampling coordinates aligned with the parcel grid.
uniform sampler2D field_mask : repeat_disable, filter_linear;
uniform vec2 parcel_metres = vec2(1.0);
uniform vec4 clearing_color : source_color = vec4(1.0);
uniform bool grid_overlay = false;
varying vec2 field_uv;

void vertex() {
	vec2 ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	field_uv = ground * vec2(1.0, -1.0) / parcel_metres + 0.5;
}

void fragment() {
	vec3 gain = src_linear(clearing_color.rgb);
	if (grid_overlay) {
		sun_paint = gain;
		shade_paint = gain * 0.52;
	} else {
		float cover = texture(field_mask, field_uv).r;
		// The first transition sits halfway between grass and soil.
		// The second only lightens soil on the way to the worn centre.
		float earth = smoothstep(0.23, 0.31, cover);
		float path = smoothstep(0.72, 0.82, cover);
		vec3 loam = mix(paint(0xe7b775), paint(0xf8d399), path);
		vec3 shaded_loam = mix(paint(0xa17246), paint(0xb88c57), path);
		sun_paint = mix(paint(0x8cb64f), loam, earth) * gain;
		shade_paint = mix(paint(0x427354), shaded_loam, earth) * gain;
	}
	roundness = 0.0;
	ALBEDO = vec3(1.0);
	SPECULAR = 0.0;
	ROUGHNESS = 1.0;
}

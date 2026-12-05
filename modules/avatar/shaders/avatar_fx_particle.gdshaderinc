// 角色挂件上的粒子特效（GPUParticles3D 的绘制材质，SEN-C-460）。Unity 粒子着色器（S_A_Tex_Add、S_A_Tex、bubble 等）都是
// 不受光的“颜色 × 强度 × 贴图 × 粒子颜色”，叠加或半透明；这里同样不受光。S_A_Tex 一族粒子颜色乘了两次
// （vertex_color_power 2），bubble 颜色不取贴图、只拿贴图 R 当透明度（color_from_texture 关、alpha_from_red 开）。
// avatar_fx_particle_add.gdshader（叠加）、avatar_fx_particle_mix.gdshader（半透明）只定混合方式。
// 粒子颜色（COLOR，来自 ParticleProcessMaterial 的颜色和颜色渐变，照 Unity 填的 sRGB 值）引擎不转换，这里在哪种渲染器下
// 都先转线性（Unity 线性空间下粒子顶点色也是转过的）。
#include "res://modules/render/gles_colour.gdshaderinc"

vec3 particle_linear(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
}

uniform sampler2D fx_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 fx_color : source_color = vec4(1.0); // Unity _Color
uniform float fx_intensity = 1.0; // Unity _Color_Intensity / _ColorIntensity
// 透明度取贴图哪个通道：false 用 A，true 用 R（黑底白图的叠加贴图没有 A 通道）。
uniform bool alpha_from_red = false;
// 颜色取不取贴图的 RGB；粒子颜色（颜色和透明度）乘几次（0、1、2）。
uniform bool color_from_texture = true;
uniform int vertex_color_power = 1;
// 朝向：0 始终朝相机（Unity Billboard / Stretched Billboard），1 按粒子自己的朝向（Unity Mesh 模式）。
uniform int facing = 0;
// 序列帧（Unity Texture Sheet Animation），帧号来自 ParticleProcessMaterial 的 anim_speed / anim_offset。
uniform int anim_h_frames = 1;
uniform int anim_v_frames = 1;

void vertex() {
	if (facing == 0) {
		mat4 world = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
		float a = INSTANCE_CUSTOM.x;
		world = world * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_MATRIX = VIEW_MATRIX * world;
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
				vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
				vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
	if (anim_h_frames * anim_v_frames > 1) {
		float h = float(anim_h_frames);
		float v = float(anim_v_frames);
		float frame = mod(floor(INSTANCE_CUSTOM.z * h * v), h * v);
		UV /= vec2(h, v);
		UV += vec2(mod(frame, h) / h, floor((frame + 0.5) / h) / v);
	}
}

void fragment() {
	vec4 t = texture(fx_tex, UV);
	vec4 vc = vec4(particle_linear(COLOR.rgb), COLOR.a);
	vc = vertex_color_power <= 0 ? vec4(1.0) : (vertex_color_power == 1 ? vc : vc * vc);
	float a = (alpha_from_red ? t.r : t.a) * fx_color.a * vc.a;
	vec3 c = (color_from_texture ? src_linear(t.rgb) : vec3(1.0)) * src_linear(fx_color.rgb) * vc.rgb * fx_intensity;
	// Unity 里强度动辄几十，靠辉光（Bloom）显出亮；角色场景没有那么亮的辉光，直接乘会白成一片。保住色相，
	// 最亮的通道压到 1。
	ALBEDO = albedo_out(c / max(1.0, max(c.r, max(c.g, c.b))));
	ALPHA = clamp(a, 0.0, 1.0);
}

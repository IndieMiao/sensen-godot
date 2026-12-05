// 水晶（skin87、skin88 的衣服、发型、头饰、鞋，SEN-C-460）。对着 Unity DonutAvatar_Crystal.shadergraph 写：
//   底色 = 反射环境 × reflect_amount + mix(色, 折射环境, refract_amount) + 边光色 × 菲涅尔^fresnel_power
//         + mix(mix(色, 白, F²), 反射环境 × cube_intensity, F²)，F = 1 - N·V，色 = tint × 底色贴图
//   自发光 = emission_color × 色 × ORME.a × emission_intensity + 色 × F
//   光滑度 = mix(ORME.g, 1, smooth_amount)、金属度 = metallic_add + ORME.b、遮蔽 = ORME.r + ao_add（只压间接光）
// 两处近似（转换报告里也记着）：skin87/88 材质用的那个水晶着色器快照里没有，参数名和 DonutAvatar_Crystal 一样、只把
// _Rough 换成了 _Smooth，按同一个算式做；Unity 的立方体环境贴图也认不出是哪张，换成 env_tex（镜面球布局的环境图，
// 默认是同目录自制的 crystal_env.png）。整体乘 final_intensity（_FinalIntensity）；底色另外归一（见 ALBEDO 那一行）。
shader_type spatial;
render_mode cull_back, depth_draw_opaque;
#include "res://modules/render/gles_colour.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable; // Unity _BaseMap
uniform sampler2D orme_tex : hint_default_black, filter_linear_mipmap, repeat_enable; // Unity _ORMEMap
uniform sampler2D env_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0); // Unity _Color
uniform vec4 emission_color : source_color = vec4(1.0); // Unity _EmissionColor
uniform vec4 fresnel_color : source_color = vec4(0.0, 0.0, 0.0, 1.0); // Unity _FresnelColor
uniform float fresnel_power = 1.0; // Unity _FresnelPower
uniform float smooth_amount = 0.5; // Unity _Smooth（DonutAvatar_Crystal 里叫 _Rough）
uniform float ao_add = 1.0; // Unity _Ao
uniform float metallic_add = 0.0; // Unity _Metallic
uniform float cube_intensity = 0.0; // Unity _CubeMapIntensity
uniform float reflect_amount = 0.0; // Unity _ReflectAmount
uniform float refract_amount = 0.0; // Unity _RefractAmount
uniform float emission_intensity = 1.0; // Unity _EmissionIntensity
uniform float final_intensity = 1.0; // Unity _FinalIntensity

// 视图空间方向 → 镜面球贴图（相机正前方看到的那张球）。
vec3 env_at(vec3 dir) {
	vec3 r = vec3(dir.xy, dir.z + 1.0);
	vec2 uv = r.xy / (2.0 * max(length(r), 1e-4)) + 0.5;
	return src_linear(texture(env_tex, vec2(uv.x, 1.0 - uv.y)).rgb);
}

void fragment() {
	vec3 c = src_linear(tint.rgb) * src_linear(texture(albedo_tex, UV).rgb);
	vec4 orme = texture(orme_tex, UV);
	float f1 = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float f2 = f1 * f1;
	vec3 refl = env_at(reflect(-VIEW, NORMAL));
	vec3 refr = env_at(refract(-VIEW, NORMAL, 1.0 / 1.5));
	vec3 base = refl * reflect_amount + mix(c, refr, refract_amount)
			+ src_linear(fresnel_color.rgb) * pow(f1, fresnel_power)
			+ mix(mix(c, vec3(1.0), f2), refl * cube_intensity, f2);
	// 上面四项里底色算了两遍（折射那项和最后的菲涅尔混合各一份），1:1 照搬整件发白；同主着色器 _Kd/_Ke 的做法把总量
	// 归一，乘 0.5。
	ALBEDO = albedo_out(base * final_intensity * 0.5);
	EMISSION = albedo_out(final_intensity * (src_linear(emission_color.rgb) * c * orme.a * emission_intensity + c * f1));
	ROUGHNESS = 1.0 - clamp(mix(orme.g, 1.0, smooth_amount), 0.0, 1.0);
	METALLIC = clamp(metallic_add + orme.b, 0.0, 1.0);
	SPECULAR = 0.5;
	AO = clamp(orme.r + ao_add, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.0;
}

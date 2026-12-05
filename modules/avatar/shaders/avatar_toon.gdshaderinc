// 统一 avatar 材质：对齐 Unity DonutAvatar 的 **URP Lit（PBR）** 语义。
//
// 2026-09-01 修正（真机 lookdev 与森森正式版比对后）：
// 一期把 56 种 Unity shader 收敛成一个自定义两段 toon ramp，并按名字把 Unity 的
// PBR 参数硬套到含义无关的 ramp 参数上，结果画面完全没有体积感（硬边平色）。
// 查证原图 Assets/_Gensen/Characters/Materials/DonutAvatar.shadergraph：目标是
// UniversalLitSubTarget，只写 BaseColor / Emission / Smoothness / Metallic /
// Occlusion / NormalTS 这些**标准表面输出**，没有任何自定义光照函数——
// 那种"黏土玩具"的柔和体积来自 Lambert 的自然渐变 + 环境光填充 + 宽高光。
//
// 三处错位（均已修正）：
//   _Ksmooth  是 Smoothness（roughness = 1 - it），不是 ramp 宽度。
//             原先写死 ROUGHNESS=1 / SPECULAR=0，把高光整个掐死。
//   _Kshadow  是 graph 内部的 Lerp 系数，不是"暗部亮度"。原先 0.85 让亮暗只差 15%。
//   AO        按 URP Occlusion 语义只压间接光；原先直接乘进 ALBEDO，连直接光一起压。
//
// 所以这里**不写 light()**，交给引擎标准光照——既是对齐原版，也更简单。
//
// SEN-C-454：DonutAvatar 的变体（透明、双面、镂空、彩色边光、ORM）共用这一份。正反面和混合方式是
// render_mode，只能写在各自的 .gdshader 里（avatar_toon*.gdshader），它们 #define 后 include 这里：
//   AVATAR_ALPHA  透明（DonutAvatar_Alpha*）：ALPHA 取底色贴图的 A，自发光也乘 A（同原图）
//   AVATAR_CLIP   镂空（*Mask*）：底色贴图 A 低于 alpha_scissor 的地方不画（原图阈值默认 0.5）
// 其余效果是参数，默认值什么都不加——主着色器的材质（已迁的全部部件）画出来和以前一样。
// GLES 下贴图取到的是 sRGB 原值、ALBEDO / EMISSION 也要交 sRGB：乘 lit_w 之前先转线性，算完再转回去，
// 否则系数 k 在 GLES 下等于 k^2.2，人物整体偏暗（SGODOT-458）。Mobile / Vulkan 下这两个函数原样返回。
#include "res://modules/render/gles_colour.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
// 主着色器只用 R（遮蔽）；ORM 类材质这里放 ORM 贴图：R 遮蔽、G 粗糙、B 金属、A 发光遮罩（ORME）。
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.3; // Unity _Kao
uniform float smoothness : hint_range(0.0, 1.0) = 0.1; // Unity _Ksmooth
uniform float diffuse_strength : hint_range(0.0, 2.0) = 1.0; // Unity _Kd
uniform float emission_strength : hint_range(0.0, 2.0) = 0.0; // Unity _Ke
uniform float rim_strength : hint_range(0.0, 1.0) = 0.0; // Unity _FresnelHighLight
// 彩色边光（DonutAvatar_FresnelColor*）：菲涅尔 ^ rim_power × rim_color 加进自发光。颜色可以超过 1（HDR）。
uniform vec4 rim_color : source_color = vec4(0.0, 0.0, 0.0, 1.0); // Unity _FresnelColor
uniform float rim_power : hint_range(0.1, 16.0) = 1.0; // Unity _FresnelPower
// 贴图色边光（DonutAvatar_FresnelTexColor、skin09/skin10）：菲涅尔 ^ rim_power × 底色 × 它。
uniform float rim_tex_strength : hint_range(0.0, 4.0) = 0.0; // _FresnelColorIntensity，或 _FresnelIntensity × _Kd
// ORME 的 A 通道发光遮罩：ao_tex.a × rim_color × 它（Unity _MaskEmissiveIntensity）。
uniform float mask_emission : hint_range(0.0, 4.0) = 0.0;
// 金属度：常数（DonutAvatar_Metalic 的 _M）；metallic_from_tex 时是 ao_tex.b 的倍数（ORM 的 _KMetallic）。
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform bool metallic_from_tex = false;
// ORM 的 G：光滑度 = smoothness × (1 - G)。
uniform bool roughness_from_tex = false;
// ORM 的 R 作 URP Occlusion：clamp(R × 它)，只压间接光。0 表示不用（主着色器没有这个输出）。
uniform float occlusion_strength : hint_range(0.0, 4.0) = 0.0; // Unity _KAo
#ifdef AVATAR_CLIP
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
#endif

void fragment() {
	vec4 alb = texture(albedo_tex, UV);
	vec4 orm = texture(ao_tex, UV);
	// _Kd（受光）与 _Ke（平光地板）在 Unity 材质里成对出现，且和常常大于 1
	// （body 0.8/0.6、eyes 1/1、水晶发 0.5/0.8）——更像美术在配"受光 vs 平光"的
	// 配比，而不是两个独立的绝对值。1:1 照搬进 Godot 会把总能量顶到 1.4，
	// 皮肤这种浅底色直接裁成纯白、体积感消失（2026-09-01 真机实测）。
	// 这里保住美术选的比例、把总量归一到 ≤1；和本来就 ≤1 的材质不受影响。
	float energy = max(diffuse_strength + emission_strength, 1.0);
	float lit_w = diffuse_strength / energy;
	float flat_w = emission_strength / energy;
	vec3 a = src_linear(alb.rgb);
	ALBEDO = albedo_out(a * lit_w);
	// URP 的 Occlusion 只压间接光。AO_LIGHT_AFFECT=0 就是这个语义。
	AO = mix(1.0, orm.r, ao_strength);
	if (occlusion_strength > 0.0) {
		AO *= clamp(orm.r * occlusion_strength, 0.0, 1.0);
	}
	AO_LIGHT_AFFECT = 0.0;
	ROUGHNESS = clamp(1.0 - smoothness * (roughness_from_tex ? 1.0 - orm.g : 1.0), 0.0, 1.0);
	SPECULAR = 0.5; // URP Lit 非金属反射率 0.04 ≈ Godot SPECULAR 0.5
	METALLIC = metallic_from_tex ? clamp(orm.b * metallic, 0.0, 1.0) : metallic;
	float fresnel = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(fresnel, 3.0);
	float rim_c = pow(fresnel, rim_power);
	vec3 e = a * (flat_w + rim * rim_strength + rim_c * rim_tex_strength)
			+ src_linear(rim_color.rgb) * (rim_c + orm.a * mask_emission);
#ifdef AVATAR_ALPHA
	ALPHA = alb.a;
	e *= alb.a;
#endif
#ifdef AVATAR_CLIP
	ALPHA = alb.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
#endif
	EMISSION = albedo_out(e);
}

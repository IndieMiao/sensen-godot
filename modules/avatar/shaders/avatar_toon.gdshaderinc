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
#ifdef AVATAR_FX
// SEN-C-460 第四批：各包自带着色器在主着色器上多出来的效果（avatar_toon_fx*.gdshader 才有）。默认值什么都不加。
// 顶点飘动（*_WPO、skin30、wpo，DonutAvatar_WPO 一族）：Unity 是
//   pos += axis × sin(pos.x + noise(uv × tiling + time × speed × panner).r) × intensity × mask(uv).r
// pos.x 是 Unity 模型坐标，Godot 这边 x 反号；axis 由 tools/unity_export/materials.py 换成 Godot 坐标。
uniform sampler2D wpo_noise_tex : hint_default_black, filter_linear, repeat_enable;
uniform sampler2D wpo_mask_tex : hint_default_black, filter_linear, repeat_enable;
uniform float wpo_intensity = 0.0; // Unity _wpo_intensity
uniform float wpo_speed = 0.0; // Unity _wpo_speed
uniform vec3 wpo_axis = vec3(0.0);
uniform vec2 wpo_panner = vec2(0.5, -0.5); // Unity 平移子图的 (0.5, 0.5)，V 朝向和 Godot 相反
// _BaseTexPower（skin29_Fresnel）、_BasePower（skin30_alpha）：底色先取这个次方。skin29 底色和自发光都取，
// skin30 只有自发光那份取，分成两个参数。
uniform float base_tex_power = 1.0;
uniform float albedo_tex_power = 1.0;
// 自发光贴图（skin30 的 _EmissiveTex、skin30_alpha 的流光）：emission_tex(扭动后的 uv × tiling + time × scroll)
// × emission_mask_tex × emission_tex_strength 加进自发光。扭动：distort_tex(uv + time × (0.25, 0)).rg × distort_strength。
uniform sampler2D emission_tex : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D emission_mask_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D distort_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float emission_tex_strength = 0.0;
uniform vec2 emission_tex_tiling = vec2(1.0);
uniform vec2 emission_tex_scroll = vec2(0.0);
uniform float distort_strength = 0.0;
// 正反两面不同底色（DonutAvatar_TwoSideSignColor*）：背面用 back_tex。
uniform sampler2D back_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_back_tex = false;
// 闪烁的星星（Skin45）：star_color × saturate(star_tex.a × 溶解(star_dissolve_tex.r, fract(time × star_speed)))
// × star_strength，同时加进底色和自发光（原图 BaseColor 和 Emission 都加了这一项）。
uniform sampler2D star_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D star_dissolve_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 star_color : source_color = vec4(0.0, 0.0, 0.0, 1.0); // Unity _StarColor
uniform float star_strength = 0.0; // Unity _StariIntensity
uniform float star_speed = 1.0;
// 转动的星星（Skin46）：star_spin_tex、star_spin_tex2 各绕一个中心转（每秒 0.5、-1 弧度），相加 × star_spin_strength。
// 中心是 Unity UV 的 (0.65, 0.15)、(0.2, 0.35)，Godot 的 V 朝向相反，转向也跟着反。
uniform sampler2D star_spin_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D star_spin_tex2 : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float star_spin_strength = 0.0; // Unity _rotatorStarIntensity
uniform vec2 star_spin_speeds = vec2(0.5, -1.0);
// 遮罩色（skin45Alpha）：mask_tex.g × mask_color 加进自发光。
uniform sampler2D mask_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec4 mask_color : source_color = vec4(0.0, 0.0, 0.0, 1.0); // Unity _MaskColor
// 透明度用常数（_AlphaUseTexOrFloat 关）：>= 0 时 ALPHA 取它，否则取底色贴图的 A。
uniform float alpha_value = -1.0; // Unity _Alpha

void vertex() {
	if (wpo_intensity != 0.0) {
		float n = textureLod(wpo_noise_tex, UV + TIME * wpo_speed * wpo_panner, 0.0).r;
		float s = sin(-VERTEX.x + n) * wpo_intensity;
		VERTEX += wpo_axis * s * textureLod(wpo_mask_tex, UV, 0.0).r;
	}
}

vec2 avatar_spin(vec2 uv, vec2 center, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	uv -= center;
	return vec2(uv.x * c - uv.y * s, uv.x * s + uv.y * c) + center;
}
#endif

void fragment() {
	vec4 alb = texture(albedo_tex, UV);
#ifdef AVATAR_FX
	if (use_back_tex && !FRONT_FACING) {
		alb = texture(back_tex, UV);
	}
#endif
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
#ifdef AVATAR_FX
	if (albedo_tex_power != 1.0) {
		ALBEDO = albedo_out(pow(a, vec3(albedo_tex_power)) * lit_w);
	}
	if (base_tex_power != 1.0) {
		e += (pow(a, vec3(base_tex_power)) - a) * flat_w;
	}
	if (emission_tex_strength != 0.0) {
		vec2 euv = UV + texture(distort_tex, UV + TIME * vec2(0.25, 0.0)).rg * distort_strength;
		e += src_linear(texture(emission_tex, euv * emission_tex_tiling + TIME * emission_tex_scroll).rgb)
				* texture(emission_mask_tex, UV).r * emission_tex_strength;
	}
	if (star_strength != 0.0) {
		// 溶解子图快照里没有，按常见写法：溶解值从 0 走到 1，贴图 R 比它大 1/3 以上的地方全亮。
		float d = clamp((texture(star_dissolve_tex, UV).r - fract(TIME * star_speed)) * 3.0, 0.0, 1.0);
		vec3 star = src_linear(star_color.rgb) * clamp(texture(star_tex, UV).a * d, 0.0, 1.0) * star_strength;
		ALBEDO = albedo_out((a + star) * lit_w);
		e += star;
	}
	if (star_spin_strength != 0.0) {
		vec4 s1 = texture(star_spin_tex, avatar_spin(UV, vec2(0.65, 0.85), -star_spin_speeds.x * TIME));
		vec4 s2 = texture(star_spin_tex2, avatar_spin(UV, vec2(0.2, 0.65), -star_spin_speeds.y * TIME));
		e += src_linear(s1.rgb + s2.rgb) * star_spin_strength;
	}
	e += src_linear(mask_color.rgb) * texture(mask_tex, UV).g;
	if (alpha_value >= 0.0) {
		alb.a = alpha_value;
	}
#endif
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

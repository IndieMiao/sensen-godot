class_name AvatarMaterialFactory
extends RefCounted

const SHADER := preload("res://modules/avatar/shaders/avatar_toon.gdshader")
## SEN-C-454：Unity DonutAvatar 的透明、双面、镂空变体。键是 "<blend>" 或 "<blend>_double"，blend 是
## opaque / alpha / clip（tools/unity_export/materials.py 从 shadergraph 的表面类型、正反面、镂空读出来）。
## 变体用到才加载（不 preload）：哪个场景引用了这个类，也不会顺带把用不到的着色器都载进来。
const SHADERS := {
	"opaque": "res://modules/avatar/shaders/avatar_toon.gdshader",
	"opaque_double": "res://modules/avatar/shaders/avatar_toon_double.gdshader",
	"alpha": "res://modules/avatar/shaders/avatar_toon_alpha.gdshader",
	"alpha_double": "res://modules/avatar/shaders/avatar_toon_alpha_double.gdshader",
	"clip": "res://modules/avatar/shaders/avatar_toon_clip.gdshader",
	"clip_double": "res://modules/avatar/shaders/avatar_toon_clip_double.gdshader",
}
const TEXTURE_KEYS := ["albedo_tex", "ao_tex"]
## 与 avatar_toon.gdshaderinc 的 uniform 名一一对应；由 tools/unity_export/materials.py
## 的 FLOAT_MAP 从 Unity .mat 抽出。2026-09-01 起按 URP Lit 真实语义命名
## （smoothness/diffuse_strength），不再有 shadow_value/shadow_softness——
## 那两个是把 Unity PBR 参数错当成 toon ramp 参数的产物。
## rim_power 起是 SEN-C-454 的边光、ORM 参数（materials.material_params）。
const FLOAT_KEYS := ["ao_strength", "smoothness", "diffuse_strength",
	"emission_strength", "rim_strength", "rim_power", "rim_tex_strength", "mask_emission", "metallic",
	"occlusion_strength", "alpha_scissor"]
const COLOR_KEYS := ["rim_color"]
const BOOL_KEYS := ["metallic_from_tex", "roughness_from_tex"]

## params："blend"（opaque/alpha/clip，缺省 opaque）、"double_sided"（缺省 false），其余是 uniform：
## 贴图（Texture2D 或 res:// 路径）、数值、颜色（Color 或 [r, g, b, a]）、开关。不认识的键忽略。
static func create(params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader_for(String(params.get("blend", "opaque")), bool(params.get("double_sided", false)))
	for key in TEXTURE_KEYS:
		if not params.has(key):
			continue
		var v = params[key]
		if v is String:
			v = load(v)
		if v is Texture2D:
			m.set_shader_parameter(key, v)
	for key in FLOAT_KEYS:
		if params.has(key):
			m.set_shader_parameter(key, float(params[key]))
	for key in COLOR_KEYS:
		if not params.has(key):
			continue
		var c = params[key]
		if c is Array and c.size() >= 3:
			c = Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]) if c.size() > 3 else 1.0)
		if c is Color:
			m.set_shader_parameter(key, c)
	for key in BOOL_KEYS:
		if params.has(key):
			m.set_shader_parameter(key, bool(params[key]))
	return m

## 混合方式和正反面对应的着色器；不认识的混合方式按不透明。
static func shader_for(blend: String, double_sided: bool) -> Shader:
	var key := blend if SHADERS.has(blend) else "opaque"
	if double_sided:
		key += "_double"
	return SHADER if key == "opaque" else load(SHADERS[key]) as Shader

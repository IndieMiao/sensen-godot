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
## SEN-C-460：第四批各包自带着色器。"fx" 是主着色器加 AVATAR_FX 一段（顶点飘动、自发光贴图、星星等），同样分
## 混合方式和正反面；"crystal" 是水晶（只有不透明单面，skin87/88 的材质都是这样）。
const FX_SHADERS := {
	"opaque": "res://modules/avatar/shaders/avatar_toon_fx.gdshader",
	"opaque_double": "res://modules/avatar/shaders/avatar_toon_fx_double.gdshader",
	"alpha": "res://modules/avatar/shaders/avatar_toon_fx_alpha.gdshader",
	"alpha_double": "res://modules/avatar/shaders/avatar_toon_fx_alpha_double.gdshader",
	"clip": "res://modules/avatar/shaders/avatar_toon_fx_clip.gdshader",
	"clip_double": "res://modules/avatar/shaders/avatar_toon_fx_clip_double.gdshader",
}
const CRYSTAL_SHADER := "res://modules/avatar/shaders/avatar_crystal.gdshader"
const CRYSTAL_ENV := "res://modules/avatar/shaders/crystal_env.png"
## 粒子特效的绘制材质（SEN-C-460），键是 Unity 粒子材质的混合方式：add 叠加、mix 半透明。
const PARTICLE_SHADERS := {
	"add": "res://modules/avatar/shaders/avatar_fx_particle_add.gdshader",
	"mix": "res://modules/avatar/shaders/avatar_fx_particle_mix.gdshader",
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
## SEN-C-460 的参数：只在 fx、crystal 着色器里有，配方里有才设（已迁部件的配方一个都没有）。
const FX_TEXTURE_KEYS := ["wpo_noise_tex", "wpo_mask_tex", "emission_tex", "emission_mask_tex", "distort_tex",
	"back_tex", "star_tex", "star_dissolve_tex", "star_spin_tex", "star_spin_tex2", "mask_tex", "orme_tex", "env_tex"]
const FX_FLOAT_KEYS := ["wpo_intensity", "wpo_speed", "base_tex_power", "albedo_tex_power", "emission_tex_strength",
	"distort_strength", "star_strength", "star_speed", "star_spin_strength", "alpha_value", "fresnel_power", "smooth_amount", "ao_add",
	"metallic_add", "cube_intensity", "reflect_amount", "refract_amount", "emission_intensity", "final_intensity"]
const FX_COLOR_KEYS := ["star_color", "mask_color", "tint", "emission_color", "fresnel_color"]
const FX_VECTOR_KEYS := ["wpo_axis", "wpo_panner", "emission_tex_tiling", "emission_tex_scroll", "star_spin_speeds"]
const FX_BOOL_KEYS := ["use_back_tex"]

## params："shader"（toon / fx / crystal，缺省 toon）、"blend"（opaque/alpha/clip，缺省 opaque）、"double_sided"
## （缺省 false），其余是 uniform：贴图（Texture2D 或 res:// 路径）、数值、颜色（Color 或 [r, g, b, a]）、向量（数组）、
## 开关。不认识的键忽略。
static func create(params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var kind := String(params.get("shader", "toon"))
	var blend := String(params.get("blend", "opaque"))
	var double_sided := bool(params.get("double_sided", false))
	if kind == "crystal":
		m.shader = load(CRYSTAL_SHADER) as Shader
	elif kind == "fx":
		m.shader = fx_shader_for(blend, double_sided)
	else:
		m.shader = shader_for(blend, double_sided)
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
	if kind == "fx" or kind == "crystal":
		_set_fx_params(m, params)
		if kind == "crystal" and not params.has("env_tex"):
			m.set_shader_parameter("env_tex", load(CRYSTAL_ENV))
	return m

static func _set_fx_params(m: ShaderMaterial, params: Dictionary) -> void:
	for key in FX_TEXTURE_KEYS:
		var v = params.get(key)
		if v is String:
			v = load(v)
		if v is Texture2D:
			m.set_shader_parameter(key, v)
	for key in FX_FLOAT_KEYS:
		if params.has(key):
			m.set_shader_parameter(key, float(params[key]))
	for key in FX_COLOR_KEYS:
		var c = params.get(key)
		if c is Array and c.size() >= 3:
			m.set_shader_parameter(key, Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]) if c.size() > 3 else 1.0))
		elif c is Color:
			m.set_shader_parameter(key, c)
	for key in FX_VECTOR_KEYS:
		var a = params.get(key)
		if a is Array and a.size() == 2:
			m.set_shader_parameter(key, Vector2(float(a[0]), float(a[1])))
		elif a is Array and a.size() == 3:
			m.set_shader_parameter(key, Vector3(float(a[0]), float(a[1]), float(a[2])))
	for key in FX_BOOL_KEYS:
		if params.has(key):
			m.set_shader_parameter(key, bool(params[key]))

## 粒子特效的绘制材质（SEN-C-460）："blend"（add/mix，缺省 add）、"texture"（Texture2D 或 res:// 路径）、"color"、
## "intensity"、"alpha_from_red"、"color_from_texture"、"vertex_color_power"、"facing"（billboard 朝相机 / mesh 按粒子
## 朝向）、"anim"（[横帧数, 竖帧数]）。
static func particle(params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(PARTICLE_SHADERS.get(String(params.get("blend", "add")), PARTICLE_SHADERS["add"])) as Shader
	var tex = params.get("texture")
	if tex is String and tex != "":
		tex = load(tex)
	if tex is Texture2D:
		m.set_shader_parameter("fx_tex", tex)
	var c = params.get("color")
	if c is Array and c.size() >= 3:
		m.set_shader_parameter("fx_color", Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]) if c.size() > 3 else 1.0))
	if params.has("intensity"):
		m.set_shader_parameter("fx_intensity", float(params.intensity))
	if params.has("alpha_from_red"):
		m.set_shader_parameter("alpha_from_red", bool(params.alpha_from_red))
	if params.has("color_from_texture"):
		m.set_shader_parameter("color_from_texture", bool(params.color_from_texture))
	if params.has("vertex_color_power"):
		m.set_shader_parameter("vertex_color_power", int(params.vertex_color_power))
	m.set_shader_parameter("facing", 1 if String(params.get("facing", "billboard")) == "mesh" else 0)
	var anim = params.get("anim")
	if anim is Array and anim.size() == 2:
		m.set_shader_parameter("anim_h_frames", int(anim[0]))
		m.set_shader_parameter("anim_v_frames", int(anim[1]))
	return m

## 混合方式和正反面对应的着色器；不认识的混合方式按不透明。
static func shader_for(blend: String, double_sided: bool) -> Shader:
	var key := blend if SHADERS.has(blend) else "opaque"
	if double_sided:
		key += "_double"
	return SHADER if key == "opaque" else load(SHADERS[key]) as Shader

## SEN-C-460：AVATAR_FX 那一组变体，选法同 shader_for。
static func fx_shader_for(blend: String, double_sided: bool) -> Shader:
	var key := blend if FX_SHADERS.has(blend) else "opaque"
	if double_sided:
		key += "_double"
	return load(FX_SHADERS[key]) as Shader

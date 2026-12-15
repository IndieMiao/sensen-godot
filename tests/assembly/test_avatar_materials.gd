extends GdUnitTestSuite
## SEN-C-454：Unity DonutAvatar 的透明、双面、镂空、边光、ORM 变体（modules/avatar/shaders/avatar_toon*.gdshader，
## 逻辑在 avatar_toon.gdshaderinc）。放在 assembly 套件里：所有角色都用这几个着色器，合并检查要跑到。

const VARIANTS := ["avatar_toon", "avatar_toon_double", "avatar_toon_alpha", "avatar_toon_alpha_double",
	"avatar_toon_clip", "avatar_toon_clip_double"]

## 无头的占位渲染器也会把着色器语言整段编译一遍（编不过时打 SHADER ERROR、参数表是空的），所以参数表齐全就说明
## 每个变体都编得过；主着色器一编不过，所有角色都画不出来。
func test_every_variant_compiles() -> void:
	for f in VARIANTS:
		var shader: Shader = load("res://modules/avatar/shaders/%s.gdshader" % f)
		var names := []
		for u in shader.get_shader_uniform_list():
			names.append(String(u.name))
		for p in ["albedo_tex", "ao_tex", "smoothness", "rim_color", "rim_power", "rim_tex_strength", "mask_emission",
				"metallic", "metallic_from_tex", "roughness_from_tex", "occlusion_strength"]:
			assert_array(names).contains([p])
		assert_bool(names.has("alpha_scissor")).is_equal(f.contains("_clip"))

## SEN-C-454：透明、双面、镂空各是一个着色器文件（render_mode 只能写死），逻辑都在同一份 include。
func test_blend_and_sides_pick_the_variant() -> void:
	var cases := {
		["opaque", false]: ["avatar_toon.gdshader", "cull_back", ""],
		["opaque", true]: ["avatar_toon_double.gdshader", "cull_disabled", ""],
		["alpha", false]: ["avatar_toon_alpha.gdshader", "blend_mix, cull_back", "#define AVATAR_ALPHA"],
		["alpha", true]: ["avatar_toon_alpha_double.gdshader", "blend_mix, cull_disabled", "#define AVATAR_ALPHA"],
		["clip", false]: ["avatar_toon_clip.gdshader", "cull_back", "#define AVATAR_CLIP"],
		["clip", true]: ["avatar_toon_clip_double.gdshader", "cull_disabled", "#define AVATAR_CLIP"],
	}
	for key in cases:
		var want: Array = cases[key]
		var m := AvatarMaterialFactory.create({"blend": key[0], "double_sided": key[1]})
		assert_str(m.shader.resource_path).is_equal("res://modules/avatar/shaders/" + want[0])
		var code := FileAccess.get_file_as_string(m.shader.resource_path)
		assert_str(code).contains("render_mode %s" % want[1])
		if want[2] != "":
			assert_str(code).contains(want[2])
		else:
			assert_str(code).not_contains("#define AVATAR_")
	# 没写混合方式的（所有已迁部件的配方）和不认识的，都是原来的不透明单面。
	assert_object(AvatarMaterialFactory.create({}).shader).is_same(AvatarMaterialFactory.SHADER)
	assert_object(AvatarMaterialFactory.create({"blend": "additive"}).shader).is_same(AvatarMaterialFactory.SHADER)

func test_factory_sets_rim_and_orm_params() -> void:
	var m := AvatarMaterialFactory.create({"blend": "clip", "double_sided": true, "rim_color": [1.1, 2.35, 1.9, 1.0],
		"rim_power": 2.25, "rim_tex_strength": 0.4, "mask_emission": 0.5, "metallic": 1.0, "occlusion_strength": 1.0,
		"metallic_from_tex": true, "roughness_from_tex": true})
	var c: Color = m.get_shader_parameter("rim_color")
	assert_float(c.g).is_equal_approx(2.35, 0.001)
	assert_float(m.get_shader_parameter("rim_power")).is_equal_approx(2.25, 0.001)
	assert_float(m.get_shader_parameter("rim_tex_strength")).is_equal_approx(0.4, 0.001)
	assert_float(m.get_shader_parameter("mask_emission")).is_equal_approx(0.5, 0.001)
	assert_float(m.get_shader_parameter("metallic")).is_equal_approx(1.0, 0.001)
	assert_float(m.get_shader_parameter("occlusion_strength")).is_equal_approx(1.0, 0.001)
	assert_bool(m.get_shader_parameter("metallic_from_tex")).is_true()
	assert_bool(m.get_shader_parameter("roughness_from_tex")).is_true()

## 新加的参数默认什么都不加：主着色器的材质（已迁的全部部件，都不设这些参数）画出来和以前一样。
func test_new_params_default_to_nothing() -> void:
	var inc := FileAccess.get_file_as_string("res://modules/avatar/shaders/avatar_toon.gdshaderinc")
	for line in ["uniform vec4 rim_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);",
			"uniform float rim_tex_strength : hint_range(0.0, 4.0) = 0.0;",
			"uniform float mask_emission : hint_range(0.0, 4.0) = 0.0;",
			"uniform float metallic : hint_range(0.0, 1.0) = 0.0;",
			"uniform bool metallic_from_tex = false;", "uniform bool roughness_from_tex = false;",
			"uniform float occlusion_strength : hint_range(0.0, 4.0) = 0.0;"]:
		assert_str(inc).contains(line)
	# 主着色器没有透明和镂空那两段。
	assert_str(FileAccess.get_file_as_string("res://modules/avatar/shaders/avatar_toon.gdshader")) \
		.contains("render_mode cull_back, depth_draw_opaque;").not_contains("#define")

## 已迁的部件（内置清单和第一批各包）材质都还是主着色器、没有新参数：这张卡不改它们的 .res。第二批（SEN-C-455）
## 的包按 Unity 着色器用了变体，不在这里查。
func test_migrated_parts_keep_the_main_shader() -> void:
	var entries: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://assets/avatar/parts_manifest.json")) as Dictionary).parts
	var batch1: Array = (JSON.parse_string(FileAccess.get_file_as_string("res://tools/unity_export/batch1.json")) as Dictionary).dirs
	var first := batch1.map(func(d): return String(d).to_lower())
	for pack in DirAccess.get_directories_at("res://assets/avatar/packs"):
		if not first.has(pack):
			continue
		var path := "res://assets/avatar/packs/%s/parts_manifest.json" % pack
		if FileAccess.file_exists(path):
			entries.append_array((JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary).parts.slice(0, 2))
	var checked := 0
	for e in entries:
		var def := load(String(e.res)) as AvatarPartDef
		if def == null or def.mesh == null:
			continue
		for s in def.mesh.get_surface_count():
			var mat := def.mesh.surface_get_material(s) as ShaderMaterial
			assert_object(mat).is_not_null()
			assert_object(mat.shader).is_same(AvatarMaterialFactory.SHADER)
			for p in ["rim_color", "rim_tex_strength", "mask_emission", "metallic", "metallic_from_tex",
					"roughness_from_tex", "occlusion_strength"]:
				assert_that(mat.get_shader_parameter(p)).is_null()
			checked += 1
	assert_int(checked).is_greater(60)

## SEN-C-455 第二批：透明、双面、镂空、ORM 的部件 .res 里确实用了对应的变体和参数（真机核对的那几件）。
func test_second_batch_parts_use_the_variants() -> void:
	var cases := {
		"glass/parts/glass37.res": "avatar_toon_alpha.gdshader",
		"skin05/parts/cloth5_2.res": "avatar_toon_double.gdshader",
		"skin89/parts/cloth88.res": "avatar_toon_clip_double.gdshader",
		"skin61/parts/hairhat73.res": "avatar_toon_alpha.gdshader",
		"skin104/parts/cloth105.res": "avatar_toon.gdshader",
	}
	for res in cases:
		var def := load("res://assets/avatar/packs/" + res) as AvatarPartDef
		assert_object(def).is_not_null()
		var mat := _first_material(def)
		assert_object(mat).is_not_null()
		assert_str(mat.shader.resource_path.get_file()).is_equal(cases[res])
	# ORM：遮蔽只算 ORM 的 R × occlusion_strength 一道，主着色器那道 ao_strength 关掉（SEN-C-455#6）。
	var orm := _first_material(load("res://assets/avatar/packs/skin104/parts/cloth105.res") as AvatarPartDef)
	assert_float(orm.get_shader_parameter("occlusion_strength")).is_equal_approx(1.0, 0.001)
	assert_float(orm.get_shader_parameter("ao_strength")).is_equal_approx(0.0, 0.001)
	assert_bool(orm.get_shader_parameter("metallic_from_tex")).is_true()
	var rim: Color = _first_material(load("res://assets/avatar/packs/skin89/parts/cloth88.res") as AvatarPartDef) \
		.get_shader_parameter("rim_color")
	assert_float(rim.g).is_greater(0.5)

## 蒙皮件的材质在网格上，挂点件的在部件场景的网格节点上。
func _first_material(def: AvatarPartDef) -> ShaderMaterial:
	if def.mesh != null:
		return def.mesh.surface_get_material(0) as ShaderMaterial
	var root := def.scene.instantiate()
	var mesh := root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mat := mesh.mesh.surface_get_material(0) as ShaderMaterial
	root.free()
	return mat

## SEN-C-460 第四批：AVATAR_FX 变体（主着色器加顶点飘动、自发光贴图、星星等）、水晶、粒子特效的着色器都编得过，参数齐全。
const FX_VARIANTS := ["avatar_toon_fx", "avatar_toon_fx_double", "avatar_toon_fx_alpha", "avatar_toon_fx_alpha_double",
	"avatar_toon_fx_clip", "avatar_toon_fx_clip_double"]

func _uniforms(path: String) -> Array:
	var names := []
	for u in (load(path) as Shader).get_shader_uniform_list():
		names.append(String(u.name))
	return names

func test_fx_crystal_and_particle_shaders_compile() -> void:
	for f in FX_VARIANTS:
		var names := _uniforms("res://modules/avatar/shaders/%s.gdshader" % f)
		for p in ["albedo_tex", "rim_color", "wpo_noise_tex", "wpo_mask_tex", "wpo_intensity", "wpo_axis",
				"base_tex_power", "albedo_tex_power", "emission_tex", "emission_tex_scroll", "distort_tex", "back_tex",
				"use_back_tex", "star_tex", "star_dissolve_tex", "star_color", "star_spin_tex", "star_spin_tex2",
				"mask_tex", "mask_color", "alpha_value"]:
			assert_array(names).contains([p])
		assert_bool(names.has("alpha_scissor")).is_equal(f.contains("_clip"))
	assert_array(_uniforms(AvatarMaterialFactory.CRYSTAL_SHADER)).contains(["albedo_tex", "orme_tex", "env_tex", "tint",
		"fresnel_color", "smooth_amount", "cube_intensity", "refract_amount", "final_intensity"])
	for blend in AvatarMaterialFactory.PARTICLE_SHADERS:
		assert_array(_uniforms(AvatarMaterialFactory.PARTICLE_SHADERS[blend])).contains(["fx_tex", "fx_color",
			"fx_intensity", "alpha_from_red", "color_from_texture", "vertex_color_power", "facing", "anim_h_frames",
			"anim_v_frames"])

## 主着色器和 SEN-C-454 的六个变体里没有 AVATAR_FX 那一段：已迁部件画法和开销都不变。
func test_fx_section_only_in_fx_variants() -> void:
	for f in VARIANTS:
		assert_str(FileAccess.get_file_as_string("res://modules/avatar/shaders/%s.gdshader" % f)).not_contains("AVATAR_FX")
		assert_array(_uniforms("res://modules/avatar/shaders/%s.gdshader" % f)).not_contains(["wpo_intensity"])
	for f in FX_VARIANTS:
		var code := FileAccess.get_file_as_string("res://modules/avatar/shaders/%s.gdshader" % f)
		assert_str(code).contains("#define AVATAR_FX")
		var plain := FileAccess.get_file_as_string("res://modules/avatar/shaders/%s.gdshader" % f.replace("_fx", ""))
		# 正反面和混合方式和同名的非 fx 变体一样
		assert_str(code.get_slice("render_mode", 1).get_slice(";", 0)).is_equal(plain.get_slice("render_mode", 1).get_slice(";", 0))

func test_factory_builds_fx_crystal_and_particle_materials() -> void:
	var m := AvatarMaterialFactory.create({"shader": "fx", "blend": "alpha", "double_sided": true, "wpo_intensity": 0.03,
		"wpo_speed": 0.25, "wpo_axis": [-0.0, 1.0, 1.0], "emission_tex_scroll": [-0.55, 0.55], "use_back_tex": true,
		"star_color": [0.0, 2.06, 7.92, 1.0], "wpo_noise_tex": "res://modules/avatar/shaders/wpo_noise.png",
		"smoothness": 0.1})
	assert_str(m.shader.resource_path.get_file()).is_equal("avatar_toon_fx_alpha_double.gdshader")
	assert_float(m.get_shader_parameter("wpo_intensity")).is_equal_approx(0.03, 0.0001)
	assert_vector(m.get_shader_parameter("wpo_axis")).is_equal(Vector3(0, 1, 1))
	assert_vector(m.get_shader_parameter("emission_tex_scroll")).is_equal(Vector2(-0.55, 0.55))
	assert_bool(m.get_shader_parameter("use_back_tex")).is_true()
	assert_float((m.get_shader_parameter("star_color") as Color).b).is_equal_approx(7.92, 0.001)
	assert_object(m.get_shader_parameter("wpo_noise_tex")).is_not_null()
	assert_float(m.get_shader_parameter("smoothness")).is_equal_approx(0.1, 0.0001)
	# fx 的参数只在 fx / crystal 着色器上设：主着色器的配方带了也不管（已迁部件的配方都没有）
	assert_that(AvatarMaterialFactory.create({"wpo_intensity": 1.0}).get_shader_parameter("wpo_intensity")).is_null()
	var c := AvatarMaterialFactory.create({"shader": "crystal", "cube_intensity": 2.9, "tint": [1, 1, 1, 0]})
	assert_str(c.shader.resource_path).is_equal(AvatarMaterialFactory.CRYSTAL_SHADER)
	assert_float(c.get_shader_parameter("cube_intensity")).is_equal_approx(2.9, 0.001)
	assert_str((c.get_shader_parameter("env_tex") as Texture2D).resource_path).is_equal(AvatarMaterialFactory.CRYSTAL_ENV)
	var p := AvatarMaterialFactory.particle({"blend": "mix", "texture": "res://modules/avatar/shaders/fx_dot.png",
		"color": [0.2, 0.57, 0.9, 1.0], "intensity": 10.0, "alpha_from_red": true, "facing": "mesh", "anim": [6, 6],
		"color_from_texture": false, "vertex_color_power": 2})
	assert_str(p.shader.resource_path).is_equal(AvatarMaterialFactory.PARTICLE_SHADERS["mix"])
	assert_float(p.get_shader_parameter("fx_intensity")).is_equal_approx(10.0, 0.001)
	assert_int(p.get_shader_parameter("facing")).is_equal(1)
	assert_int(p.get_shader_parameter("anim_h_frames")).is_equal(6)
	assert_bool(p.get_shader_parameter("alpha_from_red")).is_true()
	assert_bool(p.get_shader_parameter("color_from_texture")).is_false()
	assert_int(p.get_shader_parameter("vertex_color_power")).is_equal(2)
	assert_str(AvatarMaterialFactory.particle({}).shader.resource_path).is_equal(AvatarMaterialFactory.PARTICLE_SHADERS["add"])

## SEN-C-856：平涂映射表（avatar_finish.FLAT）覆盖每个 avatar_toon* 变体和水晶，单面的 fx_alpha、fx_clip 也在内，远端包用到
## 哪一种都换成平涂，不退回标准光照；平涂版的正反面、混合方式和原着色器一样，只多 AVATAR_FLAT。
func test_flat_finish_maps_every_toon_variant() -> void:
	var flat: Dictionary = load("res://modules/avatar/shaders/avatar_finish.gd").FLAT
	var dir := "res://modules/avatar/shaders"
	var toon := Array(DirAccess.get_files_at(dir)).filter(func(f: String) -> bool:
		return f.get_extension() == "gdshader" and (f.begins_with("avatar_toon") or f == "avatar_crystal.gdshader"))
	assert_int(toon.size()).is_equal(13)
	for f in toon:
		var path: String = dir.path_join(f)
		assert_bool(flat.has(path)).override_failure_message(path).is_true()
		var painted := (flat[path] as Shader).code
		var source := FileAccess.get_file_as_string(path)
		assert_str(painted).contains("#define AVATAR_FLAT")
		assert_str(painted.get_slice("render_mode", 1).get_slice(";", 0)).override_failure_message(path) \
			.is_equal(source.get_slice("render_mode", 1).get_slice(";", 0))
		for define in ["AVATAR_ALPHA", "AVATAR_CLIP", "AVATAR_FX"]:
			assert_bool(painted.contains("#define " + define)).override_failure_message("%s %s" % [path, define]) \
				.is_equal(source.contains("#define " + define))

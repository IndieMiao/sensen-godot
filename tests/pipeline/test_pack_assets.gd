extends GdUnitTestSuite
## The converted on-demand pack parts (SEN-C-429, tools/unity_export/convert.py --batch + extract_parts.gd): each
## pack's manifest names parts that load, keep their files inside the pack's directory (the whole directory becomes
## one downloadable pack and is left out of every package) and carry a colour texture.

const MANIFEST := "res://assets/avatar/parts_manifest.json"

func _packs() -> Dictionary:
	var out := {}
	for path in PartCatalog.pack_manifests():
		out[path.get_base_dir()] = JSON.parse_string(FileAccess.get_file_as_string(path))
	return out

func test_each_pack_manifest_names_its_own_parts() -> void:
	var builtin := {}
	for p in JSON.parse_string(FileAccess.get_file_as_string(MANIFEST)).parts:
		builtin[p.id] = true
	var seen := {}
	var packs := _packs()
	assert_int(packs.size()).is_greater(0)
	for dir in packs:
		var data: Dictionary = packs[dir]
		var pack: String = dir.get_file()
		assert_str(str(data.pack)).is_equal(pack)
		assert_int(data.parts.size()).override_failure_message(dir).is_greater(0)
		for p in data.parts:
			assert_str(str(p.pack)).is_equal(pack)
			assert_bool(str(p.res).begins_with(dir + "/parts/")).override_failure_message(p.res).is_true()
			assert_str(str(p.thumb)).is_empty()
			assert_bool(builtin.has(p.id) or seen.has(p.id)).override_failure_message(p.id).is_false()
			assert_str(str(p.unity_guid)).has_length(32)
			seen[p.id] = true

func test_every_pack_part_loads_with_a_colour_texture_from_its_pack() -> void:
	var packs := _packs()
	for dir in packs:
		for p in packs[dir].parts:
			var def := load(str(p.res)) as AvatarPartDef
			assert_object(def).override_failure_message(str(p.res)).is_not_null()
			if def == null:
				continue
			assert_str(def.id).is_equal(str(p.id))
			assert_str(String(def.slot)).is_equal(str(p.slot))
			var meshes: Array[Mesh] = []
			if def.attach == "mesh":
				assert_object(def.mesh).is_not_null()
				assert_object(def.skin).override_failure_message(p.id).is_not_null()
				meshes.append(def.mesh)
			else:
				assert_object(def.scene).is_not_null()
				var inst: Node = (def.scene as PackedScene).instantiate()
				var found := inst.find_children("*", "MeshInstance3D", true, false)
				# A socket part bakes only its own meshes, never a whole outfit FBX (cf. test_converted_assets). A
				# particles-only one (SEN-C-460: skin29 pocketBag2, skin30 pocketBag3) has none.
				if found.is_empty():
					assert_array(inst.find_children("*", "GPUParticles3D", true, false)).override_failure_message(
						p.id).is_not_empty()
				else:
					assert_int(found.size()).override_failure_message(p.id).is_between(1, 3)
				for mi in found:
					meshes.append((mi as MeshInstance3D).mesh)
				inst.free()
			for mesh in meshes:
				for s in mesh.get_surface_count():
					var mat := mesh.surface_get_material(s) as ShaderMaterial
					assert_object(mat).override_failure_message(p.id).is_not_null()
					var tex: Texture2D = mat.get_shader_parameter("albedo_tex") as Texture2D if mat else null
					assert_object(tex).override_failure_message("%s: 没有颜色贴图" % p.id).is_not_null()
					if tex:
						assert_bool(tex.resource_path.begins_with(dir + "/source/")).override_failure_message(
							"%s: %s" % [p.id, tex.resource_path]).is_true()

## SEN-C-457 第三批：自带骨骼的挂件（配方 tier 1）部件场景里带自己的骨架和一段循环、自动播放的待机动画，动画轨道都指到
## 这副骨架上的骨骼。第三批里 40 件，第四批（SEN-C-461）4 件，其余挂点件没有动画。
func test_rigged_pack_parts_carry_their_skeleton_and_looping_idle() -> void:
	var packs := _packs()
	var rigged := 0
	for dir in packs:
		for p in packs[dir].parts:
			if p.attach != "socket":
				continue
			var def := load(str(p.res)) as AvatarPartDef
			var inst: Node = (def.scene as PackedScene).instantiate()
			var players := inst.find_children("*", "AnimationPlayer", true, false)
			if int(p.tier) != 1:
				assert_array(players).override_failure_message(p.id).is_empty()
				inst.free()
				continue
			rigged += 1
			assert_int(players.size()).override_failure_message(p.id).is_equal(1)
			var player := players[0] as AnimationPlayer
			assert_str(player.autoplay).override_failure_message(p.id).is_equal("idle")
			var idle := player.get_animation("idle")
			assert_int(idle.loop_mode).override_failure_message(p.id).is_equal(Animation.LOOP_LINEAR)
			assert_float(idle.length).override_failure_message(p.id).is_greater(0.5)
			assert_int(idle.get_track_count()).override_failure_message(p.id).is_greater(0)
			var skel := inst.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
			for t in idle.get_track_count():
				var path := idle.track_get_path(t)
				assert_str(String(path.get_concatenated_names())).is_equal(String(skel.name))
				assert_int(skel.find_bone(String(path.get_concatenated_subnames()))).override_failure_message(
					"%s: %s" % [p.id, path]).is_not_equal(-1)
			inst.free()
	assert_int(rigged).is_equal(44)

## SEN-C-457：tools/unity_export/overrides.json 指定双面的部件（伞面、巫师帽这类从上面或正面看是背面的单面壳），
## 部件里每块面的材质都用双面着色器。
func test_double_sided_overrides_draw_both_faces() -> void:
	var overrides: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/unity_export/overrides.json"))
	var wanted := {}
	for id in overrides:
		if overrides[id] is Dictionary and overrides[id].get("double_sided", false):
			wanted[id] = true
	assert_array(wanted.keys()).contains(["backpack40", "backpack49", "hairhat81", "hairhat82"])
	var checked := 0
	var packs := _packs()
	for dir in packs:
		for p in packs[dir].parts:
			if not wanted.has(p.id):
				continue
			checked += 1
			var def := load(str(p.res)) as AvatarPartDef
			var meshes: Array[Mesh] = []
			if def.attach == "mesh":
				meshes.append(def.mesh)
			else:
				var inst: Node = (def.scene as PackedScene).instantiate()
				for mi in inst.find_children("*", "MeshInstance3D", true, false):
					meshes.append((mi as MeshInstance3D).mesh)
				inst.free()
			assert_array(meshes).override_failure_message(p.id).is_not_empty()
			for mesh in meshes:
				for s in mesh.get_surface_count():
					var mat := mesh.surface_get_material(s) as ShaderMaterial
					assert_str(mat.shader.resource_path).override_failure_message(p.id).ends_with("_double.gdshader")
	assert_int(checked).is_equal(wanted.size())

## SEN-C-461：overrides.json 按面指定材质的多材质件，每块面用指定的颜色贴图（null 是按文件名认出的那块）；带附带模型的
## 挂件（skin87 hairHat100 是头发加一圈水晶）两个模型都在部件场景里。
func test_surface_and_extra_model_overrides() -> void:
	var overrides: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/unity_export/overrides.json"))
	var checked := 0
	var packs := _packs()
	for dir in packs:
		for p in packs[dir].parts:
			var ov = overrides.get(p.id)
			if not (ov is Dictionary and (ov.has("surfaces") or ov.has("extra_models"))):
				continue
			checked += 1
			var def := load(str(p.res)) as AvatarPartDef
			var meshes: Array[Mesh] = []
			if def.attach == "mesh":
				meshes.append(def.mesh)
			else:
				var inst: Node = (def.scene as PackedScene).instantiate()
				for mi in inst.find_children("*", "MeshInstance3D", true, false):
					meshes.append((mi as MeshInstance3D).mesh)
				inst.free()
			# 主模型一个网格，每个附带模型一个；面比指定的多时，多出来的用最后一个（同 extract_parts.gd）。
			var specs: Array = [ov.get("surfaces", [null])]
			for extra in ov.get("extra_models", []):
				specs.append(extra.surfaces)
			assert_int(meshes.size()).override_failure_message(p.id).is_equal(specs.size())
			for m in mini(meshes.size(), specs.size()):
				var list: Array = specs[m]
				if m == 0 and ov.has("surfaces"):
					assert_int(meshes[0].get_surface_count()).override_failure_message(p.id).is_equal(list.size())
				for s in meshes[m].get_surface_count():
					var spec = list[mini(s, list.size() - 1)]
					var tex := (meshes[m].surface_get_material(s) as ShaderMaterial).get_shader_parameter("albedo_tex") as Texture2D
					assert_object(tex).override_failure_message(p.id).is_not_null()
					if spec is Dictionary and tex:
						assert_str(tex.resource_path).override_failure_message(p.id).ends_with("/" + String(spec.albedo).get_file())
	assert_int(checked).is_equal(14)

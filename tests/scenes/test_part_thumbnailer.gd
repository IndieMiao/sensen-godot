extends GdUnitTestSuite
## 缩略图取景方向（SEN-C-570）：挂在背后的部件从身后拍，其它部件仍从正面拍。
## 哪些槽位挂在背后是逐件穿上量出来的（tools/dev/bag_orientation_sheet.tscn）：Backpack 71 件里 69 件中心在胸骨后方，
## 另 2 件是剑和光环；Shoulder 挂在身侧、Waist 在腰前、Sling 大多在胸前，都保持正面取景。
## SEN-C-571：部件按穿上后的朝向摆上台（骨骼挂点的件不再拍成侧面），身后取景时灯随相机转；蒙皮件按骨架摆出的位置取景，
## 纯特效件换粒子面片来拍；Sling 的 messengerbag18 系列包身挂在背后，单独从身后拍。
## SEN-C-583：Backpack 的 backpack42 光环挂在头后、正面朝前，单独从正面拍，只按网格取景。
## SEN-C-587：粒子点把取景框撑到网格长边 1.2 倍以上的件（backpack41、hairhat101、backpack42）只按网格取景，其它件不变。

const BOX := AABB(Vector3(-0.2, 0.9, -0.35), Vector3(0.4, 0.5, 0.2))


func _center() -> Vector3:
	return BOX.position + BOX.size * 0.5


## Camera3D 朝自身 -Z 看。
func _forward(t: Transform3D) -> Vector3:
	return -t.basis.z


func test_front_view_sits_on_plus_z_and_looks_toward_minus_z() -> void:
	var t := PartThumbnailer.camera_transform(BOX)
	assert_float(t.origin.z).is_greater(_center().z)
	assert_vector(_forward(t)).is_equal_approx(Vector3.FORWARD, Vector3.ONE * 1e-5)
	# 与改动前的取景完全一致：零旋转，正对包围盒中心。
	assert_vector(t.basis.get_euler()).is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-5)
	assert_float(t.origin.x).is_equal_approx(_center().x, 1e-5)
	assert_float(t.origin.y).is_equal_approx(_center().y, 1e-5)


func test_back_view_sits_on_minus_z_and_looks_toward_plus_z() -> void:
	var t := PartThumbnailer.camera_transform(BOX, true)
	assert_float(t.origin.z).is_less(_center().z)
	assert_vector(_forward(t)).is_equal_approx(Vector3.BACK, Vector3.ONE * 1e-5)
	assert_vector(t.basis.y).is_equal_approx(Vector3.UP, Vector3.ONE * 1e-5)
	assert_float(t.origin.x).is_equal_approx(_center().x, 1e-5)
	assert_float(t.origin.y).is_equal_approx(_center().y, 1e-5)


func test_back_view_is_front_view_with_the_figure_turned_around() -> void:
	## 和换装房里把人物转半圈再看是同一画面：同样距离，左右也随之互换。
	var front := PartThumbnailer.camera_transform(BOX)
	var back := PartThumbnailer.camera_transform(BOX, true)
	assert_float(absf(back.origin.z - _center().z)).is_equal_approx(front.origin.z - _center().z, 1e-5)
	# 相机右手方向：正面看是 +X，背面看是 -X。
	assert_vector(front.basis.x).is_equal_approx(Vector3.RIGHT, Vector3.ONE * 1e-5)
	assert_vector(back.basis.x).is_equal_approx(Vector3.LEFT, Vector3.ONE * 1e-5)


func test_back_worn_slots_come_from_the_slot_table() -> void:
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	assert_bool(thumber.shows_back(&"backpack")).is_true()
	# Sling（messengerBag）多斜挎在胸前，Shoulder 挂在身侧，Waist 在腰前：仍从正面拍。
	for slot in [&"body", &"eyes", &"hairHat", &"cloth", &"shoes", &"glass", &"mask", &"headset",
			&"handleft", &"handright", &"messengerBag", &"shoulderBag", &"pocketBag"]:
		assert_bool(thumber.shows_back(slot)).override_failure_message("%s 应从正面取景" % slot).is_false()
	assert_bool(thumber.shows_back(&"unknown_slot")).is_false()


func test_flag_is_read_from_slot_data_not_slot_names() -> void:
	## 换一张槽位表，同一个槽位名的取景方向跟着数据走。
	var table := AvatarSlotTable.new()
	var slot := AvatarSlotDef.new()
	slot.slot_name = &"hairHat"
	slot.thumb_from_back = true
	table.slots.append(slot)
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	thumber.slot_table = table
	assert_bool(thumber.shows_back(&"hairHat")).is_true()
	assert_bool(thumber.shows_back(&"messengerBag")).is_false()


func test_back_worn_slots_hold_parts_in_the_model_frame() -> void:
	## 从身后取景是在部件自身坐标里把相机放到 -Z。只有挂点帧与模型轴对齐时（做骨骼轴向归一化、不带授权旋转），
	## 部件自身的 -Z 才是穿上后人物的背后；bone_axes 槽位的部件按骨骼系摆放，这样翻转会拍歪。
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	var flagged := 0
	for s in table.slots:
		if not s.thumb_from_back: continue
		flagged += 1
		assert_bool(s.bone_axes).override_failure_message("%s 按骨骼系摆放" % s.slot_name).is_false()
		assert_vector(s.socket_offset_rot_deg).override_failure_message(String(s.slot_name)).is_equal(Vector3.ZERO)
	assert_int(flagged).is_equal(1)


# --- SEN-C-571：挂在骨骼上的件按穿上后的朝向拍、灯随身后取景转身、按实际位置取景 ---

const BASE_RIG := "res://assets/avatar/base/base_rig.tscn"


func _rig_skeleton() -> Skeleton3D:
	var rig: Node3D = auto_free((load(BASE_RIG) as PackedScene).instantiate())
	add_child(rig)
	var skel := rig.get_node("Skeleton3D") as Skeleton3D
	skel.reset_bone_poses()
	return skel


func test_light_turns_round_with_the_camera_from_behind() -> void:
	## 换装房看背面是人物转身、灯不动：相机系里看，身后取景的主光和正面取景时一样。
	var front := PartThumbnailer.light_basis()
	var back := PartThumbnailer.light_basis(true)
	assert_vector(front.get_euler()).is_equal_approx(PartThumbnailer.LIGHT_ROT_DEG * (PI / 180.0), Vector3.ONE * 1e-5)
	var front_cam := PartThumbnailer.camera_transform(BOX).basis
	var back_cam := PartThumbnailer.camera_transform(BOX, true).basis
	assert_vector(back_cam.inverse() * -back.z).is_equal_approx(front_cam.inverse() * -front.z, Vector3.ONE * 1e-5)
	# 主光照向背后取景时朝外的那面（-Z），而不是只照到贴背那面。
	assert_float((-back.z).z).is_greater(0.0)
	assert_float((-front.z).z).is_less(0.0)


func test_bone_axes_slots_are_posed_as_they_hang_on_the_rig() -> void:
	## 和换装房里 assembler 的挂法一样：骨骼挂点（BoneAttachment3D）→ socket 帧 → 部件。缩略图台上的朝向要与之相同。
	var skel := _rig_skeleton()
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	var bone_axes := 0
	for s in table.slots:
		if s.attach_bone.is_empty(): continue
		var bone := skel.find_bone(s.attach_bone)
		var attach: BoneAttachment3D = auto_free(BoneAttachment3D.new())
		skel.add_child(attach)
		attach.bone_name = s.attach_bone
		var frame := Node3D.new()
		frame.transform = AvatarAssembler.socket_frame(skel, bone, s)
		attach.add_child(frame)
		await get_tree().process_frame
		var worn := PartThumbnailer.worn_basis(skel, s)
		assert_bool(worn.is_equal_approx(frame.global_basis.orthonormalized())) \
			.override_failure_message("%s: %s vs %s" % [s.slot_name, worn, frame.global_basis]).is_true()
		if s.bone_axes:
			bone_axes += 1
			# 骨骼自己的轴向和模型轴不一致，不套这一层就拍成侧面。
			assert_bool(worn.is_equal_approx(Basis.IDENTITY)).override_failure_message(String(s.slot_name)).is_false()
		else:
			# 做了轴向归一化的槽位（背包、帽子、头饰等）不变：缩略图和改前一样。
			assert_bool(worn.is_equal_approx(Basis.IDENTITY)).override_failure_message(String(s.slot_name)).is_true()
	assert_int(bone_axes).is_equal(5)   # shoulderBag、messengerBag、pocketBag、handleft、handright


func test_socket_parts_stand_on_the_stage_in_their_worn_orientation() -> void:
	var skel := _rig_skeleton()
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	thumber.skeleton = skel
	var scene := PackedScene.new()
	var model := Node3D.new()
	scene.pack(model)
	model.free()
	var def := AvatarPartDef.new()
	def.attach = "socket"
	def.scene = scene
	def.offset_rot_deg = Vector3(0.0, 90.0, 0.0)
	var pocket: Node3D = auto_free(thumber._build(def, table.slot(&"pocketBag")))
	var part := pocket.get_child(0) as Node3D
	assert_bool(pocket.basis.is_equal_approx(PartThumbnailer.worn_basis(skel, table.slot(&"pocketBag")))).is_true()
	assert_vector(part.rotation_degrees).is_equal_approx(Vector3(0.0, 90.0, 0.0), Vector3.ONE * 1e-3)
	var pack: Node3D = auto_free(thumber._build(def, table.slot(&"backpack")))
	assert_bool(pack.basis.is_equal_approx(Basis.IDENTITY)).is_true()
	# 手持两个槽位也按骨骼系摆放，但 T 姿势下手骨的朝向让风车、火把只剩一条边或一团：保持改前的摆法（SEN-C-571 V-2030）。
	for hand in [&"handleft", &"handright"]:
		assert_bool(table.slot(hand).bone_axes).is_true()
		var held: Node3D = auto_free(thumber._build(def, table.slot(hand)))
		assert_bool(held.basis.is_equal_approx(Basis.IDENTITY)).override_failure_message(String(hand)).is_true()
	# 没给骨架：按部件自身坐标摆（改动前的样子）。
	thumber.skeleton = null
	var bare: Node3D = auto_free(thumber._build(def, table.slot(&"pocketBag")))
	assert_bool(bare.basis.is_equal_approx(Basis.IDENTITY)).is_true()


## 一根骨头、一个三角形的蒙皮网格：网格建在 y 0..1，骨架静止姿势把骨头放到 y=-1。
func _skinned_part() -> Node3D:
	var root: Node3D = auto_free(Node3D.new())
	var skel := Skeleton3D.new()
	skel.add_bone("b")
	skel.set_bone_rest(0, Transform3D(Basis.IDENTITY, Vector3(0.0, -1.0, 0.0)))
	skel.reset_bone_poses()
	root.add_child(skel)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	arrays[Mesh.ARRAY_BONES] = PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var skin := Skin.new()
	skin.add_named_bind("b", Transform3D.IDENTITY)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.skin = skin
	mi.skeleton = NodePath("..")
	skel.add_child(mi)
	return root


func test_skinned_parts_are_framed_where_their_skeleton_puts_them() -> void:
	## backpack17：网格自身的包围盒比骨架摆出来的位置高了近 0.9 m，按它取景主体就落到画面下方。
	var part := _skinned_part()
	add_child(part)
	assert_float(DressingCamera.merged_aabb(part).position.y).is_equal_approx(0.0, 1e-5)
	var box := PartThumbnailer.subject_box(part)
	assert_vector(box.position).is_equal_approx(Vector3(0.0, -1.0, 0.0), Vector3.ONE * 1e-5)
	assert_vector(box.size).is_equal_approx(Vector3(1.0, 1.0, 0.0), Vector3.ONE * 1e-5)


func test_worn_pose_is_switched_on_only_for_the_bag_slots() -> void:
	## 摆成穿上后朝向的只有本卡要修的 Shoulder、Sling、Waist，由槽位表的数据决定。
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	var on: Array[String] = []
	for s in table.slots:
		if s.thumb_worn_pose:
			on.append(String(s.slot_name))
	on.sort()
	assert_array(on).is_equal(["messengerBag", "pocketBag", "shoulderBag"])


func test_skinned_parts_that_sit_in_their_own_box_keep_the_old_frame() -> void:
	## hairhat37、hairhat38 这类自带骨架的帽子，蒙皮后和网格自身的包围盒大致重合：照旧按网格自身的包围盒取景，缩略图不变。
	var part := _skinned_part()
	var skel := part.get_child(0) as Skeleton3D
	skel.set_bone_rest(0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1, 0.0)))
	skel.reset_bone_poses()
	add_child(part)
	assert_bool(PartThumbnailer.subject_box(part).is_equal_approx(DressingCamera.merged_aabb(part))).is_true()


func _particles(material: Material = null) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = ParticleProcessMaterial.new()
	var quad := QuadMesh.new()
	quad.material = material
	p.draw_pass_1 = quad
	p.lifetime = 2.0
	return p


func test_effect_only_parts_stand_in_one_particle_quad_per_emitter() -> void:
	## pocketbag2/3 只有粒子：get_aabb() 为空，原来量出零大小、不出图。每个持续发射的粒子节点换一片它自己的面片来拍。
	var root: Node3D = auto_free(Node3D.new())
	var look := StandardMaterial3D.new()
	var main := _particles(look)
	main.position = Vector3(0.0, 0.8, 0.0)
	root.add_child(main)
	var burst := _particles()   # 子发射器：跟着母粒子炸开，不算
	burst.name = "Burst"
	root.add_child(burst)
	main.sub_emitter = main.get_path_to(burst)
	var once := _particles()    # 一次性的：加载时炸一下就没了
	once.one_shot = true
	root.add_child(once)
	var idle := _particles()    # 不在发射：画面上没有它
	idle.emitting = false
	root.add_child(idle)
	add_child(root)
	assert_float(DressingCamera.merged_aabb(root).get_volume()).is_equal(0.0)   # 只量到粒子节点所在的几个点
	assert_int(PartThumbnailer.stand_in_effects(root)).is_equal(1)
	for p in [main, burst, once, idle]:
		assert_bool(p.visible).is_false()
	var samples := root.find_children("*", "MeshInstance3D", false, false)
	assert_int(samples.size()).is_equal(1)
	var sample := samples[0] as MeshInstance3D
	assert_object(sample.mesh).is_same(main.draw_pass_1)
	assert_object(sample.mesh.surface_get_material(0)).is_same(look)
	assert_vector(sample.global_position).is_equal_approx(main.global_position, Vector3.ONE * 1e-5)
	var box := PartThumbnailer.subject_box(root)
	assert_vector(box.get_center()).is_equal_approx(Vector3(0.0, 0.8, 0.0), Vector3.ONE * 1e-5)
	assert_vector(box.size).is_equal_approx(Vector3(1.0, 1.0, 0.0), Vector3.ONE * 1e-5)


func test_parts_with_geometry_keep_their_particles() -> void:
	## 有网格的件（带粒子的背饰、帽子）不换：取景和改前一样，粒子照旧。
	var root: Node3D = auto_free(Node3D.new())
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	root.add_child(mesh)
	var p := _particles()
	p.position = Vector3(0.0, 2.0, 0.0)
	root.add_child(p)
	add_child(root)
	var before := DressingCamera.merged_aabb(root)
	assert_int(PartThumbnailer.stand_in_effects(root)).is_equal(0)
	assert_bool(p.visible).is_true()
	assert_bool(PartThumbnailer.subject_box(root).is_equal_approx(before)).is_true()


func test_back_worn_parts_can_be_named_in_a_front_slot() -> void:
	## Sling 大多挂在胸前，但 messengerbag18 系列包身挂在后腰，从正面只看到一根背带：这几件单独从身后拍。
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	for id in ["messengerbag18", "messengerbag18_1", "messengerbag18_2", "messengerbag18_3"]:
		assert_bool(thumber.shows_back(&"messengerBag", id)).override_failure_message(id).is_true()
	assert_bool(thumber.shows_back(&"messengerBag", "messengerbag17")).is_false()
	assert_bool(thumber.shows_back(&"messengerBag")).is_false()
	# 别的槽位不受这张名单影响。
	assert_bool(thumber.shows_back(&"shoulderBag", "messengerbag18")).is_false()
	assert_bool(thumber.shows_back(&"backpack", "backpack1")).is_true()


# --- SEN-C-583：backpack42 光环挂在头后、正面朝前，从身后拍是空白：单独从正面拍，只按网格取景 ---

const HALO := "backpack42"


func _catalog() -> PartCatalog:
	var cat := PartCatalog.load_from_file("res://assets/avatar/parts_manifest.json")
	cat.add_pack(PartCatalog.PACK_PARTS)
	return cat


func test_front_facing_parts_can_be_named_in_a_back_slot() -> void:
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	assert_bool(thumber.shows_back(&"backpack", HALO)).is_false()
	assert_bool(thumber.faces_front(&"backpack", HALO)).is_true()
	# 槽位本身仍从身后取景；名单只管点名的件，也不影响别的槽位。
	assert_bool(thumber.shows_back(&"backpack")).is_true()
	assert_bool(thumber.faces_front(&"backpack")).is_false()
	assert_bool(thumber.faces_front(&"hairHat", HALO)).is_false()
	assert_bool(thumber.shows_back(&"messengerBag", HALO)).is_false()
	# Backpack 其它件（含同一资源包里的件）照旧从身后拍，取景也不改。
	var cat := _catalog()
	var others := 0
	for id in cat.all_ids():
		var meta: PartCatalog.AvatarPartMeta = cat.part(id)
		if meta.slot != &"backpack" or id == HALO: continue
		others += 1
		assert_bool(thumber.shows_back(&"backpack", id)).override_failure_message(id).is_true()
		assert_bool(thumber.faces_front(&"backpack", id)).override_failure_message(id).is_false()
	assert_int(others).is_greater(60)


func test_only_the_halo_is_named_front_facing() -> void:
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	var named: Array[String] = []
	for s in table.slots:
		for id in s.thumb_front_parts:
			named.append("%s/%s" % [s.slot_name, id])
	assert_array(named).is_equal(["backpack/" + HALO])


func test_meshes_only_frame_leaves_particle_points_out() -> void:
	var root: Node3D = auto_free(Node3D.new())
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	root.add_child(mesh)
	var p := _particles()
	p.position = Vector3(0.0, -2.0, 0.0)
	root.add_child(p)
	add_child(root)
	assert_float(PartThumbnailer.subject_box(root).position.y).is_equal_approx(-2.0, 1e-5)
	assert_bool(PartThumbnailer.subject_box(root, true).is_equal_approx(mesh.get_aabb())).is_true()


## 在相机里看得到的网格面投影面积（单面材质只算朝相机的面；Godot 以顺时针为正面）。
func _seen_area(root: Node3D, cam: Transform3D) -> float:
	var area := 0.0
	var forward := -cam.basis.z
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var xf := mi.global_transform
		for s in mi.mesh.get_surface_count():
			var shader := (mi.mesh.surface_get_material(s) as ShaderMaterial).shader.code
			assert_bool(shader.contains("cull_back")).is_true()
			var arrays := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for t in range(0, idx.size(), 3):
				var a := xf * v[idx[t]]
				var normal := (xf * v[idx[t + 2]] - a).cross(xf * v[idx[t + 1]] - a)
				area += maxf(-normal.dot(forward), 0.0) * 0.5
	return area


func test_halo_thumbnail_sees_the_halo_whole_and_centred() -> void:
	## 光环是一片单面网格，正面朝 +Z（穿上后朝前）：身后取景时一个面都看不到，缩略图空白；正面取景整片都在。
	var cat := _catalog()
	var meta: PartCatalog.AvatarPartMeta = cat.part(HALO)
	var def := load(meta.res_path) as AvatarPartDef
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	var part: Node3D = auto_free(thumber._build(def, thumber.slot_table.slot(meta.slot)))
	add_child(part)
	await get_tree().process_frame
	var box := PartThumbnailer.subject_box(part, thumber.faces_front(meta.slot, HALO))
	var cam := PartThumbnailer.camera_transform(box, thumber.shows_back(meta.slot, HALO))
	var behind := PartThumbnailer.camera_transform(box, true)
	assert_float(_seen_area(part, behind)).is_equal(0.0)
	assert_float(_seen_area(part, cam)).is_greater(0.8)
	# 只按光环本身取景：画面中心就是光环中心，粒子散到腰下的点不再把它挤到画面上方。
	var halo := part.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var halo_box := halo.global_transform * halo.get_aabb()
	assert_bool(box.is_equal_approx(halo_box)).override_failure_message("%s vs %s" % [box, halo_box]).is_true()
	assert_float(PartThumbnailer.subject_box(part).size.y).is_greater(halo_box.size.y * 1.4)
	# 主光照在朝相机的那一面上。
	assert_float((-PartThumbnailer.light_basis(false).z).z).is_less(0.0)


# --- SEN-C-587：粒子点把取景框撑大的件只按网格取景，主体完整居中；其它件取景不变 ---

## 全部带粒子的件（tools/dev/thumb_frame_audit.tscn 逐件量出，stand_in_effects 之后仍有可见粒子的 8 件）。
const STRETCHED := ["backpack41", "backpack42", "hairhat101"]
const KEPT := ["backpack14", "backpack15", "hairhat37", "hairhat38", "headset27"]


func _mesh_with_particle_at(y: float) -> Node3D:
	var root: Node3D = auto_free(Node3D.new())
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()   # 1 m 见方，中心在原点
	root.add_child(mesh)
	var p := _particles()
	p.position = Vector3(0.0, y, 0.0)
	root.add_child(p)
	add_child(root)
	return root


func test_frame_drops_particle_points_that_stretch_it() -> void:
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	# 粒子点在网格下方 1.5 m：长边从 1 撑到 2，只按网格取景，画面中心回到网格中心。
	var far := _mesh_with_particle_at(-2.0)
	var box := thumber.frame_box(far, &"backpack", "any")
	assert_bool(box.is_equal_approx(AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE))).override_failure_message(str(box)).is_true()
	var cam := PartThumbnailer.camera_transform(box, true)
	assert_vector(Vector3(cam.origin.x, cam.origin.y, 0.0)).is_equal_approx(Vector3.ZERO, Vector3.ONE * 1e-5)


func test_frame_keeps_particle_points_within_the_limit() -> void:
	## 粒子点只把长边撑大不到 1.2 倍：和改前一样连粒子点一起量。
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	var near := _mesh_with_particle_at(-0.65)   # 长边 1.15
	assert_bool(thumber.frame_box(near, &"backpack", "any").is_equal_approx(PartThumbnailer.subject_box(near))).is_true()
	assert_float(PartThumbnailer.subject_box(near).size.y).is_equal_approx(1.15, 1e-5)
	# 粒子点落在网格里面：两种量法本来就一样。
	var inside := _mesh_with_particle_at(0.2)
	assert_bool(thumber.frame_box(inside, &"hairHat", "any").is_equal_approx(PartThumbnailer.subject_box(inside))).is_true()


func test_stretch_is_judged_on_the_long_side_the_camera_frames() -> void:
	var mesh := AABB(Vector3.ZERO, Vector3(1.0, 0.4, 0.3))
	# 粒子点往高处撑，只要没超过网格长边（x）的 1.2 倍，取景距离就几乎不变：不算撑大。
	assert_bool(PartThumbnailer.particles_stretch(AABB(Vector3.ZERO, Vector3(1.0, 1.15, 0.3)), mesh)).is_false()
	assert_bool(PartThumbnailer.particles_stretch(AABB(Vector3.ZERO, Vector3(1.0, 1.25, 0.3)), mesh)).is_true()
	# 深度（z）方向不影响画面大小。
	assert_bool(PartThumbnailer.particles_stretch(AABB(Vector3.ZERO, Vector3(1.0, 0.4, 3.0)), mesh)).is_false()
	# 量不出网格的（纯粒子、没换上面片）照旧按粒子点取景。
	assert_bool(PartThumbnailer.particles_stretch(AABB(Vector3.ZERO, Vector3.ONE), AABB())).is_false()


func _staged(thumber: PartThumbnailer, cat: PartCatalog, id: String) -> Node3D:
	var meta: PartCatalog.AvatarPartMeta = cat.part(id)
	var def := load(meta.res_path) as AvatarPartDef
	var part: Node3D = auto_free(thumber._build(def, thumber.slot_table.slot(meta.slot)))
	add_child(part)
	return part


func test_particle_stretched_parts_are_framed_on_their_mesh_whole_and_centred() -> void:
	var cat := _catalog()
	var thumber: PartThumbnailer = auto_free(PartThumbnailer.new())
	var parts := {}
	for id in STRETCHED + KEPT:
		parts[id] = _staged(thumber, cat, id)
	await get_tree().process_frame
	for id in STRETCHED + KEPT:
		var part: Node3D = parts[id]
		PartThumbnailer.stand_in_effects(part)
		var slot := cat.part(id).slot
		var full := PartThumbnailer.subject_box(part)
		var mesh := PartThumbnailer.subject_box(part, true)
		var box := thumber.frame_box(part, slot, id)
		var particles := part.find_children("*", "GPUParticles3D", true, false).filter(
			func(p): return (p as Node3D).is_visible_in_tree())
		assert_int(particles.size()).override_failure_message(id).is_greater(0)
		if id in STRETCHED:
			# 只按网格取景：主体（网格）整个在框里、画面中心就是网格中心。
			assert_bool(box.is_equal_approx(mesh)).override_failure_message("%s %s vs %s" % [id, box, mesh]).is_true()
			assert_float(maxf(full.size.x, full.size.y)).override_failure_message(id) \
				.is_greater(maxf(mesh.size.x, mesh.size.y) * PartThumbnailer.PARTICLE_STRETCH_LIMIT)
			var cam := PartThumbnailer.camera_transform(box, thumber.shows_back(slot, id))
			assert_vector(Vector3(cam.origin.x, cam.origin.y, 0.0)).override_failure_message(id) \
				.is_equal_approx(Vector3(mesh.get_center().x, mesh.get_center().y, 0.0), Vector3.ONE * 1e-4)
		else:
			# 其它带粒子的件取景和改前完全一样。
			assert_bool(box.is_equal_approx(full)).override_failure_message("%s %s vs %s" % [id, box, full]).is_true()

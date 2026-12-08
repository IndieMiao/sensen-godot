extends GdUnitTestSuite
## 缩略图取景方向（SEN-C-570）：挂在背后的部件从身后拍，其它部件仍从正面拍。
## 哪些槽位挂在背后是逐件穿上量出来的（tools/dev/bag_orientation_sheet.tscn）：Backpack 71 件里 69 件中心在胸骨后方，
## 另 2 件是剑和光环；Shoulder 挂在身侧、Waist 在腰前、Sling 大多在胸前，都保持正面取景。
## SEN-C-571：部件按穿上后的朝向摆上台（骨骼挂点的件不再拍成侧面），身后取景时灯随相机转，取景按蒙皮和粒子的实际位置。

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


func _particles(radius: float, speed: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	mat.emission_ring_axis = Vector3(0, 0, 1)
	mat.emission_ring_radius = radius
	mat.emission_ring_inner_radius = radius
	mat.emission_ring_height = 0.0
	mat.direction = Vector3(0, 0, 1)
	mat.spread = 0.0
	mat.initial_velocity_min = speed
	mat.initial_velocity_max = speed
	mat.gravity = Vector3.ZERO
	mat.scale_min = 0.02
	mat.scale_max = 0.02
	p.process_material = mat
	p.draw_pass_1 = QuadMesh.new()
	p.lifetime = 2.0
	return p


func test_effect_only_parts_get_a_frame_from_their_emitters() -> void:
	## pocketbag2/3 只有粒子：get_aabb() 为空，原来量出零大小、不出图。按发射环和飞行距离估。
	var root: Node3D = auto_free(Node3D.new())
	var main := _particles(0.35, 0.5)
	root.add_child(main)
	var burst := _particles(5.0, 5.0)   # 子发射器：跟着母粒子走，不计
	burst.name = "Burst"
	root.add_child(burst)
	main.sub_emitter = main.get_path_to(burst)
	var idle := _particles(5.0, 5.0)    # 不在发射：画面上没有它
	idle.emitting = false
	root.add_child(idle)
	add_child(root)
	assert_float(DressingCamera.merged_aabb(root).size.length()).is_equal(0.0)
	var box := PartThumbnailer.subject_box(root)
	var grow := 0.01
	assert_vector(box.position).is_equal_approx(Vector3(-0.35 - grow, -0.35 - grow, -grow), Vector3.ONE * 1e-4)
	assert_vector(box.size).is_equal_approx(Vector3(0.7 + 2 * grow, 0.7 + 2 * grow, 1.0 + 2 * grow), Vector3.ONE * 1e-4)

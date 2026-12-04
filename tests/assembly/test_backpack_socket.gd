extends GdUnitTestSuite
## 背饰挂点偏移（C-428）。
##
## Unity 的 DT_AvatarBase.prefab 里 backpack_socket 挂在 Chest_M 下，局部位移 (-0.079, -0.265, -0.001)，
## 局部旋转与头部挂点相同（(-0.5, 0.5, 0.5, 0.5)，即骨骼轴向归一化），所以只有位移需要搬过来。
## Unity 导入 FBX 时取反 X，骨骼局部位移换到 Godot 是 (0.079, -0.265, -0.001)；再乘 Chest_M 的
## rest 基换到归一化后的模型系，得到槽位表里的 (-0.001, 0.0692, -0.2677)：胸骨后方约 0.27m、上方约 0.07m。
## 没有这个偏移时，背饰的中心落在胸骨上，整件插进身体里。

const UNITY_LOCAL_POS := Vector3(-0.079, -0.265, -0.001)

func test_backpack_slot_carries_the_unity_socket_offset() -> void:
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	var bp := table.slot(&"backpack")
	assert_str(bp.attach_bone).is_equal("Chest_M")
	assert_vector(bp.socket_offset_rot_deg).is_equal(Vector3.ZERO)
	var rest := _chest_rest()
	var expected := rest.basis.orthonormalized() * Vector3(-UNITY_LOCAL_POS.x, UNITY_LOCAL_POS.y, UNITY_LOCAL_POS.z)
	assert_vector(bp.socket_offset_pos).is_equal_approx(expected, Vector3.ONE * 0.0005)

func test_other_slots_keep_zero_offsets() -> void:
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	for s in table.slots:
		if s.slot_name == &"backpack":
			continue
		assert_vector(s.socket_offset_pos).override_failure_message(String(s.slot_name)).is_equal(Vector3.ZERO)
		assert_vector(s.socket_offset_rot_deg).override_failure_message(String(s.slot_name)).is_equal(Vector3.ZERO)

func test_backpack_frame_sits_behind_the_chest() -> void:
	var rig: Node = load("res://assets/avatar/base/base_rig.tscn").instantiate()
	var skel: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	var bone := skel.find_bone("Chest_M")
	var chest := skel.get_bone_global_rest(bone)
	var frame := chest * AvatarAssembler.socket_frame(skel, bone, table.slot(&"backpack"))
	var d := frame.origin - chest.origin
	assert_float(d.z).is_between(-0.28, -0.25)   # 角色面朝 +Z，背后是 -Z
	assert_float(d.y).is_between(0.06, 0.08)
	assert_float(absf(d.x)).is_less(0.005)
	# 挂点帧仍与模型轴对齐（旋转只做骨骼轴向归一化）
	assert_vector(frame.basis.get_euler()).is_equal_approx(Vector3.ZERO, Vector3.ONE * 0.001)
	rig.free()

func _chest_rest() -> Transform3D:
	var rig: Node = load("res://assets/avatar/base/base_rig.tscn").instantiate()
	var skel: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	var t := skel.get_bone_global_rest(skel.find_bone("Chest_M"))
	rig.free()
	return t

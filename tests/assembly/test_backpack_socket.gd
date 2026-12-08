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

## SEN-C-553：backpack48（煎锅，skin76）照 Unity ap_backpack48.asset 的偏移 y=0.665，在背饰挂点帧里整件
## 抬到头顶上方（网格中心离挂点帧约 +0.75m），别的在售背包中心都在帧下方 0～0.3m。overrides.json 用 "postion"
## 改写成贴背的位置；这里查部件资源、两份清单三处一致，且网格中心落在其它背包同一范围里。
const BACKPACK48_RES := "res://assets/avatar/packs/skin76/parts/backpack48.res"

func test_backpack48_sits_on_the_back() -> void:
	var def: AvatarPartDef = load(BACKPACK48_RES)
	var inst: Node3D = def.scene.instantiate()
	var box := _mesh_box(inst, Transform3D.IDENTITY)
	inst.free()
	var center := def.offset_pos + box.get_center()
	assert_float(center.y).is_between(-0.3, 0.0)
	# 锅柄斜向左上伸出，包围盒中心比锅身偏 -x 约 6cm；锅身本身居中（看过正背侧四向渲染）。
	assert_float(absf(center.x)).is_less(0.15)
	assert_float(center.z).is_between(-0.1, 0.0)
	# 原来整件最高处在挂点帧上方 1.07m（头顶以上）；现在只有锅柄尖到肩上方。
	assert_float(def.offset_pos.y + box.end.y).is_less(0.35)
	for manifest in ["res://assets/avatar/pack_parts.json", "res://assets/avatar/packs/skin76/parts_manifest.json"]:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(manifest))
		var entry: Dictionary = data.parts.filter(func(p): return p.id == "backpack48")[0]
		var pos: Array = entry.offset.pos
		assert_vector(Vector3(pos[0], pos[1], pos[2])).override_failure_message(manifest).is_equal_approx(def.offset_pos, Vector3.ONE * 0.0005)

func _mesh_box(node: Node, xf: Transform3D) -> AABB:
	var box := AABB()
	var local: Transform3D = (node as Node3D).transform if node is Node3D else Transform3D.IDENTITY
	var here: Transform3D = xf * local
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		box = here * (node as MeshInstance3D).mesh.get_aabb()
	for c in node.get_children():
		var sub := _mesh_box(c, here)
		if sub.size != Vector3.ZERO:
			box = sub if box.size == Vector3.ZERO else box.merge(sub)
	return box

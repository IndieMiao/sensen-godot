extends GdUnitTestSuite
## 不做骨骼轴向归一化的挂点（SEN-C-429）。
##
## Unity 的 DT_AvatarBase.prefab 里，头部四个挂点和背饰的 *_socket 带着轴向归一化那层旋转 (-0.5, 0.5, 0.5, 0.5)，
## 斜挎包、腰包、肩包和两只手的 *_socket 是单位旋转：部件自身的偏移是在原始骨骼系里写的。Godot 这边这五个槽位
## 标 bone_axes，socket 帧就是骨骼系；不然 messengerBag17 这种挂点斜挎包会横着戳出去，腰包有的跑到背后。

const BONE_AXES := [&"shoulderBag", &"messengerBag", &"pocketBag", &"handleft", &"handright"]

func test_only_the_unity_identity_sockets_follow_the_bone() -> void:
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	for s in table.slots:
		assert_bool(s.bone_axes).override_failure_message(String(s.slot_name)).is_equal(BONE_AXES.has(s.slot_name))

func test_socket_frames() -> void:
	var rig: Node = load("res://assets/avatar/base/base_rig.tscn").instantiate()
	var skel: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	for slot in BONE_AXES:
		var def := table.slot(slot)
		var frame := AvatarAssembler.socket_frame(skel, skel.find_bone(def.attach_bone), def)
		assert_bool(frame.is_equal_approx(Transform3D.IDENTITY)).override_failure_message(String(slot)).is_true()
	for slot in [&"hairHat", &"glass", &"backpack"]:
		var def := table.slot(slot)
		var bone := skel.find_bone(def.attach_bone)
		var frame := AvatarAssembler.socket_frame(skel, bone, def)
		# Still normalised: in model space the frame is axis-aligned.
		var model := skel.get_bone_global_rest(bone).basis.orthonormalized() * frame.basis
		assert_vector(model.get_euler()).override_failure_message(String(slot)).is_equal_approx(Vector3.ZERO, Vector3.ONE * 0.001)
	rig.free()

## SEN-C-456：Unity 里 shoudlerBag_socket 的父节点和 backpack_socket（Chest_M）不是同一根骨骼。肩包挂点件全在第三批，
## 挂在 Chest_M 时 6 件里 4 件陷进胸口；挂在 Neck_M（和 Chest_M 同轴向，高 0.19 m）时猫、鸟、提袋都落在肩上。
func test_shoulder_bag_socket_is_the_neck_bone() -> void:
	var table: AvatarSlotTable = load("res://modules/avatar/data/slot_table.tres")
	assert_str(table.slot(&"shoulderBag").attach_bone).is_equal("Neck_M")
	assert_str(table.slot(&"backpack").attach_bone).is_equal("Chest_M")
	assert_str(table.slot(&"messengerBag").attach_bone).is_equal("Chest_M")

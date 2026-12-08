extends GdUnitTestSuite
## 缩略图取景方向（SEN-C-570）：挂在背后的部件从身后拍，其它部件仍从正面拍。
## 哪些槽位挂在背后是逐件穿上量出来的（tools/dev/bag_orientation_sheet.tscn）：Backpack 71 件里 69 件中心在胸骨后方，
## 另 2 件是剑和光环；Shoulder 挂在身侧、Waist 在腰前、Sling 大多在胸前，都保持正面取景。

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

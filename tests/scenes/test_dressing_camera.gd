extends GdUnitTestSuite
## 取景回归：包围盒合并正确、距离随高度/宽度增长、v_offset 把角色抬到上方可用区。

func _cam() -> DressingCamera:
	var c := DressingCamera.new()
	c.drawer_height = 312.0
	c.safe_margin_top = 24.0
	c.safe_margin_bottom = 24.0
	add_child(auto_free(c))
	return c

func _box(pos: Vector3, size: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.position = pos + size * 0.5   # BoxMesh 以原点为中心
	return mi

func test_merged_aabb_unions_all_visual_children() -> void:
	var root := Node3D.new()
	add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.6, 0.4)))
	root.add_child(_box(Vector3(-0.5, 1.6, -0.5), Vector3(1.0, 0.5, 1.0)))  # 高帽子
	var box := DressingCamera.merged_aabb(root)
	assert_float(box.size.y).is_equal_approx(2.1, 0.01)
	assert_float(box.size.x).is_equal_approx(1.0, 0.01)

func test_merged_aabb_of_empty_root_is_degenerate() -> void:
	var root := Node3D.new()
	add_child(auto_free(root))
	assert_float(DressingCamera.merged_aabb(root).size.y).is_equal(0.0)

func test_merged_aabb_ignores_non_geometry_visual_instances() -> void:
	## 回归：RigActivity（modules/avatar/assembly/rig_activity.gd）会给 rig 挂一个
	## VisibleOnScreenNotifier3D 用于可见性节流，其 aabb 是硬编码的通用剔除框
	## AABB((-0.5,0,-0.5),(1,2,1))，与角色实际渲染范围无关。它只继承 VisualInstance3D、
	## 不继承 GeometryInstance3D，_visuals() 必须把它排除，否则会把取景撑大到剔除框的尺寸。
	var root := Node3D.new()
	add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.6, 0.4)))
	var notifier := VisibleOnScreenNotifier3D.new()
	notifier.aabb = AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 2.0, 1.0))
	root.add_child(notifier)
	auto_free(notifier)
	var box := DressingCamera.merged_aabb(root)
	assert_float(box.size.y).is_equal_approx(1.6, 0.01)
	assert_float(box.size.x).is_equal_approx(0.4, 0.01)

func test_reframe_sets_flat_perspective_and_no_rotation() -> void:
	var cam := _cam()
	var root := Node3D.new()
	add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.6, 0.4)))
	cam.reframe(root, Vector2(360, 800))
	assert_float(cam.fov).is_equal(35.0)
	assert_vector(cam.rotation).is_equal_approx(Vector3.ZERO, Vector3(0.001, 0.001, 0.001))
	assert_float(cam.position.z).is_greater(4.0)     # 拉远，透视变平
	assert_bool(cam.v_offset < 0.0).is_true()        # 负值把角色抬到画面上方

func test_reframe_scale_is_identical_regardless_of_equipment() -> void:
	## 产品口径：换发型不能改变角色在画面中的比例。
	## 旧行为是按 merged_aabb 取景，戴高帽子相机就后退（实测 hairhat0 1.721m →
	## hairhat101 1.971m，差 14%，屏幕上肉眼可见地忽大忽小）。现在一律对着
	## reference_box() 取景，距离与 v_offset 必须完全一致。
	var plain := Node3D.new(); add_child(auto_free(plain))
	plain.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.6, 0.4)))
	var hatted := Node3D.new(); add_child(auto_free(hatted))
	hatted.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.6, 0.4)))
	hatted.add_child(_box(Vector3(-0.5, 1.6, -0.5), Vector3(1.0, 0.6, 1.0)))
	var a := _cam(); a.reframe(plain, Vector2(360, 800))
	var b := _cam(); b.reframe(hatted, Vector2(360, 800))
	assert_float(b.position.z).is_equal_approx(a.position.z, 0.0001)
	assert_float(b.v_offset).is_equal_approx(a.v_offset, 0.0001)
	assert_float(b.position.y).is_equal_approx(a.position.y, 0.0001)

func test_reframe_scale_is_identical_regardless_of_body_rotation() -> void:
	## 拖拽转身会改变包围盒宽度（A 字站姿侧面比正面窄）。按实际包围盒取景时画面
	## 会随转身左右"呼吸"，同样违反比例恒定。
	var facing := Node3D.new(); add_child(auto_free(facing))
	facing.add_child(_box(Vector3(-0.6, 0.0, -0.15), Vector3(1.2, 1.7, 0.3)))
	var turned := Node3D.new(); add_child(auto_free(turned))
	turned.add_child(_box(Vector3(-0.15, 0.0, -0.6), Vector3(0.3, 1.7, 1.2)))
	var a := _cam(); a.reframe(facing, Vector2(360, 800))
	var b := _cam(); b.reframe(turned, Vector2(360, 800))
	assert_float(b.position.z).is_equal_approx(a.position.z, 0.0001)

func test_each_slot_maps_to_a_body_region() -> void:
	assert_int(DressingCamera.region_for_slot(&"hairHat")).is_equal(DressingCamera.Region.HEAD)
	assert_int(DressingCamera.region_for_slot(&"glass")).is_equal(DressingCamera.Region.HEAD)
	assert_int(DressingCamera.region_for_slot(&"cloth")).is_equal(DressingCamera.Region.TORSO)
	assert_int(DressingCamera.region_for_slot(&"messengerBag")).is_equal(DressingCamera.Region.TORSO)
	assert_int(DressingCamera.region_for_slot(&"shoes")).is_equal(DressingCamera.Region.FEET)
	# 未知槽位退回全身，而不是随便推近到某处
	assert_int(DressingCamera.region_for_slot(&"body")).is_equal(DressingCamera.Region.FULL)

func test_zooming_to_a_region_moves_the_camera_closer() -> void:
	var cam := _cam()
	var root := Node3D.new(); add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	cam.reframe(root, Vector2(360, 800))
	var full_z := cam.position.z
	for region in [DressingCamera.Region.HEAD, DressingCamera.Region.TORSO,
			DressingCamera.Region.FEET]:
		cam.focus_region = region
		cam.reframe(root, Vector2(360, 800))
		assert_float(cam.position.z).is_less(full_z)
	# 推近到头部时相机要抬到头的高度，否则是从腰部仰视脸
	cam.focus_region = DressingCamera.Region.HEAD
	cam.reframe(root, Vector2(360, 800))
	assert_float(cam.position.y).is_greater(1.0)

func test_head_region_covers_normal_hair_and_starts_below_the_chin() -> void:
	## HEAD 盒不覆盖最高发型（那样普通发型头顶会空一大块），但**必须**盖住
	## 常见身高 REF_HEIGHT，否则连默认发型都要溢出，推近就没法看了。
	## 最高的几顶溢出到顶栏那条带子里，是否还在画面内由
	## test_dressing_room_layout 的 test_head_zoom_keeps_the_tallest_hair_on_screen 守。
	var head := DressingCamera.region_box(DressingCamera.Region.HEAD)
	assert_float(head.position.y + head.size.y).is_greater_equal(DressingCamera.REF_HEIGHT)
	assert_float(head.position.y + head.size.y).is_less(
		DressingCamera.REF_HEIGHT + DressingCamera.HEAD_OVERFLOW)
	# 下界要含一点肩颈做参照，但不能低到把整个胸口都框进来
	assert_float(head.position.y).is_between(0.9, 1.3)
	assert_float(head.size.x).is_less(DressingCamera.REF_WIDTH)

func test_region_zoom_keeps_scale_constant_within_a_level() -> void:
	## "换发型不改变比例"在分区取景下的正确表述：同一档里换任何部件，
	## 距离必须完全一致——分区盒也是固定的，不读实际包围盒。
	var plain := Node3D.new(); add_child(auto_free(plain))
	plain.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	var hatted := Node3D.new(); add_child(auto_free(hatted))
	hatted.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	hatted.add_child(_box(Vector3(-0.5, 1.7, -0.5), Vector3(1.0, 0.27, 1.0)))
	for region in [DressingCamera.Region.FULL, DressingCamera.Region.HEAD,
			DressingCamera.Region.TORSO, DressingCamera.Region.FEET]:
		var a := _cam(); a.focus_region = region; a.reframe(plain, Vector2(360, 800))
		var b := _cam(); b.focus_region = region; b.reframe(hatted, Vector2(360, 800))
		assert_float(b.position.z).is_equal_approx(a.position.z, 0.0001)
		assert_float(b.v_offset).is_equal_approx(a.v_offset, 0.0001)

func test_reference_box_is_body_scaled_and_hair_only_overflows_a_little() -> void:
	## 参考盒按**身体**定，不含高发型余量——否则短发角色要连带缩小 15%，头顶空一大块。
	## 于是两条边界都要守：
	##   1. 光身体（默认装扮）必须装得下 REF_HEIGHT，否则脚或头当场被裁；
	##   2. 最高的发型溢出量不超过 HEAD_OVERFLOW，溢出部分才塞得进顶栏那条透明带子。
	## 新增更高的部件时这里会红，提示重新权衡 REF_HEIGHT / HEAD_OVERFLOW。
	if not FileAccess.file_exists("res://assets/avatar/parts_manifest.json"):
		push_warning("转换产物缺失，跳过")
		return
	var rig: AvatarRig = Avatar.create_rig()
	add_child(auto_free(rig))
	rig.apply_config(Avatar.slot_table.default_config())
	for i in 900:
		if not rig.is_busy():
			break
		await get_tree().process_frame
	assert_float(DressingCamera.merged_aabb(rig).size.y).is_less_equal(DressingCamera.REF_HEIGHT)
	var ceiling := DressingCamera.REF_HEIGHT + DressingCamera.HEAD_OVERFLOW
	for meta in Avatar.catalog.parts_for_slot(&"hairHat"):
		rig.equip(&"hairHat", meta.id)
		for i in 900:
			if not rig.is_busy():
				break
			await get_tree().process_frame
		var box := DressingCamera.merged_aabb(rig)
		assert_float(box.size.y).is_less_equal(ceiling)
		assert_float(box.size.x).is_less_equal(DressingCamera.REF_WIDTH)

func test_reframe_is_noop_for_empty_subject() -> void:
	var cam := _cam()
	cam.position = Vector3(1.0, 2.0, 3.0)
	var root := Node3D.new(); add_child(auto_free(root))
	cam.reframe(root, Vector2(360, 800))
	assert_vector(cam.position).is_equal_approx(Vector3(1.0, 2.0, 3.0), Vector3(0.001, 0.001, 0.001))

func test_reframe_is_noop_when_drawer_fills_screen() -> void:
	var cam := _cam()
	cam.drawer_height = 800.0
	cam.position = Vector3(1.0, 2.0, 3.0)
	var root := Node3D.new(); add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.6, 0.4)))
	cam.reframe(root, Vector2(360, 800))
	assert_vector(cam.position).is_equal_approx(Vector3(1.0, 2.0, 3.0), Vector3(0.001, 0.001, 0.001))

## SEN-C-615: with the buy bar up (clear_of_bar), a close framing fits every corner of its part's box between the
## top margin and the drawer (which then reaches to the bar's top), BAR_FIT_MARGIN clear, and inside the screen's sides.
func _bar_cam(size: Vector2) -> DressingCamera:
	var vp := SubViewport.new()
	vp.size = Vector2i(size)
	add_child(auto_free(vp))
	var c := DressingCamera.new()
	vp.add_child(c)
	c.make_current()
	c.safe_margin_top = 68.0
	c.safe_margin_bottom = 0.0
	c.drawer_height = 262.0 + 70.0
	c.clear_of_bar = true
	return c

func test_bar_fit_puts_every_corner_of_the_part_between_the_bars() -> void:
	var root := Node3D.new(); add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	for size in [Vector2(360, 640), Vector2(360, 800), Vector2(400, 640)]:
		for region in [DressingCamera.Region.HEAD, DressingCamera.Region.TORSO, DressingCamera.Region.FEET]:
			var cam := _bar_cam(size)
			cam.focus_region = region
			cam.reframe(root, size)
			var top: float = cam.safe_margin_top + DressingCamera.BAR_FIT_MARGIN
			var bottom: float = size.y - cam.drawer_height - DressingCamera.BAR_FIT_MARGIN
			var box := DressingCamera.region_box(region)
			var lo := INF
			var hi := -INF
			for i in 8:
				var p := cam.unproject_position(box.get_endpoint(i))
				lo = minf(lo, p.y)
				hi = maxf(hi, p.y)
				assert_float(p.x).is_between(DressingCamera.BAR_FIT_SIDE - 0.5, size.x - DressingCamera.BAR_FIT_SIDE + 0.5)
			assert_float(lo).override_failure_message("%s %d: top %.1f" % [size, region, lo]).is_greater_equal(top - 0.5)
			assert_float(hi).override_failure_message("%s %d: foot %.1f" % [size, region, hi]).is_less_equal(bottom + 0.5)
			# centred in the strip, and no nearer than the plain framing
			assert_float((lo + hi) * 0.5).is_equal_approx((top + bottom) * 0.5, 1.0)
			var plain := _bar_cam(size)
			plain.clear_of_bar = false
			plain.focus_region = region
			plain.reframe(root, size)
			assert_float(cam.position.z).is_greater_equal(plain.position.z - 0.0001)
			assert_vector(cam.rotation).is_equal_approx(Vector3.ZERO, Vector3(0.001, 0.001, 0.001))

func test_bar_fit_keeps_scale_constant_and_leaves_the_whole_figure_alone() -> void:
	var plain := Node3D.new(); add_child(auto_free(plain))
	plain.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	var hatted := Node3D.new(); add_child(auto_free(hatted))
	hatted.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	hatted.add_child(_box(Vector3(-0.5, 1.7, -0.5), Vector3(1.0, 0.27, 1.0)))
	var size := Vector2(360, 800)
	for region in [DressingCamera.Region.FULL, DressingCamera.Region.HEAD,
			DressingCamera.Region.TORSO, DressingCamera.Region.FEET]:
		var a := _bar_cam(size); a.focus_region = region; a.reframe(plain, size)
		var b := _bar_cam(size); b.focus_region = region; b.reframe(hatted, size)
		assert_float(b.position.z).is_equal_approx(a.position.z, 0.0001)
		assert_float(b.v_offset).is_equal_approx(a.v_offset, 0.0001)
	# the whole figure: the same framing with or without the exact fit
	var fit := _bar_cam(size); fit.reframe(plain, size)
	var old := _bar_cam(size); old.clear_of_bar = false; old.reframe(plain, size)
	assert_vector(fit.position).is_equal_approx(old.position, Vector3(0.0001, 0.0001, 0.0001))
	assert_float(fit.v_offset).is_equal_approx(old.v_offset, 0.0001)

func test_bar_fit_falls_back_to_the_whole_figure_when_the_strip_is_too_short() -> void:
	## A part that would need the camera farther than the whole figure's framing shows the whole figure instead.
	var root := Node3D.new(); add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	var size := Vector2(360, 640)
	var box := DressingCamera.region_box(DressingCamera.Region.TORSO)
	assert_vector(DressingCamera.fit_between(box, size, 300.0, 301.0, 8.0, 0.0, 5.0)).is_equal(Vector2.ZERO)
	assert_float(DressingCamera.fit_between(box, size, 100.0, 300.0, 8.0, 0.0, 5.0).x).is_greater(0.0)
	var cam := _bar_cam(size)
	cam.drawer_height = 540.0   # 32 px left over the drawer: 8 between the margins
	cam.focus_region = DressingCamera.Region.TORSO
	cam.reframe(root, size)
	var full := _bar_cam(size)
	full.drawer_height = 540.0
	full.reframe(root, size)
	assert_vector(cam.position).is_equal_approx(full.position, Vector3(0.0001, 0.0001, 0.0001))
	assert_float(cam.v_offset).is_equal_approx(full.v_offset, 0.0001)

## SEN-C-634 (C-615#54: Outfit 1's shorts under the buy bar): the top framing's box reaches down to the hem of an
## outfit hanging below the torso box, and is the torso box for none or a shorter one.
func test_outfit_box_lowers_the_torso_box_to_the_hem() -> void:
	var torso := DressingCamera.region_box(DressingCamera.Region.TORSO)
	assert_bool(DressingCamera.outfit_box(INF).is_equal_approx(torso)).is_true()
	assert_bool(DressingCamera.outfit_box(torso.position.y).is_equal_approx(torso)).is_true()
	assert_bool(DressingCamera.outfit_box(0.645).is_equal_approx(torso)).is_true()   # Outfit 73, the qipao, ends above it
	var shorts := DressingCamera.outfit_box(0.545)                   # Outfit 1's shorts
	assert_float(shorts.position.y).is_equal_approx(0.545, 0.0001)
	assert_float(shorts.end.y).is_equal_approx(torso.end.y, 0.0001)
	assert_float(shorts.size.x).is_equal_approx(torso.size.x, 0.0001)
	assert_float(shorts.size.z).is_equal_approx(torso.size.z, 0.0001)
	assert_float(DressingCamera.outfit_box(-0.004).position.y).is_equal(0.0)   # no lower than the ground

func test_bar_fit_holds_the_whole_outfit_between_the_bars() -> void:
	var root := Node3D.new(); add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	for size in [Vector2(360, 640), Vector2(360, 800), Vector2(400, 640), Vector2(360, 780)]:
		for hem in [0.545, 0.458, 0.092]:   # shorts, a short skirt, trousers to the ankle
			var cam := _bar_cam(size)
			cam.focus_region = DressingCamera.Region.TORSO
			cam.outfit_floor = hem
			cam.reframe(root, size)
			var what := "%s hem %.3f" % [size, hem]
			var top: float = cam.safe_margin_top + DressingCamera.BAR_FIT_MARGIN
			var bottom: float = size.y - cam.drawer_height - DressingCamera.BAR_FIT_MARGIN
			var box := DressingCamera.outfit_box(hem)
			for i in 8:
				var p := cam.unproject_position(box.get_endpoint(i))
				assert_float(p.y).override_failure_message("%s: corner %d at %.1f" % [what, i, p.y]).is_between(top - 0.5, bottom + 0.5)
				assert_float(p.x).is_between(DressingCamera.BAR_FIT_SIDE - 0.5, size.x - DressingCamera.BAR_FIT_SIDE + 0.5)
			# pulled back from the top's own framing, as far as the outfit needs
			var short := _bar_cam(size)
			short.focus_region = DressingCamera.Region.TORSO
			short.reframe(root, size)
			assert_float(cam.position.z).override_failure_message(what).is_greater(short.position.z)
			assert_vector(cam.rotation).is_equal_approx(Vector3.ZERO, Vector3(0.001, 0.001, 0.001))

func test_outfit_floor_leaves_tops_other_framings_and_the_bar_gone_as_they_were() -> void:
	var root := Node3D.new(); add_child(auto_free(root))
	root.add_child(_box(Vector3(-0.2, 0.0, -0.2), Vector3(0.4, 1.7, 0.4)))
	var size := Vector2(360, 800)
	var cases := [[DressingCamera.Region.TORSO, true, 0.645], [DressingCamera.Region.TORSO, false, 0.545],
		[DressingCamera.Region.HEAD, true, 0.545], [DressingCamera.Region.FEET, true, 0.545],
		[DressingCamera.Region.FULL, true, 0.545], [DressingCamera.Region.FULL, false, 0.545]]
	for c in cases:
		var a := _bar_cam(size); a.focus_region = c[0]; a.clear_of_bar = c[1]; a.reframe(root, size)
		var b := _bar_cam(size); b.focus_region = c[0]; b.clear_of_bar = c[1]; b.outfit_floor = c[2]; b.reframe(root, size)
		assert_vector(b.position).override_failure_message(str(c)).is_equal_approx(a.position, Vector3(0.0001, 0.0001, 0.0001))
		assert_float(b.v_offset).override_failure_message(str(c)).is_equal_approx(a.v_offset, 0.0001)

func test_outfit_floor_of_reads_the_drawn_part_only() -> void:
	## The hem of the part the rig draws in the slot (its mesh's lowest point in the world), INF for another part
	## (a stand-in while the outfit loads), none, or no rig.
	assert_float(DressingCamera.outfit_floor_of(null, &"cloth", "cloth1_2")).is_equal(INF)
	if not FileAccess.file_exists("res://assets/avatar/parts_manifest.json"):
		push_warning("转换产物缺失，跳过")
		return
	var rig: AvatarRig = Avatar.create_rig()
	add_child(auto_free(rig))
	rig.apply_config(Avatar.slot_table.default_config())
	for i in 900:
		if not rig.is_busy(): break
		await get_tree().process_frame
	var worn: AvatarPartDef = rig.worn_part(&"cloth")
	assert_object(worn).is_not_null()
	var hem := DressingCamera.outfit_floor_of(rig, &"cloth", worn.id)
	assert_float(hem).is_equal_approx(worn.mesh.get_aabb().position.y, 0.0001)
	assert_float(hem).is_between(0.0, DressingCamera.REF_HEIGHT)
	assert_float(DressingCamera.outfit_floor_of(rig, &"cloth", "cloth_not_worn")).is_equal(INF)
	assert_float(DressingCamera.outfit_floor_of(rig, &"cloth", "")).is_equal(INF)
	rig.position.y = 0.5   # the world's height, not the mesh's own
	assert_float(DressingCamera.outfit_floor_of(rig, &"cloth", worn.id)).is_equal_approx(hem + 0.5, 0.0001)

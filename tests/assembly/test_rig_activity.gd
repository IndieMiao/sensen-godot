extends GdUnitTestSuite

## 构造一个 T1 socket 部件的真实节点形态：
## <attach_parent> -> socket_<slot>(BoneAttachment3D) -> SocketPart(Node3D) -> AnimationPlayer
## 与 assembler.gd::_sync_sockets + tools/pipeline/extract_parts.gd 产出的结构一致。
func _build_socket_player(attach_parent: Node, slot: String) -> AnimationPlayer:
	var attach := BoneAttachment3D.new()
	attach.name = "socket_%s" % slot
	attach_parent.add_child(attach)
	var socket_part := Node3D.new()
	socket_part.name = "SocketPart"
	attach.add_child(socket_part)
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	var anim := Animation.new()
	anim.length = 1.0
	var lib := AnimationLibrary.new()
	lib.add_animation("t1_anim", anim)
	player.add_animation_library("", lib)
	socket_part.add_child(player)
	return player

func test_levels_by_distance() -> void:
	var act := RigActivity.new()
	act.reduced_distance = 8.0
	act.sleep_distance = 16.0
	assert_int(act.level_for(3.0, true)).is_equal(RigActivity.Level.ACTIVE)
	assert_int(act.level_for(10.0, true)).is_equal(RigActivity.Level.REDUCED)
	assert_int(act.level_for(20.0, true)).is_equal(RigActivity.Level.SLEEP)
	assert_int(act.level_for(3.0, false)).is_equal(RigActivity.Level.SLEEP)
	act.free()

func test_apply_level_pauses_players() -> void:
	var rig := AvatarRig.new()
	var t := AvatarSlotTable.new()
	rig.slot_table = t
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("Root_M")
	rig.add_child(skel)
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	rig.add_child(ap)
	add_child(auto_free(rig))
	rig.skeleton = skel
	var act := RigActivity.new()
	rig.add_child(act)
	act.apply_level(RigActivity.Level.SLEEP)
	assert_bool(ap.playback_active).is_false()
	act.apply_level(RigActivity.Level.ACTIVE)
	assert_bool(ap.playback_active).is_true()

## 稳态 ACTIVE 下 apply_level 仍必须启动 T1 socket 动画（不只是"档位变化时"才生效）。
func test_active_apply_starts_socket_animation() -> void:
	var rig := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	rig.add_child(skel)
	var player := _build_socket_player(skel, "hairHat")
	add_child(auto_free(rig))
	var act := RigActivity.new()
	rig.add_child(act)
	act.apply_level(RigActivity.Level.ACTIVE)
	assert_bool(player.is_playing()).is_true()
	act.apply_level(RigActivity.Level.SLEEP)
	assert_bool(player.playback_active).is_false()

## SEN-C-456：远处（REDUCED）挂件的待机动画不停，降到每秒 reduced_anim_fps 次更新，每次补上攒下的时间。
func test_reduced_level_steps_socket_animation_at_the_reduced_rate() -> void:
	var rig := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	rig.add_child(skel)
	var player := _build_socket_player(skel, "backpack")
	add_child(auto_free(rig))
	var act := RigActivity.new()
	rig.add_child(act)
	assert_float(act.reduced_anim_fps).is_equal(10.0)   # 默认值，写在 docs/plans/C-456.md
	act.apply_level(RigActivity.Level.REDUCED)
	assert_bool(player.is_playing()).is_true()
	assert_bool(player.playback_active).is_true()
	assert_int(player.callback_mode_process).is_equal(AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL)
	act.step_reduced(0.06)
	assert_float(player.current_animation_position).is_equal(0.0)   # 不到 0.1 秒不更新
	act.step_reduced(0.06)
	assert_float(player.current_animation_position).is_equal_approx(0.12, 0.0001)   # 一次补上攒下的 0.12 秒
	act.step_reduced(0.05)
	assert_float(player.current_animation_position).is_equal_approx(0.12, 0.0001)
	act.apply_level(RigActivity.Level.ACTIVE)
	assert_int(player.callback_mode_process).is_equal(AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE)
	assert_bool(player.playback_active).is_true()
	act.step_reduced(1.0)   # ACTIVE 档由动画自己每帧更新，这里不再推进
	assert_float(player.current_animation_position).is_equal_approx(0.12, 0.0001)
	act.apply_level(RigActivity.Level.SLEEP)
	assert_bool(player.playback_active).is_false()

## 60 帧/秒时每 6 帧更新一次（攒出的 6/60 秒按浮点算略小于 0.1，不能因此拖到第 7 帧，那就成了每秒 8.6 次）。
func test_reduced_level_at_60_fps_updates_every_sixth_frame() -> void:
	var rig := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	rig.add_child(skel)
	var player := _build_socket_player(skel, "backpack")
	add_child(auto_free(rig))
	var act := RigActivity.new()
	rig.add_child(act)
	act.apply_level(RigActivity.Level.REDUCED)
	var updates := 0
	var last := 0.0
	for i in 54:   # 0.9 秒，动画（1 秒）还没播完
		act.step_reduced(1.0 / 60.0)
		if player.current_animation_position != last:
			updates += 1
			last = player.current_animation_position
	assert_int(updates).is_equal(9)
	assert_float(last).is_equal_approx(0.9, 0.0001)

func test_reduced_rate_zero_stops_socket_animation() -> void:
	var rig := Node3D.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	rig.add_child(skel)
	var player := _build_socket_player(skel, "backpack")
	add_child(auto_free(rig))
	var act := RigActivity.new()
	act.reduced_anim_fps = 0.0
	rig.add_child(act)
	act.apply_level(RigActivity.Level.REDUCED)
	assert_bool(player.playback_active).is_false()
	assert_bool(player.is_playing()).is_false()

## 装配变化（slot_applied）后必须重新按当前档位应用一次，
## 否则异步换装/初次装配挂上的 T1 socket 动画永远不会被启动。
func test_reapply_on_slot_applied() -> void:
	var rig := AvatarRig.new()
	var t := AvatarSlotTable.new()
	var sdef := AvatarSlotDef.new()
	sdef.slot_name = &"glass"
	sdef.attach_bone = "Bone_A"
	sdef.required = false
	sdef.default_part = ""
	t.slots.append(sdef)
	rig.slot_table = t
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("Bone_A")
	rig.add_child(skel)
	add_child(auto_free(rig))
	rig.skeleton = skel
	var player := _build_socket_player(skel, "glass")
	var act := RigActivity.new()
	rig.add_child(act)
	rig.slot_applied.emit(&"glass", "x")
	assert_bool(player.is_playing()).is_true()

func test_blob_shadow_attach_idempotent() -> void:
	var rig := Node3D.new()
	add_child(auto_free(rig))
	BlobShadow.attach(rig)
	BlobShadow.attach(rig)  # 幂等：不重复挂
	var shadows := 0
	var node: MeshInstance3D = null
	for c in rig.get_children():
		if c.name == "blob_shadow":
			shadows += 1
			node = c
	assert_int(shadows).is_equal(1)
	assert_object(node.mesh).is_not_null()
	assert_bool(node.material_override is StandardMaterial3D).is_true()
	assert_int(node.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

## SEN-C-460：挂件上的粒子特效 ACTIVE 照常，REDUCED 一半粒子、每秒模拟 10 次，SLEEP 不发也不画。
func test_particles_follow_the_level() -> void:
	var rig := Node3D.new()
	var socket := Node3D.new()
	socket.name = "SocketPart"
	rig.add_child(socket)
	var p := GPUParticles3D.new()
	socket.add_child(p)
	add_child(auto_free(rig))
	var act := RigActivity.new()
	rig.add_child(act)
	assert_float(act.reduced_particle_ratio).is_equal_approx(0.5, 0.001)
	assert_int(act.reduced_particle_fps).is_equal(10)
	act.apply_level(RigActivity.Level.ACTIVE)
	assert_bool(p.emitting).is_true()
	assert_bool(p.visible).is_true()
	assert_float(p.amount_ratio).is_equal_approx(1.0, 0.001)
	assert_int(p.fixed_fps).is_equal(30)
	act.apply_level(RigActivity.Level.REDUCED)
	assert_bool(p.emitting).is_true()
	assert_float(p.amount_ratio).is_equal_approx(0.5, 0.001)
	assert_int(p.fixed_fps).is_equal(10)
	act.apply_level(RigActivity.Level.SLEEP)
	assert_bool(p.emitting).is_false()
	assert_bool(p.visible).is_false()
	act.apply_level(RigActivity.Level.ACTIVE)
	assert_bool(p.emitting).is_true()
	assert_bool(p.visible).is_true()
	assert_float(p.amount_ratio).is_equal_approx(1.0, 0.001)

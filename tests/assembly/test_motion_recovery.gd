extends GdUnitTestSuite

func test_locomotion_after_every_labour_clip_matches_a_clean_pose() -> void:
	var rig: AvatarRig = auto_free(Avatar.create_rig())
	add_child(rig)
	await get_tree().process_frame
	rig.set_process(false)
	var ap := rig.get_node("AnimationPlayer") as AnimationPlayer
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for locomotion in ["run", "idle", "walk"]:
		ap.stop()
		rig.skeleton.reset_bone_poses()
		rig.play_motion(locomotion)
		ap.advance(0.2)
		var expected := []
		for bone in rig.skeleton.get_bone_count(): expected.append(rig.skeleton.get_bone_pose(bone))
		for labour in ["labour_clear", "labour_till", "labour_sow", "labour_water", "labour_harvest", "labour_drain", "labour_shelter", "emote_wave"]:
			rig.play_motion(labour)
			ap.advance(1.1)
			rig.play_motion(locomotion)
			ap.advance(0.2)
			for bone in rig.skeleton.get_bone_count():
				assert_bool(rig.skeleton.get_bone_pose(bone).is_equal_approx(expected[bone])).override_failure_message("%s -> %s: %s" % [labour, locomotion, rig.skeleton.get_bone_name(bone)]).is_true()
	await get_tree().process_frame

## SEN-C-606: a switch with `blend` starts from the pose drawn before it and, the blend over, draws the new clip exactly
## as a cut leaves it (tracks the new clip lacks at rest, not the old clip's values).
func test_blended_switch_eases_into_the_clean_pose() -> void:
	var rig: AvatarRig = auto_free(Avatar.create_rig())
	add_child(rig)
	await get_tree().process_frame
	rig.set_process(false)
	var ap := rig.get_node("AnimationPlayer") as AnimationPlayer
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var hand := _drawn(rig, "Wrist_R")
	rig.play_motion("run")
	ap.advance(0.2)
	var clean := []
	for bone in rig.skeleton.get_bone_count(): clean.append(rig.skeleton.get_bone_pose(bone))
	var clean_hand := _bone_at(rig, "Wrist_R")
	rig.play_motion("labour_till", 0.2)
	ap.advance(1.1)
	await _frames(ap, 0.3)
	var before := rig.to_local(hand.global_position)
	rig.play_motion("run", 0.2)
	ap.advance(0.2)
	await _frames(ap, 0.0)
	var cut := before.distance_to(clean_hand)
	assert_float(cut).is_greater(0.1)
	assert_float(rig.to_local(hand.global_position).distance_to(before)).override_failure_message("the first frame still near the old pose").is_less(cut * 0.4)
	await _frames(ap, 0.3)
	assert_float(rig.to_local(hand.global_position).distance_to(clean_hand)).override_failure_message("the blend over: the clean run").is_less(0.001)
	for bone in rig.skeleton.get_bone_count():
		assert_bool(rig.skeleton.get_bone_pose(bone).is_equal_approx(clean[bone])).override_failure_message("blended labour_till -> run: %s" % rig.skeleton.get_bone_name(bone)).is_true()

## SEN-C-606: hold_bones draws the named bones in its rotations over whatever plays, and lets go of them again.
func test_held_bones_are_drawn_over_the_clip() -> void:
	var rig: AvatarRig = auto_free(Avatar.create_rig())
	add_child(rig)
	await get_tree().process_frame
	rig.set_process(false)
	var ap := rig.get_node("AnimationPlayer") as AnimationPlayer
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	rig.play_motion("run")
	ap.advance(0.3)
	var elbow := _drawn(rig, "Elbow_R")
	var held := Quaternion(Vector3.RIGHT, 1.0)
	rig.hold_bones({"Elbow_R": held, "NoSuchBone": held})
	await _frames(ap, 0.0)
	assert_float(elbow.global_basis.get_rotation_quaternion().angle_to(_parent_basis(rig, "Elbow_R") * held)).override_failure_message("held over the run").is_less(0.01)
	rig.hold_bones({}, 0.1)
	await _frames(ap, 0.2)
	assert_float(elbow.global_basis.get_rotation_quaternion().angle_to(_parent_basis(rig, "Elbow_R") * rig.skeleton.get_bone_pose_rotation(rig.skeleton.find_bone("Elbow_R"))))\
		.override_failure_message("let go: the clip's own").is_less(0.01)

## Frames for `seconds` (at least one), the clip held where it is but applied again each frame, as a playing clip is.
func _frames(ap: AnimationPlayer, seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	ap.advance(0)
	await get_tree().process_frame
	await get_tree().process_frame
	while Time.get_ticks_msec() < until:
		ap.advance(0)
		await get_tree().process_frame

## A bone as drawn: after the skeleton's modifiers, which its own poses leave out.
func _drawn(rig: AvatarRig, bone: String) -> Node3D:
	var mark := BoneAttachment3D.new()
	mark.bone_name = bone
	mark.use_external_skeleton = true
	mark.external_skeleton = NodePath("../Skeleton3D")
	rig.add_child(mark)
	return mark

## A bone where the clip alone puts it, in the rig's space.
func _bone_at(rig: AvatarRig, bone: String) -> Vector3:
	return rig.to_local(rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone(bone)).origin)

## The world rotation of a bone's parent as the clip puts it.
func _parent_basis(rig: AvatarRig, bone: String) -> Quaternion:
	var parent := rig.skeleton.get_bone_parent(rig.skeleton.find_bone(bone))
	return (rig.skeleton.global_basis * rig.skeleton.get_bone_global_pose(parent).basis).get_rotation_quaternion()

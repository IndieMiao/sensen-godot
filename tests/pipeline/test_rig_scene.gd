extends GdUnitTestSuite
## SEN-C-456: extract_parts.gd builds a socket part that keeps its own skeleton and loops its idle animation. Tested on
## hand-built stand-ins for the imported model and animation FBX scenes (the same node shapes Godot's FBX import gives:
## <root> → Skeleton3D → skinned MeshInstance3D, and <root> → Skeleton3D + AnimationPlayer with "Skeleton3D:<bone>"
## tracks), so no FBX is imported here.

const Extract := preload("res://tools/pipeline/extract_parts.gd")

func _skeleton(bones: Array) -> Skeleton3D:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	for i in bones.size():
		skel.add_bone(bones[i])
		if i > 0: skel.set_bone_parent(i, i - 1)
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, Vector3(0, 0.1 * i, 0)))
	skel.reset_bone_poses()
	return skel

func _model() -> Node3D:
	var root := Node3D.new()
	root.name = "SK_backpack01"
	var holder := Node3D.new()
	holder.name = "RootNode"
	holder.position = Vector3(0, 0.5, 0)
	root.add_child(holder)
	var skel := _skeleton(["root_jnt", "tail_jnt", "end_jnt"])
	holder.add_child(skel)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	var mi := MeshInstance3D.new()
	mi.name = "backpack01_mod"
	mi.mesh = mesh
	var skin := Skin.new()
	skin.add_named_bind("tail_jnt", Transform3D.IDENTITY)
	mi.skin = skin
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	return root

func _anim_scene(tracks: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "AS_backpack01_idle01"
	root.add_child(_skeleton(["root_jnt", "tail_jnt", "extra_jnt"]))
	var anim := Animation.new()
	anim.length = 2.0
	for path in tracks:
		var t := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(t, NodePath(path))
		anim.rotation_track_insert_key(t, 0.0, Quaternion.IDENTITY)
		anim.rotation_track_insert_key(t, 1.0, tracks[path])
		anim.rotation_track_insert_key(t, 2.0, Quaternion.IDENTITY)
	var lib := AnimationLibrary.new()
	lib.add_animation("RESET", Animation.new())
	lib.add_animation("AS_backpack01_idle01", anim)
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.add_animation_library("", lib)
	root.add_child(player)
	return root

func _materials() -> Array[ShaderMaterial]:
	var m: Array[ShaderMaterial] = [ShaderMaterial.new()]
	return m

const SWING := Quaternion(Vector3.FORWARD, 0.5)

func test_the_part_keeps_its_skeleton_skin_and_a_looping_idle() -> void:
	var model := _model()
	var anim := _anim_scene({"Skeleton3D:tail_jnt": SWING, "Skeleton3D:extra_jnt": SWING, "RootNode:x": SWING})
	var notes := []
	var materials := _materials()
	var root := Extract.build_rig_scene(model, anim, materials, notes)
	assert_object(root).is_not_null()
	assert_str(String(root.name)).is_equal("SocketPart")
	var skel := root.get_node("Skeleton3D") as Skeleton3D
	assert_int(skel.get_bone_count()).is_equal(3)
	assert_vector(skel.position).is_equal(Vector3(0, 0.5, 0))   # where the skeleton sits in the FBX
	var mi := skel.get_node("backpack01_mod") as MeshInstance3D
	assert_object(mi.skin).is_not_null()
	assert_object(mi.skin).is_not_same(model.find_child("backpack01_mod", true, false).skin)
	assert_str(String(mi.skeleton)).is_equal("..")
	assert_int(mi.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_object(mi.mesh.surface_get_material(0)).is_same(materials[0])
	var player := root.get_node("AnimationPlayer") as AnimationPlayer
	assert_array(Array(player.get_animation_list())).is_equal(["idle"])
	assert_str(player.autoplay).is_equal("idle")
	var idle := player.get_animation("idle")
	assert_int(idle.loop_mode).is_equal(Animation.LOOP_LINEAR)
	assert_int(idle.get_track_count()).is_equal(1)   # the bone the model lacks and the node track are left out
	assert_str(String(idle.track_get_path(0))).is_equal("Skeleton3D:tail_jnt")
	assert_array(notes).is_equal(["待机动画去掉 2 条对不上模型骨骼的轨道"])
	for n in root.find_children("*", "", true, false):
		assert_object(n.owner).override_failure_message(String(n.name)).is_same(root)
	model.free()
	anim.free()
	root.free()

## Packed and instanced as the game does, the idle plays and swings the bone, and comes back round.
func test_the_packed_part_plays_its_idle() -> void:
	var model := _model()
	var anim := _anim_scene({"Skeleton3D:tail_jnt": SWING})
	var root := Extract.build_rig_scene(model, anim, _materials(), [])
	var packed := PackedScene.new()
	assert_int(packed.pack(root)).is_equal(OK)
	model.free()
	anim.free()
	root.free()
	var part := auto_free(packed.instantiate()) as Node3D
	add_child(part)
	var player := part.get_node("AnimationPlayer") as AnimationPlayer
	var skel := part.get_node("Skeleton3D") as Skeleton3D
	var bone := skel.find_bone("tail_jnt")
	assert_bool(player.is_playing()).is_true()   # autoplay
	player.seek(1.0, true)
	assert_float(skel.get_bone_pose_rotation(bone).angle_to(SWING)).is_less(0.001)
	player.seek(2.0, true)
	player.advance(1.0)   # past the end it loops instead of stopping
	assert_bool(player.is_playing()).is_true()
	assert_float(skel.get_bone_pose_rotation(bone).angle_to(SWING)).is_less(0.001)

func test_a_model_without_skeleton_or_an_animation_without_matching_bones_is_refused() -> void:
	var flat := Node3D.new()
	var anim := _anim_scene({"Skeleton3D:tail_jnt": SWING})
	var notes := []
	assert_object(Extract.build_rig_scene(flat, anim, _materials(), notes)).is_null()
	assert_array(notes).is_equal(["模型里没有骨架"])
	var model := _model()
	var other := _anim_scene({"Skeleton3D:extra_jnt": SWING})
	notes.clear()
	assert_object(Extract.build_rig_scene(model, other, _materials(), notes)).is_null()
	assert_array(notes).is_equal(["待机动画里没有对得上模型骨骼的轨道"])
	var empty := Node3D.new()
	notes.clear()
	assert_object(Extract.build_rig_scene(model, empty, _materials(), notes)).is_null()
	assert_array(notes).is_equal(["待机动画 FBX 里没有动画"])
	for n in [flat, anim, model, other, empty]:
		n.free()

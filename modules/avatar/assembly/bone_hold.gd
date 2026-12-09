extends SkeletonModifier3D
## SEN-C-606: holds some bones still in a set local rotation over whatever clip plays: the arm carrying the pail while the
## legs run. AvatarRig.hold_bones sets it and fades into and out of it (PoseFade comes after it on the skeleton).

var _held := {}   # bone index -> local rotation

## Holds the named bones in their rotations ({} lets go); unknown bone names are left out.
func hold(rotations: Dictionary) -> void:
	_held.clear()
	var skeleton := get_skeleton()
	if skeleton == null: return
	for name: String in rotations:
		var bone := skeleton.find_bone(name)
		if bone >= 0: _held[bone] = rotations[name]

func holding() -> bool:
	return not _held.is_empty()

func _process_modification_with_delta(_delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null: return
	for bone: int in _held:
		skeleton.set_bone_pose_rotation(bone, _held[bone])

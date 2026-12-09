extends SkeletonModifier3D
## SEN-C-606: the crossfade behind AvatarRig.play_motion's `blend`. The rig still cuts to the new clip (stop, rest pose,
## first frame: tracks the new clip lacks do not keep the old clip's values); this modifier, the skeleton's last, eases
## what is drawn from the pose drawn just before the cut to the new clip over the fade's length, so the cut is not seen.
## It keeps the pose it drew each frame (after the modifiers before it, BoneHold), which is what a fade starts from.

var _position := PackedVector3Array()
var _rotation: Array[Quaternion] = []
var _scale := PackedVector3Array()
var _from_position := PackedVector3Array()
var _from_rotation: Array[Quaternion] = []
var _from_scale := PackedVector3Array()
var _length := 0.0
var _left := 0.0

## From the pose drawn last to whatever plays, over `seconds`. Nothing drawn yet (the rig just made): no fade.
func fade(seconds: float) -> void:
	var skeleton := get_skeleton()
	if seconds <= 0.0 or skeleton == null or _rotation.size() != skeleton.get_bone_count(): return
	_from_position = _position.duplicate()
	_from_rotation = _rotation.duplicate()
	_from_scale = _scale.duplicate()
	_length = seconds
	_left = seconds

## True while a fade is under way.
func fading() -> bool:
	return _left > 0.0

func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null: return
	var count := skeleton.get_bone_count()
	if _left > 0.0 and _from_rotation.size() == count:
		_left = maxf(_left - delta, 0.0)
		# The old pose's share, easing out: 1 at the cut, 0 once the fade is over.
		var old := smoothstep(0.0, 1.0, _left / _length)
		for i in count:
			skeleton.set_bone_pose_position(i, skeleton.get_bone_pose_position(i).lerp(_from_position[i], old))
			skeleton.set_bone_pose_rotation(i, skeleton.get_bone_pose_rotation(i).slerp(_from_rotation[i], old))
			skeleton.set_bone_pose_scale(i, skeleton.get_bone_pose_scale(i).lerp(_from_scale[i], old))
	_position.resize(count)
	_scale.resize(count)
	_rotation.resize(count)
	for i in count:
		_position[i] = skeleton.get_bone_pose_position(i)
		_rotation[i] = skeleton.get_bone_pose_rotation(i)
		_scale[i] = skeleton.get_bone_pose_scale(i)

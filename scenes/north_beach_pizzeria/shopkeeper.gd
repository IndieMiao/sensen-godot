extends Node3D
## The same authored look drives the room rig and P0KeeperPortraits' npc:north_beach_pizzaiolo.
## This foot pivot can turn toward a customer without moving the counter or the dialogue marker.
const LOOK := "north_beach_pizzaiolo"
const ROSTER := "res://assets/p0/outpost_npcs.json"

func _ready() -> void:
	var roster: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROSTER))
	var outfit := OnlineAppearance.config({"version": 1, "slots": roster.npcs[LOOK].slots}, true)
	var rig := Avatar.create_rig()
	# Keep the keeper awake at the same orthographic room distances as P0Outpost's NPCs.
	for child in rig.get_children():
		if child is RigActivity:
			child.reduced_distance = 50.0
			child.sleep_distance = 80.0
	add_child(rig)
	rig.config_applied.connect(func(_outfit: AvatarConfig): rig.play_motion("idle"))
	rig.apply_config(outfit)

## Presentation hook for a room controller. The shared avatar faces model +Z and stays upright.
func face_toward(world_point: Vector3) -> void:
	var direction := world_point - global_position
	direction.y = 0.0
	if direction.length_squared() > 0.000001:
		look_at(global_position + direction, Vector3.UP, true)

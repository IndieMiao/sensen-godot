extends SceneTree
## C-616 review captures: the same outfit on the dynamic farm's profile (the room hero, parcel_profile.gd) and in the
## dressing room, for each outfit given. Runs on any revision, so the same script shoots the before and the after:
##   xvfb-run -a godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility --resolution 1080x1920 \
##     --script res://tools/dev/c616_shots.gd -- <out_dir> <name>=<slot>:<part>,<slot>:<part> [...]
## `<name>=` alone keeps the default look. Shots: <name>_profile.png, <name>_dressing.png.
## The outfits are saved under a scratch user directory, never the player's.

var out := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c616_shots"
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred(args.slice(1))

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _idle(rig: Node) -> void:
	for i in 900:
		if rig != null and not rig.is_busy(): return
		await process_frame

func _run(outfits: PackedStringArray) -> void:
	var avatar: Node = root.get_node("Avatar")
	avatar.store.base_dir = "user://c616_shots_store"
	avatar.user_id = "c616"
	TranslationServer.set_locale("en")
	if outfits.is_empty(): outfits = PackedStringArray(["default="])
	for spec in outfits:
		var name := spec.get_slice("=", 0)
		var config: Object = avatar.slot_table.default_config()
		for pair in spec.get_slice("=", 1).split(",", false):
			config.slots[StringName(pair.get_slice(":", 0))] = pair.get_slice(":", 1)
		avatar.save_outfit(config)
		await _profile(name)
		await _dressing(name)
	quit()

func _profile(name: String) -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("9FB98A")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var Host: GDScript = load("res://scenes/dynamic_farm/parcel_profile.gd")
	var home := {"name": "1340 Valencia St", "status": "Carrots ready in 3h 32m", "ready": false, "pressed": func(): pass}
	var host: Control = Host.open(backdrop, Vector3.ZERO, home)
	await _frames(30)
	await _idle(host.top().preview.rig)
	await _frames(60)
	await _shot(name + "_profile")
	host.close()
	await _frames(2)
	backdrop.queue_free()
	await _frames(2)

func _dressing(name: String) -> void:
	var room: Node = load("res://scenes/dressing_room/dressing_room.tscn").instantiate()
	root.add_child(room)
	await _idle(room.rig)
	await _frames(120)
	await _shot(name + "_dressing")
	room.queue_free()
	await _frames(4)

extends SceneTree
## C-289: the parcel the host opens (dynamic_farm.STAGED_BUILD) lays itself out on a worker thread, frames going on
## meanwhile (the host's loading layer moves), into the same parcel as the one-frame build tests and tools still get.
## Freed while it works, its thread is waited for and nothing comes up.
## Loaded at run time: the scene's scripts use autoloads a preload here would compile before.
var _packed: PackedScene
var _farm: GDScript
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

func _scene(raw: Dictionary, staged: bool) -> Node3D:
	var scene: Node3D = _packed.instantiate()
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "preview_only": true}
	if staged: args[_farm.STAGED_BUILD] = true
	scene.setup(args)
	return scene

## Frames drawn until `scene` is up (or has failed), at most `limit`.
func _until_up(scene: Node3D, limit := 3000) -> int:
	var frames := 0
	while scene.loading() and frames < limit:
		await process_frame
		frames += 1
	return frames

func _run() -> void:
	_packed = load("res://scenes/dynamic_farm/dynamic_farm.tscn")
	_farm = load("res://scenes/dynamic_farm/dynamic_farm.gd")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var whole := _scene(raw, false)
	root.add_child(whole)
	_check(whole._ground != null and whole._task == -1, "built directly, the parcel is laid out within add_child as before")
	await _until_up(whole)
	_check(whole._ready_sent and not whole._failed, "the one-frame build comes up")
	var staged := _scene(raw, true)
	root.add_child(staged)
	_check(staged._ground == null and staged._task >= 0, "for the host, add_child returns with the layout on a worker thread")
	var frames := await _until_up(staged)
	_check(frames > 1 and staged._ready_sent and not staged._failed, "frames go on while it is laid out, then it comes up (%d)" % frames)
	for key in ["layout_sha256", "instances", "batches", "placed_triangles", "unique_triangles", "core_cells",
			"extension_cells", "reserved_placement_cells", "shadow_budget_rejected", "core_obstacles", "bank"]:
		_check(str(staged._summary.get(key)) == str(whole._summary.get(key)), "the same parcel either way: " + key)
	_check(staged._ground.get_parent() == staged and staged._ground.get_child_count() == whole._ground.get_child_count(),
		"its ground is in the scene, in as many pieces")
	whole.queue_free(); staged.queue_free()
	await process_frame
	# Back while it is laid out (held there 400 ms): the scene goes at once, its thread waited for; nothing comes up.
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, 400)
	var left := _scene(raw, true)
	var up := [false]
	left.preview_ready.connect(func(_s): up[0] = true)
	root.add_child(left)
	_check(left._task >= 0 and left._ground == null, "a scene left while laid out")
	root.remove_child(left)
	left.free()
	for frame in 3: await process_frame
	_check(not up[0], "freed while laid out: it never comes up, and its thread was waited for (no crash)")
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, null)
	print("STAGED_BUILD_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

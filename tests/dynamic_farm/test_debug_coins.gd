extends SceneTree
## SEN-C-509 (owner's C-497#4 question 6): the internal test package's debug coins button on one's own farm. Only with
## `sensen/dynamic_farm/debug_coins` (set by the internal package alone; the release package refuses it at staging and
## readback, tools/android/test_worker_apk.py) is there a `DebugCoins` button; a press sends one `debug_coins` command and
## the reply's coins show in the top bar's capsule. A refusal (production answers 403 DEBUG_COINS_DISABLED) changes nothing.
## Without the setting, and on another player's farm, there is no button.
## SEN-C-722 (SEN-C-544#81): in a voice team the button covers none of the game's controls (the mic key it once sat on,
## the team pill, the place chip, the top bar, the guide bar, the bottom keys and bar, the phone button), and every one
## of them draws over it.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_debug_coins.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const SETTING := "sensen/dynamic_farm/debug_coins"
var checks := 0
var failures := 0

## The local save, and the internal test server's answer to `debug_coins` (or production's 403 with `refuse`).
class DebugStore extends LocalStore:
	var refuse := false
	var sent: Array = []
	func send(base_version: int, commands: Array) -> Dictionary:
		sent.append(commands)
		if commands.size() != 1 or commands[0].get("type") != "debug_coins": return super.send(base_version, commands)
		var saved := _load()
		if base_version != saved.version: return _failure("VERSION_CONFLICT", 0, {}, saved.farm, saved.version)
		if refuse: return _failure("DEBUG_COINS_DISABLED", 0, {}, saved.farm, saved.version)
		var farm: Dictionary = saved.farm.duplicate(true)
		farm.coins = int(farm.get("coins", 0)) + int(commands[0].amount)
		_save(farm, saved.version + 1)
		return {"ok": true, "farm": farm, "farm_version": saved.version + 1, "server_time": int(Time.get_unix_time_from_system() * 1000.0)}

## The voice team as the scene's row reads it, in a team of two (as test_parcel_farming_scene's TeamStandIn).
class TeamStandIn extends Node:
	signal changed
	signal card_changed
	func shows() -> bool: return true
	func in_team() -> bool: return true
	func members() -> Array: return [{"handle": "me"}, {"handle": "leo"}]
	func anyone_speaking() -> bool: return false
	func banned() -> bool: return false
	func can_speak() -> bool: return true
	func microphone_on() -> bool: return false
	func microphone_refused() -> bool: return false
	func speaking(_h: String) -> bool: return false
	func self_handle() -> String: return "me"
	func invite_card() -> Control: return null

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _wait_for(cond: Callable, secs := 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < deadline: await process_frame
	return cond.call()

## The own farm on its local save; returns the scene once its save is applied.
func _open(raw: Dictionary, store: DebugStore) -> Node:
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 30.0), "own parcel opens")
	var farming: Node = scene.get_node("ParcelFarming")
	_check(await _wait_for(func(): return farming.loaded()), "the save is applied")
	return scene

func _close(scene: Node) -> void:
	scene.queue_free()
	await process_frame
	await process_frame

## A local save with 40 coins, welcomed long ago (no gift on entering).
func _store(raw: Dictionary) -> DebugStore:
	var dir := "user://test_debug_coins_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.coins = 40
	seeded.welcomed_at = now - 8 * 86400000
	seeded.grants = {"watering": now}
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 3, "farm": seeded}))
	file.close()
	return DebugStore.new(raw.block_id, dir)

## SEN-C-722: in a team, on the smallest canvas (360x640) and a tall one (360x780), the button's rect meets none of the
## game's controls showing, and it sits under all of them (just over the world's touches). Both as a phone opens the farm
## (at its final size, never resized: V-2622, the button was placed before the phone button and stayed on the quick bar)
## and with the screen resized afterwards.
func _clear_of_controls(scene: Node, farming: Node, button: Button) -> void:
	var stand_in := _join_team(scene)
	var window_size := root.size
	for canvas: Vector2i in [Vector2i(360, 640), Vector2i(360, 780)]:
		root.size = canvas
		await process_frame
		await process_frame
		await _check_placement(scene, farming, button, canvas, "resized to")
	root.size = window_size
	await _leave_team(scene, stand_in)

## The scene's voice row in a team of two (TeamStandIn); _leave_team gives the real one back.
func _join_team(scene: Node) -> TeamStandIn:
	var row: Control = scene._voice_row
	var stand_in := TeamStandIn.new()
	stand_in.set_meta(&"real", row.get("team"))
	root.add_child(stand_in)
	row.set("team", stand_in)
	row.call("sync")
	return stand_in

func _leave_team(scene: Node, stand_in: TeamStandIn) -> void:
	var row: Control = scene._voice_row
	row.set("team", stand_in.get_meta(&"real"))
	row.call("sync")
	stand_in.queue_free()
	await process_frame

func _check_placement(scene: Node, farming: Node, button: Button, canvas: Vector2i, how: String) -> void:
	var row: Control = scene._voice_row
	var tag := "%s %s" % [how, canvas]
	scene._place_guide()
	await process_frame
	await process_frame
	var box: Control = row.get("box")
	var key: Control = row.get("key")
	_check(box.is_visible_in_tree() and key.is_visible_in_tree(), "%s: in a team the pill and mic key show" % tag)
	var own := button.get_global_rect()
	var others := {"mic key": key, "team pill": row.get("pill"), "place chip": scene._place_chip, "top bar": scene._header,
		"guide bar": farming._tip, "action keys": farming._keys, "second action": farming._second, "quick bar": farming._bar,
		"phone button": farming.phone_button}
	for label: String in others:
		var c: Control = others[label]
		if c == null or not c.is_visible_in_tree(): continue
		_check(not own.intersects(c.get_global_rect()), "%s: +1000 %s clear of the %s %s" % [tag, own, label, c.get_global_rect()])
	var phone: Rect2 = farming.phone_button.get_global_rect()
	_check(own.position.x >= 0.0 and own.end.y <= canvas.y and is_equal_approx(own.end.y, phone.end.y) and own.end.x < phone.position.x
		and own.position.y > (key as Control).get_global_rect().end.y,
		"%s: on screen, on the phone button's row just left of it, under the team row (%s / %s)" % [tag, own, phone])
	var canvas_layer: Node = button.get_parent()
	_check(button.get_index() == scene._controls.get_index() + 1, "%s: just over the world's touches" % tag)
	for c: Node in [scene._header, scene._place_chip, row, farming._ui]:
		_check(c.get_parent() == canvas_layer and c.get_index() > button.get_index(), "%s: %s draws over the button" % [tag, c.name])

## V-2622: the farm opened at its final size and never resized, as on a phone.
func _opened_at_size(raw: Dictionary) -> void:
	var window_size := root.size
	for canvas: Vector2i in [Vector2i(360, 640), Vector2i(360, 780)]:
		root.size = canvas
		await process_frame
		var scene := await _open(raw, _store(raw))
		var button: Button = scene._debug_coins
		_check(button != null, "opened at %s: the button" % canvas)
		if button != null:
			var stand_in := _join_team(scene)
			await _check_placement(scene, scene.get_node("ParcelFarming"), button, canvas, "opened at")
			await _leave_team(scene, stand_in)
		await _close(scene)
	root.size = window_size
	await process_frame

func _run() -> void:
	var raw: Dictionary = Fixture.farm()
	# The release and preview packages: no setting, no button.
	ProjectSettings.set_setting(SETTING, null)
	var plain := await _open(raw, _store(raw))
	_check(plain.find_child("DebugCoins", true, false) == null and plain._debug_coins == null, "no debug coins button without the setting")
	await _close(plain)

	# The internal package: the button, on the phone button's row just left of it.
	ProjectSettings.set_setting(SETTING, true)
	await _opened_at_size(raw)
	var store := _store(raw)
	var scene := await _open(raw, store)
	var farming: Node = scene.get_node("ParcelFarming")
	var before := int(farming.farm.get("coins", 0))
	var after := before + 1000
	var button: Button = scene._debug_coins
	_check(button != null and button.get_parent() == scene._canvas and button.text == "+1000", "the internal package shows +1000")
	if button != null:
		_check(button.size.y >= 44.0, "a 44 touch target")
		await _clear_of_controls(scene, farming, button)
		button.pressed.emit()
		_check(await _wait_for(func(): return int(farming.farm.get("coins", 0)) == after), "a press adds 1000 coins (%d → %s)" % [before, farming.farm.get("coins")])
		_check(store.sent.back() == [{"type": "debug_coins", "amount": 1000}], "it sends one debug_coins command (%s)" % [store.sent.back()])
		_check(await _wait_for(func(): return scene._coins.text == scene.coins_text(after), 5.0), "the coins capsule reads %d (%s)" % [after, scene._coins.text])
		_check(await _wait_for(func(): return not button.disabled, 5.0), "the button is pressable again")
		# Production's answer: 403 DEBUG_COINS_DISABLED; nothing changes.
		store.refuse = true
		var version: int = farming.farm_version
		button.pressed.emit()
		_check(await _wait_for(func(): return store.sent.size() >= 2 and not button.disabled, 5.0), "a refused press comes back")
		_check(int(farming.farm.get("coins", 0)) == after and farming.farm_version == version, "a refusal changes neither coins nor version")
	await _close(scene)
	ProjectSettings.set_setting(SETTING, null)
	print("DEBUG_COINS_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

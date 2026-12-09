extends SceneTree
## SEN-C-509 (owner's C-497#4 question 6): the internal test package's debug coins button on one's own farm. Only with
## `sensen/dynamic_farm/debug_coins` (set by the internal package alone; the release package refuses it at staging and
## readback, tools/android/test_worker_apk.py) is there a `DebugCoins` button; a press sends one `debug_coins` command and
## the reply's coins show in the top bar's capsule. A refusal (production answers 403 DEBUG_COINS_DISABLED) changes nothing.
## Without the setting, and on another player's farm, there is no button.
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

func _run() -> void:
	var raw: Dictionary = Fixture.farm()
	# The release and preview packages: no setting, no button.
	ProjectSettings.set_setting(SETTING, null)
	var plain := await _open(raw, _store(raw))
	_check(plain.find_child("DebugCoins", true, false) == null and plain._debug_coins == null, "no debug coins button without the setting")
	await _close(plain)

	# The internal package: the button, under the place chip at the right.
	ProjectSettings.set_setting(SETTING, true)
	var store := _store(raw)
	var scene := await _open(raw, store)
	var farming: Node = scene.get_node("ParcelFarming")
	var before := int(farming.farm.get("coins", 0))
	var after := before + 1000
	var button: Button = scene._debug_coins
	_check(button != null and button.get_parent() == scene._canvas and button.text == "+1000", "the internal package shows +1000")
	if button != null:
		_check(button.offset_top >= scene._place_chip.offset_bottom and button.size.y >= 44.0, "under the place chip, a 44 touch target")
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

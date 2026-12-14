extends SceneTree
## SEN-C-777 (R20, R37; C-748 final §8): the fish traps at the pier (parcel_pier.tscn on the local stand-in): with a trap in the bag,
## its facility button and `Fish Traps` strip by the entrance (LOCK-07 v2); the panel's row per trap (`Empty` → Set with a Pea Bait,
## `8h left` → a grey Collect, `Ready · 3 fish` → Collect); Set takes the bait and the save fixes the fish; eight hours on (the
## save's clock) Collect brings them into the bag. Without a trap no button.
##   godot --headless --path . --script res://tests/dynamic_farm/test_pier_traps.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_pier.tscn"
const PARCEL := "p-3512001"
const T0 := 1795392000000
const HOUR := 3600000
var DIR := "user://test_pier_traps_%d" % OS.get_process_id()
var checks := 0
var failures := 0
var _start := 0
var _shift_ms := 0
## Loaded at run time (they use autoloads).
var TrapsPanel: GDScript

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func push_instance(_path: String, _args := {}) -> Node: return null
	func pop_instance() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _until(cond: Callable, secs := 30.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < deadline: await process_frame
	return cond.call()

func _run() -> void:
	_start = Time.get_ticks_msec()
	TrapsPanel = load("res://scenes/dynamic_farm/traps_panel.gd")
	_model()
	DirAccess.make_dir_recursive_absolute(DIR)
	var router := Router.new()
	RouterFixture.install(root, router)
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0 + Time.get_ticks_msec() - _start + _shift_ms
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"fish_trap": 1, "bait_pea": 2},
		"welcomed_at": T0 - 86400000, "coins": 40, "level": 2}), 3)
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	router.stack.append(pier)
	root.add_child(pier)
	_check(await _until(func() -> bool: return not (pier.farm.is_empty() or pier.busy)), "the pier reads the save")
	var traps: Control = pier.traps_facility
	_check(traps != null, "the traps' facility is on the pier")
	# SEN-C-852 (SEN-C-832#15): the traps' own model on its mount by the entrance, standing while a trap is owned.
	var mount: Node3D = pier.pier.get_node_or_null(traps.MOUNT)
	_check(mount != null and mount == traps.mount_node and traps.spot == pier.walkable_point(pier.entrance + traps.SPOT)
		and mount.transform.is_equal_approx(traps.placement(traps.spot)) and is_equal_approx(mount.rotation_degrees.y, -78.0),
		"the traps' mount stands at their spot, turned −78° (%s)" % [mount.transform if mount != null else null])
	var trap_model: Node3D = mount.get_node_or_null("FishTrap") if mount != null else null
	_check(trap_model != null and trap_model.scene_file_path == traps.MODEL and trap_model.scale.is_equal_approx(Vector3.ONE),
		"the mount holds SEN-C-832's fish trap at its own size")
	_check(await _until(func() -> bool: return mount != null and mount.visible, 5.0), "a trap owned: its model shows")
	await _until(func() -> bool: return traps.spot != Vector3.ZERO, 5.0)
	_check(await _until(func() -> bool: return traps.icon.visible, 10.0) and not traps.bar.visible, "from the entrance: the traps' button, no strip yet")
	pier.walk_to(traps.spot)
	_check(await _until(func() -> bool: return traps.bar.visible, 15.0) and traps.bar.text == "Fish Traps" and traps.bar.fact == "",
		"walked up: the `Fish Traps` strip, nothing ready")
	pier.open_traps()
	_check(await _until(func() -> bool: return pier.traps_panel != null, 5.0), "a tap opens the traps' panel")
	var panel: Control = pier.traps_panel
	var row_icon := panel.find_child("Card_0", true, false).find_child("Icon", true, false) as TextureRect if panel.find_child("Card_0", true, false) != null else null
	_check(row_icon != null and row_icon.texture != null and row_icon.texture.resource_path == "res://assets/ui/v3/items/icon_item_fish_trap.png",
		"the trap's row shows the fish trap's own item art")
	_check(panel.title == "Fish Traps" and panel.keys.size() == 1 and panel.keys[0].label == "Set" and panel.keys[0].reason == "",
		"one trap: Fish Trap 1, Set")
	panel.keys[0].activated.emit()
	_check(await _until(func() -> bool: return pier.farm.get("traps", []).size() == 1 and int(pier.farm.bag.get("bait_pea", 0)) == 1),
		"Set: a pea bait taken, the trap set with its fish")
	_check((pier.farm.traps[0].fish as Array).size() == 3, "three fish fixed")
	await _until(func() -> bool: return pier.traps_panel.keys.has(0) and pier.traps_panel.keys[0].label == "Collect", 3.0)
	_check(pier.traps_panel.keys[0].reason == "Collect", "set: Collect waits (grey)")
	_shift_ms = 8 * HOUR + 1000
	var result: Dictionary = await pier.trap_command({"type": "collect_trap", "trap": 0})
	var fish := 0
	for id: String in pier.farm.bag: if id.begins_with("fish_") and id != "fish_trap": fish += int(pier.farm.bag[id])
	_check(result.get("ok", false) and fish == 3 and not pier.farm.has("traps"), "eight hours on: Collect, three fish in the bag (%s, %d, %s)" % [result.get("code"), fish, pier.farm.get("traps")])
	_check(pier.toast.current_text().begins_with("+"), "the catch is toasted (%s)" % pier.toast.current_text())
	pier.close_traps()
	print("PIER_TRAPS_TESTS checks=%d failures=%d" % [checks, failures])
	root.remove_child(pier)
	pier.free()
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	quit(1 if failures else 0)

## The panel's rows (pure).
func _model() -> void:
	var rules := ParcelFarm.rules()
	_check(TrapsPanel.model(rules, {"bag": {}}, T0).is_empty(), "no trap, no row")
	var rows: Array = TrapsPanel.model(rules, {"bag": {"fish_trap": 2}, "traps": [{"set_at": T0 - HOUR, "fish": ["fish_carp", "fish_carp", "fish_carp"]}]}, T0)
	_check(rows.size() == 2 and rows[0].state == "7h left" and rows[0].reason == "Collect" and rows[1].state == "Empty" and rows[1].reason == "Set"
		and rows[1].tiles[0].id == "bait_pea", "set 1h ago: 7h left; the second empty, no bait: a grey Set")
	rows = TrapsPanel.model(rules, {"bag": {"fish_trap": 1, "bait_pea": 1}, "traps": [{"set_at": T0 - 9 * HOUR, "fish": ["fish_carp", "fish_carp", "fish_carp"]}]}, T0)
	_check(rows[0].state == "Ready · 3 fish" and rows[0].command == {"type": "collect_trap", "trap": 0}, "ready: Collect")

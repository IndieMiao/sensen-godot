extends GdUnitTestSuite
## SEN-C-552 (SEN-C-510 R3/R4): a phone with no look of its own saved (a new install, another phone, its data cleared)
## takes the look the server keeps (the parcel farm's `outfit`) from the home read on the map, the farm's entry and the
## dressing room's shop; a look saved on this phone stays.

const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const RemoteStore := preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const WardrobeShop := preload("res://modules/avatar/wardrobe_shop.gd")

const DIR := "test_server_outfit"
const GLASSES := "glass10"   # a pack part, bought with coins

var _saved_base_dir: String
var _saved_user_id: String
var _saved_owned: Dictionary
var _heard: Array = []

## The map's claim endpoints with the home read only.
class HomeApi:
	var parcel := {}
	func mine() -> Dictionary:
		await Engine.get_main_loop().process_frame
		return {"ok": true, "status": 200, "code": "", "parcel": parcel}
	func starter_zone() -> Dictionary:
		return {"ok": true, "status": 200, "code": "", "zone": {}}

func before_test() -> void:
	_saved_base_dir = Avatar.store.base_dir
	_saved_user_id = Avatar.user_id
	_saved_owned = Avatar.owned_parts.duplicate()
	Avatar.store.base_dir = "user://" + DIR
	Avatar.user_id = "server_outfit_user"
	_clear()
	Avatar.set_owned_parts([])
	_heard = []
	Avatar.outfit_saved.connect(_on_saved)

func after_test() -> void:
	Avatar.outfit_saved.disconnect(_on_saved)
	Avatar.set_owned_parts([])
	_clear()
	Avatar.store.base_dir = _saved_base_dir
	Avatar.user_id = _saved_user_id
	Avatar.owned_parts = _saved_owned

func _clear() -> void:
	var d := DirAccess.open("user://")
	if d and d.dir_exists(DIR):
		for f in DirAccess.get_files_at("user://" + DIR): d.remove(DIR + "/" + f)

func _on_saved(config: AvatarConfig) -> void:
	_heard.append([config.duplicate_config(), Avatar.restoring])

## A builtin part of `slot` other than its default one.
func _builtin(slot: StringName) -> String:
	var fallback: String = Avatar.slot_table.default_config().slots.get(slot, "")
	for meta in Avatar.catalog.parts_for_slot(slot):
		if not meta.unreleased and meta.id != fallback: return meta.id
	return ""

func _look(parts: Dictionary) -> Dictionary:
	var cfg := Avatar.slot_table.default_config()
	for slot in parts: cfg.slots[slot] = parts[slot]
	return WardrobeShop.appearance(cfg)

func test_a_phone_with_no_look_saved_takes_the_servers() -> void:
	var cloth := _builtin(&"cloth")
	assert_bool(Avatar.store.has_outfit(Avatar.user_id)).is_false()
	assert_bool(Avatar.take_server_outfit(_look({&"cloth": cloth}))).is_true()
	assert_bool(Avatar.store.has_outfit(Avatar.user_id)).is_true()
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(cloth)
	# everything following the saved look hears it, told it came from the server
	assert_int(_heard.size()).is_equal(1)
	assert_str(_heard[0][0].slots[&"cloth"]).is_equal(cloth)
	assert_bool(_heard[0][1]).is_true()
	assert_bool(Avatar.restoring).is_false()

func test_a_look_saved_here_stays() -> void:
	var mine := Avatar.slot_table.default_config()
	assert_int(Avatar.save_outfit(mine)).is_equal(OK)
	_heard = []
	assert_bool(Avatar.take_server_outfit(_look({&"cloth": _builtin(&"cloth")}))).is_false()
	assert_array(Avatar.load_outfit().changed_slots(mine)).is_empty()
	assert_array(_heard).is_empty()

func test_no_outfit_or_a_malformed_one_changes_nothing() -> void:
	for raw in [null, {}, {"version": 2, "slots": {}}, {"version": 1, "slots": []}, "cloth1"]:
		assert_bool(Avatar.take_server_outfit(raw)).is_false()
	assert_bool(Avatar.store.has_outfit(Avatar.user_id)).is_false()
	assert_array(_heard).is_empty()

func test_the_farm_brings_the_bought_parts_the_look_wears() -> void:
	var farm := {"parts_bought": {GLASSES: 1}, "outfit": _look({&"glass": GLASSES})}
	assert_bool(Avatar.take_server_farm(farm)).is_true()
	assert_bool(Avatar.owns_part(GLASSES)).is_true()
	assert_str(Avatar.load_outfit().slots[&"glass"]).is_equal(GLASSES)
	assert_array(Avatar.store.load_owned(Avatar.user_id)).contains([GLASSES])

func test_the_home_read_on_the_map_restores_the_look() -> void:
	var cloth := _builtin(&"cloth")
	var api := HomeApi.new()
	api.parcel = {"parcel_id": "p1", "farm": {"outfit": _look({&"cloth": cloth})}}
	var claims := Claims.new()
	claims.api = api
	add_child(auto_free(claims))
	await claims.start()
	assert_bool(claims.has_home()).is_true()
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(cloth)

func test_the_farms_entry_restores_the_look() -> void:
	var cloth := _builtin(&"cloth")
	var store := RemoteStore.new(null, "p1", "d1")
	var out: Dictionary = store._result(ApiClient.Response.new(true, 200, {"parcel": {"parcel_id": "p1",
		"dataset_version": "d1", "farm_version": 4, "farm": {"v": 1, "outfit": _look({&"cloth": cloth})}}}), true)
	assert_bool(out.ok).is_true()
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(cloth)

func test_another_parcels_farm_is_not_taken() -> void:
	var store := RemoteStore.new(null, "p1", "d1")
	var out: Dictionary = store._result(ApiClient.Response.new(true, 200, {"parcel": {"parcel_id": "p2",
		"dataset_version": "d1", "farm_version": 4, "farm": {"outfit": _look({&"cloth": _builtin(&"cloth")})}}}), false)
	assert_str(out.code).is_equal("OTHER_PARCEL")
	assert_bool(Avatar.store.has_outfit(Avatar.user_id)).is_false()

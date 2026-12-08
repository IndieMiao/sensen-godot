extends GdUnitTestSuite
## SEN-C-562: the saved look is the signed-in account's (Avatar.use_account, called by Net on every sign-in, restore
## and sign-out). Another account signed in on the same phone neither wears nor saves the previous account's look: it
## starts from its own, else from its server's (take_server_farm), else from the default look. A look saved before the
## saves were per account goes to the first account signed in, unconfirmed: that account's server look replaces it.

const WardrobeShop := preload("res://modules/avatar/wardrobe_shop.gd")
const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const RemoteStore := preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")

const DIR := "test_account_outfit"
const ACCOUNT := "user://test_account_outfit_account.json"
const A := "acct_a"
const B := "acct_b"
const GLASSES := "glass10"   # a pack part, bought with coins

var _saved_base_dir: String
var _saved_user_id: String
var _saved_owned: Dictionary
var _heard: Array = []

## SEN-C-574: a request whose answer waits until `go` is emitted (an account switch is made meanwhile).
class Gate:
	signal go
	var asked := 0

## The map's claim endpoints with the home read only, answered once the gate opens.
class HomeApi:
	var gate: Gate
	var parcel := {}
	func mine() -> Dictionary:
		gate.asked += 1
		await gate.go
		return {"ok": true, "status": 200, "code": "", "parcel": parcel}
	func starter_zone() -> Dictionary:
		return {"ok": true, "status": 200, "code": "", "zone": {}}

func before_test() -> void:
	_saved_base_dir = Avatar.store.base_dir
	_saved_user_id = Avatar.user_id
	_saved_owned = Avatar.owned_parts.duplicate()
	Avatar.store.base_dir = "user://" + DIR
	Avatar.user_id = Avatar.SIGNED_OUT
	_clear()
	Avatar.set_owned_parts([])
	_heard = []
	Avatar.outfit_saved.connect(_on_saved)
	AccountSession.new().clear(ACCOUNT)

func after_test() -> void:
	Avatar.outfit_saved.disconnect(_on_saved)
	Avatar.set_owned_parts([])
	_clear()
	Avatar.store.base_dir = _saved_base_dir
	Avatar.user_id = _saved_user_id
	Avatar.owned_parts = _saved_owned
	AccountSession.new().clear(ACCOUNT)

func _clear() -> void:
	var d := DirAccess.open("user://")
	if d and d.dir_exists(DIR):
		for f in DirAccess.get_files_at("user://" + DIR): d.remove(DIR + "/" + f)

func _on_saved(config: AvatarConfig) -> void:
	_heard.append([config.duplicate_config(), Avatar.restoring, Avatar.user_id])

## A builtin part of `slot` other than its default one (`skip`: and other than these).
func _builtin(slot: StringName, skip: Array = []) -> String:
	var fallback: String = Avatar.slot_table.default_config().slots.get(slot, "")
	for meta in Avatar.catalog.parts_for_slot(slot):
		if not meta.unreleased and meta.id != fallback and not skip.has(meta.id): return meta.id
	return ""

func _config(parts: Dictionary) -> AvatarConfig:
	var cfg := Avatar.slot_table.default_config()
	for slot in parts: cfg.slots[slot] = parts[slot]
	return cfg

func _default_cloth() -> String:
	return Avatar.slot_table.default_config().slots[&"cloth"]

func test_another_account_does_not_wear_the_previous_ones_look() -> void:
	var cloth_a := _builtin(&"cloth")
	Avatar.use_account(A)
	assert_int(Avatar.save_outfit(_config({&"cloth": cloth_a}))).is_equal(OK)
	_heard = []
	Avatar.use_account(B)
	assert_str(Avatar.user_id).is_equal(B)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())
	assert_bool(Avatar.has_own_outfit()).is_false()
	# everything wearing the saved look hears B's, as a look not saved by the player
	assert_int(_heard.size()).is_equal(1)
	assert_str(_heard[0][0].slots[&"cloth"]).is_equal(_default_cloth())
	assert_bool(_heard[0][1]).is_true()
	assert_bool(Avatar.restoring).is_false()
	# A's look is kept for A
	assert_str(Avatar.store.load_outfit(A).slots[&"cloth"]).is_equal(cloth_a)

func test_the_new_account_takes_its_servers_look_and_saves_only_its_own() -> void:
	var cloth_a := _builtin(&"cloth")
	var cloth_b := _builtin(&"cloth", [cloth_a])
	Avatar.use_account(A)
	Avatar.set_owned_parts([GLASSES])
	assert_int(Avatar.save_outfit(_config({&"cloth": cloth_a, &"glass": GLASSES}))).is_equal(OK)
	Avatar.use_account(B)
	# B's farm on the server: B's look; A's bought part is not B's
	assert_bool(Avatar.owns_part(GLASSES)).is_false()
	assert_bool(Avatar.take_server_farm({"parts_bought": {}, "outfit": WardrobeShop.appearance(_config({&"cloth": cloth_b}))})).is_true()
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(cloth_b)
	assert_str(Avatar.load_outfit().slots[&"glass"]).is_not_equal(GLASSES)
	# B saves: B's save only
	var shoes := _builtin(&"shoes")
	assert_int(Avatar.save_outfit(_config({&"cloth": cloth_b, &"shoes": shoes}))).is_equal(OK)
	var a := Avatar.store.load_outfit(A)
	assert_str(a.slots[&"cloth"]).is_equal(cloth_a)
	assert_str(a.slots[&"glass"]).is_equal(GLASSES)
	assert_array(Avatar.store.load_owned(A)).contains([GLASSES])
	# back to A: A's look and parts again
	Avatar.use_account(A)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(cloth_a)
	assert_bool(Avatar.owns_part(GLASSES)).is_true()
	Avatar.use_account(B)
	assert_str(Avatar.load_outfit().slots[&"shoes"]).is_equal(shoes)

func test_a_server_with_no_look_leaves_the_default_one() -> void:
	Avatar.use_account(A)
	assert_int(Avatar.save_outfit(_config({&"cloth": _builtin(&"cloth")}))).is_equal(OK)
	Avatar.use_account(B)
	assert_bool(Avatar.take_server_farm({"v": 1})).is_false()
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())
	assert_bool(Avatar.store.has_outfit(B)).is_false()

func test_signing_out_wears_no_accounts_look() -> void:
	Avatar.use_account(A)
	assert_int(Avatar.save_outfit(_config({&"cloth": _builtin(&"cloth")}))).is_equal(OK)
	Avatar.use_account("")
	assert_str(Avatar.user_id).is_equal(Avatar.SIGNED_OUT)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())

func test_a_look_saved_before_goes_to_the_first_account_unconfirmed() -> void:
	var old := _builtin(&"cloth")
	assert_int(Avatar.store.save_outfit(Avatar.SIGNED_OUT, _config({&"cloth": old}))).is_equal(OK)
	Avatar.store.save_owned(Avatar.SIGNED_OUT, [GLASSES])
	Avatar.use_account(A)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(old)
	assert_bool(Avatar.owns_part(GLASSES)).is_true()
	assert_bool(Avatar.store.has_outfit(Avatar.SIGNED_OUT)).is_false()
	assert_bool(Avatar.has_own_outfit()).is_false()
	# the account's server look replaces it
	var server := _builtin(&"cloth", [old])
	assert_bool(Avatar.take_server_outfit(WardrobeShop.appearance(_config({&"cloth": server})))).is_true()
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(server)
	assert_bool(Avatar.has_own_outfit()).is_true()
	# and no later account gets it
	Avatar.use_account(B)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())

func test_a_save_confirms_the_look_saved_before() -> void:
	assert_int(Avatar.store.save_outfit(Avatar.SIGNED_OUT, _config({&"cloth": _builtin(&"cloth")}))).is_equal(OK)
	Avatar.use_account(A)
	assert_bool(Avatar.has_own_outfit()).is_false()
	var mine := _config({&"shoes": _builtin(&"shoes")})
	assert_int(Avatar.save_outfit(mine)).is_equal(OK)
	assert_bool(Avatar.has_own_outfit()).is_true()
	assert_bool(Avatar.take_server_outfit(WardrobeShop.appearance(_config({})))).is_false()
	assert_array(Avatar.load_outfit().changed_slots(mine)).is_empty()

func test_a_look_saved_before_is_put_aside_for_an_account_with_its_own() -> void:
	var own := _builtin(&"cloth")
	assert_int(Avatar.store.save_outfit(A, _config({&"cloth": own}))).is_equal(OK)
	assert_int(Avatar.store.save_outfit(Avatar.SIGNED_OUT, _config({&"cloth": _builtin(&"cloth", [own])}))).is_equal(OK)
	Avatar.use_account(A)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(own)
	assert_bool(Avatar.has_own_outfit()).is_true()
	assert_bool(Avatar.store.has_outfit(Avatar.SIGNED_OUT)).is_false()
	Avatar.use_account(B)
	assert_bool(Avatar.store.has_outfit(B)).is_false()

func _net(responses: Array) -> Array:
	var t := FakeTransport.new(responses)
	var n = load("res://modules/net/net_service.gd").new()
	add_child(auto_free(n))
	n.use_transport(t.callable(), "https://account.test/v1", ACCOUNT)
	n.avatar_follows_account = true
	return [n, t]

func test_net_switches_the_saves_on_sign_in_and_sign_out() -> void:
	var pair := _net([
		{"status": 404, "json": {"code": "NO_FARM"}},   # A's farm
		{"status": 401, "json": {"code": "UNAUTHENTICATED"}},   # online probe
		{"status": 204, "json": {}},   # DELETE /auth/token
		{"status": 404, "json": {"code": "NO_FARM"}},   # B's farm
		{"status": 401, "json": {"code": "UNAUTHENTICATED"}},
	])
	var n = pair[0]
	var cloth_a := _builtin(&"cloth")
	assert_bool(await n.sign_in_with({"token": "tok-a", "user_id": A, "player_id": "pa"})).is_true()
	assert_str(Avatar.user_id).is_equal(A)
	assert_int(Avatar.save_outfit(_config({&"cloth": cloth_a}))).is_equal(OK)
	await n.sign_out(false)
	assert_str(Avatar.user_id).is_equal(Avatar.SIGNED_OUT)
	assert_bool(await n.sign_in_with({"token": "tok-b", "user_id": B, "player_id": "pb"})).is_true()
	assert_str(Avatar.user_id).is_equal(B)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())
	assert_str(Avatar.store.load_outfit(A).slots[&"cloth"]).is_equal(cloth_a)

func test_net_restoring_the_saved_account_wears_its_look() -> void:
	var cloth_a := _builtin(&"cloth")
	assert_int(Avatar.store.save_outfit(A, _config({&"cloth": cloth_a}))).is_equal(OK)
	AccountSession.new().adopt({"token": "tok-a", "user_id": A, "player_id": "pa"}, ACCOUNT)
	var pair := _net([{"status": 200, "json": {"user_id": A, "player_id": "pa"}}])
	var n = pair[0]
	assert_bool(await n.restore_saved_account()).is_true()
	assert_str(Avatar.user_id).is_equal(A)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(cloth_a)

func test_a_tests_injected_transport_leaves_the_saves_alone() -> void:
	var t := FakeTransport.new([{"status": 404, "json": {}}, {"status": 401, "json": {}}])
	var n = load("res://modules/net/net_service.gd").new()
	add_child(auto_free(n))
	n.use_transport(t.callable(), "https://account.test/v1", ACCOUNT)
	Avatar.user_id = "set_by_test"
	assert_bool(await n.sign_in_with({"token": "tok-a", "user_id": A, "player_id": "pa"})).is_true()
	assert_str(Avatar.user_id).is_equal("set_by_test")


# --- SEN-C-574: answers in flight across a switch, the look saved before handed over once ---

## A farm as the server keeps it for an account: its look and bought parts.
func _farm(cloth: String) -> Dictionary:
	return {"parts_bought": {GLASSES: 1}, "outfit": WardrobeShop.appearance(_config({&"cloth": cloth, &"glass": GLASSES}))}

## B has no look of its own: nothing written for B, B wears the default look and owns none of A's parts.
func _assert_b_untouched() -> void:
	assert_str(Avatar.user_id).is_equal(B)
	assert_bool(Avatar.store.has_outfit(B)).is_false()
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())
	assert_bool(Avatar.owns_part(GLASSES)).is_false()
	assert_array(Avatar.store.load_owned(B)).is_empty()

func test_an_answer_asked_for_the_previous_account_is_not_taken() -> void:
	Avatar.use_account(A)
	Avatar.use_account(B)
	_heard = []
	assert_bool(Avatar.take_server_farm(_farm(_builtin(&"cloth")), A)).is_false()
	assert_bool(Avatar.take_server_outfit(WardrobeShop.appearance(_config({&"cloth": _builtin(&"cloth")})), A)).is_false()
	Avatar.set_owned_parts([GLASSES], A)
	_assert_b_untouched()
	assert_array(_heard).is_empty()
	# asked for B: taken
	assert_bool(Avatar.take_server_farm(_farm(_builtin(&"cloth")), B)).is_true()
	assert_bool(Avatar.owns_part(GLASSES)).is_true()

func test_the_shops_read_in_flight_across_a_switch_is_dropped() -> void:
	var gate := Gate.new()
	var shop := WardrobeShop.new()
	var cloth_a := _builtin(&"cloth")
	shop.request = func(_method: String, _path: String, _body: Variant) -> Dictionary:
		gate.asked += 1
		await gate.go
		return {"ok": true, "status": 200, "json": {"shop": [], "bought": {GLASSES: 1}, "coins": 50, "farm_version": 3,
			"outfit": WardrobeShop.appearance(_config({&"cloth": cloth_a, &"glass": GLASSES}))}}
	Avatar.use_account(A)
	var done := [null]
	var read := func(): done[0] = await shop.fetch()
	read.call()
	assert_int(gate.asked).is_equal(1)
	Avatar.use_account(B)
	gate.go.emit()
	await get_tree().process_frame
	assert_bool(done[0]).is_false()
	assert_int(shop.state).is_equal(WardrobeShop.State.FAILED)
	_assert_b_untouched()
	assert_bool(Avatar.store.has_outfit(A)).is_false()   # nor kept as A's: A reads its own again

func test_the_shops_command_answer_across_a_switch_is_dropped() -> void:
	var gate := Gate.new()
	var shop := WardrobeShop.new()
	shop.state = WardrobeShop.State.READY
	shop.farm_version = 3
	shop.request = func(_method: String, _path: String, _body: Variant) -> Dictionary:
		gate.asked += 1
		await gate.go
		return {"ok": false, "status": 409, "json": {"code": "VERSION_CONFLICT",
			"parcel": {"farm_version": 4, "farm": {"coins": 5, "parts_bought": {GLASSES: 1}}}}}
	Avatar.use_account(A)
	var done := [null]
	var buy := func(): done[0] = await shop.buy(GLASSES)
	buy.call()
	Avatar.use_account(B)
	gate.go.emit()
	await get_tree().process_frame
	assert_str(done[0].code).is_equal(WardrobeShop.ACCOUNT_CHANGED)
	assert_bool(done[0].ok).is_false()
	assert_int(gate.asked).is_equal(1)   # not sent again with the new account's token
	assert_int(shop.farm_version).is_equal(3)
	_assert_b_untouched()

func test_the_farms_answer_in_flight_across_a_switch_is_dropped() -> void:
	var gate := Gate.new()
	var transport := func(_method: String, _url: String, _headers: PackedStringArray, _body: String) -> ApiClient.Response:
		gate.asked += 1
		await gate.go
		return ApiClient.Response.new(true, 200, {"parcel": {"parcel_id": "p1", "dataset_version": "d1", "farm_version": 4,
			"farm": _farm(_builtin(&"cloth"))}})
	var store := RemoteStore.new(ApiClient.new("https://example.test/v1", transport), "p1", "d1")
	for kind in ["enter", "read", "send"]:
		Avatar.use_account(A)
		var done := [null]
		var ask := func():
			match kind:
				"enter": done[0] = await store.enter()
				"read": done[0] = await store.read()
				_: done[0] = await store.send(3, [])
		ask.call()
		Avatar.use_account(B)
		gate.go.emit()
		await get_tree().process_frame
		assert_bool(done[0].ok).override_failure_message(kind).is_true()   # the farm is still shown as it came
		_assert_b_untouched()
	assert_int(gate.asked).is_equal(3)

func test_the_home_read_on_the_map_across_a_switch_is_dropped() -> void:
	var api := HomeApi.new()
	api.gate = Gate.new()
	api.parcel = {"parcel_id": "p1", "farm": _farm(_builtin(&"cloth"))}
	var claims := Claims.new()
	claims.api = api
	add_child(auto_free(claims))
	Avatar.use_account(A)
	claims.start()
	Avatar.use_account(B)
	api.gate.go.emit()
	await get_tree().process_frame
	assert_bool(claims.has_home()).is_true()
	_assert_b_untouched()

func test_the_look_saved_before_is_handed_over_only_once() -> void:
	var old := _builtin(&"cloth")
	assert_int(Avatar.store.save_outfit(Avatar.SIGNED_OUT, _config({&"cloth": old}))).is_equal(OK)
	Avatar.use_account(A)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(old)
	assert_bool(Avatar.store.handed_over()).is_true()
	# a look saved later while signed out stays the signed-out one's
	Avatar.use_account("")
	var later := _builtin(&"cloth", [old])
	Avatar.store.save_owned(Avatar.SIGNED_OUT, [GLASSES])
	assert_int(Avatar.save_outfit(_config({&"cloth": later}))).is_equal(OK)
	Avatar.use_account(B)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())
	assert_bool(Avatar.store.has_outfit(B)).is_false()
	assert_bool(Avatar.owns_part(GLASSES)).is_false()
	assert_str(Avatar.store.load_outfit(Avatar.SIGNED_OUT).slots[&"cloth"]).is_equal(later)
	# A signing in again does not get it either
	Avatar.use_account(A)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(old)

func test_nothing_to_hand_over_still_marks_it_done() -> void:
	Avatar.use_account(A)
	assert_bool(Avatar.store.handed_over()).is_true()
	Avatar.use_account("")
	assert_int(Avatar.save_outfit(_config({&"cloth": _builtin(&"cloth")}))).is_equal(OK)
	Avatar.use_account(B)
	assert_str(Avatar.load_outfit().slots[&"cloth"]).is_equal(_default_cloth())

func test_net_follows_the_account_once_the_session_has_switched() -> void:
	var pair := _net([
		{"status": 404, "json": {"code": "NO_FARM"}},
		{"status": 401, "json": {"code": "UNAUTHENTICATED"}},
		{"status": 204, "json": {}},
	])
	var n = pair[0]
	var tokens: Array = []
	var record := func(_config: AvatarConfig): tokens.append([Avatar.user_id, n.client.token])
	Avatar.outfit_saved.connect(record)
	assert_bool(await n.sign_in_with({"token": "tok-a", "user_id": A, "player_id": "pa"})).is_true()
	await n.sign_out(false)
	Avatar.outfit_saved.disconnect(record)
	# the saves switch with the new token already in use: a request sent with the old one was asked for the old account
	assert_array(tokens).is_equal([[A, "tok-a"], [Avatar.SIGNED_OUT, ""]])

extends SceneTree
## C-32 claim flow against the in-memory C-31 stand-in and a fake native bridge. Fake data proves the client
## logic only; it is not evidence of a real claim, a save or device rendering.
const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const ClaimApi := preload("res://modules/dynamic_farm/map/claim_api.gd")
const Selection := preload("res://modules/dynamic_farm/map/selection_controller.gd")
const FakeServer := preload("res://modules/dynamic_farm/map/fake_parcel_server.gd")
const Fixture := preload("res://tests/dynamic_farm/selection_fixtures.gd")
const CameraInput := preload("res://modules/dynamic_farm/map/geo_native_camera.gd")
const OWN_FARM := "sensen/dynamic_farm/own_farm"
const LOCAL_SAVE := "sensen/dynamic_farm/local_farm_save"
const Farm := preload("res://modules/dynamic_farm/parcel_farm.gd")
const Guide := preload("res://modules/dynamic_farm/parcel_guide.gd")
const RouterFixture := preload("res://tests/dynamic_farm/app_router_fixture.gd")
const FirstHomeMarkerScript := preload("res://scenes/dynamic_farm/first_home_marker.gd")
const ParcelCoins := preload("res://modules/dynamic_farm/parcel_coins.gd")
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
class Native extends MapBridge:
	var states := {} # block_id -> {selected, claimed, own[, candidate]}, as native ParcelLayerState keeps them
	var batches: Array = []
	var names: Array = []
	var highlights: Array = []
	func supports_parcels() -> bool: return true
	func set_parcel_states(gen: int, batch: String) -> void:
		batches.append([gen, JSON.parse_string(batch)])
		for row in JSON.parse_string(batch):
			if row.selected or row.claimed or row.own or row.get("candidate", false): states[row.block_id] = row
			else: states.erase(row.block_id)
	func set_parcel_claims(_gen: int, claims: String) -> void: names = JSON.parse_string(claims)
	func set_parcel_building_highlight(gen: int, key: String, parcel := "") -> void: highlights.append([gen, key, parcel])
	var zones: Array = [] # [generation, zone JSON] as sent (C-130)
	func set_starter_zone(gen: int, json: String) -> void: zones.append([gen, json])
## The map's 3D opening needs a bridge that can make the map opaque (C-115's room opens like the parcel).
class OpaqueBridge extends MapBridge:
	func supports_surface_opacity() -> bool: return true
	func set_map_occlusion_color(_rgb: String) -> bool: return true
	func set_godot_surface_opaque(_opaque: bool) -> bool: return true
class Router extends Node:
	var opened: Array = []
	func open_instance(path: String, args: Dictionary, _hold := Callable()) -> void: opened.append([path, args])
	func top_instance() -> Node: return null
class Selector extends Node:
	signal changed
	var selection := {}
	var busy := false
	var map_ready := true
	var parcels := true # SEN-C-884: the map has parcel layers (as on Android)
	var generation := 4
	var message := ""
	var manifest := {"native_map": {"minzoom": 16}}
	var _options: Array = []
	var opened := 0
	var releases_opened: Array = []
	var releases := {} # Earlier releases still serving their farms (selection_controller.release_base).
	var homes: Array = []
	func open_farm(release := "") -> void: opened += 1; releases_opened.append(release)
	func home_release(claimed: String) -> String: return claimed if releases.has(claimed) else str(manifest.get("dataset_version", ""))
	func select_home(id: String, release: String) -> void: homes.append([id, release])
	var config := {}
	var taps := 0
	func tap(_point: Vector2, _zoom: float) -> void: taps += 1
	var retries := 0
	func retry() -> void: retries += 1
	func pause() -> void: pass
	func activate() -> void: pass
var checks := 0
var failures := 0

func _initialize() -> void: _run.call_deferred()

func check(value: bool, text: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", text)

func controller(server: RefCounted, token: String, native: Native) -> Node:
	var c := Claims.new(); c.api = ClaimApi.new(server.client(token)); c.bridge = native
	root.add_child(c)
	return c

func _run() -> void:
	await _server_contract()
	await _first_home_flow()
	await _map_card()
	await _second_parcel_card()
	await _repick_flow()
	await _account_restore()
	await _account_kept_on_server_errors()
	await _account_row()
	await _home_framing()
	await _earlier_release_home()
	await _no_guest_sign_in()
	await _account_gate()
	await _starter_zone()
	await _first_home_light()
	await _offered_houses_3d()
	await _home_self_heal()
	await _plot_coins_refresh()
	await _home_retry_rules()
	await _first_sign_in_home()
	for name in ACCOUNT_FILES:
		if FileAccess.file_exists(_account_file(name)): DirAccess.remove_absolute(_account_file(name))
	print("DYNAMIC CLAIM ", checks - failures, "/", checks)
	quit(1 if failures else 0)

func _server_contract() -> void:
	var server := FakeServer.new()
	var a := ClaimApi.new(server.client("fake-a"))
	var b := ClaimApi.new(server.client("fake-b"))
	var center := [-122.45, 37.73]
	var free_id := _free_ids(server, 2)
	var first: Dictionary = await a.claim(free_id[0], center)
	check(first.ok and first.status == 201 and first.parcel.parcel_id == free_id[0], "first claim is created (201)")
	var again: Dictionary = await a.claim(free_id[0], center)
	check(again.ok and again.status == 200, "retrying the same claim is idempotent (200)")
	var second: Dictionary = await a.claim(free_id[1], center)
	check(not second.ok and second.code == "ALREADY_CLAIMED" and second.parcel.parcel_id == free_id[0], "a second parcel is refused with the player's own parcel")
	var taken: Dictionary = await b.claim(free_id[0], center)
	check(not taken.ok and taken.code == "PARCEL_TAKEN", "another player's parcel cannot be claimed")
	var seen: Dictionary = await b.owners([free_id[0], free_id[1]])
	check(seen.owners[free_id[0]].owner == "other" and seen.owners[free_id[0]].nickname == "Ash", "the other account sees owner 'other' with the claimer's nickname")
	check(seen.owners[free_id[1]].owner == "none", "untouched parcel is unclaimed")
	var mine: Dictionary = await a.owners([free_id[0]])
	check(mine.owners[free_id[0]].owner == "mine", "the claimer sees owner 'mine'")
	var area: Dictionary = await b.owners_in([-122.46, 37.72, -122.44, 37.74])
	check(area.ok and area.owners.has(free_id[0]), "area query lists claimed parcels")
	check(not (await a.owners_in([-123.0, 37.0, -122.0, 38.0])).ok, "area wider than 0.25° is not requested")
	server.reselect = false
	var refused: Dictionary = await a.abandon()
	check(not refused.ok and refused.status == 403 and refused.code == "RESELECT_DISABLED", "release server refuses give-up")
	check((await a.mine()).parcel.parcel_id == free_id[0], "refused give-up keeps the home")
	server.reselect = true
	check((await a.abandon()).ok and (await a.mine()).parcel.is_empty(), "internal server lets the player give up and choose again")
	check((await ClaimApi.new(server.client("nobody")).claim(free_id[1], center)).code == "UNAUTHENTICATED", "unknown token cannot claim")
	# C-43: claims carry the configured release; a client still on another release is refused.
	var r5 := FakeServer.new(); r5.dataset = "sf-dynamic-farm-20261124-r5"
	var r5_id: String = _free_ids(r5, 1)[0]
	var stale: Dictionary = await ClaimApi.new(r5.client("fake-a")).claim(r5_id, center)
	check(not stale.ok and stale.code == "SCHEMA", "claim for another dataset release is refused")
	var current: Dictionary = await ClaimApi.new(r5.client("fake-a"), r5.dataset).claim(r5_id, center)
	check(current.ok and current.parcel.dataset_version == r5.dataset, "claim on the configured release records that release")
	check((await ClaimApi.new(r5.client("fake-a"), r5.dataset).owners([r5_id])).owners[r5_id].owner == "mine", "owner query uses the configured release")

func _first_home_flow() -> void:
	var server := FakeServer.new()
	var ids := _free_ids(server, 2)
	var taken := _taken_id(server)
	var native := Native.new()
	var a := controller(server, "fake-a", native)
	await a.start()
	check(a.mine_known and not a.has_home(), "a new player has no home yet")
	a.attach(4, ids[0])
	await process_frame
	check(a.status(ids[0]) == "none" and native.states.is_empty(), "claimable selection adds no parcel state (C-28 yellow building fill stays)")
	check(native.highlights.is_empty(), "claimable selection keeps the yellow building highlight")
	await a.claim({"block_id": ids[0], "center": [-122.45, 37.73]})
	check(a.has_home() and a.status(ids[0]) == "mine", "claim makes the parcel the player's home")
	check(native.states[ids[0]].own and native.states[ids[0]].selected and not native.states[ids[0]].claimed, "own parcel is sent as own (green) and selected")
	check(native.highlights.back() == [4, "", ""], "owned selection drops the yellow highlight so green shows")
	a.attach(4, ids[1])
	await process_frame
	check(a.status(ids[1]) == "none" and a.has_home(), "another free parcel stays unclaimable for a player with a home")
	check(native.states[ids[0]].own and not native.states[ids[0]].selected, "home stays green after selecting elsewhere")
	await a.claim({"block_id": ids[1], "center": [-122.45, 37.73]})
	check(a.message == "You already have a home." and a.status(ids[1]) == "none", "client cannot take a second parcel")
	a.attach(4, taken)
	await process_frame
	check(a.status(taken) == "other" and native.states[taken].claimed and not native.states[taken].own, "someone else's parcel is sent as claimed (red)")
	check(native.names.any(func(row): return row.block_id == taken and row.nickname == FakeServer.NEIGHBOUR), "claimer name layer gets the neighbour's nickname")
	# Reopen: a fresh controller and a new native generation read the home back from the server.
	a.pause(); a.queue_free()
	var reopened := Native.new()
	var again := controller(server, "fake-a", reopened)
	await again.start()
	again.attach(9, "")
	check(again.has_home() and reopened.states[ids[0]].own and reopened.batches.back()[0] == 9, "reopening restores the green home on the new generation")
	var b_native := Native.new()
	var b := controller(server, "fake-b", b_native)
	await b.start()
	b.attach(4, ids[0])
	await process_frame
	check(b.status(ids[0]) == "other" and b.nickname(ids[0]) == "Ash" and b_native.states[ids[0]].claimed, "second account sees the first account's home in red with its name")
	await b.claim({"block_id": ids[0], "center": [-122.45, 37.73]})
	check(not b.has_home() and b.message == "Someone just claimed this parcel.", "second account cannot claim the first account's home")
	again.reselect = false
	await again.abandon()
	check(again.has_home(), "without the internal setting give-up does nothing")
	again.reselect = true
	await again.abandon()
	check(not again.has_home() and not reopened.states.has(ids[0]), "internal give-up clears the home and its green state")
	var guest := controller(server, "nobody", Native.new())
	await guest.start()
	check(guest.signed_out and not guest.mine_known, "signed-out player is told to sign in, not offered a claim")
	# A failed first read is retried when the player picks a parcel.
	var flaky := controller(server, "fake-b", Native.new())
	flaky.api.client.token = "nobody"
	await flaky.start()
	check(not flaky.mine_known, "first read can fail")
	flaky.api.client.token = "fake-b"
	flaky.attach(4, ids[1])
	await process_frame
	check(flaky.mine_known and not flaky.signed_out and flaky.status(ids[1]) == "none", "selecting a parcel retries the player's own parcel")
	# Area reads keep adding rows; the list stays bounded and keeps the home and the selection.
	var many := {}
	for i in Claims.MAX_OWNERS + 50: many["p-9%05d" % i] = {"owner": "other", "nickname": "N"}
	again.mine = {"parcel_id": "p-home"}; again.owners["p-home"] = {"owner": "mine", "nickname": ""}
	again.attach(9, "p-sel"); again.owners["p-sel"] = {"owner": "other", "nickname": "S"}
	again._merge(many)
	check(again.owners.size() == Claims.MAX_OWNERS and again.owners.has("p-home") and again.owners.has("p-sel") and again.owners.has("p-9%05d" % (Claims.MAX_OWNERS + 49)), "owner list is capped below the native limit, keeping home, selection and newest rows")
	again.queue_free(); b.queue_free(); guest.queue_free(); flaky.queue_free()

func _map_card() -> void:
	var server := FakeServer.new()
	var ids := _free_ids(server, 2)
	var taken := _taken_id(server)
	var native := Native.new()
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page) # Without the isolated build flag the page builds its UI only.
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation # No native camera: skip framing and area reads.
	page._claims = controller(server, "fake-a", native); page._claims.changed.connect(page._render)
	await page._claims.start()
	page._claims.reselect = false
	# C-35: with nothing selected the card says where to go next, only in a package that enters one's own farm.
	selector.selection = {}
	page._render()
	check(page._message.text == page.PICK_PREVIEW and page._hint.visible and not page._card.visible,
		"preview package, nothing selected: the hint says 'Choose a parcel to explore in 3D.' and no card shows")
	ProjectSettings.set_setting(OWN_FARM, true)
	page._render()
	check(page._message.text == page.PICK_FIRST, "no home yet, nothing selected: 'Tap a building to choose your first home.'")
	# C-88#5: the selector's idle prompt and the next step said the same thing at the top and the bottom; one line now.
	selector.message = Selection.PROMPT
	page._render()
	var said := func(text: String) -> int: return page.find_children("*", "Label", true, false).filter(func(l): return l.text == text and l.is_visible_in_tree()).size()
	check(page._message.text == page.PICK_FIRST and said.call(page.PICK_FIRST) == 1 and said.call(Selection.PROMPT) == 0,
		"with no home the map says 'Tap a building to choose your first home.' once and not the idle prompt as well")
	selector.message = Selection.QUERY_FAILED
	page._render()
	check(page._error_card.visible and page._error_line.text == Selection.QUERY_FAILED and not page._hint.visible and page._retry.visible,
		"a failed read shows its line with Retry on the load-failure card, not in the hint")
	selector.message = "Zoom in to choose a farm."
	page._render()
	check(not page._error_card.visible and page._message.text == "Zoom in to choose a farm.", "what the map is doing reads in the hint")
	selector.message = ""
	var farming_page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(farming_page)
	check(page.find_children("*", "Label", true, false).any(func(l): return l.text.begins_with("Explore and walk.")) \
		and not farming_page.find_children("*", "Label", true, false).any(func(l): return l.text.begins_with("Explore and walk.")),
		"only the preview package still says farming comes later")
	farming_page.queue_free()
	selector.selection = Fixture.metadata(ids[0]); selector.selection.block_id = ids[0]
	page._render(); await process_frame
	check(page._claim.visible and not page._claim.disabled and not page._enter.visible and page._open.visible, "free parcel shows 'Make this my first home'")
	check(page._card.visible and not page._hint.visible and page._card_tag.text == "Parcel" and page._details.text == "Not claimed"
		and page._card_name.text == str(selector.selection.name), "the parcel card names the parcel, says it is not claimed, and the hint steps aside")
	# SEN-C-793 (R31): the card says the most land the parcel can open (the server's cap).
	var core := int(selector.selection.core_cell_count)
	check(page._card_land.visible and page._card_land.text == page.land_line(core)
		and page._card_land.text == "Land up to %d tiles" % clampi(roundi(core * 0.42 / 10.0) * 10, 240, 600),
		"the parcel card: '%s'" % page._card_land.text)
	page._claim.pressed.emit()
	check(page._confirm.visible and not page._claim.visible, "claim asks for confirmation first")
	page._claim_selection(); await process_frame
	check(page._enter.visible and not page._claim.visible and not page._open.visible, "after claiming the card offers 'Enter my farm'")
	check(page._card_tag.text == "Your home" and page._details.text == "Your home" and not page._confirm.visible and not page._claim_toast.visible,
		"the claimed parcel's card reads 'Your home'")
	page._claims.message = "Could not claim. Try again."; page._render()
	check(page._claim_toast.visible and page._claim_note.text == "Could not claim. Try again.", "a claim failure shows on a toast")
	page._claims.message = ""; page._render()
	var picked: Dictionary = selector.selection
	selector.selection = {}
	page._render()
	check(page._message.text == page.PICK_HOME, "with a home, nothing selected: 'Tap your green parcel, then Enter my farm.'")
	await _map_guide(page, selector, picked)
	ProjectSettings.set_setting(OWN_FARM, false)
	selector.selection = picked
	page._render()
	check(not page._reselect.visible, "release package shows no give-up entry")
	check(native.states[ids[0]].own, "claimed parcel turns green on the map")
	page._enter.pressed.emit()
	check(selector.opened == 1 and page._entering == ids[0], "'Enter my farm' opens the parcel as an entry to that home")
	page._preview()
	check(selector.opened == 2 and page._entering.is_empty(), "'Preview in 3D' opens a read-only preview")
	page._claims.reselect = true; page._render()
	check(page._reselect.visible, "internal package shows 'Give up and choose again'")
	# Q-156: the server refuses a guest's give-up, so a guest (no account) has no give-up entry; signing in shows it.
	var account: AccountSession = root.get_node("Net").account
	page._sync_guest(); page._render()
	check(page._claims.guest and not page._reselect.visible and page._enter.visible, "a guest with a home sees no give-up entry")
	page._claims.abandon(); await process_frame
	check(page._claims.has_home() and not page._claims.busy, "a guest's give-up is not sent")
	account.token = "fake-a"; account.user_id = "user-a"
	page._sync_guest(); page._render()
	check(not page._claims.guest and page._reselect.visible, "after signing in the give-up entry appears")
	account.token = ""; account.user_id = ""
	selector.selection = Fixture.metadata(ids[1]); selector.selection.block_id = ids[1]
	page._render(); await process_frame
	check(not page._claim.visible and page._details.text == "You already have a home.", "a second free parcel cannot be claimed")
	selector.selection = Fixture.metadata(taken); selector.selection.block_id = taken
	page._render(); await process_frame
	check(not page._claim.visible and page._open.visible and page._details.text == "Claimed by " + FakeServer.NEIGHBOUR, "someone else's parcel is view-only with the claimer's name")
	# C-894 (C-887): a Chinese claimer on the card. Where the system has no Chinese face (iOS: boxes) the owner line
	# draws Nunito Bold with Noto Sans SC behind it; on a phone, and for an English name on iOS, Nunito alone as before.
	var system_before: bool = ChatFont.system_cjk
	page._claims.owners[taken].nickname = "测试D"
	for system in [true, false]:
		ChatFont.system_cjk = system
		page._render()
		check(page._details.text == "Claimed by 测试D" and page._details.has_theme_font_override(&"font") != system
			and (page._details.get_theme_font(&"font") == ChatFont.cjk(&"bold")) != system,
			"%s: the card's `Claimed by 测试D` draws %s" % ["a phone" if system else "iOS", "in its style's Nunito" if system else "in Nunito with Noto Sans SC"])
	page._claims.owners[taken].nickname = FakeServer.NEIGHBOUR
	page._render()
	check(not page._details.has_theme_font_override(&"font"), "iOS: `Claimed by` an English name goes back to Nunito alone")
	ChatFont.system_cjk = system_before
	page._claims.owners[taken].nickname = "" # An owner without a display name, or a PARCEL_TAKEN race before the re-read.
	page._render()
	check(page._details.text == "Claimed" and native.names.any(func(row): return row.block_id == taken and row.nickname == "Claimed"), "an owner without a name reads 'Claimed' on the card and on the map")
	page._claims.owners[taken].nickname = FakeServer.NEIGHBOUR
	page._claims.reselect = true
	selector.selection = Fixture.metadata(ids[0]); selector.selection.block_id = ids[0]
	page._render(); await process_frame
	page._reselect.pressed.emit(); await process_frame
	check(not page._claims.has_home() and page._claim.visible, "giving up lets the player choose again")
	var guest := controller(server, "nobody", Native.new())
	await guest.start()
	page._claims = guest; guest.changed.connect(page._render)
	selector.selection = Fixture.metadata(ids[1]); selector.selection.block_id = ids[1]
	page._render(); await process_frame
	check(guest.status(ids[1]) == "unknown" and page._details.text == "Sign in to claim a home." and not page._claim.visible, "signed-out player sees 'Sign in to claim a home.' even though ownership can't be read")
	check(page._account_button.visible and page._account_button.text == "Sign in", "signed-out player gets a 'Sign in' button")
	page._account_button.pressed.emit(); await process_frame
	var panels: Array = page.find_children("*", "AccountPanel", true, false)
	check(panels.size() == 1 and panels[0].mode == "sign_in", "'Sign in' opens the existing account panel")
	for panel in panels: panel.free()
	# After signing in, ownership is re-read for the new identity.
	guest.api.client.token = "fake-b"
	guest.forget(); await process_frame
	page._render()
	check(not guest.signed_out and guest.mine_known and guest.status(ids[1]) == "none" and page._claim.visible, "after signing in the card re-reads ownership and offers the claim")
	page.queue_free(); selector.queue_free(); guest.queue_free()
	await process_frame

## C-61: the card names the next step done off the parcel (the home's save). C-115: Market and Carpenter are gone; the
## Washington Square pin opens its place card and Go opens the 3D room through the router, with the home's parcel save.
func _map_guide(page: Control, selector: Node, home_pick: Dictionary) -> void:
	var home := str(page._claims.mine.parcel_id)
	var carrot := {"v": 1, "house": {"x": 4, "y": 4, "width": 3, "depth": 3, "rotation": 0}, "cleared": [], "tilled": [],
		"crops": {}, "bag": {"crop_carrot": 1}, "welcomed_at": 0}
	page.home_farm = Farm.normalize(carrot); page._farm_parcel = "p-elsewhere"
	page._render()
	check(page._message.text == page.PICK_HOME, "a save of another parcel says nothing about this home")
	page._farm_parcel = home
	# C-175: past the first sale, 0.4.5's steps (the coop, its egg, Scott's upgrade); those done on the parcel say PICK_HOME.
	var coop := {"id": 2, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 0, "built_at": 1}
	var claimed := {"sales": 1, "bag": {}, "blueprints_claimed": {"coop": 1}}
	var barn := {"id": 3, "type": "barn", "model": "cow_barn", "x": 30, "y": 20, "width": 11, "depth": 6, "rotation": 0, "built_at": 1}
	var pen := {"id": 4, "type": "sheep_pen", "model": "sheep_pen", "x": 30, "y": 30, "width": 6, "depth": 6, "rotation": 0, "built_at": 1}
	# SEN-C-776 (final plan §9): no first-sale coop blueprint; the coop from the start, then Lv2, then its hens; the barn's
	# blueprint free from Lv3 and its coins, Timber and Stone; the pen's from Lv5.
	var lv2 := claimed.merged({"buildings": [coop], "level": 2}, true)
	var lines := [[{}, "Tap Washington Square to sell your carrot."],
		[{"sales": 1, "bag": {}}, page.PICK_HOME],
		[{"sales": 1, "bag": {}, "level": 2}, page.PICK_HOME],
		[claimed.merged({"buildings": [coop]}, true), "Enter my farm and grow crops for your upgrade."],
		[claimed.merged({"buildings": [coop], "bag": {"crop_carrot": 5, "crop_wheat": 5}, "coins": 95}, true), "Enter my farm and grow carrots to sell."],
		[claimed.merged({"buildings": [coop], "bag": {"crop_carrot": 7, "crop_wheat": 5}, "coins": 95}, true), "Tap Washington Square to sell farm goods."],
		[claimed.merged({"buildings": [coop], "bag": {"crop_carrot": 5, "crop_wheat": 5}, "coins": 100}, true), "Tap Washington Square to upgrade your farm."],
		[claimed.merged({"buildings": [coop.merged({"animals": []})], "bag": {"crop_carrot": 5, "crop_wheat": 5}, "coins": 100}, true),
			"Tap Washington Square to upgrade your farm."],
		[lv2, "Enter my farm and buy Carrot Seeds at the Home Stall."],   # SEN-C-778: the home stall's
		[lv2.merged({"bag": {"crop_carrot": 1}}, true), page.PICK_HOME],
		[lv2.merged({"drop_seq": 1, "bag": {"egg": 1}}, true), "Tap Washington Square to sell your egg."],
		[lv2.merged({"drop_seq": 1}, true), "Tap Washington Square to deliver a request at the Request Board."],
		# Lv3 asks for eggs and fish (SEN-C-754): nothing to name off the parcel.
		[lv2.merged({"drop_seq": 1, "requests_done": 1, "coins": 599}, true), page.PICK_HOME],
		[lv2.merged({"drop_seq": 1, "level": 3, "requests_done": 1}, true), "Tap Washington Square for the Barn Blueprint."],
		[lv2.merged({"drop_seq": 1, "level": 3, "requests_done": 1, "blueprints_claimed": {"barn": 1}}, true), "Enter my farm and gather Timber and Stone."],
		[lv2.merged({"drop_seq": 1, "level": 3, "requests_done": 1, "blueprints_claimed": {"barn": 1}, "bag": {"wood": 20, "stone": 10}, "coins": 599}, true),
			"Tap Washington Square to deliver requests and sell."],
		[lv2.merged({"drop_seq": 1, "level": 3, "requests_done": 1, "blueprints_claimed": {"barn": 1}, "bag": {"wood": 20, "stone": 10}, "coins": 600}, true),
			page.PICK_HOME],
		[lv2.merged({"buildings": [coop, barn], "drop_seq": 1, "level": 3, "requests_done": 1}, true), "Enter my farm and grow crops for your upgrade."],
		[lv2.merged({"buildings": [coop, barn], "drop_seq": 1, "level": 5, "requests_done": 1}, true), "Tap Washington Square for the Sheep Pen Blueprint."],
		[lv2.merged({"buildings": [coop, barn], "drop_seq": 1, "level": 5, "requests_done": 1, "blueprints_claimed": {"sheep_pen": 1},
			"bag": {"wood": 15, "stone": 15}, "coins": 1199}, true), "Tap Washington Square to deliver requests and sell."],
		[lv2.merged({"buildings": [coop, barn, pen], "drop_seq": 1, "level": 5, "requests_done": 1}, true), page.PICK_HOME]]
	for row: Array in lines:
		var save: Dictionary = carrot.duplicate(true)
		save.merge(row[0], true)
		page.home_farm = Farm.normalize(save)
		page._render()
		check(page._message.text == row[1], "nothing selected, %s: '%s' (got '%s')" % [row[0], row[1], page._message.text])
	# C-264 (V-861): the carrot harvested and still in the bag while another one in the ground has ripened since (or waits
	# dry for the well): the parcel would ask for Harvest / the well first, the map still sends the player to sell.
	var sell_line := "Tap Washington Square to sell your carrot."
	for ground: Array in [[{"crop": "crop_carrot", "planted_at": 1, "ripe_at": 2, "watered_at": 1}, {}, "a carrot ripe in the ground"],
			[{"crop": "crop_carrot", "planted_at": 1, "ripe_at": Farm.NEVER, "watered_at": null}, {}, "a dry carrot (the well's blueprint from the start, SEN-C-776)"]]:
		var save: Dictionary = carrot.duplicate(true)
		save.tilled = ["10,10"]
		save.crops = {"10,10": ground[0]}
		save.bag.merge(ground[1])
		page.home_farm = Farm.normalize(save)
		var on_parcel := Guide.step(page.home_farm, page.farm_now())
		page._render()
		check(on_parcel in ["harvest", "well"] and page._message.text == sell_line,
			"C-264: a carrot in the bag, %s (parcel: %s): the map says '%s' (got '%s')" % [ground[2], on_parcel, sell_line, page._message.text])
	# C-264: the map reads the farm on the server's clock (the read's server_time), as the parcel does: an egg due an hour
	# from this device's now is laid already when the server is two hours ahead.
	var device_now := int(Time.get_unix_time_from_system() * 1000.0)
	var egg_save: Dictionary = carrot.duplicate(true)
	egg_save.merge(claimed.merged({"buildings": [coop], "level": 2, "drop_seq": 1, "bag": {"egg": 1},
		"drops": [{"id": 1, "item": "egg", "amount": 1, "building": 2, "animal": 0, "spot": 0, "ready_at": device_now + 3600000}]}, true), true)
	page.home_farm = Farm.normalize(egg_save)
	page._render()
	check(page._message.text == "Tap Washington Square to sell your egg.", "C-264: the next egg not laid yet: sell the one in the bag")
	page._farm_clock_offset_ms = 2 * 3600000
	page._render()
	check(page._message.text == page.PICK_HOME, "C-264: on a server two hours ahead it is laid: pick it up on the parcel (got '%s')" % page._message.text)
	page._farm_clock_offset_ms = 0
	page.home_farm = Farm.normalize(carrot)
	selector.selection = home_pick
	page._render()
	check(page._details.text == "Your home" and page._guide.visible and page._guide.text == "Tap Washington Square to sell your carrot.", "the home selected: its card adds the next step")
	selector.selection = {}
	page._render(); await process_frame
	check(not page.find_children("*", "Button", true, false).any(func(b): return b.text in ["Market", "Carpenter", "Loading…"]),
		"the map has no Market or Carpenter button")
	var entry: Control = page._entry
	page._camera.frame_center(entry.LON, entry.LAT, 17.5)
	page._render(); await process_frame
	var at: Vector2 = entry.screen_point()
	check(entry.visible and entry.pin.visible and entry.pin.text == "Washington Square", "the Washington Square pin shows in San Francisco")
	check(at.distance_to(page._camera.size * 0.5) < 1.0, "the pin stands on its own spot (here the map's centre)")
	var taps: int = selector.taps
	page._on_map_tap((at + Vector2(0, 200)) / page._camera.size)
	check(selector.taps == taps + 1 and not entry.is_open(), "a tap elsewhere still picks a building")
	page._on_map_tap((at - Vector2(0, 16)) / page._camera.size)
	await process_frame
	check(selector.taps == taps + 1 and entry.is_open() and not page._bottom.visible, "a tap on the pin opens its place card instead")
	check(not page._locate.visible and not page._home.visible,
		"the locate and My home keys step aside for the card")
	var labels: Array = entry.card.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(labels.has("Washington Square Travel Post") and labels.has("Market · Carpenter") and labels.has("Distance")
		and entry.card.find_child("Primary", true, false) != null, "the card: name, Market · Carpenter, Distance from home, Go (%s)" % [labels])
	check(page.is_back_navigation_locked() and not entry.is_open() and page._bottom.visible
		and page._locate.visible and page._home.visible,
		"Back closes the card first; the keys come back")
	# C-232: the Aquatic Park pier's pin, carded the same way: its name (no subtitle, C-232#28), Distance, Go.
	var pier_pin: Control = page._pier
	page._camera.frame_center(pier_pin.lon, pier_pin.lat, 17.5)
	page._render(); await process_frame
	var pier_at: Vector2 = pier_pin.screen_point()
	check(pier_pin.visible and pier_pin.pin.visible and pier_pin.pin.text == "Aquatic Park" and pier_at.distance_to(page._camera.size * 0.5) < 1.0,
		"the Aquatic Park pin shows on its spot")
	page._on_map_tap((pier_at - Vector2(0, 16)) / page._camera.size)
	await process_frame
	var pier_labels: Array = pier_pin.card.find_children("*", "Label", true, false).map(func(l): return l.text) if pier_pin.is_open() else []
	check(pier_pin.is_open() and not entry.is_open() and pier_labels.has("Aquatic Park Pier") and not pier_labels.has("Fishing")
		and pier_labels.has("Distance") and pier_pin.card.find_child("Primary", true, false) != null and not page._bottom.visible,
		"a tap on it opens its card: Aquatic Park Pier, Distance, Go (%s)" % [pier_labels])
	check(page.is_back_navigation_locked() and not pier_pin.is_open() and page._bottom.visible, "Back closes the pier's card")
	# C-438 (LOCK-19 增补, Q-698): the North Beach Pizzeria's pin, shown from the rules' farm level by the home's save as last
	# read (SEN-C-753: 1 since LOCK-19's review, SEN-Q-1231: open from the start), carded the same way, and giving way to
	# Washington Square's where the two would overlap (C-431#19).
	var pizza: Control = page._pizza
	var saved_farm: Dictionary = page.home_farm
	check(page.pizzeria_level() == 1 and int(saved_farm.get("level", 1)) == 1, "the pizzeria opens at Lv1; this save is Lv1")
	page._camera.frame_center(pizza.lon, pizza.lat, 17.5)
	page._render(); await process_frame
	var pizza_at: Vector2 = pizza.screen_point()
	check(page.pizzeria_open() and pizza.visible and pizza.pin.visible and pizza.pin.text == "Pizzeria"
		and pizza_at.distance_to(page._camera.size * 0.5) < 1.0 and pier_pin.visible,
		"at Lv1, from the start, the pizzeria's pin shows on its spot")
	check(not pizza.gives_way(pizza_at), "close in, beside Washington Square, it does not give way")
	page._on_map_tap((pizza_at - Vector2(0, 16)) / page._camera.size)
	await process_frame
	var pizza_labels: Array = pizza.card.find_children("*", "Label", true, false).map(func(l): return l.text) if pizza.is_open() else []
	check(pizza.is_open() and not entry.is_open() and not pier_pin.is_open() and pizza_labels.has("North Beach Pizzeria")
		and pizza_labels.has("Distance") and pizza.card.find_child("Primary", true, false) != null and not page._bottom.visible,
		"a tap on it opens its card: North Beach Pizzeria, Distance, Go (%s)" % [pizza_labels])
	check(page.is_back_navigation_locked() and not pizza.is_open() and page._bottom.visible, "Back closes the pizzeria's card")
	page._camera.frame_center(entry.LON, entry.LAT, 14.0)
	page._render(); await process_frame
	check(entry.pin.visible and pizza.visible and not pizza.pin.visible and pizza.gives_way(pizza.screen_point()),
		"zoomed out, where the two pins would overlap, the pizzeria gives way to Washington Square")
	page._on_map_tap((pizza.screen_point() - Vector2(0, 16)) / page._camera.size)
	await process_frame
	check(not pizza.is_open(), "a pin that gave way takes no tap")
	entry.close_card()
	page._render(); await process_frame
	page._camera.frame_center(entry.LON, entry.LAT + 0.0004, 17.5) # the pin low on the screen, where the card goes
	await process_frame
	var low: Vector2 = entry.screen_point()
	page._on_map_tap((low - Vector2(0, 16)) / page._camera.size)
	check(low.y > page._camera.size.y * page.PIN_CLEAR_OF_CARD and entry.is_open() and page._camera.flying(),
		"a pin low on the screen flies to the middle as its card opens")
	entry.close_card(); page._camera.stop(); page._camera.frame_center(entry.LON, entry.LAT, 17.5)
	await process_frame
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	page._bridge = OpaqueBridge.new()
	ProjectSettings.set_setting(LOCAL_SAVE, true) # the room trades through the device save, not a server
	page._on_map_tap((at - Vector2(0, 16)) / page._camera.size)
	await process_frame
	(entry.card.find_child("Primary", true, false) as UiCommandButton).activated.emit()
	await process_frame
	# C-188: Go walks the avatar to the pin first (a tap skips the walk); the room opens once the iris has closed on it.
	check(router.opened.is_empty() and page._travel.heading(page.TOWN), "Go walks the avatar to the pin before the room opens")
	page._on_map_tap(Vector2(0.5, 0.5))
	var until := Time.get_ticks_msec() + 3000
	while router.opened.is_empty() and Time.get_ticks_msec() < until: await process_frame
	var opened: Array = router.opened.back() if not router.opened.is_empty() else ["", {}]
	check(opened[0] == "res://scenes/dynamic_farm/parcel_outpost.tscn" and str(opened[1].get("parcel_id")) == home
		and opened[1].get("store") != null and opened[1].store.block_id == home and not entry.is_open(),
		"Go opens the 3D room with the home's parcel save")
	until = Time.get_ticks_msec() + 3000
	while page._traveling() and Time.get_ticks_msec() < until: await process_frame # this router never opens it: the iris opens again
	check(not page._traveling() and page._travel.at == page.MapTravel.HOME, "the room did not open: the avatar is back home")
	RouterFixture.restore(root, router, real_router)
	page._bridge = null
	ProjectSettings.set_setting(LOCAL_SAVE, null)
	# Without a home the card says so and has no Go.
	entry.home_center = []
	entry.open_card()
	check(entry.card.find_child("Primary", true, false) == null and entry.card.find_children("*", "Label", true, false).any(
		func(l): return l.text == "Claim a home first."), "without a home: Claim a home first., no Go")
	entry.close_card()
	page.home_farm = {}; page._farm_parcel = ""
	page._render()

## The z a CanvasItem draws at (its z_index added up through relative parents).
func _draw_z(item: CanvasItem) -> int:
	var z := 0
	var node: Node = item
	while node is CanvasItem:
		z += (node as CanvasItem).z_index
		if not (node as CanvasItem).z_as_relative: break
		node = node.get_parent()
	return z

## Parcel ids the fake neighbour does not own.
## SEN-C-779: buying a second parcel from its card (outside the starter zone, from the server's offer, greyed below Lv6), its
## card line and keys (collect its line, give it up) and giving it up; the home's card stays "Your home".
func _second_parcel_card() -> void:
	var server := FakeServer.new(); server.level = 5
	var ids := _free_ids(server, 3)
	server.zone = _zone([ids[0]])
	ProjectSettings.set_setting(OWN_FARM, true)
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	page._claims = controller(server, "fake-a", Native.new()); page._claims.changed.connect(page._render)
	await page._claims.start()
	selector.selection = Fixture.metadata(ids[0]); selector.selection.block_id = ids[0]
	page._claim_selection(); await process_frame
	await page._claims.start()
	check(page._claims.plots.size() == 1 and int(page._claims.plots[0].nth) == 0, "the home is the first of the player's parcels")
	selector.selection = Fixture.metadata(ids[1]); selector.selection.block_id = ids[1]
	page._render()
	check(await _until(func(): return page._claims.offers.has(ids[1])), "a free parcel outside the starter zone: the server's offer is read")
	page._render(); await process_frame
	check(page._buy_key.visible and page._buy_key.disabled and page._buy_key.text == "Farm Lv6 needed"
		and page._details.text == "200 tiles · 5,000 Coins · 40 Timber · 40 Stone", "below Lv6 the key is grey and the card says the price (%s / %s)" % [page._buy_key.text, page._details.text])
	check(page._card_land.text == "Land up to 200 tiles", "a parcel to buy is open whole: its land line is its cells (%s)" % page._card_land.text)
	server.level = 6; page._claims.offers = {}; page._render()
	await _until(func(): return page._claims.offers.has(ids[1]))
	page._render(); await process_frame
	check(page._buy_key.visible and not page._buy_key.disabled and page._buy_key.text == "Buy as 2nd farm", "at Lv6: 'Buy as 2nd farm'")
	page._buy_key.pressed.emit(); await process_frame
	var dialog: Control = page._buy_dialog
	var keys: Array = dialog.find_children("*", "Button", true, false).map(func(b): return b.text)
	check(dialog.visible and keys == ["Crab Pots · 20 Crab a day", "Grape Trellis · 3 Raisins a day", "Greenhouse · 67 Tomato a day", "Not now"],
		"the dialog offers the three lines and Not now (%s)" % [keys])
	await page._buy("crab_pots"); await process_frame
	await _until(func(): return not page._claims._reading_mine)
	page._render(); await process_frame
	check(page._claims.status(ids[1]) == "mine" and page._claims.bought(ids[1]) and not dialog.visible, "bought: the parcel is the player's second")
	check(page._details.text == "Your 2nd farm · Crab Pots" and page._card_tag.text == "Parcel" and page._enter.visible, "its card: 'Your 2nd farm · Crab Pots' and Enter my farm (%s)" % page._details.text)
	check(page._card_land.text == "Land up to 200 tiles", "a bought parcel's land line is its cells (%s)" % page._card_land.text)
	check(page._collect_key.visible and page._collect_key.text == "Collect 20 Crab" and page._plot_give_up.visible and not page._reselect.visible,
		"its line's collect key and 'Give up this farm' (%s)" % page._collect_key.text)
	check(page.collected_line({"bag": {"crab": 3}}, {"bag": {"crab": 43}}, "crab") == "+40 Crab" and page.collected_line({}, {}, "crab") == "",
		"the collect toast says what the server gave (two batches: +40), not the day's estimate (C-779#133)")
	var opened: int = selector.opened
	page._enter.pressed.emit()
	check(selector.opened == opened + 1 and page._entering == ids[1], "'Enter my farm' opens the second parcel as the player's own")
	page._entering = ""
	selector.selection = Fixture.metadata(ids[0]); selector.selection.block_id = ids[0]
	page._render(); await process_frame
	check(page._details.text == "Your home" and page._card_tag.text == "Your home" and not page._plot_give_up.visible and not page._collect_key.visible,
		"the home's card stays 'Your home', with no give-up and no line")
	selector.selection = Fixture.metadata(ids[1]); selector.selection.block_id = ids[1]
	page._render(); await process_frame
	page._plot_give_up.pressed.emit(); await process_frame
	check(page._plot_give_up_dialog.visible, "giving it up asks first")
	await page._plot_give_up_now(ids[1]); await process_frame
	await _until(func(): return not page._claims._reading_mine)
	page._render(); await process_frame
	check(page._claims.status(ids[1]) == "none" and page._claims.plots.size() == 1 and not page._plot_give_up.visible, "given up: the parcel is free again")
	check(page._claims.refunded == {"coins": 1000, "items": {}} and page.refund_line({"coins": 1000, "items": {"wood": 8, "stone": 8}}) == "+1,000 Coins · 8 Timber · 8 Stone"
		and page.PLOT_GIVE_UP_NOTE == "Crops are lost.", "the give-up dialog says only 'Crops are lost.'; what came back is reported after (C-779#124)")
	ProjectSettings.set_setting(OWN_FARM, false)
	page.queue_free(); selector.queue_free(); page._claims.queue_free()
	await process_frame

## SEN-C-805: after the farm wipe an old player moves their home once, for free, to a free starter-zone house, or keeps it;
## a new player has no such choice and claims as before. Against the stand-in server: client logic only.
func _repick_flow() -> void:
	var server := FakeServer.new()
	var ids := _free_ids(server, 5)
	server.zone = _zone([ids[0], ids[1], ids[2], ids[3]])
	var center := [-122.45, 37.73]
	var api_a := ClaimApi.new(server.client("fake-a"))
	check((await api_a.claim(ids[0], center)).ok, "Ash had a home before the wipe")
	server.repick["fake-a"] = true
	check((await api_a.mine()).repick == true, "the home read says the free re-pick is open")
	var outside: Dictionary = await api_a.repick(ids[4], center)
	check(not outside.ok and outside.code == "OUTSIDE_STARTER_ZONE", "a re-pick outside the starter zone is refused as a claim is")
	# The map page, as _map_card builds it.
	ProjectSettings.set_setting(OWN_FARM, true)
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	var native := Native.new()
	page._claims = controller(server, "fake-a", native); page._claims.changed.connect(page._render); page._claims.claimed.connect(page._celebrate)
	await page._claims.start(); page._render(); await process_frame
	check(page._claims.repick and page._repick_dialog.visible, "an old player with the re-pick open is asked once as the map frames the home")
	var keys: Array = page._repick_dialog.find_children("*", "Button", true, false).map(func(b): return b.text)
	check(keys == [page.REPICK_GO, page.REPICK_KEEP] and _says(page._repick_dialog, page.REPICK_TITLE), "the question offers 'Move home' and 'Stay here' (%s)" % [keys])
	# The copy PM finalised in SEN-C-805#6 (SEN-C-45, LOCK-23).
	check([page.REPICK_TITLE, page.REPICK_LINE, page.REPICK_GO, page.REPICK_KEEP, page.PICK_NEW, page.MOVE_KEY, page.MOVE_ASK, page.MOVE_NOTE,
		Claims.MOVING, Claims.REPICK_GONE, Claims.MOVE_FAILED, Claims.KEEP_FAILED] == ["Move your home?", "Free, one time only.", "Move home", "Stay here",
		"Tap a house to move there.", "Move here", "Move here?", "Only once.", "Moving…", "You can't move again.", "Couldn't move. Try again.",
		"Couldn't save. Try again."], "the re-pick's copy is PM's final (SEN-C-805#6)")
	page._close_repick(); page._render()
	check(not page._repick_dialog.visible and page._claims.repick, "a tap outside closes it and keeps the choice")
	page._render()
	check(not page._repick_dialog.visible, "it is asked once a map visit")
	# SEN-C-870: signed out and another account signed in on the same map: that account's home is asked about too.
	page._account_changed(); await page._claims.start(); page._render(); await process_frame
	check(page._repick_dialog.visible, "after an account change the re-pick is asked again as the home is framed")
	page._close_repick(); page._render()
	# The home's card: Enter my farm asks first (entering keeps the home), and has the same key.
	selector.selection = Fixture.metadata(ids[0]); selector.selection.block_id = ids[0]
	page._render(); await process_frame
	check(page._repick_key.visible and page._repick_key.text == page.REPICK_GO and page._enter.visible, "the home's card has 'Move home' beside Enter my farm")
	var opened: int = selector.opened
	page._enter.pressed.emit(); await process_frame
	check(page._repick_dialog.visible and selector.opened == opened, "Enter my farm asks the question first and does not open the farm yet")
	page._start_repick(); await process_frame
	check(page._claims.repicking and not page._repick_dialog.visible and page._repick_key.text == page.REPICK_KEEP, "Move home: picking, the key now reads 'Stay here'")
	selector.selection = {}
	page._render()
	check(page._message.text == page.PICK_NEW, "nothing selected: '%s'" % page._message.text)
	# Another player's, outside the zone: no move.
	selector.selection = Fixture.metadata(ids[4]); selector.selection.block_id = ids[4]
	page._claims.owners[ids[4]] = {"owner": "none", "nickname": ""}
	page._render(); await process_frame
	check(not page._claim.visible and not page._buy_key.visible and page._details.text == Claims.OUTSIDE_ZONE, "a parcel outside the starter zone cannot be moved to (and is not offered to buy)")
	server.claims[ids[1]] = {"player": "fake-b", "center": center}
	selector.selection = Fixture.metadata(ids[1]); selector.selection.block_id = ids[1]
	page._render(); await process_frame
	await _until(func(): return page._claims.status(ids[1]) == "other")
	page._render()
	check(not page._claim.visible and page._details.text.begins_with("Claimed by"), "someone else's house cannot be moved to")
	selector.selection = Fixture.metadata(ids[2]); selector.selection.block_id = ids[2]
	page._render(); await process_frame
	await _until(func(): return page._claims.status(ids[2]) == "none")
	page._render()
	check(page._claim.visible and page._claim.text == page.MOVE_KEY and page._details.text == page.NOT_CLAIMED, "a free starter-zone house offers 'Move here'")
	page._claim.pressed.emit()
	check(page._move_confirm.visible and not page._confirm.visible and _says(page._move_confirm, page.MOVE_ASK) and _says(page._move_confirm, page.MOVE_NOTE),
		"moving asks 'Move here?' and says 'Only once.'")
	page._claim_selection()
	await _until(func(): return not page._claims.busy)
	page._render(); await process_frame
	check(page._claims.status(ids[2]) == "mine" and page._claims.status(ids[0]) == "none" and str(page._claims.mine.parcel_id) == ids[2],
		"moved: the new house is the home, the old one is free again")
	check(native.states.has(ids[2]) and native.states[ids[2]].own and not native.states.has(ids[0]), "the map paints the new home green and the old one plain")
	check(page._celebration.visible and not page._claims.repick and not page._claims.repicking and not page._repick_key.visible, "the move is celebrated and the choice is gone")
	page._close_celebration()
	check((await api_a.repick(ids[3], center)).code == "REPICK_UNAVAILABLE", "only once: the server refuses a second move")
	await page._claims.start()
	check(not page._claims.repick, "read again, the home has no re-pick")
	page.queue_free(); selector.queue_free(); page._claims.queue_free()
	await process_frame
	# Bea keeps her home from Enter my farm; the farm then opens.
	var page2 = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page2)
	var selector2 := Selector.new(); root.add_child(selector2)
	page2._selector = selector2; page2._camera = CameraInput.new(); page2.add_child(page2._camera)
	page2._framed = true; page2._area_generation = selector2.generation; page2._repick_asked = true
	server.repick["fake-b"] = true
	page2._claims = controller(server, "fake-b", Native.new()); page2._claims.changed.connect(page2._render)
	await page2._claims.start()
	selector2.selection = Fixture.metadata(ids[1]); selector2.selection.block_id = ids[1]
	page2._render(); await process_frame
	page2._enter.pressed.emit(); await process_frame
	check(page2._repick_dialog.visible and selector2.opened == 0, "Bea: Enter my farm asks first")
	await page2._keep_home(); await process_frame
	check(not page2._claims.repick and not server.repick.has("fake-b") and selector2.opened == 1 and page2._entering == ids[1],
		"Stay here: the server forgets the re-pick and the farm opens")
	check(not page2._repick_key.visible, "kept: the home's card no longer offers a new home")
	page2.queue_free(); selector2.queue_free(); page2._claims.queue_free()
	await process_frame
	# A new player: no question, first come, first served as before.
	var c := controller(server, "fake-b", Native.new())
	server.claims.erase(ids[1])
	await c.start()
	check(not c.has_home() and not c.repick and not c.movable(ids[3]), "a new player has no re-pick")
	c.start_repick()
	check(not c.repicking, "and cannot start one")
	await c.claim({"block_id": ids[0], "center": center})
	check(c.has_home() and str(c.mine.parcel_id) == ids[0], "the house the old player left is anyone's, first come, first served")
	ProjectSettings.set_setting(OWN_FARM, false)
	c.queue_free()
	await process_frame

func _free_ids(server: RefCounted, count: int) -> Array:
	var ids: Array = []
	var n := 0
	while ids.size() < count:
		n += 1
		var id := "p-%d" % (3139000 + n)
		if id.hash() % 3 != 0: ids.append(id)
	return ids

func _taken_id(_server: RefCounted) -> String:
	var n := 0
	while true:
		n += 1
		var id := "p-%d" % (5402000 + n)
		if id.hash() % 3 == 0: return id
	return ""

## Net.restore_saved_account: reloads a saved token only; an invalid token is dropped, nothing signs in anonymously.
func _account_restore() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	var calls: Array = []
	var valid := {"value": true}
	var transport := func(method: String, url: String, headers: PackedStringArray, _body: String) -> ApiClient.Response:
		calls.append([method, url.trim_prefix("https://restore.test/v1"), "authorization: Bearer saved-token" in headers])
		if url.ends_with("/users/me"):
			return ApiClient.Response.new(true, 200, {"user_id": "u1", "player_id": "p1", "display_name": "Ash"}) if valid.value else ApiClient.Response.new(true, 401, {"code": "UNAUTHENTICATED"})
		return ApiClient.Response.new(true, 404, {"code": "NOT_FOUND"})
	var path := _account_file("c32_restore_account")
	net.use_transport(transport, "https://restore.test/v1", path)
	check(not await net.restore_saved_account() and calls.is_empty(), "no saved account: nothing is requested, no anonymous login")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"token": "saved-token", "user_id": "u1", "player_id": "p1"})); f.close()
	check(await net.restore_saved_account() and net.client.token == "saved-token", "saved account token is restored")
	check(calls.size() == 1 and calls[0] == ["GET", "/users/me", true], "restore only checks /users/me with the saved token")
	net.use_transport(transport, "https://restore.test/v1", path)
	valid.value = false; calls.clear()
	check(not await net.restore_saved_account() and net.client.token.is_empty() and not FileAccess.file_exists(path), "rejected token is cleared, not replaced by a guest login")
	check(calls.all(func(c): return c[1] == "/users/me"), "no other endpoint is called on restore")

## C-110: only an explicit 401 drops the saved account. Server errors, rate limits and a lost network keep it
## (and its file), record why for the map's notice, and a later check that reaches the server clears the notice.
func _account_kept_on_server_errors() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	var path := _account_file("c110_restore_account")
	var saved := {"token": "saved-token", "user_id": "u1", "player_id": "p1", "display_name": "Ash"}
	var cases := [
		["503 server error", ApiClient.Response.new(true, 503, {}), "HTTP_503"],
		["500 with a code", ApiClient.Response.new(true, 500, {"code": "INTERNAL"}), "INTERNAL"],
		["429 rate limit", ApiClient.Response.new(true, 429, {"code": "RATE_LIMITED"}), "RATE_LIMITED"],
		["no network", ApiClient.Response.new(false, 0, {}, "offline"), "TRANSPORT"],
	]
	for row in cases:
		var answer: ApiClient.Response = row[1]
		var transport := func(_m: String, _u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response: return answer
		net.use_transport(transport, "https://restore.test/v1", path)
		_write(path, JSON.stringify(saved))
		var kept: bool = await net.restore_saved_account()
		check(kept and net.account.signed_in() and net.client.token == "saved-token", "%s: saved account is kept" % row[0])
		check(str(net.get("restore_error")) == row[2], "%s: the reason is kept for the map's notice (%s)" % [row[0], row[2]])
		var reread := AccountSession.new()
		check(reread.load_saved(path) and reread.token == "saved-token" and reread.display_name == "Ash", "%s: account file is left intact" % row[0])
	# The next check reaches the server: the notice goes away and the account is refreshed.
	var calls: Array = []
	var ok_transport := func(_m: String, u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		calls.append(u); return ApiClient.Response.new(true, 200, {"user_id": "u1", "player_id": "p1", "display_name": "Ash B"})
	net.client.transport = ok_transport
	check(await net.restore_saved_account() and str(net.get("restore_error")).is_empty() and calls.size() == 1 and net.account.display_name == "Ash B", "a kept account is checked again and the notice clears once the server answers")
	# Only 401 clears it.
	var gone := func(_m: String, _u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response: return ApiClient.Response.new(true, 401, {"code": "UNAUTHENTICATED"})
	net.use_transport(gone, "https://restore.test/v1", path)
	_write(path, JSON.stringify(saved))
	check(not await net.restore_saved_account() and not net.account.signed_in() and net.client.token.is_empty() and not FileAccess.file_exists(path) and str(net.get("restore_error")).is_empty(), "401: saved account and its file are cleared")
	net.use_transport(gone, "https://restore.test/v1", "user://test_account.json")

## C-110: the account chip always shows who is signed in with Sign in / Sign out, selected parcel or not (C-106: the
## chip at the top right, C-85 ⑤ D).
func _account_row() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	var path := _account_file("c110_row_account")
	var calls: Array = []
	var transport := func(method: String, url: String, headers: PackedStringArray, _b: String) -> ApiClient.Response:
		calls.append([method, url.trim_prefix("https://row.test/v1"), "authorization: Bearer row-token" in headers])
		if url.ends_with("/auth/token"): return ApiClient.Response.new(true, 200, {"ok": true})
		return ApiClient.Response.new(true, 401, {"code": "UNAUTHENTICATED"})
	net.use_transport(transport, "https://row.test/v1", path)
	var server := FakeServer.new()
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	page._claims = controller(server, "nobody", Native.new()); page._claims.changed.connect(page._render)
	await page._claims.start()
	page._render()
	check(page._account_button.visible and page._account_button.text == "Sign in" and not page._avatar.visible and not page._account_button.disabled,
		"signed out, nothing selected: the chip reads 'Sign in'")
	page._restoring = true; page._render()
	check(page._account_button.text == page.BUSY_DOTS and page._account_button.disabled, "while the saved account is checked: • • • on the chip and no tap")
	page._restoring = false
	net.account.adopt({"token": "row-token", "user_id": "u1", "player_id": "p1", "display_name": "Ash"}, path)
	net.client.token = "row-token"
	page._render()
	check(page._account_button.text == "Ash" and page._avatar.visible and not page._account_toast.visible, "signed in: the chip shows the avatar and 'Ash'")
	await _map_coins(page)
	await _chinese_names(page)
	selector.selection = Fixture.metadata(_free_ids(server, 1)[0]); selector.selection.block_id = _free_ids(server, 1)[0]
	page._render()
	check(page._account_button.visible and page._account_button.text == "Ash", "the account entry stays while a parcel is selected")
	net.restore_error = "HTTP_503"; page._render()
	check(page._account_toast.visible and page._account_note.text == page.ACCOUNT_KEPT and page._account_button.text == "Ash" and not page._account_button.disabled,
		"an account kept through a server error says so and can still open the profile")
	net.restore_error = ""
	# C-293: the chip is the map's way to the profile; no Sign out question on the map any more.
	page.profile_wait_seconds = 0.2
	page._account_button.pressed.emit()
	for i in 300:
		if page._profile != null: break
		await process_frame
	check(page._profile != null and net.account.signed_in() and page._account_button.disabled and page.find_child("SignOutConfirm", true, false) == null,
		"a tap on the chip opens the profile; nothing is cleared")
	page._profile.back(); await process_frame
	check(page._profile == null and page._hud.visible and not page._account_button.disabled, "closing it gives the map and the chip back")
	# C-256: the dialogs draw over the place pins' names (the Aquatic Park name printed over Sign out, V-819).
	var name_z := _draw_z(page._pier.pin._label_box)
	check(_draw_z(page._quit_confirm) > name_z and _draw_z(page._confirm) > name_z,
		"the Quit and Claim dialogs draw over the place pins' names (z %d / %d over %d)" % [_draw_z(page._quit_confirm), _draw_z(page._confirm), name_z])
	# Settings › Sign out on the profile (parcel_profile.gd, C-293).
	page._open_profile()
	for i in 300:
		if page._profile != null: break
		await process_frame
	var host: Control = page._profile
	host.open_settings(); host.confirm_sign_out()
	calls.clear()
	await host._sign_out()
	await process_frame
	check(not net.account.signed_in() and not FileAccess.file_exists(path) and net.client.token.is_empty(), "'Sign out' clears this phone's account and its file")
	check(calls.size() >= 1 and calls[0] == ["DELETE", "/auth/token", true] and not calls.any(func(c): return c[1] == "/auth/anonymous"), "sign-out revokes this phone's token and does not sign in as a guest")
	check(page._profile == null and page._account_button.text == "Sign in" and not page._avatar.visible, "the profile closes; the chip offers 'Sign in' again")
	# C-146: even with C-100's old install-and-play switch left set, nothing signs in as a guest any more.
	net.account.adopt({"token": "row-token", "user_id": "u1", "player_id": "p1", "display_name": "Ash"}, path)
	net.client.token = "row-token"
	ProjectSettings.set_setting("sensen/dynamic_farm/guest_play", true)
	page._open_profile()
	for i in 300:
		if page._profile != null: break
		await process_frame
	host = page._profile
	host.open_settings(); host.confirm_sign_out()
	calls.clear()
	await host._sign_out()
	ProjectSettings.set_setting("sensen/dynamic_farm/guest_play", null)
	check(not net.account.signed_in() and calls.size() >= 1 and calls[0][1] == "/auth/token" and not calls.any(func(c): return c[1] == "/auth/anonymous"), "C-146: sign-out never signs in as a guest, whatever the old guest_play setting says")
	page.queue_free(); selector.queue_free()
	await process_frame
	net.use_transport(transport, "https://row.test/v1", "user://test_account.json")

## C-110: the map opens on the player's home, waits for the account and home before the first framing, never moves
## a camera the player moved, and "My home" brings the camera back.
## SEN-C-623 (design SEN-C-622 图 1 / 图 7, owner SEN-Q-971; PM's notes C-623#5): the farm's coins capsule on the map's top
## row between the city chip and the account chip, with a home only; neither the city chip nor the coins shrink, the
## account chip cuts its name with … in the room left (a short name keeps its width); no home, no coins.
func _map_coins(page: Control) -> void:
	var own_before = ProjectSettings.get_setting(OWN_FARM, false)
	ProjectSettings.set_setting(OWN_FARM, true)
	ParcelCoins.forget()
	var row: HBoxContainer = page._account_button.get_parent()
	var coins: Control = page._coins
	var mine_before: Dictionary = page._claims.mine
	page._claims.mine = {}
	page._render()
	await process_frame
	check(coins != null and not coins.visible, "no home: no coins on the map")
	page._claims.mine = {"parcel_id": "p-coins", "center": [-122.4, 37.7]}
	page._render()
	await process_frame
	check(not coins.visible, "a home whose save has not been read yet: still no coins (no 0 shown)")
	ParcelCoins.publish(1250, ParcelCoins.current_user(), "p-coins", 3)
	page._render()
	for i in 3: await process_frame
	var names: Array = row.get_children().filter(func(c): return c.visible and not str(c.name).begins_with("@")).map(func(c): return str(c.name))
	check(coins.visible and coins.label.text == "1250" and coins.get_index() == page._account_button.get_index() - 1
		and names == ["City", "Coins", "Account"], "with the save read: the coins between the city chip and the account chip (%s)" % [names])
	var short_w: float = page._account_button.size.x
	var coin_rect: Rect2 = coins.get_global_rect()
	var acct: Rect2 = page._account_button.get_global_rect()
	check(is_equal_approx(acct.position.x - coin_rect.end.x, float(row.get_theme_constant("separation"))) and acct.end.x <= row.get_global_rect().end.x + 0.5
		and is_equal_approx(coin_rect.size.y, 32.0), "the account chip keeps its place at the right, the coins %d left of it (%s, %s)"
		% [row.get_theme_constant("separation"), coin_rect, acct])
	# A 360 wide phone (the top row 12 in from either side, as on a phone), whatever this window is.
	var right_before: float = page._top.offset_right
	page._top.offset_right = -(page.get_viewport_rect().size.x - 348.0)
	var net = root.get_node("Net")
	var long_name := "Sunflower Meadow Keeper"
	net.account.display_name = long_name
	ParcelCoins.publish(128500, ParcelCoins.current_user(), "p-coins", 4)
	page._render()
	for i in 600:
		if coins.label.text == "128500": break
		await process_frame
	for i in 3: await process_frame
	var city: Rect2 = page._city.get_global_rect()
	coin_rect = coins.get_global_rect()
	acct = page._account_button.get_global_rect()
	var room: float = 348.0 - page._top.offset_left - page._city.size.x - coins.size.x - 3.0 * row.get_theme_constant("separation")
	check(coins.label.text == "128500" and acct.end.x <= row.get_global_rect().end.x + 0.5 and coin_rect.end.x <= acct.position.x
		and city.end.x <= coin_rect.position.x and room < page.ACCOUNT_MAX_W and is_equal_approx(acct.size.x, floorf(room)),
		"a long name and six digits: the account chip takes the room left (%.0f of %.0f; city %s, coins %s, account %s)"
		% [acct.size.x, room, city, coin_rect, acct])
	check(page._account_button.text == long_name and page._account_button.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE
		and page._account_button.clip_text, "… the name is cut with a … that always shows (the chip's text stays whole)")
	net.account.display_name = "Ash"
	page._render()
	for i in 3: await process_frame
	check(is_equal_approx(page._account_button.size.x, short_w), "a short name keeps its width (%.0f)" % page._account_button.size.x)
	page._top.offset_right = right_before
	page._claims.mine = mine_before
	page._render()
	await process_frame
	check(not coins.visible, "the home gone: the coins go")
	ProjectSettings.set_setting(OWN_FARM, own_before)
	ParcelCoins.forget()

## C-888 (C-883#21): a Chinese name on the account chip and the profile. Where the system has no Chinese face (iOS:
## boxes) the chip and the profile's name draw Nunito ExtraBold with Noto Sans SC behind it, the chip measured in it;
## where it has one (a phone) they keep Nunito alone as before, and an English name keeps Nunito on iOS too.
func _chinese_names(page: Control) -> void:
	var net = root.get_node("Net")
	var system_before: bool = ChatFont.system_cjk
	var nunito := UiKit.font(&"extrabold")
	var with_cjk: Font = ChatFont.cjk(&"extrabold")
	var ProfilePage: GDScript = load("res://scenes/dynamic_farm/parcel_profile_page.gd")
	for system in [true, false]:
		ChatFont.system_cjk = system
		net.account.display_name = "测试C"
		page._account_styled = false   # the same name again: styled anew
		page._render()
		await process_frame
		var font: Font = page._account_button.get_theme_font(&"font")
		var wanted: Font = nunito if system else with_cjk
		var text_w := wanted.get_string_size("测试C", HORIZONTAL_ALIGNMENT_LEFT, -1, page._account_button.get_theme_font_size(&"font_size")).x
		check(page._account_button.text == "测试C" and font == wanted and page._account_w >= text_w,
			"%s: the chip draws 测试C in %s (%.0f wide, the name %.0f)" % ["a phone" if system else "iOS", "Nunito alone" if system else "Nunito with Noto Sans SC", page._account_w, text_w])
		var profile: Control = ProfilePage.new({"profile": {"name": "测试C"}})
		var shown: Font = profile.name_label.get_theme_font(&"font")
		check(profile.name_label.text == "测试C" and (shown == with_cjk) != system and profile.name_label.has_theme_font_override(&"font") != system,
			"%s: the profile's name 测试C %s" % ["a phone" if system else "iOS", "keeps its style's Nunito" if system else "has Noto Sans SC behind Nunito"])
		profile.free()
	net.account.display_name = "Ash"
	page._render()
	await process_frame
	check(page._account_button.get_theme_font(&"font") == nunito, "iOS: an English name goes back to Nunito alone")
	var profile: Control = ProfilePage.new({"profile": {"name": "Ash"}})
	check(not profile.name_label.has_theme_font_override(&"font"), "iOS: an English name on the profile keeps its style's Nunito")
	profile.free()
	ChatFont.system_cjk = system_before
	page._render()
	await process_frame

func _home_framing() -> void:
	var server := FakeServer.new()
	var home_id: String = _free_ids(server, 1)[0]
	var home_center := [-122.4101, 37.7801]
	await ClaimApi.new(server.client("fake-a")).claim(home_id, home_center)
	var area := [-122.4519, 37.7294]
	var make := func(token: String) -> Array:
		var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
		root.add_child(page)
		var selector := Selector.new(); root.add_child(selector)
		selector.manifest = {"native_map": {"minzoom": 16, "center": area, "initial_zoom": 16.5}}
		page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
		page._camera.user_moved.connect(func(): page._player_moved = true)
		page._area_generation = selector.generation
		page._claims = controller(server, token, Native.new()); page._claims.changed.connect(page._render)
		page._camera.frame_center(-122.50, 37.80, 15.0) # Wherever the native map happened to start.
		return [page, selector]
	var near := func(camera: Control, point: Array, zoom: float) -> bool:
		return absf(camera.center[0] - point[0]) < 1e-6 and absf(camera.center[1] - point[1]) < 1e-6 and is_equal_approx(camera.zoom, zoom)
	var pair: Array = make.call("fake-a")
	var page = pair[0]
	page._restoring = true; page._render()
	check(not page._framed and near.call(page._camera, [-122.50, 37.80], 15.0), "the first framing waits while the saved account is checked")
	page._restoring = false
	await page._claims.start()
	check(page._framed and near.call(page._camera, home_center, page.HOME_ZOOM), "with a home, the map opens on the home")
	check(page._home.visible and not page._home.disabled, "'My home' is shown for a player with a home")
	page._camera.frame_center(-122.43, 37.76, 16.0); page._camera.user_moved.emit()
	page._render()
	check(near.call(page._camera, [-122.43, 37.76], 16.0), "later renders do not pull a moved camera back")
	page._home.pressed.emit()
	check(page._camera.flying(), "'My home' flies (C-112)")
	await create_timer(page._camera.FLIGHT_MAX_S + 0.3).timeout
	check(near.call(page._camera, home_center, page.HOME_ZOOM), "'My home' brings the camera back to the home")
	# C-112: farm-dev's locate key flies back to the player's home too.
	page._camera.frame_center(-122.43, 37.76, 16.0); page._camera.user_moved.emit()
	check(page._locate.visible and not page._locate.disabled and page._locate.icon != null, "the locate key is shown and enabled")
	page._locate.pressed.emit()
	await create_timer(page._camera.FLIGHT_MAX_S + 0.3).timeout
	check(near.call(page._camera, home_center, page.HOME_ZOOM), "the locate key brings the camera back to the home")
	# Back from the parcel: the same map page keeps the player's view.
	page._camera.frame_center(-122.42, 37.77, 17.0); page._camera.user_moved.emit()
	await page._claims.start(); page._render()
	check(near.call(page._camera, [-122.42, 37.77], 17.0), "re-reading the home after a return does not reframe")
	page.queue_free(); pair[1].queue_free()
	# No home: the dataset's area.
	pair = make.call("fake-b")
	page = pair[0]
	await page._claims.start()
	check(page._framed and near.call(page._camera, area, 16.5) and not page._home.visible, "without a home, the map opens on the dataset's area and has no 'My home'")
	page._camera.frame_center(-122.43, 37.76, 18.0); page._camera.user_moved.emit()
	page._locate.pressed.emit()
	await create_timer(page._camera.FLIGHT_MAX_S + 0.3).timeout
	check(not page._locate.disabled and near.call(page._camera, area, 16.5), "without a home, the locate key goes back to the dataset's area")
	page.queue_free(); pair[1].queue_free()
	# The player moved before the home was known: their view is kept.
	pair = make.call("fake-a")
	page = pair[0]
	page._camera.frame_center(-122.44, 37.75, 17.0); page._camera.user_moved.emit()
	await page._claims.start()
	check(near.call(page._camera, [-122.44, 37.75], 17.0) and page._home.visible, "a camera the player already moved is not taken over; 'My home' is still offered")
	page.queue_free(); pair[1].queue_free()
	# A home that becomes known after the first framing (sign-in, retried read) is framed once.
	pair = make.call("nobody")
	page = pair[0]
	await page._claims.start()
	check(page._framed and near.call(page._camera, area, 16.5), "signed out: the dataset's area")
	page._claims.api.client.token = "fake-a"
	page._account_changed(); await process_frame; await process_frame
	check(near.call(page._camera, home_center, page.HOME_ZOOM), "after signing in the map moves to the new account's home")
	page.queue_free(); pair[1].queue_free()
	await process_frame

## C-113 Q-172: with the map on r8, a home claimed on r6 is entered in its r6 farm, from the card or from "My home"
## (r8 has no farm for a few r6 parcels, so its building may not be on the map); a home claimed on r8 enters r8.
func _earlier_release_home() -> void:
	const R6 := "sf-dynamic-farm-20261124-r6"
	const R8 := "sf-dynamic-farm-20261125-r8"
	ProjectSettings.set_setting(OWN_FARM, true)
	for case in [[R6, R6, "r6"], [R8, R8, "r8"], ["sf-dynamic-farm-20261118-r4", R8, "an unlisted r4"]]:
		var server := FakeServer.new(); server.dataset = case[0]
		var home_id: String = _free_ids(server, 1)[0]
		await ClaimApi.new(server.client("fake-a"), case[0]).claim(home_id, [-122.4101, 37.7801])
		var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
		root.add_child(page)
		var selector := Selector.new(); root.add_child(selector)
		selector.manifest = {"dataset_version": R8, "native_map": {"minzoom": 16, "center": [-122.45, 37.73], "initial_zoom": 16.5}}
		selector.releases = {R6: "https://old.invalid/r6/"}
		page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
		page._framed = true; page._area_generation = selector.generation
		page._claims = controller(server, "fake-a", Native.new()); page._claims.changed.connect(page._render)
		await page._claims.start()
		page._home.pressed.emit()
		check(selector.homes == ([[home_id, R6]] if case[1] == R6 else []), "home claimed on %s: 'My home' %s" % [case[2],
			"also selects it from its r6 farm" if case[1] == R6 else "only flies there"])
		selector.selection = Fixture.metadata(home_id); selector.selection.block_id = home_id
		page._render()
		check(page._enter.visible, "home claimed on %s: the card offers 'Enter my farm'" % case[2])
		page._enter.pressed.emit()
		check(selector.releases_opened == [case[1]] and page._entering == home_id, "home claimed on %s: 'Enter my farm' opens its %s farm" % [case[2], "r6" if case[1] == R6 else "r8"])
		page._preview()
		check(selector.releases_opened.back() == "", "a 3D preview always reads the map's release")
		page.queue_free(); selector.queue_free()
		await process_frame
	ProjectSettings.set_setting(OWN_FARM, false)

## C-672 (as C-671's test_cottage): a saved account's file, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed file let another run write or delete it mid-check ("no saved
## account" seeing the other run's). Any left are removed when the run ends.
const ACCOUNT_FILES := ["c32_restore_account", "c110_restore_account", "c110_row_account", "c146_guest_account", "c146_gate_account", "c721_heal_account", "c730_first_sign_in", "c873_plot_coins_account"]

static func _account_file(name: String) -> String:
	return "user://%s_%d.json" % [name, OS.get_process_id()]

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text); f.close()

## C-146 (no guest entry): Net.dynamic_farm_sign_in only reloads a saved account; it never signs in anonymously, with or
## without a saved account, and a package that does not restore accounts signs in as nobody.
func _no_guest_sign_in() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	var calls: Array = []
	var transport := func(method: String, url: String, headers: PackedStringArray, _body: String) -> ApiClient.Response:
		var path := url.trim_prefix("https://guest.test/v1")
		calls.append([method, path])
		if path == "/auth/anonymous": return ApiClient.Response.new(true, 200, {"player_id": "g1", "token": "guest-token"})
		if path == "/users/me":
			return ApiClient.Response.new(true, 200, {"user_id": "u1", "player_id": "p1"}) if "authorization: Bearer saved-token" in headers else ApiClient.Response.new(true, 401, {"code": "UNAUTHENTICATED"})
		return ApiClient.Response.new(true, 404, {"code": "NOT_FOUND"})
	var path := _account_file("c146_guest_account")
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	net.use_transport(transport, "https://guest.test/v1", path)
	check(not await net.dynamic_farm_sign_in(true) and calls.is_empty() and net.client.token.is_empty(), "no saved account: nothing signs in, no anonymous login")
	check(not await net.dynamic_farm_sign_in(false) and calls.is_empty() and net.client.token.is_empty(), "a package that does not restore accounts signs in as nobody")
	_write(path, JSON.stringify({"token": "saved-token", "user_id": "u1", "player_id": "p1"}))
	check(await net.dynamic_farm_sign_in(true) and net.client.token == "saved-token" and net.account.signed_in(), "a saved account is reloaded")
	check(calls.all(func(c): return c[1] != "/auth/anonymous"), "never an anonymous login")
	net.use_transport(transport, "https://guest.test/v1", path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	net.use_transport(transport, "https://guest.test/v1", "user://test_account.json")

## C-146: a package that signs in (account_restore) opens the map only with an account. Without a saved one the map
## stands behind the sign-in panel, which has no ✕ and closes only once signed in; Back there leaves the app instead of
## opening anything; signing out takes the map and its parcels away and brings the panel back.
class GateBridge extends MapBridge:
	var visible_calls: Array = []
	var backs := 0
	func set_map_visible(v: bool) -> void: visible_calls.append(v)
	func move_task_to_back() -> bool: backs += 1; return true
class GateSelector extends Selector:
	var paused := 0
	var activated := 0
	func pause() -> void: paused += 1
	func activate() -> void: activated += 1
func _account_gate() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	const RESTORE := "sensen/dynamic_farm/account_restore"
	var path := _account_file("c146_gate_account")
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var calls: Array = []
	var transport := func(method: String, url: String, headers: PackedStringArray, _b: String) -> ApiClient.Response:
		calls.append([method, url.trim_prefix("https://gate.test/v1")])
		if url.ends_with("/users/me") and "authorization: Bearer gate-token" in headers:
			return ApiClient.Response.new(true, 200, {"user_id": "u1", "player_id": "p1", "display_name": "Ash"})
		if url.ends_with("/auth/token"): return ApiClient.Response.new(true, 200, {"ok": true})
		return ApiClient.Response.new(true, 401, {"code": "UNAUTHENTICATED"})
	net.use_transport(transport, "https://gate.test/v1", path)
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	check(not page.account_required(), "the isolated preview (no account_restore) needs no account")
	check(await page.signed_in_first() and page.find_children("*", "AccountPanel", true, false).is_empty(), "…and opens without the sign-in panel")
	ProjectSettings.set_setting(RESTORE, true)
	check(page.account_required(), "internal and release packages (account_restore) need an account")
	# No saved account: the panel, with no way past it.
	var done := {"value": null}
	var entry := func(): done.value = await page.signed_in_first()
	entry.call()
	await process_frame
	var panels: Array = page.find_children("*", "AccountPanel", true, false)
	check(panels.size() == 1 and panels[0].gate and not panels[0]._close.visible, "no saved account: the sign-in panel opens with no ✕")
	check(panels[0].mode == "sign_in" and panels[0].action_button("to_sign_up") != null, "it signs in or leads to sign-up")
	check(not page._hud.visible and page._gated and done.value == null, "the map's keys are hidden and the map does not open")
	check(not calls.any(func(c): return c[1] == "/auth/anonymous"), "nothing signs in as a guest")
	panels[0].dismiss(); await process_frame
	check(is_instance_valid(panels[0]) and not panels[0].is_queued_for_deletion() and done.value == null, "it cannot be dismissed while signed out")
	page._bridge = GateBridge.new()
	check(page.is_back_navigation_locked() and page._bridge.backs == 1 and not page._suspended and not page._leaving, "Back on the panel leaves the app; nothing of the map is opened or suspended")
	# Signing in (sign-up signs in too) closes it and the map goes on.
	net.account.adopt({"token": "gate-token", "user_id": "u1", "player_id": "p1", "display_name": "Ash"}, path)
	net.client.token = "gate-token"
	panels[0].dismiss()
	for i in 5: await process_frame
	check(done.value == true and page._hud.visible and not page._gated, "once signed in the panel closes and the map opens")
	# A saved account goes straight in.
	calls.clear()
	check(await page.signed_in_first() and page.find_children("*", "AccountPanel", true, false).is_empty(), "a saved account opens the map without the panel")
	# Signing out takes the map away and brings the panel back; signing in again loads the map for that account.
	var selector := GateSelector.new(); root.add_child(selector)
	var server := FakeServer.new()
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	page._claims = controller(server, "nobody", Native.new()); page._claims.changed.connect(page._render)
	page._claims.mine = {"parcel_id": "p-1", "center": [-122.4, 37.7]}; page._claims.mine_known = true
	var bridge := GateBridge.new(); page._bridge = bridge
	var out := {"done": false}
	# Settings › Sign out on the profile (C-293): the phone signs out, then the profile's signed_out reaches the map.
	var leave := func(): await net.sign_out(false); await page._signed_out(); out.done = true
	leave.call()
	for i in 5: await process_frame
	panels = page.find_children("*", "AccountPanel", true, false)
	check(not net.account.signed_in() and panels.size() == 1 and panels[0].gate, "after signing out the sign-in panel is back, with no ✕")
	check(selector.paused == 1 and not page._claims.mine_known and page._claims.mine.is_empty() and not page._hud.visible, "the map's parcels and the player's home are gone")
	check(not page._camera.input_enabled, "the map does not move behind the panel")
	root.transparent_bg = true
	page._notification(Node.NOTIFICATION_APPLICATION_PAUSED) # Google's account picker covers the app (C-175)
	check(page._suspended and not root.transparent_bg, "leaving the app behind the panel suspends the map")
	page._notification(Node.NOTIFICATION_APPLICATION_RESUMED) # back from the picker (or the background) meanwhile
	check(selector.activated == 0 and page._gated and not page._suspended, "returning to the app keeps the panel and does not load the map")
	net.account.adopt({"token": "gate-token", "user_id": "u1", "player_id": "p1", "display_name": "Ash"}, path)
	net.client.token = "gate-token"
	panels[0].dismiss()
	for i in 5: await process_frame
	check(out.done and selector.activated == 1 and bridge.visible_calls.has(true) and page._hud.visible and not page._gated, "signing in again loads the map for that account")
	check(root.transparent_bg, "a sign-in that left the app (Google) shows the map through the viewport, not a grey screen (C-175)")
	check(not calls.any(func(c): return c[1] == "/auth/anonymous"), "no guest sign-in at any point")
	ProjectSettings.set_setting(RESTORE, null)
	page.queue_free(); selector.queue_free()
	await process_frame
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	net.use_transport(transport, "https://gate.test/v1", "user://test_account.json")

## C-130 starter zone: the server's zone (fake stand-in with the same answers) decides where a player without a home may
## claim; the map lands there, hides the claim button outside it and sends the zone to its own native layer.
const ZONE_CENTER := [-122.40732, 37.79925]
func _zone(ids: Array) -> Dictionary:
	return {"id": "north-beach", "name": "North Beach", "community_id": "sf", "dataset_version": "x",
		"boundary": [[-122.409202, 37.800444], [-122.406038, 37.800839], [-122.405498, 37.79802], [-122.408632, 37.797627], [-122.409202, 37.800444]],
		"center": ZONE_CENTER, "zoom": 17, "parcel_ids": ids}

func _starter_zone() -> void:
	var server := FakeServer.new()
	var ids := _free_ids(server, 3)
	var api := ClaimApi.new(server.client("fake-a"))
	var off: Dictionary = await api.starter_zone()
	check(off.ok and off.zone.is_empty(), "zone switched off: an empty zone")
	server.zone = _zone([ids[0], ids[1]])
	var on: Dictionary = await ClaimApi.new(server.client("nobody")).starter_zone()
	check(on.ok and on.zone.parcel_ids.has(ids[0]) and not on.zone.parcel_ids.has(ids[2]) and on.zone.zoom == 17.0, "the zone is public and parsed")
	for bad in [{"boundary": []}, {"center": [0, 99]}, {"zoom": 30}, {"parcel_ids": ["3139001"]}, {"parcel_ids": []}]:
		var broken := _zone([ids[0]]); broken.merge(bad, true)
		check(ClaimApi.parse_zone(broken).is_empty(), "a malformed zone is refused: %s" % JSON.stringify(bad))
	var outside: Dictionary = await api.claim(ids[2], [-122.45, 37.73])
	check(not outside.ok and outside.status == 403 and outside.code == "OUTSIDE_STARTER_ZONE", "the stand-in refuses a claim outside the zone like the server")
	# Controller: the zone is read with the home and sent to its own native layer for every generation.
	var native := Native.new()
	var c := controller(server, "fake-b", native)
	await c.start(); await process_frame
	check(c.zone_known and c.in_zone(ids[0]) and not c.in_zone(ids[2]), "the controller knows which parcels are in the zone")
	c.attach(4, "")
	var sent: Dictionary = JSON.parse_string(native.zones.back()[1])
	check(native.zones.back()[0] == 4 and sent.boundary.size() == 5 and sent.line_color == "#3E7D43" and sent.mask_opacity == 0.55, "the zone goes to the native layer with its style")
	var count := native.zones.size()
	c.attach(4, ids[0]); await process_frame
	check(native.zones.size() == count, "the zone is not resent for the same generation")
	c.show_zone(4)
	check(native.zones.size() == count, "nor by the marker's own entry")
	c.show_zone(6)
	check(native.zones.size() == count + 1 and native.zones.back()[0] == 6 and native.zones.back()[1] == native.zones[count - 1][1], "its own entry sends it for a generation whose parcel layers are not ready yet")
	c.attach(5, ids[0]); await process_frame
	check(native.zones.back()[0] == 5, "a new generation gets the zone again")
	await c.claim({"block_id": ids[2], "center": [-122.45, 37.73]})
	check(not c.has_home() and c.message == Claims.OUTSIDE_ZONE, "a claim outside the zone says so and gives no home")
	await process_frame
	await c.claim({"block_id": ids[0], "center": [-122.45, 37.73]})
	check(c.has_home() and c.status(ids[0]) == "mine", "a claim inside the zone gives the home")
	c.queue_free()
	var plain := Native.new()
	var unzoned := controller(FakeServer.new(), "fake-a", plain)
	await unzoned.start(); unzoned.attach(4, "")
	check(unzoned.in_zone(ids[2]) and plain.zones.back() == [4, ""], "without a zone every parcel may be claimed and the layer is cleared")
	unzoned.queue_free()
	# Map: lands on the zone without a home, offers claiming only inside it.
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	selector.manifest = {"native_map": {"minzoom": 16, "center": [-122.4519, 37.7294], "initial_zoom": 16.5}}
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._camera.user_moved.connect(func(): page._player_moved = true)
	page._area_generation = selector.generation
	var other := FakeServer.new(); other.zone = _zone([ids[0], ids[1]])
	var page_native := Native.new()
	page._claims = controller(other, "fake-b", page_native); page._claims.changed.connect(page._render)
	page._camera.frame_center(-122.50, 37.80, 15.0)
	selector.map_ready = false # C-130 V-362: below the selectable zoom the parcel layers do not load.
	await page._claims.start(); await process_frame
	check(not page_native.zones.is_empty() and page_native.zones.back()[0] == selector.generation and not page_native.zones.back()[1].is_empty(), "the starter zone marker is drawn before the parcel layers are ready")
	check(page_native.batches.is_empty(), "parcel colours still wait for the parcel layers")
	selector.map_ready = true
	var near := func(point: Array, zoom: float) -> bool:
		return absf(page._camera.center[0] - point[0]) < 1e-6 and absf(page._camera.center[1] - point[1]) < 1e-6 and is_equal_approx(page._camera.zoom, zoom)
	check(page._framed and near.call(ZONE_CENTER, 17.0), "without a home the map opens on the starter zone")
	ProjectSettings.set_setting(OWN_FARM, true)
	selector.selection = Fixture.metadata(ids[2]); selector.selection.block_id = ids[2]
	page._render(); await process_frame
	check(not page._claim.visible and page._details.text.ends_with(Claims.OUTSIDE_ZONE) and page._open.visible, "a free parcel outside the zone: no claim button, 'Not in the starter area.', preview still offered")
	selector.selection = Fixture.metadata(ids[1]); selector.selection.block_id = ids[1]
	page._render(); await process_frame
	check(page._claim.visible and not page._details.text.ends_with(Claims.OUTSIDE_ZONE), "a free parcel inside the zone can be claimed")
	page._camera.frame_center(-122.43, 37.76, 18.0); page._camera.user_moved.emit()
	page._locate.pressed.emit()
	await create_timer(page._camera.FLIGHT_MAX_S + 0.3).timeout
	check(near.call(ZONE_CENTER, 17.0), "without a home the locate key goes back to the starter zone")
	ProjectSettings.set_setting(OWN_FARM, false)
	page.queue_free(); selector.queue_free()
	# A home outside the zone (claimed before it) is still the home: the map opens there, never on the zone.
	var before := FakeServer.new()
	var far_home := [-122.4101, 37.7801]
	await ClaimApi.new(before.client("fake-a")).claim(ids[2], far_home)
	before.zone = _zone([ids[0]])
	var kept := controller(before, "fake-a", Native.new())
	await kept.start()
	check(kept.has_home() and kept.mine.parcel_id == ids[2], "a home outside the zone is kept")
	kept.queue_free()
	await process_frame

## C-286 (playtest G01, G04, G08): without a home the map lands on a lit, free starter-zone house close enough to tell
## the houses apart and welcomes the player; a claim the server accepts is celebrated with a card whose primary key enters
## the farm; the parcel card's counts say what each kind of cell allows.
func _first_home_light() -> void:
	# The shipped list: every house in the shipped starter zone, claimable there (not too small), at a selectable zoom.
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://modules/dynamic_farm/map/config.json"))
	var shipped: Array = load("res://scenes/dynamic_farm/dynamic_farm_map.gd").first_home_examples(config)
	var zone_file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/farm/data/dynamic_farm_starter_zone.json"))
	var sf: Dictionary = zone_file.zones[0]
	check(shipped.size() >= 3 and shipped.size() == config.first_home.examples.size(), "config.json lists several well-formed houses to light (%d)" % shipped.size())
	check(sf.dataset_version == config.dataset_version and shipped.all(func(row): return sf.parcels.has(row[0]) and not row[0] in sf.too_small),
		"each is a claimable parcel of the shipped starter zone, on the map's dataset")
	check(float(config.first_home.zoom) >= 16.0 and float(config.first_home.zoom) <= 21.0, "the landing zoom is one where parcels can be picked")
	check(not Claims.valid_example(["3139001", 0, 0]) and not Claims.valid_example(["p-1", 0, 99]) and not Claims.valid_example(["p-1", 0]),
		"a malformed row is dropped")
	# Controller: the first candidate in the zone that nobody owns.
	var server := FakeServer.new()
	var ids := _free_ids(server, 3)
	var taken := _taken_id(server)
	var outside: String = ids[2]
	server.zone = _zone([ids[0], ids[1], taken])
	var rows := [[taken, -122.4071, 37.7992], [outside, -122.4072, 37.7993], [ids[0], -122.4073, 37.7994], [ids[1], -122.4074, 37.7995]]
	var c := controller(server, "fake-b", Native.new())
	c.examples = rows
	await c.start(); await process_frame
	c.pick_example(); await process_frame; await process_frame
	check(c.example.get("parcel_id") == ids[0] and c.example.center == [-122.4073, 37.7994], "the lit house skips one already claimed and one outside the zone")
	c.owners[ids[0]] = {"owner": "other", "nickname": ""}
	c.pick_example(); await process_frame; await process_frame
	check(c.example.get("parcel_id") == ids[1], "a lit house someone claims meanwhile gives way to the next free one")
	c.owners[ids[1]] = {"owner": "other", "nickname": ""}
	c.pick_example(); await process_frame
	check(c.example.is_empty(), "none left: nothing is lit")
	var asked := [0]
	c.changed.connect(func(): asked[0] += 1)
	c.pick_example(); await process_frame
	check(asked[0] == 0 and not c.reading_example(), "and the map does not keep asking")
	c.queue_free()
	# Map: lands on the lit house at first_home.zoom, welcomes once, lights it, and the hint names it.
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	selector.manifest = {"native_map": {"minzoom": 16, "center": [-122.4519, 37.7294], "initial_zoom": 16.5}}
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._area_generation = selector.generation
	ProjectSettings.set_setting(OWN_FARM, true)
	var fresh := FakeServer.new(); fresh.zone = _zone([ids[0], ids[1], taken])
	page._claims = controller(fresh, "fake-a", Native.new()); page._claims.changed.connect(page._render)
	page._claims.claimed.connect(page._celebrate)
	page._claims.examples = rows
	page._camera.frame_center(-122.50, 37.80, 15.0)
	await page._claims.start(); await process_frame; await process_frame; await process_frame
	var lit: Array = page._claims.example.get("center", [])
	check(page._framed and page._claims.example.get("parcel_id") == ids[0], "the map waits for the lit house before its first framing")
	check(lit.size() == 2 and absf(page._camera.center[0] - lit[0]) < 1e-9 and absf(page._camera.center[1] - lit[1]) < 1e-9
		and is_equal_approx(page._camera.zoom, page.FIRST_HOME_ZOOM), "it lands on the lit house at the first-home zoom (18 without config)")
	check(page._welcome.visible and _says(page._welcome, page.WELCOME_TITLE) and _says(page._welcome, page.WELCOME_LINE), "and welcomes the player to San Francisco, saying why there")
	check(page._marker.visible and page._marker.screen_point().distance_to(page._camera.size * 0.5) < 0.5, "the ring sits on the lit house, in the middle of the screen")
	check(page._marker.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the ring takes no input: a tap there picks the house as any building tap")
	check(page._message.text == page.PICK_LIT, "the hint says 'Tap the glowing house to make it your first home.'")
	page._welcome.get_node("Center/Panel").find_children("*", "Button", true, false)[0].pressed.emit()
	check(not page._welcome.visible, "'Find my home' closes the welcome")
	page._framed = false; page._render()
	check(not page._welcome.visible, "the welcome shows once per visit")
	selector.config = {"first_home": {"zoom": 17.25}}
	check(is_equal_approx(page.first_home_zoom(), 17.25), "config.json first_home.zoom sets the landing zoom")
	selector.config = {"first_home": {"zoom": 40}}
	check(is_equal_approx(page.first_home_zoom(), 21.0), "within the camera's range")
	# G08: the card's counts, same numbers, players' words.
	selector.selection = Fixture.metadata(ids[0]); selector.selection.block_id = ids[0]
	selector.selection.core_cell_count = 3929; selector.selection.extension_cell_count = 1907
	page._render(); await process_frame
	check(page._card_cells.text == "3929 farm & build tiles · 1907 walk-only tiles", "the counts read '3929 farm & build tiles · 1907 walk-only tiles'")
	check(not page._marker.visible, "with a house selected the ring steps aside")
	# G04: the claim is celebrated; its primary key enters the farm in one tap.
	page._claim.pressed.emit(); page._claim_selection(); await process_frame
	check(page._claims.has_home() and page._celebration.visible and _says(page._celebration, page.CLAIMED_TITLE) and _says(page._celebration, page.CLAIMED_LINE),
		"a claim the server accepts shows 'Welcome home!'")
	check(page._celebration.get_node("Center/Panel").find_children("*", "Panel", true, false).size() >= FirstHomeMarkerScript.BURST_DOTS, "with a sparkle round the house")
	check(not page._marker.visible and page._claims.example.is_empty(), "the ring is gone with the home")
	var keys: Array = page._celebration.get_node("Center/Panel").find_children("*", "Button", true, false)
	check(keys.size() == 2 and keys[0].text == "Enter my farm" and keys[1].text == page.CLAIMED_LATER, "its keys: Enter my farm, Later")
	var opened := selector.opened
	keys[0].pressed.emit(); await process_frame
	check(not page._celebration.visible and selector.opened == opened + 1 and page._entering == ids[0], "Enter my farm on the card opens the new home")
	page._celebrate(); await process_frame
	keys[1].pressed.emit()
	check(not page._celebration.visible and page._enter.visible, "Later keeps the map, with Enter my farm on the home's card")
	var failed := FakeServer.new()
	page._claims = controller(failed, "fake-b", Native.new()); page._claims.claimed.connect(page._celebrate)
	await page._claims.start()
	await page._claims.claim({"block_id": taken, "center": [-122.45, 37.73]})
	check(not page._celebration.visible, "a refused claim is not celebrated")
	ProjectSettings.set_setting(OWN_FARM, false)
	page.queue_free(); selector.queue_free()
	await process_frame

## C-311 (SEN-C-303#4, C-286): the 3D buildings colour the still-free offered houses apart while the player has no home;
## that never gets in the way of C-286's start: the map still lands flat on the lit house, the ring still picks it, a
## pick still turns it claimable yellow (native highlight, no extra state) and the claim is still celebrated.
func _offered_houses_3d() -> void:
	var server := FakeServer.new()
	var ids := _free_ids(server, 3)
	var taken := _taken_id(server)
	var outside: String = ids[2]
	server.zone = _zone([ids[0], ids[1], taken])
	var rows := [[taken, -122.4071, 37.7992], [outside, -122.4072, 37.7993], [ids[0], -122.4073, 37.7994], [ids[1], -122.4074, 37.7995]]
	var native := Native.new()
	var c := controller(server, "fake-b", native)
	c.examples = rows
	c.attach(6, "")
	check(native.states.is_empty(), "nothing is offered before the server says the player has no home")
	await c.start(); await process_frame
	c.refresh([taken]); await process_frame; await process_frame
	check(c.candidates() == [ids[0], ids[1]], "offered: the listed houses in the zone that nobody owns (not %s, not one outside)" % taken)
	check(native.states.has(ids[0]) and native.states[ids[0]].get("candidate", false) and not native.states[ids[0]].selected
		and not native.states[ids[0]].claimed and not native.states[ids[0]].own, "each goes to the native 3D layer as an offered house")
	check(not native.states.has(outside) and native.states[taken].claimed and not native.states[taken].get("candidate", false),
		"one outside the zone is not offered; a taken one stays someone else's red")
	var plain: Array = native.batches.map(func(b): return b[1]).reduce(func(all, rows_): return all + rows_, [])
	check(plain.all(func(row): return row.has("candidate") == row.get("candidate", false)), "rows say candidate only when true (optional natively)")
	# Picking the lit house: the claimable yellow highlight as before (C-28); its offered colour stays underneath.
	var highlights := native.highlights.size()
	c.attach(6, ids[0]); await process_frame
	check(native.highlights.size() == highlights and native.states[ids[0]].get("candidate", false) and not native.states[ids[0]].selected,
		"a picked offered house adds no selected state: the native claimable highlight raises it and turns it yellow")
	await c.claim({"block_id": ids[0], "center": [-122.4073, 37.7994]})
	check(c.has_home() and c.candidates().is_empty(), "a claim ends the offer")
	check(native.states[ids[0]].own and not native.states[ids[0]].get("candidate", false) and not native.states.has(ids[1]),
		"the new home turns green and the other offered houses go back to plain")
	c.queue_free()
	# The map page: C-286's start is unchanged with the 3D layer: lands flat on the lit house, ring on it, hint, welcome.
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	selector.manifest = {"native_map": {"minzoom": 16, "center": [-122.4519, 37.7294], "initial_zoom": 16.5}}
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._area_generation = selector.generation
	ProjectSettings.set_setting(OWN_FARM, true)
	var fresh := FakeServer.new(); fresh.zone = _zone([ids[0], ids[1], taken])
	var page_native := Native.new()
	page._claims = controller(fresh, "fake-a", page_native); page._claims.changed.connect(page._render)
	page._claims.claimed.connect(page._celebrate)
	page._claims.examples = rows
	page._claims.attach(selector.generation, "")
	page._camera.frame_center(-122.50, 37.80, 15.0)
	await page._claims.start(); await process_frame; await process_frame; await process_frame
	check(page._framed and is_zero_approx(page._camera.pitch) and is_equal_approx(page._camera.zoom, page.FIRST_HOME_ZOOM),
		"the first framing is still flat (pitch 0) at the first-home zoom: the 3D buildings wait for the player's two fingers")
	check(page._marker.visible and page._marker.screen_point().distance_to(page._camera.size * 0.5) < 0.5 and page._message.text == page.PICK_LIT,
		"the ring sits on the lit house and the hint still says 'Tap the glowing house…'")
	check(page_native.states.has(ids[0]) and page_native.states[ids[0]].get("candidate", false), "the lit house is among the offered ones")
	# Tilted, the ring stays on the house's ground point: a tap there is answered from the ground point (the 3D layer is
	# never hit-tested natively), so it still picks the lit house.
	page._camera.set_pitch(55.0)
	var lit: Array = page._claims.example.center
	check(page._marker.visible and page._marker.screen_point().distance_to(page._camera.geo_screen(float(lit[0]), float(lit[1]))) < 0.5
		and page._marker.mouse_filter == Control.MOUSE_FILTER_IGNORE, "tilted, the ring stays on the house's ground point and lets the tap through")
	page._camera.set_pitch(0.0)
	ProjectSettings.set_setting(OWN_FARM, false)
	page.queue_free(); selector.queue_free()
	await process_frame

func _says(node: Node, text: String) -> bool:
	return node.find_children("*", "Label", true, false).any(func(l): return l.text == text)

## Frames until `done` holds or `seconds` pass; whether it holds.
func _until(done: Callable, seconds := 3.0) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < until: await process_frame
	return done.call()

## SEN-C-721 (SEN-C-532#89 A, SEN-C-544#81 2): the network is down as the map starts, so the player's home cannot be read;
## it comes back, and without a restart the map has the home again: the home's read and its save's (the coins) are asked
## again by themselves. Meanwhile the player who has a home is never told to claim one.
func _home_self_heal() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	var own_before = ProjectSettings.get_setting(OWN_FARM, false)
	var local_before = ProjectSettings.get_setting(LOCAL_SAVE, false)
	ProjectSettings.set_setting(OWN_FARM, true)
	ProjectSettings.set_setting(LOCAL_SAVE, false)
	ParcelCoins.forget()
	var down := {"value": true}
	var reads := {"mine": 0}
	var farm := {"v": 1, "house": {"x": 4, "y": 4, "width": 3, "depth": 3, "rotation": 0}, "cleared": [], "tilled": [],
		"crops": {}, "bag": {}, "welcomed_at": 0, "coins": 75}
	var home := {"parcel_id": "p-3139001", "dataset_version": "sf-heal", "center": [-122.4101, 37.7801], "farm": farm,
		"farm_version": 3}
	var transport := func(method: String, url: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		var path := url.trim_prefix("https://heal.test/v1")
		var farm_read := path.begins_with("/parcels/mine?parcel_id=") # SEN-C-779: the save's read names its parcel
		path = path.get_slice("?", 0) if farm_read else path
		if method == "GET" and path == "/parcels/mine" and not farm_read: reads.mine += 1
		if down.value: return ApiClient.Response.new(false, 0, {}, "transport error: 4")
		if method == "GET" and path == "/parcels/mine":
			return ApiClient.Response.new(true, 200, {"parcel": home.duplicate(true), "server_time": int(Time.get_unix_time_from_system() * 1000.0)})
		if path.begins_with("/parcels/starter-zone"): return ApiClient.Response.new(true, 200, {"enabled": false})
		return ApiClient.Response.new(true, 404, {"code": "NOT_FOUND"})
	net.use_transport(transport, "https://heal.test/v1", _account_file("c721_heal_account"))
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	var claims := Claims.new(); claims.api = ClaimApi.new(net.client, "sf-heal"); claims.bridge = Native.new()
	root.add_child(claims)
	check(claims.retry_seconds == Claims.RETRY_SECONDS and claims.retry_limit == 0,
		"by default a failed home read is asked again after 2, 4, 8, 15, then every 30 s, with no limit (%s)" % [claims.retry_seconds])
	claims.retry_seconds = [0.05, 0.1]
	page._claims = claims; claims.changed.connect(page._render)
	page._bridge = OpaqueBridge.new() # the home's save is read for the coins only with the native map
	await claims.start()
	page._render(); await process_frame
	check(not claims.mine_known and not claims.signed_out and claims.mine_failures == 1 and claims.retry_in() > 0.0,
		"the network down: the home could not be read and is asked again by itself")
	check(page._message.text == page.LOADING_HOME and page._hint.visible and not page._error_card.visible,
		"meanwhile the hint says 'Loading your home…', not 'Choose a parcel to explore in 3D.' (%s)" % page._message.text)
	check(not page._coins.visible and not page._home.visible and page._profile_home().is_empty(), "no coins, no My home, no My farm yet")
	var entry: Control = page._entry
	entry.open_card()
	var said := func() -> Array: return entry.card.find_children("*", "Label", true, false).map(func(l): return l.text) if entry.is_open() else []
	check(said.call().has(entry.LOADING_HOME) and not said.call().has(entry.NO_HOME) and entry.card.find_child("Primary", true, false) == null,
		"the Travel Post card says 'Loading your home…', not 'Claim a home first.', and has no Go yet (%s)" % [said.call()])
	check(await _until(func(): return claims.mine_failures >= Claims.NOTICE_AFTER), "the next read by itself fails as well")
	page._render(); await process_frame
	check(claims.home_failed() and page._error_card.visible and page._error_line.text == page.HOME_FAILED and page._retry.visible
		and not page._retry.disabled and not page._hint.visible,
		"after %d failed reads the map says 'Could not load your home.' with Retry" % Claims.NOTICE_AFTER)
	check(said.call().has(entry.LOADING_HOME) and not said.call().has(entry.NO_HOME), "… and the Travel Post card still does not say 'Claim a home first.'")
	var before: int = reads.mine
	page._retry.pressed.emit()
	check(reads.mine == before + 1, "Retry asks for the home at once")
	await _until(func(): return not claims._reading_mine)
	check(claims.retry_in() > 0.0, "a Retry that fails leaves the reads going on by themselves")
	down.value = false
	check(await _until(func(): return claims.mine_known), "the network back: the home is read without a restart")
	check(claims.has_home() and str(claims.mine.parcel_id) == home.parcel_id and claims.mine_failures == 0 and claims.retry_in() == 0.0
		and not claims.home_failed(), "the home is known again and nothing more is retried")
	check(await _until(func(): return page._coins.visible and page._coins.label.text == "75"), "the coins come back (%s)" % page._coins.label.text)
	page._render(); await process_frame
	check(entry.is_open() and entry.card.find_child("Primary", true, false) != null and said.call().has("Distance")
		and not said.call().has(entry.LOADING_HOME), "the open Travel Post card now shows Distance and Go (%s)" % [said.call()])
	entry.close_card()
	page._render(); await process_frame
	check(not page._error_card.visible and page._message.text != page.LOADING_HOME and page._home.visible
		and not page._profile_home().is_empty(), "the failure card goes; My home and the profile's My farm are back")
	# The home known but its save not read (the coins): read again by itself too.
	ParcelCoins.forget(); page._render(); await process_frame
	check(not page._coins.visible, "coins forgotten for the next case")
	down.value = true
	page._farm_fresh = false; page._render()
	check(await _until(func(): return page._farm_failures >= 1 and not page._farm_reading), "the home's save could not be read")
	check(page._farm_retry.time_left > 0.0 and not page._coins.visible, "… and is asked again by itself")
	down.value = false
	check(await _until(func(): return page._coins.visible and page._coins.label.text == "75"), "the network back: the coins show again")
	check(page._farm_failures == 0 and page._farm_retry.is_stopped(), "nothing more is retried")
	page._bridge = null
	page.queue_free(); selector.queue_free(); claims.queue_free()
	await process_frame
	ParcelCoins.forget()
	ProjectSettings.set_setting(OWN_FARM, own_before)
	ProjectSettings.set_setting(LOCAL_SAVE, local_before)
	net.use_transport(func(_m: String, _u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		return ApiClient.Response.new(false, 0, {}, "offline"), "https://heal.test/v1", "user://test_account.json")

## SEN-C-873 (SEN-C-864#95): buying a second parcel or giving it up takes coins from the home's save or pays some back on
## the server; the map's coins capsule shows the server's new number at once (the home's save read again), not only after
## a visit to the farm. A refused buy reads nothing again and leaves the number as it was. A stand-in server: client logic.
func _plot_coins_refresh() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	var own_before = ProjectSettings.get_setting(OWN_FARM, false)
	var local_before = ProjectSettings.get_setting(LOCAL_SAVE, false)
	ProjectSettings.set_setting(OWN_FARM, true)
	ProjectSettings.set_setting(LOCAL_SAVE, false)
	ParcelCoins.forget()
	var dataset := "sf-c873"
	var farm := {"v": 1, "house": {"x": 4, "y": 4, "width": 3, "depth": 3, "rotation": 0}, "cleared": [], "tilled": [],
		"crops": {}, "bag": {"wood": 40, "stone": 40}, "welcomed_at": 0, "coins": 6200, "level": 6}
	var home := {"parcel_id": "p-8730001", "dataset_version": dataset, "center": [-122.4101, 37.7801], "farm": farm, "farm_version": 3}
	var second := "p-8730002"
	var plots := [{"parcel_id": home.parcel_id, "dataset_version": dataset, "center": home.center, "nth": 0}]
	var seen := {"farm_reads": 0}
	var transport := func(method: String, url: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		var path := url.trim_prefix("https://c873.test/v1")
		var at := int(Time.get_unix_time_from_system() * 1000.0)
		if method == "GET" and path.begins_with("/parcels/mine?parcel_id="):
			seen.farm_reads += 1
			return ApiClient.Response.new(true, 200, {"parcel": home.duplicate(true), "server_time": at})
		if method == "GET" and path == "/parcels/mine":
			return ApiClient.Response.new(true, 200, {"parcel": home.duplicate(true), "plots": plots.duplicate(true), "server_time": at})
		if path.begins_with("/parcels/starter-zone"): return ApiClient.Response.new(true, 200, {"enabled": false})
		if method == "POST" and path == "/parcels/mine/plots":
			if int(home.farm.coins) < 5000:
				return ApiClient.Response.new(true, 422, {"code": "NOT_ENOUGH_COINS", "detail": {"coins": home.farm.coins, "need": 5000}, "server_time": at})
			home.farm.coins = int(home.farm.coins) - 5000; home.farm.bag = {}; home.farm_version = int(home.farm_version) + 1
			plots.append({"parcel_id": second, "dataset_version": dataset, "center": home.center, "nth": 1})
			# As the server: the reply's parcel is the new one (its own save), not the home's with the coins.
			var bought := {"parcel_id": second, "dataset_version": dataset, "center": home.center, "farm": {"coins": 0}, "farm_version": 1}
			return ApiClient.Response.new(true, 201, {"parcel": bought, "plots": plots.duplicate(true), "server_time": at})
		if method == "POST" and path == "/parcels/mine/plots/abandon":
			home.farm.coins = int(home.farm.coins) + 1000; home.farm_version = int(home.farm_version) + 1
			plots.resize(1)
			return ApiClient.Response.new(true, 200, {"abandoned": {"community_id": "sf", "layer": 0, "parcel_id": second},
				"refund": {"coins": 1000, "items": {}}, "parcel": home.duplicate(true), "plots": plots.duplicate(true), "server_time": at})
		return ApiClient.Response.new(true, 404, {"code": "NOT_FOUND"})
	net.use_transport(transport, "https://c873.test/v1", _account_file("c873_plot_coins_account"))
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	var claims := Claims.new(); claims.api = ClaimApi.new(net.client, dataset); claims.bridge = Native.new()
	root.add_child(claims)
	page._claims = claims; claims.changed.connect(page._render)
	page._bridge = OpaqueBridge.new() # the home's save is read for the coins only with the native map
	await claims.start()
	page._render(); await process_frame
	check(await _until(func(): return page._coins.visible and page._coins.label.text == "6200"), "the map shows the home's coins (%s)" % page._coins.label.text)
	selector.selection = Fixture.metadata(second); selector.selection.block_id = second
	var reads: int = seen.farm_reads
	await page._buy("crab_pots")
	check(claims.bought(second), "the second parcel is bought")
	check(await _until(func(): return ParcelCoins.coins_now() == 1200 and not page._farm_reading),
		"after the buy the home's save is read again at once (coins %d)" % ParcelCoins.coins_now())
	check(seen.farm_reads == reads + 1, "… once (%d reads)" % [seen.farm_reads - reads])
	check(await _until(func(): return page._coins.label.text == "1200" and not UiMotion.rolling(page._coins.label)),
		"the coins capsule shows the server's 1200 without entering the farm (%s)" % page._coins.label.text)
	check(int(page.home_farm.get("coins", -1)) == 1200 and page.home_farm.get("bag", {}).is_empty(),
		"the map's copy of the home's save has the new coins and no Timber or Stone left")
	# A refused buy (not enough coins) changes nothing on the server: nothing is read again, the number stays.
	reads = seen.farm_reads
	var third := "p-8730003"
	selector.selection = Fixture.metadata(third); selector.selection.block_id = third
	await page._buy("crab_pots")
	check(claims.message == "Not enough Coins." and not claims.bought(third), "a buy without the coins is refused (%s)" % claims.message)
	await process_frame
	check(seen.farm_reads == reads and page._coins.label.text == "1200", "a refused buy reads nothing again; the coins stay 1200")
	# Giving the second parcel up pays a fifth back into the home's save.
	selector.selection = Fixture.metadata(second); selector.selection.block_id = second
	reads = seen.farm_reads
	await page._plot_give_up_now(second)
	check(not claims.bought(second) and claims.refunded.get("coins") == 1000, "the second parcel is given up, 1,000 Coins back")
	check(await _until(func(): return ParcelCoins.coins_now() == 2200 and not page._farm_reading),
		"after the give-up the home's save is read again at once (coins %d)" % ParcelCoins.coins_now())
	check(await _until(func(): return page._coins.label.text == "2200" and not UiMotion.rolling(page._coins.label)),
		"the coins capsule shows the server's 2200 without entering the farm (%s)" % page._coins.label.text)
	check(seen.farm_reads == reads + 1, "… read once (%d reads)" % [seen.farm_reads - reads])
	# A buy landing while a read of the home's save is out: that read's answer may be from before; it is asked again.
	home.farm.coins = 9000; home.farm_version = int(home.farm_version) + 1
	reads = seen.farm_reads
	page._farm_reading = true
	page._home_save_moved()
	check(page._farm_again and seen.farm_reads == reads, "with a read out, the home's save is marked to be read again")
	page._farm_reading = false; page._farm_again = false
	page._bridge = null
	page.queue_free(); selector.queue_free(); claims.queue_free()
	await process_frame
	ParcelCoins.forget()
	ProjectSettings.set_setting(OWN_FARM, own_before)
	ProjectSettings.set_setting(LOCAL_SAVE, local_before)
	net.use_transport(func(_m: String, _u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		return ApiClient.Response.new(false, 0, {}, "offline"), "https://c873.test/v1", "user://test_account.json")

## SEN-C-721: what stops the reads by themselves: signed out (no retry: the player is asked to sign in), leaving the
## map (pause), a set limit; and an empty home_retry_seconds turns them off.
func _home_retry_rules() -> void:
	var server := FakeServer.new()
	var guest := controller(server, "nobody", Native.new())
	await guest.start()
	check(guest.signed_out and guest.retry_in() == 0.0 and not guest.home_failed(), "signed out: no read by itself, no failure card")
	var down := func(_m: String, _u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		return ApiClient.Response.new(false, 0, {}, "offline")
	var paused := controller(server, "fake-a", Native.new())
	paused.api.client.transport = down
	await paused.start()
	check(paused.retry_in() > 0.0, "a failed read waits to be asked again")
	paused.pause()
	check(paused.retry_in() == 0.0, "leaving the map stops it (the map asks again when it shows)")
	var limited := controller(server, "fake-a", Native.new())
	limited.api.client.transport = down
	limited.retry_seconds = [0.05]; limited.retry_limit = 1
	await limited.start()
	check(limited.retry_in() > 0.0, "with a limit of 1: one read by itself")
	check(await _until(func(): return limited.mine_failures == 2), "… which fails")
	await process_frame
	check(limited.retry_in() == 0.0 and limited.home_failed(), "… and then none, the failure card's Retry stays")
	ProjectSettings.set_setting(Claims.RETRY_SETTING, [])
	var off := controller(server, "fake-a", Native.new())
	ProjectSettings.set_setting(Claims.RETRY_SETTING, null)
	off.api.client.transport = down
	await off.start()
	check(off.retry_seconds.is_empty() and off.retry_in() == 0.0, "home_retry_seconds [] turns the reads by themselves off")
	ProjectSettings.set_setting(Claims.RETRY_SETTING, [1.0, 3.0])
	var set_up := controller(server, "fake-a", Native.new())
	ProjectSettings.set_setting(Claims.RETRY_SETTING, null)
	check(set_up.retry_seconds == [1.0, 3.0], "home_retry_seconds sets the gaps")
	for c in [guest, paused, limited, off, set_up]: c.queue_free()
	await process_frame

## SEN-C-730 (SEN-C-532#89 A, #113): a fresh install, an account that has a home signs in on the sign-in panel and the
## map opens. Right after the sign-in the map asks for the home, once; that read takes a while and times out, and the
## next one fails too. The package SEN-C-532 tested (e27ee4da, before SEN-C-721) never asked again and showed the
## no-home lines ("Choose a parcel to explore in 3D.", "Claim a home first.") until a restart. Now "Loading your home…"
## meanwhile, the reads go on by themselves and the first one answered gives the hint, the green parcel and the Travel
## Post card the home. Each read is one DYNAMIC_HOME log line. An account without a home keeps the no-home lines.
func _first_sign_in_home() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		check(false, "Net autoload is present"); return
	const RESTORE := "sensen/dynamic_farm/account_restore"
	var own_before = ProjectSettings.get_setting(OWN_FARM, false)
	var local_before = ProjectSettings.get_setting(LOCAL_SAVE, false)
	ProjectSettings.set_setting(OWN_FARM, true)
	ProjectSettings.set_setting(LOCAL_SAVE, false)
	ProjectSettings.set_setting(RESTORE, true)
	ParcelCoins.forget()
	var path := _account_file("c730_first_sign_in")
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var home := {"parcel_id": "p-3139019", "dataset_version": "sf-first", "center": [-122.4101, 37.7801], "farm_version": 1,
		"farm": {"v": 1, "house": {"x": 4, "y": 4, "width": 3, "depth": 3, "rotation": 0}, "cleared": [], "tilled": [],
			"crops": {}, "bag": {}, "welcomed_at": 0, "coins": 40}}
	var server := {"failing": 2, "has_home": true}
	var reads: Array = [] # The token each home read carried.
	var transport := func(method: String, url: String, headers: PackedStringArray, _b: String) -> ApiClient.Response:
		var p := url.trim_prefix("https://first.test/v1")
		if method == "POST" and p == "/auth/email/login":
			return ApiClient.Response.new(true, 200, {"token": "first-token", "user_id": "u-first", "player_id": "p-first", "display_name": "Ash"})
		if method == "GET" and p == "/parcels/mine":
			var bearer := ""
			for h in headers:
				if h.begins_with("authorization: Bearer "): bearer = h.trim_prefix("authorization: Bearer ")
			reads.append(bearer)
			if server.failing > 0:
				server.failing -= 1
				await create_timer(0.2).timeout # a slow link, then no answer
				return ApiClient.Response.new(false, 0, {}, "transport error: %d" % HTTPRequest.RESULT_TIMEOUT)
			return ApiClient.Response.new(true, 200, {"parcel": home.duplicate(true) if server.has_home else null,
				"server_time": int(Time.get_unix_time_from_system() * 1000.0)})
		if p.begins_with("/parcels/starter-zone"): return ApiClient.Response.new(true, 200, {"enabled": false})
		return ApiClient.Response.new(true, 404, {"code": "NOT_FOUND"})
	net.use_transport(transport, "https://first.test/v1", path)
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	# No saved account: the sign-in panel; the player signs in there.
	var entered := {"value": null}
	var entry_flow := func(): entered.value = await page.signed_in_first()
	entry_flow.call()
	await process_frame
	var panels: Array = page.find_children("*", "AccountPanel", true, false)
	check(panels.size() == 1 and page._gated and reads.is_empty(), "first launch: the sign-in panel, no home read yet")
	panels[0]._email.text = "ash@example.test"; panels[0]._password.text = "correct-horse"
	await panels[0]._on_action("sign_in")
	for i in 5: await process_frame
	check(entered.value == true and not page._gated and net.account.signed_in(), "signed in: the panel closes and the map opens")
	# What _ready does next (after the age page): the map's pieces, then _start_claims.
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	var native := Native.new()
	var claims := Claims.new(); claims.api = ClaimApi.new(net.client, "sf-first"); claims.bridge = native
	page._claims = claims; claims.changed.connect(page._render); page.add_child(claims)
	claims.retry_seconds = [0.05, 0.1]
	claims.attach(selector.generation, "")
	page._bridge = OpaqueBridge.new()
	page._start_claims()
	await process_frame
	check(reads == ["first-token"], "right after the sign-in the home is asked for, with the new sign-in's token (%s)" % [reads])
	page._render(); await process_frame
	var entry: Control = page._entry
	entry.open_card()
	var said := func() -> Array: return entry.card.find_children("*", "Label", true, false).map(func(l): return l.text) if entry.is_open() else []
	check(claims._reading_mine and page._message.text == page.LOADING_HOME and said.call().has(entry.LOADING_HOME)
		and not said.call().has(entry.NO_HOME), "while it is on its way: 'Loading your home…' on the hint and the Travel Post card (%s, %s)" % [page._message.text, said.call()])
	page._start_claims(); claims.start()
	check(reads.size() == 1, "asked again meanwhile (another start, a resume): still one read on its way")
	check(await _until(func(): return claims.mine_failures == 1), "the read times out")
	check(claims.retry_in() > 0.0 and not claims.signed_out and page._message.text == page.LOADING_HOME
		and not said.call().has(entry.NO_HOME), "the home is asked again by itself; still 'Loading your home…', never 'Claim a home first.'")
	check(await _until(func(): return claims.mine_failures == 2), "the next read by itself fails too")
	check(await _until(func(): return claims.mine_known), "the third read is answered, no restart")
	# (The home known, its save is read for the coins: the same GET, a fourth one may follow.)
	check(reads.size() >= 3 and reads.all(func(t): return t == "first-token") and claims.mine_failures == 0
		and claims.retry_in() == 0.0, "three home reads, the last answered; nothing more waiting (%s)" % [reads])
	page._render(); await process_frame
	check(native.states.get(home.parcel_id, {}).get("own") == true, "the home's parcel is drawn green")
	check(page._message.text == page.PICK_HOME, "the hint has the home (%s)" % page._message.text)
	check(entry.is_open() and entry.card.find_child("Primary", true, false) != null and said.call().has("Distance")
		and not said.call().has(entry.NO_HOME), "the open Travel Post card now shows Distance and Go (%s)" % [said.call()])
	entry.close_card()
	page._render(); await process_frame
	check(page._home.visible and not page._profile_home().is_empty(), "My home and the profile's My farm show")
	# Another account, without a home: one failed read, then the server's answer: the no-home lines, as before.
	server.has_home = false; server.failing = 1
	reads.clear()
	claims.forget(); claims.start()
	check(reads.size() == 1, "another account: its home asked for once")
	check(await _until(func(): return claims.mine_known), "… answered after one failed read")
	page._render(); await process_frame
	entry.open_card()
	check(not claims.has_home() and page._message.text == page.PICK_FIRST and said.call().has(entry.NO_HOME)
		and entry.card.find_child("Primary", true, false) == null,
		"no home: '%s' and 'Claim a home first.', as before (%s)" % [page.PICK_FIRST, said.call()])
	entry.close_card()
	page._bridge = null
	page.queue_free(); selector.queue_free()
	await process_frame
	ParcelCoins.forget()
	ProjectSettings.set_setting(OWN_FARM, own_before)
	ProjectSettings.set_setting(LOCAL_SAVE, local_before)
	ProjectSettings.set_setting(RESTORE, null)
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	net.use_transport(func(_m: String, _u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		return ApiClient.Response.new(false, 0, {}, "offline"), "https://first.test/v1", "user://test_account.json")

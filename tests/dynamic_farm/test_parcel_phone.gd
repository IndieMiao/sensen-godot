extends SceneTree
## C-107 the in-game phone on one's own parcel (design C-85 ⑦ / ⑧):
## - ParcelTasks: the guide's fourteen milestones as rows (C-175; C-190 adds 0.4.6's request, barn, sheep pen and
##   sheep), done / current / todo from the save alone, at every stage of the first visit (a growing carrot waits on
##   Harvest, as does one sown dry while the guide asks for the well and water, C-151; the sheep's first wool ends the
##   list), and feeding again after selling the first egg or wool not taking the rows back once the device saw them
##   further on;
## - the kit: UiTaskRow's finishing beat, UiTaskDropDown's rows / More… / fold, UiPhone's tabs, badge and head;
## - the phone's pages over data: tasks with groups and only the current row tappable, the inbox's rows and Claim all,
##   empty Parcels / Updates, collection cards opening their grid (silhouettes for what is not got) and ‹ back;
## - the real scene on the local save: the task button in the top bar with its new-task dot, the drop-down (three rows,
##   More… opening the phone), the phone (quick bar away, three tabs, the current task's tip on a tap, Back closes it),
##   a step finished while the drop-down is up moving the rows on, and the seen task and rows done kept after reopening;
## - SEN-C-598: the farm's phone button stands where phone_key.gd puts it elsewhere, and the two keep one record (a task
##   seen by a key away from the farm clears the farm's dots once it reads the save again).
## Run in the private preview project (README), optionally with `-- <farm.json>`.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Tasks = preload("res://modules/dynamic_farm/parcel_tasks.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
## SEN-C-598: the phone button away from the farm, on the same record.
const PhoneKey = preload("res://scenes/dynamic_farm/phone_key.gd")
const PhoneSeen = preload("res://modules/dynamic_farm/parcel_phone_seen.gd")
const NOW := 1_800_000_000_000
var checks := 0
var failures := 0
var raw: Dictionary
var dir := ""
var scene
## The phone's script is loaded once the autoloads are up (it reads P0's content through P0Inbox).
var Phone: GDScript

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0])) if not args.is_empty() else Fixture.farm()
	dir = "user://test_parcel_phone_%d" % Time.get_ticks_usec()
	Phone = load("res://scenes/dynamic_farm/parcel_phone.gd")
	_task_progress()
	await _kit()
	await _pages()
	await _scene()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("PARCEL_PHONE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _farm(changes: Dictionary) -> Dictionary:
	var f := ParcelFarm.empty_state()
	f.merge(changes, true)
	f.house = ParcelFarm.home_of(f.buildings)
	return f

const HOUSE := {"model": "cottage", "x": 2, "y": 2, "width": 3, "depth": 3, "rotation": 0, "built_at": 0, "id": 1, "type": "cottage"}
const COOP := {"model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 0, "built_at": 0, "id": 2, "type": "coop"}
const EGG := {"id": 1, "item": "egg", "amount": 1, "building": 2, "animal": 0, "spot": 0, "ready_at": 0}
const BARN := {"model": "cow_barn", "x": 30, "y": 20, "width": 11, "depth": 6, "rotation": 0, "built_at": 0, "id": 3, "type": "barn"}
const PEN := {"model": "sheep_pen", "x": 30, "y": 30, "width": 6, "depth": 6, "rotation": 0, "built_at": 0, "id": 4, "type": "sheep_pen"}
const WELL := {"model": "well", "x": 40, "y": 40, "width": 1, "depth": 1, "rotation": 0, "built_at": 0, "id": 5, "type": "well"}
const WOOL := {"id": 2, "item": "wool", "amount": 1, "building": 4, "animal": 0, "spot": 0, "ready_at": 0}

func _task_progress() -> void:
	# SEN-C-776 (final plan §9 R23–R26): no Scott's-blueprint row; the well after the cottage; the upgrade before the hens.
	_check(Tasks.TASKS.size() == 14 and Tasks.keys() == ["build", "well", "till", "sow", "harvest", "sell", "coop", "upgrade", "feed",
		"sell_egg", "request", "barn", "sheep_pen", "feed_sheep"], "fourteen tasks in the guide's order (C-175, C-190, SEN-C-776)")
	_check(Tasks.done_count({}, NOW) == 0 and Tasks.current({}, NOW) == "", "no save: nothing done, no current task")
	var sold := {"buildings": [HOUSE, WELL], "sales": 1}
	var with_coop: Dictionary = sold.merged({"buildings": [HOUSE, WELL, COOP]}, true)
	var lv2: Dictionary = with_coop.merged({"level": 2}, true)
	var cases := [
		["no house: Build", {"bag": {"seed_carrot": 3, "hoe_starter": 1, "wood": 10, "stone": 8}}, 0],
		["a house, no well: the well", {"buildings": [HOUSE], "bag": {"seed_carrot": 3, "hoe_starter": 1}}, 1],
		["a house and a well: Till", {"buildings": [HOUSE, WELL], "bag": {"seed_carrot": 3, "hoe_starter": 1}}, 2],
		["tilled soil: Sow", {"buildings": [HOUSE, WELL], "tilled": ["7,7"], "bag": {"seed_carrot": 3}}, 3],
		["a carrot growing: Harvest waits", {"buildings": [HOUSE, WELL], "tilled": ["7,7"], "crops": {"7,7": {"crop": "crop_carrot", "planted_at": NOW, "ripe_at": NOW + 60000}}}, 4],
		["a ripe carrot: Harvest", {"buildings": [HOUSE, WELL], "tilled": ["7,7"], "crops": {"7,7": {"crop": "crop_carrot", "planted_at": NOW - 90000, "ripe_at": NOW - 30000}}}, 4],
		["a carrot in the bag: Sell", {"buildings": [HOUSE, WELL], "bag": {"crop_carrot": 1}}, 5],
		["sold: the coop", sold.merged({"coins": 12}, true), 6],
		["a coop at Lv1: upgrade", with_coop, 7],
		["upgraded: feed a hen", lv2.merged({"bag": {"seed_carrot": 1}}, true), 8],
		["a hen fed: sell an egg", lv2.merged({"drop_seq": 1, "drops": [EGG]}, true), 9],
		["an egg in the bag: sell it", lv2.merged({"drop_seq": 1, "bag": {"egg": 1}}, true), 9],
		["the egg sold: deliver a request", lv2.merged({"drop_seq": 1}, true), 10],
		["a request delivered: the barn", lv2.merged({"drop_seq": 1, "requests_done": 1}, true), 11],
		["the barn's blueprint taken: still the barn", lv2.merged({"drop_seq": 1, "level": 3, "requests_done": 1,
			"blueprints_claimed": {"barn": NOW}}, true), 11],
		["a barn: the sheep pen", lv2.merged({"drop_seq": 1, "requests_done": 1, "buildings": [HOUSE, WELL, COOP, BARN]}, true), 12],
		["a sheep pen: feed the sheep", lv2.merged({"drop_seq": 1, "level": 5, "requests_done": 15,
			"buildings": [HOUSE, WELL, COOP, BARN, PEN]}, true), 13],
		["the sheep fed: all done", lv2.merged({"drop_seq": 2, "level": 5, "requests_done": 15,
			"buildings": [HOUSE, WELL, COOP, BARN, PEN], "drops": [WOOL]}, true), 14],
	]
	for c: Array in cases:
		var f := _farm(c[1])
		_check(Tasks.done_count(f, NOW) == c[2], "%s (%d done, got %d)" % [c[0], c[2], Tasks.done_count(f, NOW)])
		var rows := Tasks.rows(f, NOW)
		var states := rows.map(func(r: Dictionary): return r.state)
		var want := []
		for i in rows.size(): want.append("done" if i < c[2] else "current" if i == c[2] else "todo")
		_check(states == want, c[0] + ": row states follow the count")
	_check(Tasks.current(_farm(cases[17][1]), NOW) == "", "all done: no current task")
	# Wool sold leaves nothing in the save: the device that saw every row done keeps them done.
	var wool_sold := _farm(cases[16][1])
	_check(Tasks.done_count(wool_sold, NOW, 14) == 14 and Tasks.current(wool_sold, NOW, 14) == "", "the wool sold after all rows: still all done")
	_check(Tasks.done_count(wool_sold, NOW, 13) == 13, "the sheep not yet fed on this device: Feed the sheep")
	# Feeding again after selling the first egg: the guide asks about the new egg, the rows do not go back.
	var again := _farm(lv2.merged({"drop_seq": 2, "drops": [EGG]}, true))
	_check(Tasks.done_count(again, NOW) == 9, "fed again, nothing seen further on this device: Sell an egg")
	_check(Tasks.done_count(again, NOW, 10) == 10 and Tasks.current(again, NOW, 10) == "request"
		and Tasks.rows(again, NOW, 10)[9].state == "done", "fed again after the egg row: still the request")
	_check(Tasks.done_count(again, NOW, 9) == 9, "the first egg is still to sell")
	_check(Tasks.done_count(_farm(cases[9][1]), NOW, 10) == 8, "only Sell an egg keeps what the device saw")
	# Past Lv2 an egg on the ground is no longer the first egg's row.
	_check(Tasks.done_count(_farm(lv2.merged({"level": 3, "drop_seq": 3, "drops": [EGG]}, true)), NOW) == 10,
		"Lv3 with an egg on the ground: on to the request")
	_check(Tasks.rows({}, NOW)[0].state == "current" and Tasks.rows({}, NOW)[0].group == "GET STARTED" and Tasks.rows({}, NOW)[1].group == "GET STARTED"
		and Tasks.rows({}, NOW)[5].group == "TOWN" and Tasks.rows({}, NOW)[6].group == "YOUR FARM"
		and Tasks.rows({}, NOW)[10].group == "REQUESTS & ANIMALS" and Tasks.rows({}, NOW)[13].group == "REQUESTS & ANIMALS",
		"groups: GET STARTED, TOWN, YOUR FARM, then REQUESTS & ANIMALS")
	_check(Tasks.title("sell") == "Sell to Jasmine" and Tasks.title("well") == "Build the Well" and Tasks.title("blueprint") == "", "design copy")
	_check(Tasks.title("coop") == "Build the Coop" and Tasks.title("upgrade") == "Upgrade your farm", "C-175 rows")
	_check(Tasks.title("request") == "Deliver a request" and Tasks.title("barn") == "Build the Barn"
		and Tasks.title("sheep_pen") == "Build the Sheep Pen" and Tasks.title("feed_sheep") == "Feed the sheep", "C-190 rows")
	# SEN-C-776 (R25): the well right after the cottage, from the welcome gift's Timber and Stone; a carrot sown dry waits on
	# Harvest, as one growing does.
	var rules := ParcelFarm.rules()
	var state: Dictionary = ParcelFarm.grant(rules, ParcelFarm.welcome(rules, ParcelFarm.empty_state(), NOW), NOW).state
	var steps := [[{"type": "place_house", "x": 4, "y": 4, "rotation": 0}, 1],
		[{"type": "place_building", "building": "well", "x": 30, "y": 30, "rotation": 0}, 2],
		[{"type": "clear_obstacle", "cell": "9,10"}, 2],
		[{"type": "till", "cell": "10,10"}, 3],
		[{"type": "sow", "cell": "10,10", "crop": "crop_carrot"}, 4],
		[{"type": "draw_water", "building": 2}, 4],
		[{"type": "water", "cell": "10,10"}, 4]]
	for pair: Array in steps:
		var result := ParcelFarm.apply(rules, state, [pair[0]], NOW)
		_check(result.ok, "watering walk: %s applies" % pair[0].type)
		if not result.ok: return
		state = result.state
		_check(Tasks.done_count(state, NOW) == pair[1] and Tasks.current(state, NOW) == Tasks.TASKS[pair[1]].key,
			"watering walk: after %s, %d done (got %d)" % [pair[0].type, pair[1], Tasks.done_count(state, NOW)])
	# A farm past the first carrot with a dry one: the rows stay where the save says, the device's count kept.
	var veteran := _farm(with_coop.merged({"buildings": [HOUSE, COOP], "sales": 2, "bag": {"wood": 1}, "gathered": {"x": NOW, "y": NOW},
		"tilled": ["7,7"], "crops": {"7,7": {"crop": "crop_carrot", "planted_at": NOW, "ripe_at": ParcelFarm.NEVER, "watered_at": null}}}, true))
	_check(preload("res://modules/dynamic_farm/parcel_guide.gd").step(veteran, NOW) == "well"
		and Tasks.done_count(veteran, NOW, 9) == 7 and Tasks.done_count(veteran, NOW) == 7,
		"a dry carrot on a veteran farm asks for the well; the rows do not move")

func _host(c: Control) -> Control:
	var holder := Control.new()
	holder.theme = UiKit.theme()
	holder.size = Vector2(360, 800)
	root.add_child(holder)
	holder.add_child(c)
	return holder

func _kit() -> void:
	# UiTaskRow: the finishing beat ends done, struck through and grey.
	var row := UiTaskRow.new("Sow Carrot Seeds", UiTaskRow.State.CURRENT)
	var holder := _host(row)
	row.size = Vector2(200, 28)
	await process_frame
	_check(row.strike_progress() == 0.0 and row.label().get_theme_color(&"font_color") == UiTokens.COLOR_PHONE_TEXT, "current row: no strike, phone text")
	row.complete()
	_check(row.state == UiTaskRow.State.DONE, "complete() marks it done")
	await create_timer(0.5).timeout
	_check(row.strike_progress() == 1.0 and row.label().get_theme_color(&"font_color") == UiTokens.COLOR_PHONE_TEXT_MUTED,
		"after the beat: struck through and grey")
	holder.queue_free()
	# UiTaskDropDown: at most three rows in all — More… takes the third row's place (C-185 F-12, C-T2) — no touches taken
	# by the rows, folds on its own.
	var drop := UiTaskDropDown.new()
	holder = _host(drop)
	var more := [0]
	drop.more_pressed.connect(func(): more[0] += 1)
	var folded := [0]
	drop.folded.connect(func(): folded[0] += 1)
	drop.open([{"title": "Build Cottage", "state": UiTaskRow.State.DONE}, {"title": "Till your whole yard", "state": UiTaskRow.State.CURRENT},
		{"title": "Sow Carrot Seeds", "state": UiTaskRow.State.TODO}, {"title": "Harvest a carrot", "state": UiTaskRow.State.TODO}], true)
	await process_frame
	_check(drop.rows.size() == 2 and drop.more != null and drop.more.title == "More…" and drop.get_child_count() == 3,
		"two rows round the current one, then More… as the third")
	_check(drop.rows.all(func(r: UiTaskRow): return r.mouse_filter == Control.MOUSE_FILTER_IGNORE) and drop.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"rows let touches through to the scene")
	_check(drop.rows[0].look == UiTaskRow.Look.GLASS and drop.rows[0].pill().get_theme_stylebox(&"panel").bg_color == UiTokens.COLOR_GLASS_FILL_STRONG,
		"glass rows")
	_check(drop.rows[0].size.x < drop.rows[1].size.x, "a glass pill hugs its text")
	drop.more.pressed.emit()
	await create_timer(0.3).timeout
	_check(more[0] == 1 and not drop.showing and not drop.visible and folded[0] == 1, "More… asks for the phone and folds")
	drop.open([{"title": "Build Cottage", "state": UiTaskRow.State.CURRENT}], false)
	_check(drop.more == null, "no More… with nothing more")
	await create_timer(UiTaskDropDown.STAY_S + 0.5).timeout
	_check(not drop.showing and folded[0] == 2, "folds itself after 4 s")
	holder.queue_free()
	# UiPhone: tabs, the selected one, a badge, the head.
	var phone := UiPhone.new([{"title": "Tasks", "icon": UiArt.color("tab_tasks")}, {"title": "Inbox", "icon": UiArt.color("tab_inbox")}])
	holder = _host(phone)
	await process_frame
	_check(phone.frame.size == Vector2(UiTokens.SIZE_PHONE_W, UiTokens.SIZE_PHONE_H), "224 × 436 phone")
	_check(phone.tab_count() == 2 and phone.selected == 0, "tabs, the first selected")
	# C-M4: only the unselected tab is greyed, from the incoming COLOR (texture × modulate); sampling TEXTURE again
	# and multiplying kept the icon in colour on the device.
	var grey := UiPhone.grey_material().shader.code
	_check(phone.tab(0).icon_rect().material == null and phone.tab(1).icon_rect().material == UiPhone.grey_material(),
		"the unselected tab's icon greyed, the selected one in colour")
	_check(grey.contains("dot(COLOR.rgb") and not grey.contains("texture(TEXTURE"), "grey from the incoming COLOR alone")
	phone.set_badge(1, 3)
	_check(phone.badge(1) == 3, "a red count on a tab")
	phone.set_head("Fish", true, "9/20")
	_check(phone.head_title() == "Fish" and phone.back_button().visible, "a sub-page's head with ‹")
	phone.place(Vector2(346, 300), 8)
	_check(phone.frame.position.y == 8.0 and phone.frame.position.x == 346 - UiTokens.SIZE_PHONE_W, "kept inside the top on a short screen")
	var asked := [0]
	phone.close_requested.connect(func(): asked[0] += 1)
	phone.close_button().pressed.emit()
	_check(asked[0] == 1, "✕ asks to close")
	var gone := [false]
	phone.closed.connect(func(): gone[0] = true)
	phone.close()
	await create_timer(0.4).timeout
	_check(gone[0] and not is_instance_valid(phone), "close() plays out and frees it")
	holder.queue_free()

func _texts(n: Node) -> Array:
	var out := []
	if n is Label: out.append((n as Label).text)
	if n is Button and not (n as Button).text.is_empty(): out.append((n as Button).text)
	for c in n.get_children(): out.append_array(_texts(c))
	return out

func _find(n: Node, name: String) -> Node:
	return n.find_child(name, true, false)

func _pages() -> void:
	var phone = Phone.new()
	var holder := _host(phone)
	phone.place(Vector2(346, 700))
	var bag := _farm({"buildings": [HOUSE, WELL], "tilled": ["7,7"], "bag": {"seed_carrot": 3}})
	phone.refresh(Tasks.rows(bag, NOW))
	phone.show_tab(Phone.TASKS_TAB)
	await process_frame
	var texts := _texts(phone.page)
	_check("GET STARTED" in texts and "TOWN" in texts and "Sow Carrot Seeds" in texts, "task page: groups and rows")
	var sow: UiTaskRow = _find(phone.page, "Task_sow")
	var till: UiTaskRow = _find(phone.page, "Task_till")
	var harvest: UiTaskRow = _find(phone.page, "Task_harvest")
	_check(sow.state == UiTaskRow.State.CURRENT and till.state == UiTaskRow.State.DONE and harvest.state == UiTaskRow.State.TODO,
		"done, current and todo rows")
	_check(sow.tappable and not till.tappable and not harvest.tappable, "only the current row is tappable")
	var pressed := [""]
	phone.task_pressed.connect(func(k: String): pressed[0] = k)
	sow.pressed.emit()
	_check(pressed[0] == "sow", "tapping the current row names its step")
	_check(phone.page is TouchScrollContainer, "the list scrolls (TouchScrollContainer)")
	# Inbox: the dynamic farm has none.
	phone.show_tab(Phone.INBOX_TAB, 1)
	await process_frame
	_check(phone.selected == Phone.INBOX_TAB and phone.head_title() == "Inbox", "Inbox tab")
	_check("No parcels" in _texts(phone.page), "no inbox: No parcels")
	(_find(phone.page, "Part1") as Button).pressed.emit()
	await process_frame
	_check("No updates" in _texts(phone.page), "Updates: No updates")
	(_find(phone.page, "Part0") as Button).pressed.emit()
	await process_frame
	# Inbox with P0's rows (a P0-style view).
	var view := {"inbox": {"parcels": [{"key": "p1", "id": "crop_carrot", "qty": 5, "source": "Order reward", "left": 86400000, "can_claim": true}],
		"updates": [{"key": "u1", "id": "crop_carrot", "qty": 2, "status": "expired", "coins": 18, "at": NOW, "read": false}]},
		"bag": {"capacity": 25, "free": 6}}
	phone.refresh(Tasks.rows(bag, NOW), view)
	await process_frame
	texts = _texts(phone.page)
	_check(phone.badge(Phone.INBOX_TAB) == 2, "the Inbox tab counts parcels and unread updates")
	_check("Parcels · 1" in texts and "Bag 19/25 · 6 slots free" in texts and "Claim" in texts and "Claim all · 1 slot" in texts,
		"parcels: count, capacity, Claim and Claim all")
	_check(_find(phone.page, "Unread") != null, "unread Updates: a dot on the switch")
	var claimed := [{}]
	phone.claim_requested.connect(func(cmd: Dictionary): claimed[0] = cmd)
	(_find(phone.page, "Claim") as UiCommandButton).activated.emit()
	_check(claimed[0].get("type") == "claim_parcel" and claimed[0].get("key") == "p1", "Claim asks to claim that parcel")
	# Collection: none in the dynamic farm; with data, cards then a grid.
	phone.refresh(Tasks.rows(bag, NOW))
	phone.show_tab(Phone.COLLECTION_TAB, 1)
	await process_frame
	_check(_texts(phone.page) == ["Nothing collected yet"], "no collection data: Nothing collected yet")
	var fish := {"id": "fish", "name": "Fish", "icon": UiArt.item("fish_koi"), "got": 1, "total": 4,
		"items": [{"icon": UiArt.item("fish_koi"), "got": true}, {"icon": UiArt.item("fish_perch"), "got": false},
			{"icon": UiArt.item("fish_crucian"), "got": false}, {"icon": UiArt.item("fish_sturgeon"), "got": false}]}
	phone.refresh(Tasks.rows(bag, NOW), {}, [fish, {"id": "pages", "name": "Pages", "total": 0}])
	await process_frame
	texts = _texts(phone.page)
	_check("Fish" in texts and "1/4" in texts and not "Pages" in texts, "a card per category with data; empty ones hidden")
	(_find(phone.page, "Card_fish") as Button).pressed.emit()
	await process_frame
	_check(phone.head_title() == "Fish" and phone.back_button().visible, "a card opens its grid with ‹")
	var grid := _find(phone.page, "Grid") as GridContainer
	_check(grid != null and grid.get_child_count() == 4 and grid.columns == 4, "4-column grid")
	var shades := grid.get_children().map(func(c: Node): return (c.get_child(0) as Control).modulate)
	_check(shades[0] == Color.WHITE and shades[1] == Phone.SILHOUETTE, "got in colour, the rest as silhouettes")
	phone.back_button().pressed.emit()
	await process_frame
	_check(phone.head_title() == "Collection" and not phone.back_button().visible, "‹ back to the cards")
	phone.tab(Phone.TASKS_TAB).pressed.emit()
	await create_timer(0.3).timeout
	_check(phone.selected == Phone.TASKS_TAB and phone.body.get_child_count() == 1, "switching tabs leaves one page")
	holder.queue_free()

func _store() -> RefCounted:
	return LocalStore.new(raw.block_id, dir)

func _open() -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": _store()}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): push_error(message))
	root.add_child(scene)
	var farming: Node = scene.get_node("ParcelFarming")
	farming.phone_seen_path = dir.path_join("phone.json")
	var deadline := Time.get_ticks_msec() + 30000
	while not (state.ready and farming.loaded()) and Time.get_ticks_msec() < deadline: await process_frame
	_check(state.ready, "own parcel opens")
	for _i in 3: await process_frame
	return farming

func _close() -> void:
	scene.queue_free()
	await process_frame
	await process_frame

func _scene() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var farming := await _open()
	_check(not farming.farm.is_empty(), "the save is read")
	var button: UiTaskButton = farming.task_button
	_check(button.get_parent() == scene._header and button.get_index() > farming.energy_chip.get_index() \
		and button.get_index() == scene._coins_capsule.get_index() - 1, "the task button sits in the top bar before the coins (C-186)")
	var disc := button.get_theme_stylebox(&"normal") as StyleBoxFlat
	_check(not button.flat and disc != null and disc.bg_color == UiTokens.COLOR_HUD_CLAY_FACE,
		"the task button draws the cream clay disc like Back (C-185 §3.1 B; a flat Button would draw none, V-653)")
	_check(button.visible and farming.phone_button.visible, "task and phone buttons show once the save is read")
	_check(Tasks.current(farming.farm, farming.server_now()) == "build", "first visit: Build Cottage is current")
	_check(button.badge and farming.phone_button.badge, "a task not seen yet marks both buttons")
	var bar_rect: Rect2 = farming._bar.get_global_rect()
	var phone_rect: Rect2 = farming.phone_button.get_global_rect()
	var key_rect: Rect2 = farming._keys.get_global_rect()
	_check(phone_rect.end.y <= key_rect.position.y and phone_rect.end.x <= farming._ui.size.x and phone_rect.end.y < bar_rect.position.y,
		"the phone button sits at the right above the action key")
	# SEN-C-598: where the phone button stands everywhere else (phone_key.gd) is this one's place: 8 in, 258 up (safe 0).
	var ui_size: Vector2 = farming._ui.size
	_check(phone_rect.is_equal_approx(Rect2(ui_size.x - PhoneKey.COLUMN_W, ui_size.y - PhoneKey.FARM_BOTTOM - UiTokens.SIZE_TOUCH_MIN,
		UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)), "PhoneKey.FARM_BOTTOM is the farm's own height (%s)" % [phone_rect])
	# The drop-down.
	button.pressed.emit()
	await process_frame
	var drop: UiTaskDropDown = farming.drop_down
	_check(drop.showing and drop.rows.size() == 2 and drop.more != null, "the task button drops two rows and More… (three in all)")
	_check(drop.rows[0].title == "Build Cottage" and drop.rows[0].state == UiTaskRow.State.CURRENT, "the current task leads on a first visit")
	_check(not button.badge and not farming.phone_button.badge, "seeing the task clears both dots")
	_check(not farming._tip.visible, "the tip card steps aside for the drop-down")
	_check(absf(drop.get_global_rect().position.y - (scene.top_bar_bottom() + farming.DROP_DOWN_GAP)) < 1.0,
		"the rows sit 10 under the top bar's second row")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(farming.phone_seen_path))
	_check(saved is Dictionary and saved.get(raw.block_id) is Dictionary and saved[raw.block_id].get("seen") == "build",
		"the seen task is kept on the device")
	# A step finished while the drop-down is up: the row's beat, then the rows move on.
	var next: Dictionary = farming.farm.duplicate(true)
	var at := _free_block(preload("res://modules/dynamic_farm/farm_data.gd").decode(raw))
	var house := HOUSE.duplicate()
	house.x = at.x
	house.y = at.y
	next.buildings = [house]
	next.bag.erase("blueprint_cottage")
	farming._adopt({"ok": true, "farm": next, "farm_version": farming.farm_version + 1})
	await process_frame
	_check(drop.rows[0].state == UiTaskRow.State.DONE, "the finished row turns done in place")
	_check(button.badge == false, "a step finished in view counts as seen")
	saved = JSON.parse_string(FileAccess.get_file_as_string(farming.phone_seen_path))
	_check(int(saved[raw.block_id].get("reached", 0)) == 1, "the rows counted done are kept on the device")
	await create_timer(UiTaskDropDown.DONE_STAY_S + 0.6).timeout
	# SEN-C-776 (R25): the well comes right after the cottage.
	_check(drop.showing and drop.rows[1].title == "Build the Well" and drop.rows[1].state == UiTaskRow.State.CURRENT,
		"a second later the rows show the Well as current")
	# More… opens the phone on Tasks.
	drop.more.pressed.emit()
	await create_timer(0.4).timeout
	var phone = farming.phone
	_check(phone != null and phone.selected == Phone.TASKS_TAB and phone.head_title() == "Tasks", "More… opens the phone on Tasks")
	_check(not farming._bar.visible, "the quick bar slides away under the phone")
	_check(not farming._tip.visible, "no tip card over the phone")
	var frame: Rect2 = phone.frame.get_global_rect()
	_check(absf(frame.end.x - (farming._ui.size.x - farming.PHONE_RIGHT)) < 1.0, "the phone sits 14 in from the right")
	_check(frame.position.y >= UiTokens.SIZE_SCREEN_SAFE_INSET - 0.5, "the phone stays on screen")
	_check(phone.tab_count() == 3 and phone.tab(1).get("count") == 0, "three tabs; no inbox count in the dynamic farm")
	var well: UiTaskRow = phone.page.find_child("Task_well", true, false)
	_check(well != null and well.state == UiTaskRow.State.CURRENT and well.tappable, "the phone's current row is the Well")
	phone.tab_selected.emit(Phone.INBOX_TAB)
	await create_timer(0.3).timeout
	_check("No parcels" in _texts(phone.page), "Inbox: No parcels")
	phone.tab_selected.emit(Phone.COLLECTION_TAB)
	await create_timer(0.3).timeout
	_check(_texts(phone.page) == ["Nothing collected yet"], "Collection: Nothing collected yet")
	# Back closes the phone first.
	_check(scene.close_modal() and farming.phone == null, "Back closes the phone")
	await create_timer(0.5).timeout
	_check(farming._bar.visible, "the quick bar comes back")
	# The current row in the phone: the phone closes and the step's tip shows again.
	farming._tip_closed = farming.tip_step
	farming._refresh_tip()
	_check(not farming._tip.visible, "the tip was closed by a tap")
	farming.open_phone()
	await create_timer(0.4).timeout
	(farming.phone.page.find_child("Task_well", true, false) as UiTaskRow).pressed.emit()
	await process_frame
	_check(farming.phone == null and farming._tip.visible and farming._tip.tip == preload("res://modules/dynamic_farm/parcel_guide.gd").text("well"),
		"tapping the current task closes the phone and shows its tip")
	# The profile (C-108) over an open phone: the phone goes; Back closes the profile.
	farming.open_phone()
	await process_frame
	# SEN-C-880: the parcel's profile takes its script as the map's warm-up keeps it; loaded here first, this build's later
	# starts are not first ones (no loading layer for it on the map).
	var Warm: GDScript = load("res://scenes/dynamic_farm/profile_warmup.gd")
	var warm_was := [Warm.made_file, Warm.kept]
	Warm.made_file = "user://test_parcel_phone_warm_%d.cfg" % OS.get_process_id()
	Warm.kept = null
	var first: bool = Warm.first_start()
	_check(scene.open_profile() != null and farming.phone == null and not drop.showing, "the profile closes the phone")
	_check(first and Warm.kept != null and not Warm.first_start(), "its script kept, this build's later starts not first ones")
	DirAccess.remove_absolute(Warm.made_file)
	Warm.made_file = warm_was[0]
	if warm_was[1] != null: Warm.kept = warm_was[1]
	_check(scene.close_modal() and farming.phone == null, "Back closes the profile, not a phone")
	await create_timer(0.6).timeout
	_check(not scene.profile_open(), "the profile is gone")
	# House placement holds the screen: the buttons and phone go.
	farming.held = true
	_check(not button.visible and not farming.phone_button.visible and not drop.showing, "placement hides the task and phone buttons")
	farming.held = false
	await _close()
	# Reopen on a save with the cottage built: the Well was seen in the drop-down, so no dot.
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 1, "farm": next}))
	file.close()
	farming = await _open()
	_check(farming._seen() == "well" and farming._reached() == 1, "reopening reads the seen task and the rows done")
	_check(Tasks.current(farming.farm, farming.server_now()) == "well" and not farming.task_button.badge,
		"the cottage stands, the Well already seen: no dot")
	# Rows kept from before the parcel was reset do not hold a later Sell an egg done.
	farming.tasks_reached = 7
	farming._refresh_tasks()
	_check(farming._reached() == 1 and int(JSON.parse_string(FileAccess.get_file_as_string(farming.phone_seen_path))[raw.block_id].reached) == 1,
		"a lower count from the save replaces the rows kept on the device")
	# SEN-C-598: the phone button away from the farm keeps the same record: it shows no dot for the task seen here, and a
	# task it marks seen (the cottage over the farm) clears the farm's dot once the farm reads the save again on return.
	var key: Control = PhoneKey.new()
	key.seen_path = farming.phone_seen_path
	root.add_child(key)
	key.show_save(raw.block_id, farming.farm, farming.server_now())
	_check(key.button.visible and not key.button.badge and key.seen_task == "well" and key.tasks_reached == 1,
		"a key elsewhere reads the farm's record: the Well seen, no dot")
	PhoneSeen.write(farming.phone_seen_path, raw.block_id, "", 1)
	farming.reload()
	await _until(func() -> bool: return farming.task_button.badge, 5.0)
	_check(farming.phone_button.badge and farming.task_button.badge, "back from the cottage the farm reads the record again (not seen: dots)")
	key.show_save(raw.block_id, farming.farm, farming.server_now())
	_check(key.button.badge, "the key shows the same dot")
	key.open_phone()
	await create_timer(0.3).timeout
	_check(key.phone_open() and not key.button.badge, "opening its phone sees the task")
	key.close_phone()
	farming.reload()
	await _until(func() -> bool: return not farming.task_button.badge, 5.0)
	_check(not farming.phone_button.badge and not farming.task_button.badge, "seen there, the farm's dots go too")
	key.queue_free()
	await _close()

## Waits until `done` holds, at most `seconds`.
func _until(done: Callable, seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < deadline: await process_frame

## A 3×3 core block away from the path and the arrival, for the stand-in house (as test_parcel_farming_scene).
func _free_block(data: Dictionary) -> Vector2i:
	var path := preload("res://modules/dynamic_farm/parcel_space.gd").protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 3:
			for dx in 3:
				var c := at + Vector2i(dx, dy)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6: return at
	return Vector2i(-1, -1)

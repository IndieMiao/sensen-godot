extends SceneTree
## SEN-C-704 review captures: the HAND-IN row (SEN-C-701 design v2, owner SEN-Q-1125) on Scott's Upgrade Farm, Kitchen
## Upgrades and Animals, on the bag's Blueprints page and on the Request Board, drawn by the product code against a local
## stand-in of the server's save (a scratch store; nothing goes to a server):
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c704_shots.gd -- <out_dir>
## Scott's sheets open from his greeting (parcel_town.gd); the Blueprints page opens in the farm scene's bag
## (dynamic_farm.tscn on the repository's fixture farm) and, for the gates the fixture cannot stand (a type at its level's
## limit, the cottage's indoors page), as the same BlueprintBook page on its own over a plain panel.
## Each frame prints, in logical px: `CARD <frame> <card> <w>x<h> key=<text> grey=<bool> key_rect=<rect> lines_w=<w>`,
## `GRID <frame> <card> <width> <columns> <column width>` and `TILE <frame> <card> <name> <w> <stacked> <x> <y>`.

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Book = preload("res://scenes/dynamic_farm/blueprint_book.gd")
const Thumbs = preload("res://scenes/dynamic_farm/blueprint_thumbs.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const T0 := 1795406400000
const H := 3600000
const PARCEL := "p-3512001"

var out := ""
var dir := "user://c704_shots_%d" % OS.get_process_id()
var Town: GDScript

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c704_shots"
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

## A farm with the cottage, at `level`, with `bag`, `coins`, the kitchen upgrades `built` and the livestock `buildings`.
static func farm(level: int, bag: Dictionary, coins: int, built := [], buildings := [], house := true) -> Dictionary:
	var s := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"blueprint_cottage": 1},
		"welcomed_at": T0 - 86400000, "coins": 0, "sales": 3, "blueprints_claimed": {"coop": T0 - H}})
	if house: s = ParcelFarm.apply(ParcelFarm.rules(), s, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	s.level = level
	s.bag = bag
	s.coins = coins
	s.buildings = (s.get("buildings", []) as Array).filter(func(b): return str(b.type) == "cottage") + buildings
	var ups := {}
	for u in built: ups[u] = T0 - H
	if s.get("kitchen") is Dictionary: s.kitchen.upgrades = ups
	else: s["kitchen"] = {"upgrades": ups}
	return s

static func coop(animals: Array) -> Dictionary:
	return {"id": 11, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 1,
		"built_at": T0 - 60000, "animals": animals}

static func barn(animals: Array) -> Dictionary:
	return {"id": 12, "type": "barn", "model": "cow_barn", "x": 30, "y": 20, "width": 11, "depth": 6, "rotation": 0,
		"built_at": T0 - 60000, "animals": animals, "cutouts": [[0, 0, 2, 2]]}

func _run() -> void:
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	var six := ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown"]
	# Upgrade Farm: Lv3 → Lv4 (14 Timber, 12 Stone, 600 coins).
	await _scott("c704_upgrade_short", farm(3, {"wood": 6, "stone": 12}, 640), "upgrade")
	await _scott("c704_upgrade_ready", farm(3, {"wood": 14, "stone": 12}, 640), "upgrade")
	# Kitchen Upgrades: gates (level, cottage), short, ready, the widest coins (640/3000).
	await _scott("c704_kitchen_level", farm(3, {"wood": 14, "stone": 6}, 640, ["spice_rack"]), "kitchen")
	await _scott("c704_kitchen_short", farm(5, {"wood": 14, "stone": 6}, 640, ["spice_rack"]), "kitchen")
	await _scott("c704_kitchen_ready", farm(5, {"wood": 40, "stone": 30}, 3200, ["spice_rack"]), "kitchen")
	await _scott("c704_kitchen_cottage", farm(5, {"wood": 14, "stone": 6}, 640, [], [], false), "kitchen")
	# Animals: a hen ready, a cow short of corn, no sheep pen; a full coop and a cow short of coins.
	await _scott("c704_animals_mix", farm(3, {"crop_carrot": 12, "crop_corn": 4}, 640, [], [coop(["hen_white"]), barn(["cow"])]), "animals")
	await _scott("c704_animals_full", farm(3, {"crop_carrot": 12, "crop_corn": 12}, 120, [], [coop(six), barn(["cow"])]), "animals")
	# The Request Board (C-696's rows, now the kit's HAND-IN row): a five-kind combo on the list and its sheet.
	await _board("c704_board_list", "")
	await _board("c704_board_sheet", "7")
	# The bag's Blueprints page in the farm scene, then the gates on the page alone.
	await _farm_book("c704_blueprints_bag")
	await _book_alone("c704_blueprints_gates", false)
	await _book_alone("c704_blueprints_indoors", true)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	quit()

func _store(state: Dictionary) -> RefCounted:
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0 + H
	store._save(state, 4)
	return store

func _backdrop() -> Array:
	var bg := ColorRect.new()
	bg.color = Color("#86a07a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	return [bg, host]

func _scott(name: String, state: Dictionary, sheet: String) -> void:
	var store := _store(state)
	var parts := _backdrop()
	var town: Control = Town.open(parts[1], Town.CARPENTER, store, PARCEL, dir.path_join("met.json"))
	for i in 300:
		if not town.busy: break
		await process_frame
	await _frames(10)
	match sheet:
		"upgrade": town.open_upgrade()
		"kitchen": town.open_kitchen()
		"animals": town.open_animals()
	await create_timer(0.6).timeout
	await _frames(10)
	var drawer: Control = town.stack.drawer()
	if sheet == "upgrade":
		var up: Control = drawer
		print("CARD %s page %dx%d key=%s grey=%s key_rect=%s lines_w=0" % [name, int(up.size.x), int(up.size.y), up.button.text,
			up.button.is_unavailable(), _r(up.button)])
		_grids(name, "page", up)
	else:
		for id in drawer.cards:
			var card: Control = drawer.cards[id]
			var key: Control = drawer.keys.get(id, card.find_child("Built", true, false))
			var lines: Control = card.find_child("Lines", true, false)
			var grey := key is UiCommandButton and (key as UiCommandButton).is_unavailable()
			var text: String = key.text if key != null else ""
			print("CARD %s %s %dx%d key=%s grey=%s key_rect=%s lines_w=%d" % [name, id, int(card.size.x), int(card.size.y), text, grey,
				_r(key) if key != null else "-", int(lines.size.x) if lines != null else 0])
			_grids(name, str(id), card)
	await _shot(name)
	town.close()
	(parts[1] as Node).queue_free()
	(parts[0] as Node).queue_free()
	await _frames(4)
	for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))

func _r(c: Control) -> String:
	var g := c.get_global_rect()
	return "%d,%d %dx%d" % [int(g.position.x), int(g.position.y), int(g.size.x), int(g.size.y)]

func _grids(frame: String, card: String, under: Node) -> void:
	for g: UiNeedGrid in under.find_children("*", "UiNeedGrid", true, false):
		print("GRID %s %s %.1f %d %.1f" % [frame, card, g.size.x, g.column_count(), g.column_width()])
		for t: UiNeedTile in g.tiles():
			print("TILE %s %s %s %.1f %s %.1f %.1f" % [frame, card, t.item_name, t.size.x, t.stacked(), t.position.x, t.position.y])

## The Request Board with a five-kind combo order (tracked, three kinds short) and a plain one; `sheet`: open it.
func _board(name: String, sheet: String) -> void:
	var s := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": T0})
	s.level = 4
	s.coins = 1240
	s.bag = {"crop_carrot": 6, "wood": 8, "stone": 2, "egg": 1, "dish_herbal_tea": 1}
	s.buildings = [{"id": 2, "type": "coop", "model": "chicken_yard", "x": 10, "y": 10, "width": 7, "depth": 5, "rotation": 0,
		"built_at": T0, "animals": ["hen_white"]}]
	var parts := [{"template": "fresh_greens", "item": "crop_carrot", "qty": 6}, {"template": "timber_run", "item": "wood", "qty": 8},
		{"template": "stone_order", "item": "stone", "qty": 8}, {"template": "egg_basket", "item": "egg", "qty": 4},
		{"template": "home_cooking", "item": "@dish_tier_1", "qty": 3}]
	var combo := {"id": 7, "template": "combo_order", "item": "@combo", "qty": 29, "bonus": 40, "drawn_at": T0, "status": "accepted", "parts": parts}
	var milk := {"id": 3, "template": "fresh_milk", "item": "milk", "qty": 3, "bonus": 20, "drawn_at": T0, "status": "open"}
	s.board = {"slots": [{"req": combo, "refill_at": T0}, {"req": milk, "refill_at": T0}], "seq": 9, "day": null, "done_today": 0, "bonus_today": 0}
	var store := _store(s)
	var bp := _backdrop()
	var town: Control = Town.open(bp[1], Town.BOARD, store, PARCEL, dir.path_join("met.json"))
	for i in 300:
		if not town.busy: break
		await process_frame
	await _frames(20)
	var board = town.board
	board.now_ms = func() -> int: return T0 + H
	if sheet != "":
		board.open_request(int(sheet))
		await _frames(10)
	for id in board.cards:
		var c: UiBoardCard = board.cards[id]
		if not is_instance_valid(c) or not c.is_visible_in_tree(): continue
		print("CARD %s %s %dx%d key=%s grey=%s key_rect=%s lines_w=0" % [name, id, int(c.get_parent().size.x), int(c.get_parent().size.y),
			c.command_button().text, c.command_button().is_unavailable(), _r(c.command_button())])
	_grids(name, "board", board)
	await _shot(name)
	town.close()
	(bp[1] as Node).queue_free()
	(bp[0] as Node).queue_free()
	await _frames(4)
	for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))

## The farm scene on the fixture farm, the bag on its Blueprints page: a barn and a sheep pen short of Timber, a well
## that can be placed.
func _farm_book(name: String) -> void:
	var raw: Dictionary = Fixture.farm()
	var store := LocalStore.new(raw.block_id, dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.level = 2
	seeded.bag = {"hoe_starter": 1, "pail": 1, "blueprint_barn": 1, "blueprint_sheep_pen": 1, "blueprint_well": 1, "wood": 12, "stone": 15}
	store._save(seeded, 2)
	var scene: Node = (load("res://scenes/dynamic_farm/dynamic_farm.tscn") as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 30000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 10000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	scene.open_book()
	await create_timer(1.0).timeout
	await _frames(20)
	_book_lines(name, scene._book)
	await _shot(name)
	scene.queue_free()
	await _frames(4)
	for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))

## The Blueprints page on its own over a plain panel (the bag's shell drawn as a flat board): `indoors` the cottage's
## page (`Place outdoors`), else a level-2 farm whose two wells stand (`Farm Lv3 needed`) beside a barn short of Timber.
func _book_alone(name: String, indoors: bool) -> void:
	var rules := ParcelFarm.rules()
	var s := ParcelFarm.empty_state()
	s.level = 2
	s.bag = {"blueprint_barn": 1, "blueprint_well": 1, "blueprint_coop": 1, "wood": 12, "stone": 15}
	s.buildings = [{"id": 5, "type": "well", "model": "well", "x": 4, "y": 4, "width": 2, "depth": 2, "rotation": 0, "built_at": T0}]
	var names := func(item: String) -> String: return str(load("res://modules/dynamic_farm/parcel_items.gd").name_of(item))
	var icons := func(item: String) -> Texture2D: return load("res://modules/dynamic_farm/parcel_items.gd").icon_of(item)
	var entries := Book.entries_for(rules, s, names, icons)
	if indoors: entries = Book.indoors(entries)
	var thumbs := Thumbs.new()
	root.add_child(thumbs)
	var cell := 0.8
	var thumb := func(type: String) -> Texture2D: return thumbs.texture(type, Building.base_of(rules.buildings[type]), cell)
	var bg := ColorRect.new()
	bg.color = Color("#86a07a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE, UiTokens.RADIUS_LG).with_margins(20, 20, 20, 20))
	panel.position = Vector2(46, 120)
	root.add_child(panel)
	var page := Book.new(entries, thumb, true)
	panel.add_child(page)
	await create_timer(0.8).timeout
	await _frames(20)
	_book_lines(name, page)
	await _shot(name)
	panel.queue_free()
	bg.queue_free()
	thumbs.queue_free()
	await _frames(4)

func _book_lines(name: String, book: Control) -> void:
	if book == null:
		print("CARD %s none" % name)
		return
	for e: Dictionary in book.entries:
		var card: Control = book.card_of(e.type)
		var key: UiCommandButton = book.keys[e.type]
		print("CARD %s %s %dx%d key=%s grey=%s key_rect=%s lines_w=0" % [name, e.type, int(card.size.x), int(card.size.y), key.text,
			key.is_unavailable(), _r(key)])
		_grids(name, str(e.type), card)

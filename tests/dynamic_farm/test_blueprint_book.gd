extends SceneTree
## C-228 (0.4.7; design SEN-C-227 D-555, owner SEN-Q-344) in the real scene on the local save: the blueprint book, one
## card per blueprint in the bag in the rules' order whatever can be built, and any card's Place starts that type's
## preview. Here the coop, the well and the cottage are built in that order (not the rules' cottage, coop, well), the coop
## turned once. A blueprint short of materials reads `Need N more …` and places nothing; a type at its level limit reads
## `Farm Lv3 needed`. With every blueprint used the book says `No blueprints`. The quick bar never holds a blueprint (D4).
## An older save (built before C-228, a blueprint still in the bag) opens with its buildings and that blueprint on its card.
## C-302 (SEN-C-294 R1–R3 / D1 / D2 / D5, owner SEN-Q-462): no Blueprints key (nothing bottom-left); the book is the bag's
## Blueprints page (`Items · Blueprints` tabs). The Bag end's blue disc counts the blueprints that can be placed now
## (none at 0) and the tab carries a dot; the Bag end opens on Blueprints while they are new to the page, on Items once
## seen (V-991 S2); the Seeds end opens Items. The bag's Items page has no blueprint. Place fades the bag into the preview;
## Cancel and Android Back in a preview go back to the Blueprints page where it was; Back there closes the bag.
## SEN-C-776 (LOCK-12 reconsidered, owner SEN-Q-1231; final plan §9): blueprints are kept for good — the cottage, well and
## coop from the start, the barn's claimed — so building one uses none up. A card's tiles are this parcel's price for one
## more (the barn's 600 Coins first), the paper's badge how many stand here. An older save's bag blueprints read as kept.
## SEN-C-869: three- and four-figure holdings (`Timber 400/8`, `Stone 4000/4`) fold their names onto their own lines and
## no tile runs into the next column, also when a name's words change after the first layout (木料 → Timber).
## Run in the private preview project (README), optionally with `-- <farm.json>`.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
var checks := 0
var failures := 0
var raw: Dictionary
var dir := ""
var scene

func _initialize() -> void:
	_run.call_deferred()

## C-707 (C-704 V-2558): a width a hair under a whole number of columns, as scaling leaves it (the Blueprints card's 124
## laid out as 123.99), still takes them; a width really short of one takes one fewer.
func _fractional_widths() -> void:
	var grid := UiNeedGrid.new()
	grid.min_column = UiNeedGrid.MIN_COLUMN
	var counts := {}
	for w: float in [124.0, 123.99, 123.95, 123.91, 123.8, 61.99, 248.0, 247.97, 186.0, 185.99, 185.5, 400.0, 30.0]:
		grid.size.x = w
		counts[str(w)] = grid.column_count()
	_check(counts == {"124.0": 2, "123.99": 2, "123.95": 2, "123.91": 2, "123.8": 1, "61.99": 1, "248.0": 4, "247.97": 4,
		"186.0": 3, "185.99": 3, "185.5": 2, "400.0": 4, "30.0": 1}, "columns by width, a fraction under a whole one keeps it (%s)" % [counts])
	grid.size.x = 123.99
	_check(absf(grid.column_width() - 61.995) < 0.001, "123.99: two columns of 61.995 (%s)" % grid.column_width())
	grid.free()

## SEN-C-869: tiles first laid out under 中文 (`木料 400/8` fits a 62 column on one line), then moved under a UI that does
## not translate (as the farm's): `Timber 400/8` no longer fits, so the name goes on its own line and the tile stays
## within its column, though the column's width never changed.
func _renamed_tiles() -> void:
	var was := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	var english := Control.new()
	english.theme = UiKit.theme()
	english.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	root.add_child(english)
	var tiles := [UiNeedTile.new("Timber", 400, 8, UiNeedTile.Size.S), UiNeedTile.new("Stone", 400, 4, UiNeedTile.Size.S)]
	var grid := UiNeedTile.grid(tiles)
	var col := VBoxContainer.new()
	col.theme = UiKit.theme()
	col.add_child(grid)
	root.add_child(col)
	col.size = Vector2(124.0, 0.0)
	await process_frame
	var chinese: bool = tiles.all(func(t: UiNeedTile) -> bool: return not t.stacked())
	col.reparent(english)
	col.size = Vector2(124.0, 0.0)
	for _i in 3: await process_frame
	_check(chinese and tiles.all(func(t: UiNeedTile) -> bool: return t.stacked()) and _in_columns(grid),
		"木料 400/8 on one line; renamed Timber 400/8 (and Stone 400/4) fold, each within its column (%s)" % [_tile_rects(grid)])
	english.queue_free()
	TranslationServer.set_locale(was)
	await process_frame

## Every tile of `grid` within its own column (half a pixel's slack).
func _in_columns(grid: UiNeedGrid) -> bool:
	var n := grid.column_count()
	var w := grid.column_width()
	var all := grid.tiles()
	for i in all.size():
		var t: Control = all[i]
		var left := w * (i % n)
		if t.position.x < left - 0.5 or t.position.x + t.size.x > left + w + 0.5: return false
	return true

func _tile_rects(grid: UiNeedGrid) -> Array:
	return grid.tiles().map(func(t): return [t.item_name, t.have, t.stacked(), t.position.x, t.size.x])

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0])) if not args.is_empty() else Fixture.farm()
	dir = "user://test_blueprint_book_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	_fractional_widths()
	await _renamed_tiles()
	await _any_order()
	await _older_save()
	await _big_counts()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("BLUEPRINT_BOOK_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _open(store: RefCounted) -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): push_error(message))
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 30000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	_check(state.ready, "own parcel opens")
	await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 10000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	return farming

func _close() -> void:
	scene.queue_free()
	await process_frame
	await process_frame

## A welcomed save with no building, the given bag and every core obstacle cleared (room for the coop).
func _seed(store: RefCounted, bag: Dictionary) -> Dictionary:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = bag
	store._save(seeded, 2)
	var farming := await _open(store)
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 3)
	await _close()
	return seeded

func _types(entries: Array) -> Array:
	return entries.map(func(e): return e.type)

func _book_types() -> Array:
	return _types(scene._book.entries) if scene._book != null else []

## Opens the bag on its Blueprints page (if not open) and taps `type`'s key; true when its preview is up.
func _place(type: String) -> bool:
	if not scene.book_open(): scene.open_book()
	await process_frame
	if scene._book == null or not scene._book.keys.has(type): return false
	scene._book.keys[type].pressed.emit()
	await process_frame
	return scene._placement != null and scene._placement.type == type

## The Bag end's disc: its number, or -1 while it is not drawn.
func _disc(farming: Node) -> int:
	var disc: Control = farming._bar.blueprint_disc()
	return int(disc.get("text")) if disc.visible else -1

## Visible buttons (other than the quick bar's) over the bottom-left quarter above the quick bar: the stick's corner.
func _bottom_left(farming: Node) -> Array:
	var view: Vector2 = farming._ui.size
	var bar: Rect2 = farming._bar.get_global_rect()
	var corner := Rect2(0.0, view.y * 0.5, view.x * 0.5, bar.position.y - view.y * 0.5)
	var out := []
	for b: Node in scene.find_children("*", "BaseButton", true, false):
		if not (b as Control).is_visible_in_tree() or farming._bar.is_ancestor_of(b): continue
		if (b as Control).get_global_rect().intersects(corner): out.append(b.name)
	return out

## Build in the preview; waits for the reply.
func _build() -> void:
	scene._placement._bar.confirmed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while scene._placement != null and Time.get_ticks_msec() < deadline: await process_frame
	for _i in 3: await process_frame

func _any_order() -> void:
	var store := LocalStore.new(raw.block_id, dir)
	var seeded := await _seed(store, {"hoe_starter": 1, "pail": 1, "wood": 12, "stone": 10})
	# SEN-C-776: the barn's blueprint claimed at Scott's; the cottage, well and coop are there from the start.
	seeded.blueprints_claimed = {"barn": 0}
	store._save(seeded, 4)
	var farming := await _open(store)
	farming.blueprints_seen_path = dir.path_join("blueprints_seen.json")
	# R1: no Blueprints key, nothing in the stick's corner; D2: the disc counts what can be placed (not the barn: short).
	_check(scene.get("_build") == null and _bottom_left(farming).is_empty(), "no Blueprints key bottom-left: %s" % [_bottom_left(farming)])
	_check(_disc(farming) == 3 and scene.placeable_count() == 3 and scene.blueprint_count() == 4,
		"the Bag end's disc counts the 3 blueprints that can be placed (the barn is short): %d" % _disc(farming))
	_check(farming._bar.slots.all(func(slot): return not str(slot.id).begins_with("blueprint_")), "no blueprint on the quick bar: %s" % [farming._bar.slots.map(func(s): return s.id)])
	# D1: the Bag end opens on Blueprints while they are new here.
	farming._bar.bag_end().pressed.emit()
	await process_frame
	var tabs: UiPanelTabs = farming._bag.tabs()
	_check(scene.book_open() and farming.bag_tab == "blueprints" and tabs != null and tabs.selected == 1 and not farming._bag.tag().visible,
		"the Bag end opens the bag on its Blueprints page, the tabs in the tag's place")
	_check(tabs.tab(0).text == "Items" and tabs.tab(1).text == "Blueprints" and tabs.has_dot(1) and not tabs.has_dot(0),
		"tabs Items · Blueprints, the Blueprints tab dotted")
	_check(_book_types() == ["cottage", "coop", "barn", "well"], "the page lists the blueprints in the rules' order: %s" % [_book_types()])
	_check(scene._book.cards.size() == 4 and farming._bag.body.is_ancestor_of(scene._book), "one card each, in the bag's body")
	var barn = scene._book.keys.barn
	# C-704 (SEN-Q-1125): short of Timber the barn's key is a grey `Place`, no gap written; its Timber tile is amber.
	_check(barn.reason == "Place" and barn.text == "Place" and barn.is_unavailable() and scene._book.keys.cottage.reason == ""
		and scene._book.keys.well.label == "Place", "short of Timber the barn's key is a grey Place; the others read Place (%s)" % barn.reason)
	var barn_card: Control = scene._book.card_of("barn")
	var tiles: Array = barn_card.find_children("Need_*", "", true, false)
	_check(tiles.size() == 3 and tiles[0].have == 0 and tiles[0].need == 600 and tiles[1].have == 12 and tiles[1].need == 20 and tiles[2].have == 10,
		"the barn card's NEED-TILEs (SEN-C-776): Coins 0/600, Timber 12/20, Stone 10/10")
	# C-704: the card's 124-wide column takes two equal columns: both tiles on one line, each centred in its column; the
	# card stays 248 wide.
	var grid: UiNeedGrid = barn_card.find_child("Materials", true, false)
	var centred: bool = grid != null and range(2).all(func(i: int) -> bool:
		return absf(tiles[i].position.x + tiles[i].size.x * 0.5 - grid.column_width() * (i + 0.5)) <= 0.5)
	_check(grid != null and grid.column_count() == 2 and is_equal_approx(grid.size.x, 124.0) and is_equal_approx(tiles[0].position.y, tiles[1].position.y)
		and tiles[2].position.y > tiles[0].position.y and centred and is_equal_approx(barn_card.size.x, 248.0),
		"the barn card: two columns of 62 in its 124 column, Coins and Timber side by side, Stone below, 248 wide (%s)" % [grid.size if grid else null])
	barn.pressed.emit()
	_check((UiMotion.reduced or barn.has_meta(&"_ui_shake")) and tiles[0].modulate == UiTokens.COLOR_AMBER and tiles[2].modulate == Color.WHITE,
		"a tap on the grey key shakes it and flashes the first short tile (Coins) amber")
	await process_frame
	_check(scene.book_open() and scene._placement == null, "the barn's grey key places nothing; the page stays")
	# R2: the Items page has the bag's items but no blueprint; the Blueprints tab back.
	tabs.tab_selected.emit(0)
	await process_frame
	_check(farming.bag_tab == "items" and scene._book == null and farming._bag_slots.has("hoe_starter") \
		and farming._bag_slots.keys().all(func(id): return not str(id).begins_with("blueprint_")), "the Items page: the bag's items, no blueprint: %s" % [farming._bag_slots.keys()])
	tabs.tab_selected.emit(1)
	await process_frame
	_check(scene.book_open() and _book_types().size() == 4, "the Blueprints tab shows the book again")
	_check(scene.close_modal() and not farming.bag_open(), "Back closes the bag")
	await process_frame
	# V-991 S2: seen once, the same blueprints no longer make Blueprints the first page; the disc stays.
	farming._bar.bag_end().pressed.emit()
	await process_frame
	_check(farming.bag_open() and farming.bag_tab == "items" and farming._bag.tabs().has_dot(1), "seen: the Bag end opens Items; the Blueprints tab keeps its dot")
	farming.close_bag()
	await process_frame
	_check(_disc(farming) == 3, "closed: the disc is back")
	farming._bar.seeds_pressed.emit()
	await process_frame
	_check(farming.bag_open() and farming.bag_tab == "items", "the Seeds end opens Items")
	farming.close_bag()
	await process_frame
	# The well first: its preview, the chip naming it; Cancel goes back to the Blueprints page where it was scrolled (D5).
	scene.open_book()
	for _i in 3: await process_frame
	var bar: ScrollBar = scene._book.scroll.get_v_scroll_bar()
	var bottom := int(bar.max_value - bar.page)
	scene._book.scroll.scroll_vertical = bottom
	_check(bottom > 0 and scene._book.scroll.scroll_vertical == bottom, "the page's list scrolls to its end (%d)" % bottom)
	_check(await _place("well"), "the well's Place opens the well's preview, not the first card's")
	_check(not farming.bag_open() and scene._placing_chip.visible and scene._placing_name.text == "Well", "the bag fades out; the chip under the avatar names the well")
	_check(not farming._keys.visible and not farming._bar.visible, "the preview holds the screen")
	scene._placement._bar.cancelled.emit()
	await process_frame
	_check(scene._placement == null and scene.book_open() and farming.bag_tab == "blueprints" and not scene._placing_chip.visible,
		"Cancel goes back to the bag's Blueprints page")
	for _i in 5: await process_frame
	_check(scene._book.scroll.scroll_vertical == bottom, "V-1179: back where the list was scrolled (%d, want %d)" % [scene._book.scroll.scroll_vertical, bottom])
	# V-1192: a layout pass right after (the bag and the cards settling) can make the list fit whole for a moment, which
	# clamps the scroll to 0; the page holds the position through it while it restores.
	var page: Control = scene._book
	var height: float = page.scroll.custom_minimum_size.y
	page.scroll.custom_minimum_size.y = 5000.0
	for _i in 3: await process_frame
	var clamped: int = page.scroll.scroll_vertical
	page.scroll.custom_minimum_size.y = height
	for _i in 5: await process_frame
	_check(clamped == 0 and page.scroll.scroll_vertical == bottom and page.restoring(),
		"V-1192: a pass that fits the list whole (clamped to %d) does not lose the position: %d" % [clamped, page.scroll.scroll_vertical])
	# V-1195: a later pass (after the bag's fade, past the first 600 ms) is held too.
	await create_timer(0.7).timeout
	page.scroll.custom_minimum_size.y = 5000.0
	for _i in 3: await process_frame
	page.scroll.custom_minimum_size.y = height
	for _i in 5: await process_frame
	_check(page.restoring() and page.scroll.scroll_vertical == bottom, "V-1195: a pass 0.7 s on is held too: %d" % page.scroll.scroll_vertical)
	# The player's own scrolling ends the hold: a wheel step on the list, then the list goes where the player put it.
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	page.scroll.gui_input.emit(wheel)
	page.scroll.scroll_vertical = 40
	for _i in 3: await process_frame
	_check(not page.restoring() and page.scroll.scroll_vertical == 40, "the player's own scroll ends the hold and stays (%d)" % page.scroll.scroll_vertical)
	# Android Back in the preview returns there too (the list was left at 40 above).
	var left: int = scene._book.scroll.scroll_vertical
	_check(await _place("well") and scene.close_modal() and scene.book_open(), "Back in the well's preview goes back to the page")
	for _i in 5: await process_frame
	_check(left == 40 and scene._book.scroll.scroll_vertical == left, "V-1179: Back too returns where it was scrolled (%d, want %d)"
		% [scene._book.scroll.scroll_vertical, left])
	scene.close_book()
	await process_frame
	# Android Back in a preview goes back to the page too; there it closes the bag.
	await _place("cottage")
	_check(scene.close_modal() and scene._placement == null and scene.book_open(), "Back in the cottage's preview goes back to the Blueprints page")
	_check(scene.close_modal() and not scene.book_open() and not farming.bag_open() and farming._keys.visible, "Back on the page closes the bag; the farm's keys are back")
	# Coop, then well, then cottage: none waits for another.
	_check(await _place("coop"), "the coop's Place opens its preview")
	var p = scene._placement
	p._bar.secondary_pressed.emit()
	await create_timer(0.25).timeout
	_check(p.rotation_steps == 1 and p._ghost.transform.basis.z.is_equal_approx(Vector3.BACK.rotated(Vector3.UP, PI * 0.5)),
		"Rotate turns the coop a quarter")
	if p.reason != "":
		# Turned, it may not fit where it started: back to the start's turn search.
		for i in 3:
			if p.reason == "": break
			p._bar.secondary_pressed.emit()
	var turned: int = p.rotation_steps
	_check(p.reason == "", "the coop fits (%s at %s, turn %d)" % [p.reason, p.at, turned])
	await _build()
	var built: Array = scene.buildings_state()
	_check(built.size() == 1 and built[0].type == "coop" and int(built[0].rotation) == turned, "the coop stands first, turned %d: %s" % [turned, built])
	_check(not scene.book_open() and not farming.bag_open() and _disc(farming) == 2, "built: back on the farm, the disc counts 2")
	_check(int(farming._blueprints_seen().get("blueprint_coop", -1)) == 1 and int(farming._blueprints_seen().get("blueprint_well", -1)) == 1,
		"SEN-C-776: built, the coop's blueprint is still kept and still seen: %s" % [farming._blueprints_seen()])
	_check(scene.book_entries().filter(func(e): return e.type == "coop")[0].count == 1, "the coop's card counts the one built here")
	_check(await _place("well"), "then the well")
	await _build()
	_check(await _place("cottage"), "then the cottage")
	await _build()
	built = scene.buildings_state()
	_check(_types(built) == ["coop", "well", "cottage"] and farming.farm.house is Dictionary, "coop, well, cottage stand in the order placed: %s" % [_types(built)])
	_check(_disc(farming) == -1 and not farming.blueprints_fresh(), "everything left is short (the 2nd coop ×1.25, the barn, a well's Stone): no disc")
	scene.open_book()
	await process_frame
	# SEN-C-776 (R24): kept for good; only the cottage (one per parcel) leaves the page.
	_check(_book_types() == ["coop", "barn", "well"] and not farming._bag.tabs().has_dot(1),
		"the page keeps the coop, barn and well (the cottage stands, one only), the tab without its dot: %s" % [_book_types()])
	var coop_tiles: Array = scene._book.card_of("coop").find_children("Need_*", "", true, false)
	_check(coop_tiles.size() == 2 and coop_tiles[0].need == 10 and coop_tiles[1].need == 5, "R28: the 2nd coop here asks 10 Timber, 5 Stone")
	scene.close_book()
	# No blueprint kept at all (rules without start ones): the empty page.
	var empty_page = load("res://scenes/dynamic_farm/blueprint_book.gd").new([], Callable(), false)
	var empty: Node = empty_page.find_child("Empty", true, false)
	_check(empty is Label and (empty as Label).text == "No blueprints" and empty_page.cards.is_empty(), "the empty page says No blueprints")
	empty_page.free()
	await _close()
	# Reopened, they all stand where they were.
	await _open(store)
	_check(_types(scene.buildings_state()) == ["coop", "well", "cottage"] and scene._buildings.size() == 3, "reopened, the three buildings stand")
	await _close()

## A save from before C-228 (the cottage and a well built with the Build key, a spare Lv1 well blueprint and a coop
## blueprint in the bag): it opens with both buildings. SEN-C-776: the bag's blueprints read as kept (start ones) and leave
## the bag; the coop's and a second well's cards ask their price (none in the bag here: grey Place, no disc).
func _older_save() -> void:
	var old_dir := dir + "_old"
	DirAccess.make_dir_recursive_absolute(old_dir)
	var store := LocalStore.new(raw.block_id, old_dir)
	var seeded := await _seed(store, {"hoe_starter": 1, "pail": 1, "blueprint_well": 1, "blueprint_coop": 1})
	var farming := await _open(store)
	var data: Dictionary = scene._data
	var taken := Building.blocked(farming.obstacle_cells(), farming.farm)
	var cottage_at = Building.nearest(data, data.spawn, Vector2i(3, 3), taken, farming.protected_path(), scene._walk_blocked(farming.obstacle_cells()), 0, "cottage")
	await _close()
	var cottage := {"model": "cottage", "x": cottage_at.x, "y": cottage_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"}),
		{"id": 2, "type": "well", "model": "well", "x": cottage_at.x + 4, "y": cottage_at.y, "width": 1, "depth": 1, "rotation": 0, "built_at": 0}]
	seeded.house = cottage
	store._save(seeded, 9)
	farming = await _open(store)
	_check(_types(scene.buildings_state()) == ["cottage", "well"] and scene._buildings.size() == 2, "the older save's cottage and well stand")
	_check(not farming.farm.bag.has("blueprint_well") and not farming.farm.bag.has("blueprint_coop"), "its bag blueprints read as kept, out of the bag")
	_check(_disc(farming) == -1, "nothing to pay with: no disc")
	scene.open_book()
	await process_frame
	var entries: Array = scene._book.entries
	_check(_types(entries) == ["coop", "well"] and entries[0].reason == "Place" and entries[1].reason == "Place" and int(entries[1].count) == 1,
		"the book: the coop and a second well, both grey Place (no Timber, no Stone), one well here: %s" % [entries])
	scene.close_book()
	await _close()
	for name in DirAccess.get_files_at(old_dir): DirAccess.remove_absolute(old_dir.path_join(name))
	DirAccess.remove_absolute(old_dir)

## SEN-C-869 (V-3141 #3): with 400 Timber, 4000 Stone and 20000 Coins every card's tiles fold their names and stay within
## their columns; the cards keep their width.
func _big_counts() -> void:
	var big_dir := dir + "_big"
	DirAccess.make_dir_recursive_absolute(big_dir)
	var store := LocalStore.new(raw.block_id, big_dir)
	var seeded := await _seed(store, {"hoe_starter": 1, "wood": 400, "stone": 4000})
	seeded.coins = 20000
	seeded.blueprints_claimed = {"barn": 0}
	store._save(seeded, 4)
	await _open(store)
	scene.open_book()
	for _i in 3: await process_frame
	for type in ["coop", "barn"]:
		var card: Control = scene._book.card_of(type)
		var grid: UiNeedGrid = card.find_child("Materials", true, false) if card != null else null
		_check(grid != null and grid.tiles().all(func(t: UiNeedTile) -> bool: return t.stacked()) and _in_columns(grid)
			and is_equal_approx(card.size.x, 248.0), "%s: 3- and 4-figure tiles fold, each within its column, 248 wide (%s)" % [type, _tile_rects(grid) if grid else null])
	scene.close_book()
	await _close()
	for name in DirAccess.get_files_at(big_dir): DirAccess.remove_absolute(big_dir.path_join(name))
	DirAccess.remove_absolute(big_dir)

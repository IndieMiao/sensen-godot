extends SceneTree
## SEN-C-641 (C-640 design v3, owner SEN-Q-992: LOCK-12's re-review): the bag's Items page has a second row of tabs
## `All · Seeds · Materials · Fish`, filters of the same bag, sorted by the rules' data (BagPages.categories). On the
## farm (dynamic_farm.tscn, a local save on the r4 fixture parcel) and in the cottage (parcel_cottage.tscn):
##   - the sorting: the tools (hoe, pail, every rod), every crop's seed, every gathered / cleared / building material, every
##     pier fish; All has every item but the blueprints, the tools first; each page only its own
##   - the Bag end opens All, the quick bar's Seeds end opens Seeds with its seed picked (with no seed, Seeds all the same)
##   - in one opening the panel, the band's tabs and the second row do not move between pages (All's rows of slots), the
##     slots stay Ø72 three to a row, the row stays outside the scrolling slots and each part is ≥ 44 wide and 44 high
##   - SEN-C-816 (owner SEN-Q-1350): the six parts at their own width are past the line, so the row scrolls: a drag moves
##     it and opens no page, the edges with parts past them fade, the page picked scrolls into sight
##   - the pick follows the item: kept while the page shows it, else let go; no ring stays on an emptied slot
##   - an empty page says `No seeds` / `No materials` / `No fish` on the name line; an empty All says nothing
##   - the fish, the rods, the baits and the Coffee show with the names the game gives them (C-640 §8 ①)
##   - Blueprints hides the row and is unchanged; back on Items the page is the same; the bag (capacity, items) unchanged
##   - SEN-C-648 (C-640 §4, last row): a card's Place, then Cancel in the preview: the bag opens again on Blueprints and
##     Items is still on the page that opening was on (Fish, Seeds); opened straight on Blueprints, All; closing the bag
##     and opening it again is All; a Place carried through (Build) does not open the bag again, and the next opening is All
##   godot --headless --path . --script res://tests/dynamic_farm/test_bag_pages.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const COTTAGE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const BagPages = preload("res://modules/dynamic_farm/parcel_bag_pages.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_bag_pages_%d" % OS.get_process_id()
## Every kind the farm's bag can hold, with a blueprint (Blueprints page only), as C-640's frames.
const BAG := {"hoe_starter": 1, "pail": 1, "rod_starter": 1, "bait_worm": 8, "seed_carrot": 3, "seed_potato": 4,
	"seed_corn": 6, "crop_carrot": 5, "crop_corn": 7, "egg": 3, "milk": 1, "wool": 2, "wood": 15, "stone": 9,
	"wild_herb": 6, "fish_crucian": 2, "fish_bass": 1, "fish_trout": 1, "dish_carrot_cake": 1, "drink_coffee": 1,
	"blueprint_barn": 1, "blueprint_well": 1}
const FISH_HELD := ["fish_crucian", "fish_bass", "fish_trout"]
## V-2958: the least of a title past a fading edge that shows under the fade.
const PEEK := 12.0

var checks := 0
var failures := 0

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

## A new save starts from its own order (ParcelItems keeps the bag's order per device); loaded here, not preloaded: its
## P0 content needs the autoloads.
func _forget_order() -> void:
	load("res://modules/dynamic_farm/parcel_items.gd").forget_bag_order()

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _run() -> void:
	create_timer(150).timeout.connect(func():
		push_error("test_bag_pages timed out")
		quit(1))
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	_forget_order()
	_sorting()
	var router := Router.new()
	RouterFixture.install(root, router)
	await _farm()
	_forget_order()
	await _cottage(router)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	DirAccess.remove_absolute(DIR)
	print("BAG_PAGES checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The rules' sorting (C-640 §3), and the pages of a bag in its order.
func _sorting() -> void:
	var cats := BagPages.categories(ParcelFarm.rules())
	# SEN-C-777: then the workbench's tools and fish traps (crafts with an `nth`), in the rules' order.
	_check(cats.tools == ["hoe_starter", "pail", "rod_starter", "rod_reed", "rod_carbon", "sickle", "seed_bag", "big_can", "feed_bucket", "fish_trap",
		"sickle_2", "sprinkler", "copper_sickle", "water_pump", "gold_bell_collar", "rod_pearl", "gold_sickle"], "tools: hoe, pail, every rod (%s)" % [cats.tools])
	var seeds: Array = cats.Seeds.duplicate()
	seeds.sort()
	# SEN-C-775 (R12, R13): 22 crops; a fruit tree's sapling is its blueprint (the Blueprints page). SEN-C-780: and the golden
	# pumpkin's gold seed (a rare material, on Seeds as its crop's seed).
	_check(seeds.size() == 23 and seeds.has("seed_carrot") and seeds.has("seed_melon") and seeds.has("seed_artichoke") and seeds.has("gold_seed")
		and seeds.all(func(id): return id.begins_with("seed_") or id == "gold_seed"), "Seeds: every crop's seed (%s)" % [seeds])
	var materials: Array = cats.Materials.duplicate()
	materials.sort()
	# SEN-C-777: the ingots the workbench takes, sold at Jasmine's. SEN-C-780: the rare materials but the gold seed (on Seeds).
	_check(materials == ["amber", "copper_ingot", "gem_rough", "iron_ingot", "lucky_bell", "pearl", "stone", "wild_herb", "wood"],
		"Materials: Timber, Stone, Wild Herb, the ingots, the rare materials (%s)" % [materials])
	_check(cats.Fish.size() == 14 and cats.Fish.has("fish_crucian") and cats.Fish.has("fish_salmon")
		and cats.Fish.all(func(id): return id.begins_with("fish_")), "Fish: the pier's 14 fish (%s)" % [cats.Fish])
	for id in ["bait_worm", "drink_coffee", "crop_carrot", "egg", "dish_carrot_cake"]:
		_check(not (cats.Seeds + cats.Materials + cats.Fish + cats.tools).has(id), "%s is on All only" % id)
	var ids := ["hoe_starter", "pail", "seed_carrot", "crop_carrot", "wood", "rod_starter", "fish_bass", "bait_worm"]
	_check(BagPages.page_ids(cats, ids, BagPages.ALL) == ["hoe_starter", "pail", "rod_starter", "seed_carrot", "crop_carrot", "wood", "fish_bass", "bait_worm"],
		"All: the tools first, then the bag's order")
	_check(BagPages.page_ids(cats, ids, BagPages.FISH) == ["fish_bass"] and BagPages.page_ids(cats, ids, BagPages.SEEDS) == ["seed_carrot"]
		and BagPages.page_ids(cats, ids, BagPages.MATERIALS) == ["wood"], "each category page only its own")
	_check(BagPages.slot_count(0, 3, 9) == 9 and BagPages.slot_count(10, 3, 9) == 12 and BagPages.slot_count(19, 3, 9) == 21,
		"slots: at least 9, All's items in whole rows")
	_check(BagPages.PAGES == ["All", "Seeds", "Materials", "Fish", "Goods", "Animals"]
		and BagPages.EMPTY == {"Seeds": "No seeds", "Materials": "No materials", "Fish": "No fish", "Goods": "No goods"},
		"the words (SEN-C-45, C-641#2; SEN-C-777 Goods, SEN-C-816 Animals)")

func _farm() -> void:
	var raw := Fixture.farm()
	var store := LocalStore.new(raw.block_id, DIR)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = {"blueprint_cottage": 1}
	seeded = ParcelFarm.apply(ParcelFarm.rules(), seeded, [{"type": "place_house", "x": 9, "y": 9}], now).state
	seeded.bag = BAG.duplicate()
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	store._save(seeded, 3)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	_check(farming.loaded(), "the farm loads")
	farming.bag_seen_path = DIR.path_join("bag_seen.json")
	farming.blueprints_seen_path = DIR.path_join("blueprints_seen.json")
	# The blueprints (the barn's, the first visit's well; SEN-C-776: read as kept, with the start ones) already seen: the Bag
	# end opens Items (SEN-Q-462 D1 unchanged).
	var seen := FileAccess.open(farming.blueprints_seen_path, FileAccess.WRITE)
	seen.store_string(JSON.stringify({str(raw.block_id): farming.kept_blueprints()}))
	seen.close()
	var bag_before: Dictionary = farming.farm.bag.duplicate()

	# The names (C-640 §8 ①).
	var names: Dictionary = farming.item_names()
	_check(names.get("fish_crucian") == "Pond Crucian" and names.get("fish_bass") == "Largemouth Bass" and names.get("rod_starter") == "Starter Rod"
		and names.get("rod_carbon") == "Carbon Rod" and names.get("bait_worm") == "Worm Bait" and names.get("bait_lure") == "Spinner Lure"
		and names.get("drink_coffee") == "Coffee", "the fish, rods, baits and the Coffee have the game's names (%s)" % [
			["fish_crucian", "rod_starter", "rod_carbon", "bait_worm", "bait_lure", "drink_coffee"].map(func(id): return names.get(id))])
	var bag_ids: Array = farming.bag_ids()
	for id in FISH_HELD + ["rod_starter", "bait_worm", "drink_coffee"]:
		_check(bag_ids.has(id), "the bag shows %s now" % id)

	# The Bag end: Items on All, the tools first.
	farming._bar.bag_requested.emit()
	await _frames(20)
	var bag: UiModalPanel = farming._bag
	_check(bag != null and farming.bag_tab == farming.TAB_ITEMS and farming.bag_page == "All", "the Bag end opens Items on All (%s / %s)" % [farming.bag_tab, farming.bag_page])
	var row: UiSubTabs = farming._sub_tabs
	_check(row != null and row.is_visible_in_tree() and row.count() == 6 and row.selected == 0
		and [0, 1, 2, 3, 4, 5].map(func(i): return row.tab(i).text) == ["All", "Seeds", "Materials", "Fish", "Goods", "Animals"],
		"the second row: All · Seeds · Materials · Fish · Goods (SEN-C-777) · Animals (SEN-C-816), All selected")
	_check(row.get_parent() == bag.body and not bag.scroll_part().is_ancestor_of(row) and bag.body.get_children().find(row) < bag.body.get_children().find(bag.scroll_box()),
		"the row sits on top of the Items page, outside the scrolling slots")
	var all_ids := _ids(farming)
	_check(all_ids.slice(0, 3) == ["hoe_starter", "pail", "rod_starter"], "All: the hoe, the pail and the rod first (%s)" % [all_ids])
	var expect := BAG.keys().filter(func(id): return not id.begins_with("blueprint_"))
	_check(all_ids.size() == expect.size() and expect.all(func(id): return all_ids.has(id)), "All: every item but the blueprint (%s)" % [all_ids])
	await _wait_still(bag)
	var panel := bag.frame.get_global_rect()
	var band := bag.tabs().get_global_rect()
	var row_rect := row.get_global_rect()
	var slots_n: int = farming._slots.get_child_count()
	_check(slots_n == 21 and farming._slots.columns == 3, "All: 20 items in 7 rows of 3 (%d slots)" % slots_n)
	var slot_size: Vector2 = (farming._slots.get_child(0) as Control).size
	_check(slot_size.is_equal_approx(Vector2.ONE * UiTokens.SIZE_PANEL_SLOT), "slots stay Ø%d (%s)" % [UiTokens.SIZE_PANEL_SLOT, slot_size])
	_check(is_equal_approx(row_rect.size.y, UiTokens.SIZE_TOUCH_MIN) and is_equal_approx(row_rect.size.x, UiTokens.SIZE_PANEL_W - 2 * UiTokens.SIZE_PANEL_PAD),
		"the row is 44 high across the body (%s)" % [row_rect])
	for i in 6: _check(row.tab(i).size.x >= UiTokens.SIZE_TOUCH_MIN and is_equal_approx(row.tab(i).size.y, UiTokens.SIZE_TOUCH_MIN),
		"%s's touch area ≥ 44×44 (%s)" % [row.tab(i).text, row.tab(i).size])
	# SEN-C-816 (owner SEN-Q-1350): six parts at their own width (the title plus 12 each side, at least 44) are past the
	# line, so the row scrolls; opened on All it is at its start, the right edge fading, Animals past it.
	_check(row.scrolls() and row.max_scroll() > 0.0 and is_zero_approx(row.scroll_x), "six parts: the row scrolls, at its start (%s of %s)" % [row.scroll_x, row.max_scroll()])
	for i in 6: _check(is_equal_approx(row.tab(i).size.x, maxf(UiTokens.SIZE_TOUCH_MIN, row.text_w(row.tab(i).text) + 2 * row.PART_PAD))
		and is_equal_approx(row.tab(i).mid, row.tab(i).size.x * 0.5), "%s at its own width, its title in the middle (%s)" % [row.tab(i).text, row.tab(i).size])
	for i in 5: _check(is_equal_approx(row.tab(i).position.x + row.tab(i).size.x, row.tab(i + 1).position.x), "%s next to %s" % [row.tab(i).text, row.tab(i + 1).text])
	var fade_l: Control = row.get_node("Strip/FadeLeft")
	var fade_r: Control = row.get_node("Strip/FadeRight")
	_check(fade_r.visible and not fade_l.visible and row.shown(5).end.x > row.size.x + row.reach(),
		"at the start: the right edge fades, Animals past it (%s)" % [row.shown(5)])
	# V-2958: the row shows to the panel's edges (bleed) with All at the body's left, so the right fade lies over at least
	# PEEK of a title (Q-1350's "there is more"), not bare paper.
	_check(is_equal_approx(row.reach(), UiModalPanel.SCROLL_BLEED) and is_zero_approx(row.shown(0).position.x),
		"the row reaches %s past its sides, All at the body's left (%s)" % [row.reach(), row.shown(0)])
	_check(_under_fade(row, false) >= PEEK - 0.01, "at the start: %s of a title under the right fade (≥ %d)" % [_under_fade(row, false), PEEK])
	# A drag past the slop, begun on Materials (through the viewport: the part passes it on to the row), moves the row
	# with the finger; Materials does not fire on release.
	var at := row.get_global_transform_with_canvas() * row.tab(2).get_rect().get_center()
	_mouse(at, true)
	await _frames(1)
	for k in 4:
		var move := InputEventMouseMotion.new()
		move.position = at + Vector2(-8.0 * (k + 1), 0.0)
		move.global_position = move.position
		move.relative = Vector2(-8.0, 0.0)
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(move, true)
		await _frames(1)
	_check(is_equal_approx(row.scroll_x, 24.0) and row.shown(0).position.x < 0.0 and fade_l.visible and fade_r.visible,
		"four 8 steps, past the 12 slop from the second: the row moved 24 with the finger, both edges fading (%s)" % row.scroll_x)
	_mouse(at + Vector2(-32.0, 0.0), false)
	await _frames(2)
	_check(farming.bag_page == "All" and row.selected == 0, "the drag's release opens no page (%s)" % farming.bag_page)
	row.scroll_x = 0.0
	await _frames(2)
	var drawn := row.parts_for(row.size.x)
	for i in 6: _check(is_equal_approx(row.shown(i).position.x + row.tab(i).mid, drawn[i].get_center().x),
		"%s's title at its part's middle (%s)" % [row.tab(i).text, drawn[i]])
	_check(farming._picked_name.text == "", "All: nothing picked, no line")

	# The pages in the same opening: only the slots change; the panel, the band and the row stay.
	var pages := {"Seeds": ["seed_carrot", "seed_potato", "seed_corn"], "Materials": ["wood", "stone", "wild_herb"], "Fish": FISH_HELD}
	for page: String in pages:
		row.tab(BagPages.PAGES.find(page)).pressed.emit()
		await _frames(4)
		var ids := _ids(farming)
		var want: Array = pages[page]
		_check(farming.bag_page == page and row.selected == BagPages.PAGES.find(page), "%s selected" % page)
		_check(ids.size() == want.size() and want.all(func(id): return ids.has(id)), "%s shows only its own (%s)" % [page, ids])
		_check(farming._slots.get_child_count() == slots_n, "%s: All's %d slots, the rest empty (%d)" % [page, slots_n, farming._slots.get_child_count()])
		await _wait_still(bag)
		_check(bag.frame.get_global_rect().is_equal_approx(panel) and bag.tabs().get_global_rect().is_equal_approx(band)
			and row.get_global_rect().is_equal_approx(row_rect), "%s: the panel, the band and the row do not move" % page)
	# SEN-C-816 (C-784 §2): Animals takes the slots' place at their height; the panel, the band and the row stay.
	row.tab(BagPages.PAGES.find(BagPages.ANIMALS)).pressed.emit()
	await _frames(4)
	# SEN-Q-1350: the row scrolls to the end, Animals in sight; the left edge fades, the right does not.
	var animals_part := row.shown(5)
	_check(is_equal_approx(row.scroll_x, row.max_scroll()) and animals_part.position.x >= 0.0 and is_equal_approx(animals_part.end.x, row.size.x)
		and fade_l.visible and not fade_r.visible, "Animals: the row at its end, Animals in sight at the body's right (%s, %s)" % [row.scroll_x, animals_part])
	_check(_under_fade(row, true) >= PEEK - 0.01, "at the end: %s of a title under the left fade (≥ %d)" % [_under_fade(row, true), PEEK])
	_check(farming.bag_page == BagPages.ANIMALS and farming.animals_page != null and farming.animals_page.is_visible_in_tree()
		and not bag.scroll_box().visible, "Animals: its page in the slots' place")
	await _wait_still(bag)
	_check(bag.frame.get_global_rect().is_equal_approx(panel) and bag.tabs().get_global_rect().is_equal_approx(band)
		and row.get_global_rect().is_equal_approx(row_rect), "Animals: the panel, the band and the row do not move")
	row.tab(0).pressed.emit()
	await _frames(4)
	_check(farming.animals_page == null and bag.scroll_box().visible and farming._slots.get_child_count() == slots_n, "All again: the slots back")
	_check(is_zero_approx(row.scroll_x), "All again: the row back at its start (%s)" % row.scroll_x)

	# The pick follows the item: a fish picked on Fish, then Seeds lets it go and leaves no ring.
	farming.select_bag_item("fish_bass")
	_check(farming.bag_selected == "fish_bass" and farming._picked_name.text == "Largemouth Bass ×1", "a fish picked: %s" % farming._picked_name.text)
	row.tab(1).pressed.emit()
	await _frames(2)
	_check(farming.bag_selected == "" and _ringed(farming).is_empty() and farming._picked_name.text == "",
		"Seeds lets the fish go; no ring left (%s)" % [_ringed(farming)])
	farming.select_bag_item("seed_corn")
	row.tab(0).pressed.emit()
	await _frames(2)
	_check(farming.bag_selected == "seed_corn" and _ringed(farming) == ["seed_corn"], "back on All the seed stays picked, one ring (%s)" % [_ringed(farming)])
	# Blueprints hides the row; back on Items the page is the one left.
	row.tab(3).pressed.emit()
	await _frames(2)
	farming.show_bag_tab(farming.TAB_BLUEPRINTS)
	await _frames(2)
	_check(not row.is_visible_in_tree() and farming.blueprint_page != null, "Blueprints: its page, no second row")
	farming.show_bag_tab(farming.TAB_ITEMS)
	await _frames(2)
	_check(row.is_visible_in_tree() and farming.bag_page == "Fish" and _ids(farming).size() == 3, "back on Items: Fish still")
	farming.close_bag()
	await _frames(10)
	_check(farming.bag_page == "" and farming._sub_tabs == null, "closed: no page kept")
	await _place_cancel(scene, farming)

	# The Seeds end: Seeds, its seed picked, at All's height.
	farming._bar.seeds_pressed.emit()
	await _frames(20)
	bag = farming._bag
	var seed := str(farming._bar.seeds_item.get("id", ""))
	_check(bag != null and farming.bag_page == "Seeds" and farming._sub_tabs.selected == 1 and seed != "" and farming.bag_selected == seed,
		"the Seeds end opens Seeds with %s picked (%s)" % [seed, farming.bag_selected])
	_check(farming._slots.get_child_count() == slots_n and _ringed(farming) == [seed], "at All's rows, one ring")
	await _wait_still(bag)
	_check(bag.frame.get_global_rect().is_equal_approx(panel), "the Seeds end's panel is the Bag end's")
	farming.close_bag()
	await _frames(10)
	# A middle slot (the hoe) opens All on it.
	farming.open_bag("hoe_starter")
	await _frames(4)
	_check(farming.bag_page == "All" and farming.bag_selected == "hoe_starter", "a quick bar slot opens All on its item")
	farming.close_bag()
	await _frames(10)

	# Before the first catch: Fish is empty and says so; All's rows still.
	var no_fish: Dictionary = farming.farm.bag.duplicate()
	for id in FISH_HELD: no_fish.erase(id)
	farming.farm.bag = no_fish
	farming._bar.bag_requested.emit()
	await _frames(10)
	farming._sub_tabs.tab(3).pressed.emit()
	await _frames(2)
	_check(_ids(farming).is_empty() and farming._picked_name.text == "No fish" and farming._slots.get_child_count() == 18,
		"Fish empty: `No fish`, All's 18 slots (%s, %d)" % [farming._picked_name.text, farming._slots.get_child_count()])
	farming._sub_tabs.tab(0).pressed.emit()
	await _frames(2)
	_check(farming._picked_name.text == "", "All: no empty line")
	farming.close_bag()
	await _frames(10)
	# With no seed at all the Seeds end still opens Items on Seeds (C-640 §4), saying so.
	var no_seeds: Dictionary = no_fish.duplicate()
	for id in ["seed_carrot", "seed_potato", "seed_corn"]: no_seeds.erase(id)
	farming.farm.bag = no_seeds
	farming._draw_bag()
	farming._bar.seeds_pressed.emit()
	await _frames(10)
	_check(farming.bag_tab == farming.TAB_ITEMS and farming.bag_page == "Seeds" and farming._picked_name.text == "No seeds",
		"no seed: the Seeds end opens Seeds, `No seeds` (%s / %s)" % [farming.bag_page, farming._picked_name.text])
	farming.close_bag()
	await _frames(10)
	farming.farm.bag = bag_before
	_check(farming.farm.bag == bag_before and not farming.farm.bag.has("blueprint_barn") and farming.farm.blueprints_claimed.has("barn"),
		"the bag itself is unchanged (its barn blueprint read as kept, SEN-C-776)")
	await _place_built(scene, farming)
	scene.queue_free()
	await _frames(4)

## SEN-C-648: the bag opened by the Bag end, Items on `page`, then Blueprints and the well card's Place: the preview is
## up and the bag gone. "" stays on what the opening chose (Blueprints straight from open_book).
func _to_place(scene: Node, farming: Node, page: String) -> bool:
	if page.is_empty():
		scene.open_book()
	else:
		farming._bar.bag_requested.emit()
		await _frames(6)
		farming._sub_tabs.tab(BagPages.PAGES.find(page)).pressed.emit()
		await _frames(2)
		farming._tabs.tab_selected.emit(1)
	await _frames(4)
	var book = scene._book
	if book == null or not book.keys.has("well"): return false
	book.keys["well"].pressed.emit()   # as a tap
	await _frames(4)
	return scene._placement != null and scene._placement.type == "well" and not farming.bag_open()

## SEN-C-648 (C-640 §4, last row; V-2265, V-2240): Place → Cancel opens the bag again on Blueprints, and Items is on the
## page this opening was on; a new opening is All.
func _place_cancel(scene: Node, farming: Node) -> void:
	for page: String in ["Fish", "Seeds"]:
		_check(await _to_place(scene, farming, page), "%s, Blueprints, the well's Place: its preview, the bag gone" % page)
		scene._placement._bar.cancelled.emit()   # the bar's Cancel
		await _frames(10)
		_check(scene._placement == null and farming.bag_open() and farming.bag_tab == farming.TAB_BLUEPRINTS and scene.book_open(),
			"%s: Cancel ends the preview, the bag on Blueprints again" % page)
		farming._tabs.tab_selected.emit(0)
		await _frames(4)
		_check(farming.bag_tab == farming.TAB_ITEMS and farming.bag_page == page and farming._sub_tabs.selected == BagPages.PAGES.find(page)
			and farming._sub_tabs.is_visible_in_tree(), "%s: back on Items it is %s still (%s)" % [page, page, farming.bag_page])
		var want: Array = FISH_HELD if page == "Fish" else ["seed_carrot", "seed_potato", "seed_corn"]
		var ids := _ids(farming)
		_check(ids.size() == want.size() and want.all(func(id): return ids.has(id)), "%s: its own items (%s)" % [page, ids])
		farming.close_bag()
		await _frames(10)
		farming._bar.bag_requested.emit()
		await _frames(6)
		_check(farming.bag_tab == farming.TAB_ITEMS and farming.bag_page == "All" and farming._sub_tabs.selected == 0,
			"%s: closed and opened again, All (%s)" % [page, farming.bag_page])
		farming.close_bag()
		await _frames(10)
	# Opened straight on Blueprints (open_book), the opening's Items page is All, and Cancel keeps All.
	_check(await _to_place(scene, farming, ""), "Blueprints straight: the well's Place")
	scene._placement._bar.cancelled.emit()
	await _frames(10)
	farming._tabs.tab_selected.emit(0)
	await _frames(4)
	_check(farming.bag_open() and farming.bag_page == "All" and scene._book_page == "", "Blueprints straight: Cancel, Items on All (%s)" % farming.bag_page)
	farming.close_bag()
	await _frames(10)
	# The Seeds end after a Cancel: Seeds with its seed picked, as ever.
	_check(await _to_place(scene, farming, "Fish"), "Fish again: the well's Place")
	scene._placement._bar.cancelled.emit()
	await _frames(10)
	farming.close_bag()
	await _frames(10)
	farming._bar.seeds_pressed.emit()
	await _frames(6)
	var seed := str(farming._bar.seeds_item.get("id", ""))
	_check(farming.bag_page == "Seeds" and seed != "" and farming.bag_selected == seed, "after a Cancel the Seeds end still opens Seeds on %s" % seed)
	farming.close_bag()
	await _frames(10)

## SEN-C-648: a Place carried through (the bar's Build) stays as before: the well stands, the bag does not open again,
## nothing is kept for a Cancel, and the next opening is All.
func _place_built(scene: Node, farming: Node) -> void:
	_check(await _to_place(scene, farming, "Fish"), "Fish, the well's Place (to build)")
	scene._placement._bar.confirmed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while scene._placement != null and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	var wells: Array = scene.buildings_state().filter(func(b: Dictionary): return str(b.type) == "well")
	_check(scene._placement == null and wells.size() == 1 and not farming.bag_open() and scene._book_page == "",
		"Build: the well stands, the bag stays shut, no page kept (%d wells, bag %s, page `%s`)" % [wells.size(), farming.bag_open(), scene._book_page])
	farming._bar.bag_requested.emit()
	await _frames(6)
	_check(farming.bag_page == "All", "after a Build the Bag end opens All (%s)" % farming.bag_page)
	farming.close_bag()
	await _frames(10)

func _cottage(router: Router) -> void:
	var store := LocalStore.new("p-bag-pages", DIR)
	var t0 := int(Time.get_unix_time_from_system() * 1000.0)
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = t0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], t0).state
	farm.bag = {"crop_carrot": 4, "seed_carrot": 2, "fish_carp": 1, "rod_starter": 1, "hoe_starter": 1, "blueprint_well": 1}
	farm.energy = {"value": 120, "at": t0, "rested_on": null}
	store._save(farm, 5)
	var room: Node3D = (load(COTTAGE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": "p-bag-pages", "farm": farm, "farm_version": 5, "clock_offset": 0})
	room.bag_seen_path = DIR.path_join("cottage_seen.json")
	router.stack.append(room)
	root.add_child(room)
	await _frames(6)
	room._bar.bag_requested.emit()
	await _frames(6)
	var bag: UiModalPanel = room._bag
	var row: UiSubTabs = room._sub_tabs
	var grid: GridContainer = bag.scroll_part().get_node("BagSlots")
	_check(row != null and row.is_visible_in_tree() and row.count() == 6 and room.bag_page == "All" and row.get_parent() == bag.body
		and not bag.scroll_part().is_ancestor_of(row), "cottage: the same second row, on All")
	var all_ids := _grid_ids(grid)
	_check(all_ids.slice(0, 2) == ["hoe_starter", "rod_starter"] and all_ids.size() == 5 and not all_ids.has("blueprint_well"),
		"cottage All: the tools first, no blueprint (%s)" % [all_ids])
	var slots_n := grid.get_child_count()
	await _wait_still(bag)
	var panel := bag.frame.get_global_rect()
	row.tab(3).pressed.emit()
	await _frames(4)
	_check(_grid_ids(grid) == ["fish_carp"] and grid.get_child_count() == slots_n, "cottage Fish: the carp, All's slots")
	row.tab(2).pressed.emit()
	await _frames(4)
	_check(_grid_ids(grid).is_empty() and room._bag_line.text == "No materials", "cottage Materials empty: `No materials` (%s)" % room._bag_line.text)
	await _wait_still(bag)
	_check(bag.frame.get_global_rect().is_equal_approx(panel), "cottage: the panel stays")
	room.show_bag_tab(room.TAB_BLUEPRINTS)
	await _frames(2)
	_check(not row.is_visible_in_tree(), "cottage Blueprints: no second row")
	room.close_bag()
	await _frames(6)
	room.open_bag("seed_carrot")
	await _frames(4)
	_check(room.bag_page == "Seeds" and room._bag_picked == "seed_carrot" and _grid_ids(room._bag.scroll_part().get_node("BagSlots")) == ["seed_carrot"],
		"cottage: opened on a seed, Seeds with it picked")
	room.close_bag()
	await _frames(4)

## The slots' item ids in order (the farm's bag).
func _ids(farming: Node) -> Array:
	return _grid_ids(farming._slots)

func _grid_ids(grid: GridContainer) -> Array:
	var out := []
	for slot: UiBagSlot in grid.get_children():
		if not slot.is_queued_for_deletion() and not slot.item.is_empty(): out.append(str(slot.item.id))
	return out

## The ids of the slots carrying the pick's ring ("" for an empty slot).
func _ringed(farming: Node) -> Array:
	var out := []
	for slot: UiBagSlot in farming._slots.get_children():
		if slot.state == UiBagSlot.State.SELECTED: out.append(str(slot.item.get("id", "")))
	return out

## The most of one title (in the row's coordinates) lying under the row's left or right fade.
func _under_fade(row: UiSubTabs, left: bool) -> float:
	var from := -row.reach() if left else row.size.x + row.reach() - row.FADE
	var most := 0.0
	for i in row.count():
		var a: float = row.shown(i).position.x + row.tab(i).mid - row.text_w(row.tab(i).text) * 0.5
		var b: float = a + row.text_w(row.tab(i).text)
		most = maxf(most, minf(b, from + row.FADE) - maxf(a, from))
	return most

## A left press (down) or release at `at` in the viewport, through the viewport's input.
func _mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(e, true)

## Until the panel's opening motion (M-04) is over.
func _wait_still(bag: UiModalPanel) -> void:
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and not (bag.frame.scale.is_equal_approx(Vector2.ONE) and bag.frame.modulate.a >= 1.0):
		await process_frame
	await _frames(2)

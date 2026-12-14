extends SceneTree
## SEN-C-816 (design SEN-C-784 v5, owner SEN-Q-1283): the bag's Items · Animals page (bag_animals_page.gd) on its own:
## - the model from a save: the bag's animals by kind in the page's order (the picture the first in), this parcel's
##   houses by kind then as built (the picture the last in), their places; none off the player's own farm;
## - why a house cannot take an animal (another kind's: faded only; full: `Full`) and the foot's `Coop needed`;
## - the two blocks' heights fixed whatever they hold, the dots always there, the foot's chip off the second row;
## - dragging an animal onto a house: the ring and the faded ones, ×1.12 over it, the count down by one, let go there:
##   place_requested, three dots, nothing more lifts until refresh(); let go on a faded house or elsewhere: nothing sent;
## - holding 450 ms lifts too; tapping the animal then a house places it; a tap on a house opens it, `‹` goes back;
## - taking back: a resident dragged (or tapped, then the upper block) into In Bag: stow_requested;
## - a sideways swipe or a dot turns the houses' page, the bag's staying; held at the edge while dragging turns it too;
## - away: `Only on your farm`, the animals do not lift; nothing at all: `No animals`;
## - the rules on the client (parcel_farm.gd) against the server on the shared cases (fixtures/animal_bag_cases.json, also run
##   by server/test/parcels/livestock_bag.test.ts): buying into the bag, place_animal, stow_animal, a demolished house's
##   animals into the bag, SEN-C-600's stored_animals read into the bag, a house built empty and farm Lv2's hen into the bag;
## - on the farm (the scene, a local save): new animals light the Bag end's disc and the bag opens on Animals; a hen dragged
##   onto the coop is saved there (`Chicken placed in Coop`), one dragged back from the open coop is in the bag again
##   (`Chicken moved to Bag`); a failed send says `Couldn't place. Try again.` and the hen is back in the bag.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_bag_animals_page.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
## The saves' folder, one per process (as the other scene tests: user:// is shared by every checkout on a machine).
var DIR := "user://test_bag_animals_page_%d" % OS.get_process_id()
var Page: GDScript
var checks := 0
var failures := 0
var placed := []
var stowed := []

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	Page = load("res://scenes/dynamic_farm/bag_animals_page.gd")
	_shared_cases()
	_model()
	_reasons()
	await _layout()
	await _levels()
	await _drag_place()
	await _hold_and_tap()
	await _take_back()
	await _pages()
	await _away_and_empty()
	await _on_the_farm()
	print("BAG_ANIMALS_PAGE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _rules() -> Dictionary:
	var hen := {"animals": ["hen_white"], "buy": {"max": 6}}
	return {"buildings": {"coop": {"livestock": hen}, "barn": {"livestock": {"animals": ["cow"], "buy": {"max": 4}}},
		"sheep_pen": {"livestock": {"animals": ["sheep"], "buy": {"max": 8}}}, "well": {}}}

func _building(id: int, type: String, animals: Array) -> Dictionary:
	return {"id": id, "type": type, "animals": animals}

# ---------------------------------------------------------------- the rules (shared with the server)

func _shared_cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/animal_bag_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 15, "bag cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "buildings": r.state.buildings, "drops": r.state.drops, "drop_seq": r.state.drop_seq, "bag": r.state.bag,
			"bag_animals": r.state.get("bag_animals", {}), "coins": r.state.coins, "skills": r.state.get("skills", {})} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "bag case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "bag case '%s': the input save is untouched" % c.name)

static func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Array: return v.map(func(x): return _ints(x))
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	return v

# ---------------------------------------------------------------- the model

func _model() -> void:
	var m: Dictionary = Page.model_of(_rules(), {"sheep_pen": ["sheep"], "coop": ["hen_brown", "hen_white"]},
		[_building(4, "barn", ["cow", "cow"]), _building(1, "coop", ["hen_white", "hen_brown"]), {"id": 2, "type": "well"},
			_building(5, "coop", [])], true, {"coop": true})
	_check(m.bag.map(func(r): return r.kind) == ["coop", "sheep_pen"], "the bag by kind in the page's order")
	_check(m.bag[0].look == "hen_brown" and m.bag[0].n == 2 and m.bag[0].fresh and not m.bag[1].fresh, "the first in shows; fresh as given")
	_check(m.houses.map(func(h): return h.id) == [1, 5, 4], "houses: coops (as built), then the barn; no well")
	_check(m.houses[0].rows[0].look == "hen_brown" and m.houses[0].have == 2 and m.houses[0].cap == 6, "a house's last in shows, its places")
	_check(m.houses[1].rows.is_empty() and m.houses[2].cap == 4, "an empty coop has no rows; the barn holds 4")
	# SEN-C-795: a house's places are what its own level holds (a Lv1 coop 6, a Lv2 one 10); a kind's houses highest level
	# first, then as built (C-784 §2, V-2925).
	var lv2 := _building(7, "coop", ["hen_white"])
	lv2.level = 2
	var lv3 := _building(9, "coop", [])
	lv3.level = 3
	var levels: Dictionary = Page.model_of(ParcelFarm.rules(), {}, [_building(6, "coop", []), lv2, _building(3, "barn", []), _building(8, "coop", []), lv3], true)
	var got: Array = levels.houses.map(func(h): return [h.id, h.level, h.cap])
	_check(got == [[9, 3, 14], [7, 2, 10], [6, 1, 6], [8, 1, 6], [3, 1, 4]], "by level, then as built; places by level (%s)" % [got])
	var away: Dictionary = Page.model_of(_rules(), {"coop": ["hen_white"]}, [_building(1, "coop", [])], false)
	_check(away.away and away.houses.is_empty() and away.bag.size() == 1, "away: the bag, no houses")

func _reasons() -> void:
	var coop := {"type": "coop", "have": 3, "cap": 6}
	_check(Page.reason(coop, "coop") == "", "a coop with room takes a chicken")
	_check(Page.reason({"type": "coop", "have": 6, "cap": 6}, "coop") == "Full", "a full coop: Full")
	_check(Page.reason(coop, "barn") == "-", "another kind's house: faded, nothing written")
	var m := {"away": false, "bag": [], "houses": [{"id": 1, "type": "coop", "have": 1, "cap": 6}]}
	_check(Page.needed(m, "sheep_pen") == "Sheep Pen needed" and Page.needed(m, "coop") == "", "no house of its kind: `Sheep Pen needed`")
	var names := func(id: String) -> String: return {"egg": "Egg"}.get(id, id)
	var moved: String = Page.moved_line("coop", {"egg": 1}, names)
	_check(moved == "Chicken moved to Bag · +1 Egg", "taken back with an egg: `Chicken moved to Bag · +1 Egg` (%s)" % moved)
	_check(Page.moved_line("coop", {"egg": 0}, names) == "Chicken moved to Bag", "nothing laid: `Chicken moved to Bag`")

# ---------------------------------------------------------------- the page in a panel

func _home() -> Dictionary:
	return {"away": false,
		"bag": [{"kind": "coop", "name": "Chicken", "look": "hen_white", "n": 2, "fresh": true},
			{"kind": "sheep_pen", "name": "Sheep", "look": "sheep", "n": 1, "fresh": false}],
		"houses": [{"id": 1, "type": "coop", "name": "Coop", "have": 4, "cap": 6, "rows": [{"kind": "coop", "name": "Chicken", "look": "hen_brown", "n": 4}]},
			{"id": 2, "type": "barn", "name": "Barn", "have": 2, "cap": 4, "rows": [{"kind": "barn", "name": "Cow", "look": "cow", "n": 2}]},
			{"id": 3, "type": "coop", "name": "Coop", "have": 6, "cap": 6, "rows": [{"kind": "coop", "name": "Chicken", "look": "hen_white", "n": 6}]}]}

## A page in a bag-like panel, its signals recorded.
func _open(model: Dictionary) -> Control:
	var panel := UiModalPanel.new("Bag")
	panel.name = "Panel"
	root.add_child(panel)
	var page: Control = Page.new(model)
	page.place_requested.connect(func(kind: String, building: int): placed.append([kind, building]))
	page.stow_requested.connect(func(building: int): stowed.append(building))
	panel.body.add_child(page)
	panel.open()
	await create_timer(0.4).timeout
	return page

func _close(page: Control) -> void:
	var panel: Node = page
	while panel != null and not panel is UiModalPanel: panel = panel.get_parent()
	(panel if panel != null else page).queue_free()
	await _frames(2)

func _at(c: Control) -> Vector2: return c.get_global_rect().get_center()

## SEN-C-795's levels on the page (V-2925): a Lv2 coop first with `Lv 2 · 9/10`, opened `‹  Coop · Lv 2` and `9/10`.
func _levels() -> void:
	var lv2 := _building(5, "coop", ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white"])
	lv2.level = 2
	var page: Control = await _open(Page.model_of(ParcelFarm.rules(), {"coop": ["hen_brown"]}, [_building(1, "coop", ["hen_white"]), lv2], true))
	var lines: Array = page.model.houses.map(func(h): return (page.house_slots[int(h.id)].get_parent().get_node("Line") as Label).text)
	_check(page.model.houses.map(func(h): return h.id) == [5, 1] and lines == ["Lv 2 · 9/10", "Lv 1 · 1/6"], "the Lv2 coop first: %s" % [lines])
	page.down(_at(page.house_slots[5]))
	page.up(_at(page.house_slots[5]))
	await _frames(1)
	_check((page.lower.find_child("Caption", true, false) as Label).text == "‹  Coop · Lv 2" and (page.lower.find_child("Count", true, false) as Label).text == "9/10",
		"opened: `‹  Coop · Lv 2`, `9/10`")
	await _close(page)

func _layout() -> void:
	var page: Control = await _open(_home())
	var full := [page.upper.size.y, page.lower.size.y]
	_check(page.bag_slots.size() == 2 and page.house_slots.size() == 3, "two kinds in the bag, three houses")
	_check(page.bag_slots.coop.item.qty == 2 and page.bag_slots.coop.is_new, "`x2`, the new dot")
	var line: Label = page.house_slots[1].get_parent().get_node("Line")
	_check(line.text == "Lv 1 · 4/6", "a house says its level and count, `Lv 1 · 4/6` (%s)" % line.text)
	_check((page.house_slots[3].get_parent().get_node("Line") as Label).get_theme_color(&"font_color") == UiTokens.COLOR_DISABLED_INK, "a full house's line is grey")
	page.refresh({"away": false, "bag": [], "houses": [_home().houses[0]]})
	await _frames(2)
	_check(page.upper.find_child("Note", true, false).text == "No animals" and page.bag_slots.is_empty(), "an empty bag: `No animals`, no slots")
	_check(is_equal_approx(page.upper.size.y, full[0]) and is_equal_approx(page.lower.size.y, full[1]), "the blocks keep their heights")
	await _close(page)

func _drag_place() -> void:
	placed = []
	var page: Control = await _open(_home())
	var from: Vector2 = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(2, 30))
	_check(not page.lifted.is_empty() and page.lifted.kind == "coop", "moved down past 8 px: lifted")
	await _frames(1)
	_check(page.bag_slots.coop.item.qty == 1, "its count down by one while in hand")
	_check(page.house_slots[1].state == UiBagSlot.State.SELECTED, "the coop with room rings")
	_check(page.house_slots[2].modulate.a < 0.5 and (page.house_slots[2].get_parent().get_node("Line") as Label).text == "Lv 1 · 2/4", "the barn fades, its line kept")
	_check((page.house_slots[3].get_parent().get_node("Line") as Label).text == "Full", "the full coop: Full")
	_check(page.foot_chip == null, "no `Coop needed` (this parcel has coops)")
	page.move(_at(page.house_slots[2]))
	page.up(_at(page.house_slots[2]))
	_check(placed.is_empty() and page.lifted.is_empty() and page.pending.is_empty(), "let go on the barn: nothing sent")
	await _frames(1)
	from = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, 30))
	await _frames(1)
	page.move(_at(page.house_slots[1]))
	_check(page.lifted.over == 1 and page.house_slots[1].scale.x > 1.1, "over the ringed coop: it grows")
	page.up(_at(page.house_slots[1]))
	_check(placed == [["coop", 1]], "let go on it: place_requested(coop, 1)")
	await _frames(1)
	_check(page.pending.building == 1 and page.house_slots[1].has_node("Dots") and page.bag_slots.coop.item.qty == 1, "waiting: dots on the coop, x1")
	page.down(_at(page.bag_slots.sheep_pen))
	page.move(_at(page.bag_slots.sheep_pen) + Vector2(0, 30))
	_check(page.lifted.is_empty(), "nothing lifts while one is out")
	page.up(Vector2.ZERO)
	page.fail()
	await _frames(1)
	_check(page.pending.is_empty() and page.bag_slots.coop.item.qty == 2, "failed: back to x2")
	# A sheep: no pen here.
	from = _at(page.bag_slots.sheep_pen)
	page.down(from)
	page.move(from + Vector2(0, 30))
	await _frames(2)
	_check(page.foot_chip != null and (page.foot_chip.get_node("Text") as Label).text == "Sheep Pen needed", "a sheep: `Sheep Pen needed` at the foot")
	var row2 := 0.0
	for id in page.house_slots: row2 = maxf(row2, (page.house_slots[id] as Control).get_global_rect().end.y)
	var last_row: Control = page.lower.find_child("Grid", true, false)
	_check(page.foot_chip.get_global_rect().position.y >= last_row.get_global_rect().end.y - 0.5, "the chip under the second row, not over it")
	_check(page.bag_slots.sheep_pen.item.is_empty(), "the last one lifted: its slot empties")
	page.up(from + Vector2(0, 30))
	await _frames(1)
	_check(page.bag_slots.sheep_pen.item.qty == 1 and page.foot_chip == null, "let go nowhere: back")
	await _close(page)

func _hold_and_tap() -> void:
	placed = []
	var page: Control = await _open(_home())
	page.down(_at(page.bag_slots.coop))
	await create_timer(0.55).timeout
	_check(not page.lifted.is_empty(), "held 450 ms: lifted")
	page.up(Vector2(5, 5))
	await _frames(1)
	page.down(_at(page.bag_slots.coop))
	page.up(_at(page.bag_slots.coop))
	await _frames(1)
	_check(page.picked.kind == "coop" and page.bag_slots.coop.state == UiBagSlot.State.SELECTED, "a tap picks the chicken")
	_check(page.house_slots[1].state == UiBagSlot.State.SELECTED and page.house_slots[2].modulate.a < 0.5, "the houses ring and fade as for a drag")
	page.down(_at(page.house_slots[3]))
	page.up(_at(page.house_slots[3]))
	_check(placed.is_empty(), "a tap on the full coop sends nothing")
	page.down(_at(page.house_slots[1]))
	page.up(_at(page.house_slots[1]))
	_check(placed == [["coop", 1]], "a tap on the ringed coop places it")
	page.refresh(_home())
	await _frames(1)
	page.down(_at(page.house_slots[2]))
	page.up(_at(page.house_slots[2]))
	await _frames(1)
	_check(page.open_house == 2 and page.resident_slots.has("barn"), "a tap on the barn opens it")
	_check((page.lower.find_child("Caption", true, false) as Label).text == "‹  Barn · Lv 1" and (page.lower.find_child("Count", true, false) as Label).text == "2/4", "`‹  Barn · Lv 1`, `2/4`")
	page.down(_at(page.lower.find_child("Caption", true, false)))
	page.up(_at(page.lower.find_child("Caption", true, false)))
	await _frames(1)
	_check(page.open_house == 0 and page.house_slots.size() == 3, "`‹` goes back to the list")
	await _close(page)

func _take_back() -> void:
	stowed = []
	var page: Control = await _open(_home())
	page.down(_at(page.house_slots[1]))
	page.up(_at(page.house_slots[1]))
	await _frames(1)
	var from: Vector2 = _at(page.resident_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, -30))
	await _frames(1)
	_check(page.lifted.from == "house" and page.resident_slots.coop.item.qty == 3, "a resident lifted: x3")
	page.move(_at(page.upper))
	await _frames(1)
	_check(page.lifted.over == -1, "over In Bag")
	page.up(_at(page.upper))
	_check(stowed == [1], "let go in In Bag: stow_requested(1)")
	await _frames(1)
	_check(page.resident_slots.coop.has_node("Dots"), "dots on the resident")
	page.refresh(_home())
	await _frames(1)
	_check(page.open_house == 1, "the house stays open after the answer")
	page.down(_at(page.resident_slots.coop))
	page.up(_at(page.resident_slots.coop))
	await _frames(1)
	page.down(_at(page.upper))
	page.up(_at(page.upper))
	_check(stowed == [1, 1], "tap the resident, then In Bag: stow_requested")
	await _close(page)

func _pages() -> void:
	var m := _home()
	for i in 6:
		m.houses.append({"id": 10 + i, "type": "coop", "name": "Coop", "have": 1, "cap": 6, "rows": []})
	var page: Control = await _open(m)
	_check(page.house_slots.size() == 6 and page.house_page == 0, "nine houses: six on the first page")
	var at: Vector2 = page.lower.get_global_rect().position + Vector2(20, 30)
	page.down(at)
	page.move(at + Vector2(-40, 2))
	page.up(at + Vector2(-60, 2))
	await _frames(1)
	_check(page.house_page == 1 and page.house_slots.size() == 3 and page.bag_page == 0, "a swipe left: the houses' page 2, the bag's unchanged")
	var dots: Control = page.lower.find_child("Dots", true, false)
	var first: Vector2 = dots.get_global_rect().get_center() - Vector2(Page.DOT_STEP * 0.5, 0)
	page.down(first)
	page.up(first)
	await _frames(1)
	_check(page.house_page == 0, "a tap on the first dot: page 1")
	var from: Vector2 = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, 30))
	var r: Rect2 = page.lower.get_global_rect()
	page.move(Vector2(r.end.x - 6, r.get_center().y))
	await create_timer(0.6).timeout
	_check(page.house_page == 1, "held at the right edge while dragging: the next page")
	page.up(Vector2(4, 4))
	await _close(page)

func _away_and_empty() -> void:
	var m := _home()
	m.away = true
	m.houses = []
	var page: Control = await _open(m)
	_check(page.lower.find_child("Note", true, false).text == "Only on your farm", "away: `Only on your farm`")
	var from: Vector2 = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, 30))
	_check(page.lifted.is_empty(), "away: the animals do not lift")
	page.up(from)
	page.refresh({"away": false, "bag": [], "houses": []})
	await _frames(1)
	_check(page.upper == null and page.get_child(0).text == "No animals", "nothing at all: `No animals`")
	page.refresh({"away": false, "bag": _home().bag, "houses": []})
	await _frames(1)
	_check((page.lower.find_child("Note", true, false) as Label).text == "No animal houses", "no houses: `No animal houses`")
	await _close(page)

# ---------------------------------------------------------------- on the farm

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

## Fails every send while `refuse` is up (a lost connection: no save in the answer), else the local store's.
class FlakyStore extends RefCounted:
	var store: RefCounted
	var refuse := false
	func _init(s: RefCounted) -> void: store = s
	func enter() -> Dictionary: return store.enter()
	func read() -> Dictionary: return store.read()
	func send(version: int, commands: Array) -> Dictionary:
		if refuse: return {"ok": false, "code": "NETWORK"}
		return store.send(version, commands)

func _on_the_farm() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var local := LocalStore.new(raw.block_id, DIR)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.level = 2
	seeded.bag = {"wood": 10, "stone": 5}
	var built := ParcelFarm.apply(ParcelFarm.rules(), seeded, [{"type": "place_house", "x": 9, "y": 9},
		{"type": "place_building", "building": "coop", "x": 20, "y": 9, "rotation": 0}], now)
	_check(built.ok, "farm: a cottage and a coop (%s)" % built.get("code", ""))
	seeded = built.state
	seeded.buildings[-1].animals = ["hen_white"]   # SEN-C-816: built empty; Lv2's hen placed in it
	seeded.bag = {"crop_carrot": 3}
	seeded.bag_animals = {"coop": ["hen_brown", "hen_white"]}
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	local._save(seeded, 3)
	var store := FlakyStore.new(local)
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
	farming.bag_seen_path = DIR.path_join("bag_seen.json")
	farming.blueprints_seen_path = DIR.path_join("blueprints_seen.json")
	_write(farming.bag_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	_write(farming.blueprints_seen_path, {str(raw.block_id): farming.kept_blueprints()})
	farming.set_blueprints_ready(0)
	_check(farming.animals_new == 1 and farming._bar.blueprints == 1, "the hens are new: the Bag end's disc counts 1 (%d)" % farming._bar.blueprints)
	farming._bar.bag_requested.emit()
	await create_timer(0.5).timeout
	var page = farming.animals_page
	_check(farming.bag_page == "Animals" and page != null, "the Bag end opens on Animals (new animals)")
	_check(farming._bar.blueprints == 0, "open: the disc goes")
	var coop: int = int(page.model.houses[0].id)
	_check(page.bag_slots.coop.item.qty == 2 and page.bag_slots.coop.is_new and page.house_slots.has(coop), "x2 with the new dot, the coop below")
	# Drag a hen onto the coop.
	var from: Vector2 = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, 30))
	await _frames(2)
	page.move(_at(page.house_slots[coop]))
	page.up(_at(page.house_slots[coop]))
	await create_timer(0.3).timeout
	var saved: Dictionary = local.read().farm
	_check(saved.buildings[1].animals == ["hen_white", "hen_brown"] and saved.get("bag_animals", {}) == {"coop": ["hen_white"]},
		"placed: the brown hen (first in) is in the coop, saved (%s / %s)" % [saved.buildings[1].animals, saved.get("bag_animals")])
	_check(farming._toast.current_text() == "Chicken placed in Coop", "`Chicken placed in Coop` (%s)" % farming._toast.current_text())
	_check(page.pending.is_empty() and page.bag_slots.coop.item.qty == 1 and page.house_slots[coop].get_parent().get_node("Line").text == "Lv 1 · 2/6",
		"the page follows the save: x1, Lv 1 · 2/6")
	# A failed send: the hen back in the bag, a line to try again.
	store.refuse = true
	from = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, 30))
	await _frames(2)
	page.move(_at(page.house_slots[coop]))
	page.up(_at(page.house_slots[coop]))
	await create_timer(0.3).timeout
	_check(farming._toast.current_text() == "Couldn't place. Try again." and page.pending.is_empty() and page.bag_slots.coop.item.qty == 1,
		"failed: `Couldn't place. Try again.`, the hen still in the bag")
	store.refuse = false
	# Open the coop, drag its last hen up into In Bag.
	page.down(_at(page.house_slots[coop]))
	page.up(_at(page.house_slots[coop]))
	await _frames(4)
	from = _at(page.resident_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, -30))
	await _frames(2)
	page.move(_at(page.upper))
	page.up(_at(page.upper))
	await create_timer(0.3).timeout
	saved = local.read().farm
	_check(saved.buildings[1].animals == ["hen_white"] and saved.get("bag_animals", {}) == {"coop": ["hen_white", "hen_brown"]},
		"taken back: the coop's last hen into the bag (%s)" % [saved.get("bag_animals")])
	_check(farming._toast.current_text() == "Chicken moved to Bag", "`Chicken moved to Bag` (%s)" % farming._toast.current_text())
	farming.close_bag()
	await _frames(10)
	_check(farming._bar.blueprints == 0, "seen: no disc after the bag closed")
	scene.queue_free()
	await _frames(4)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	DirAccess.remove_absolute(DIR)

func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

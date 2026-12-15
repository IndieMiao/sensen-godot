extends SceneTree
## SEN-C-829 (final plan SEN-C-748 attachment-8902 §11 R37): the card back on the farm after a while away. ParcelAway's count of
## what the farm made (crops, fruit, the bought parcel's line, animals, goods, the pier's traps), checked against what collecting
## it all puts in the bag (ParcelFarm.apply); nothing already ready before the mark, nothing under the rules' 30 minutes and
## nothing without a mark; the rows' fold past six. On the farm (dynamic_farm.tscn, the local save): entering it two hours after
## the mark shows the card (the level-up card's look, `While you were away`, a row per item, OK closes it), the time is marked
## then; back from the background (APPLICATION_RESUMED) sooner than 30 minutes nothing shows, later the card again; going to the
## background or another page over the farm marks the time. SEN-C-812: the farm's day ambience loops while it is up, out
## while another page covers it and in again on its return, gone with the farm.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_away_summary.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Away = preload("res://modules/dynamic_farm/parcel_away.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
## 2026-11-23 04:00 UTC.
const T0 := 1795406400000
const MIN := 60000
const HOUR := 3600000
var checks := 0
var failures := 0

class Router extends Node:
	var stack: Array = []
	var farm: Node
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else farm
	func push_instance(_path: String, _args := {}) -> Node: return null
	func pop_instance() -> void: pass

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

func _run() -> void:
	_rules()
	_matches_collecting()
	_since_the_mark()
	_bought_parcel()
	_rows()
	_record()
	await _farm()
	print("AWAY_SUMMARY_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The shipped 30 minutes; another or a malformed one in the rules.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.get("away") is Dictionary and int(rules.away.get("min_minutes", 0)) == 30 and Away.min_ms(rules) == 30 * MIN,
		"rules: away 30 minutes")
	_check(Away.min_ms({"away": {"min_minutes": 60}}) == HOUR and Away.min_ms({"away": {"min_minutes": 0}}) == 30 * MIN
		and Away.min_ms({}) == 30 * MIN, "rules: 60 read, 0 or none 30")

## A home farm: two ripe crops (one fertilized), a dry one, two eggs, a mill's four flour, a lemon tree and a trap, all ready
## after the mark. The card's counts are what collecting each puts in the bag.
func _farm_state() -> Dictionary:
	var s := ParcelFarm.empty_state()
	s.welcomed_at = T0 - 8 * 86400000
	s.level = 10
	s.energy = {"value": 200, "at": T0, "rested_on": null}
	s.bag = {"hoe_starter": 1}
	s.tilled = ["1,1", "1,2", "1,3"]
	s.crops = {"1,1": {"crop": "crop_carrot", "planted_at": T0 - HOUR, "watered_at": T0 - HOUR, "ripe_at": T0 + HOUR},
		"1,2": {"crop": "crop_pumpkin", "planted_at": T0 - HOUR, "watered_at": T0 - HOUR, "ripe_at": T0 + 2 * HOUR, "fertilized": true,
			"fertilizer_roll": 0},
		"1,3": {"crop": "crop_carrot", "planted_at": T0 - HOUR, "watered_at": null, "ripe_at": ParcelFarm.NEVER}}
	var rules := ParcelFarm.rules()
	s.buildings = [
		{"id": 2, "type": "mill", "model": "mill", "x": 10, "y": 0, "width": 3, "depth": 3, "rotation": 0, "built_at": 0,
			"jobs": [{"recipe": "wheat_flour", "count": 4, "seconds": 180, "start_at": T0 + 10 * MIN, "items": {"crop_wheat": 3}}]},
		{"id": 3, "type": "coop", "model": "chicken_yard", "x": 20, "y": 0, "width": 7, "depth": 5, "rotation": 0, "built_at": 0, "animals": ["chicken"]},
		{"id": 5, "type": "lemon_tree", "model": "lemon_tree", "x": 30, "y": 0, "width": 2, "depth": 2, "rotation": 0, "built_at": 0,
			"fruit_day": ParcelFarm.day_index(rules, T0)}]
	s.drops = [{"id": 1, "item": "egg", "amount": 1, "building": 3, "animal": 0, "spot": 0, "ready_at": T0 + 30 * MIN},
		{"id": 2, "item": "egg", "amount": 2, "building": 3, "animal": 0, "spot": 1, "ready_at": T0 + 5 * HOUR}]
	s.drop_seq = 2
	s.traps = [{"set_at": T0 - HOUR, "fish": ["fish_carp", "fish_carp", "fish_mullet"]}]
	return ParcelFarm.normalize(JSON.parse_string(JSON.stringify(s)))

func _total(made: Array) -> Dictionary:
	var out := {}
	for r: Array in made: out[r[0]] = int(out.get(r[0], 0)) + int(r[1])
	return out

func _matches_collecting() -> void:
	var rules := ParcelFarm.rules()
	var farm := _farm_state()
	_check(not farm.is_empty(), "the farm reads")
	var now := T0 + 30 * HOUR
	var made := Away.made(rules, farm, T0, now)
	var lemons := (ParcelFarm.fruits_hanging(rules, farm.buildings[2], now) - ParcelFarm.fruits_hanging(rules, farm.buildings[2], T0)) * 3
	_check(lemons > 0, "the lemon tree ripened while away (%d)" % lemons)
	var want := [["crop_pumpkin", 2], ["crop_carrot", 1], ["fruit_lemon", lemons], ["egg", 3], ["wheat_flour", 4], ["fish_carp", 2], ["fish_mullet", 1]]
	_check(made == want, "made: crops (the fertilized pumpkin 2, the dry carrot none), lemons, eggs, flour, fish in that order (%s)" % [made])
	var r := ParcelFarm.apply(rules, farm, [{"type": "harvest", "cell": "1,1"}, {"type": "harvest", "cell": "1,2"}, {"type": "pick_up", "drop": 1},
		{"type": "pick_up", "drop": 2}, {"type": "collect_goods", "building": 2}, {"type": "pick_fruit", "building": 5}, {"type": "collect_trap", "trap": 0}], now)
	_check(r.ok, "collecting it all is taken (%s)" % [r.get("code", "")])
	if not r.ok: return
	# A skill level reached on the way gives its gift too (R2, the 3 Lure Bait of Fishing Lv2): not something the farm made.
	var got := {}
	for item: String in r.state.bag: got[item] = int(r.state.bag[item]) - int(farm.bag.get(item, 0))
	var gifts := 0
	for up: Dictionary in Skills.level_ups(rules, farm, r.state, {}):
		for item: String in up.gifts:
			got[item] = int(got.get(item, 0)) - int(up.gifts[item])
			gifts += 1
	_check(gifts > 0, "a level gift came on the way (Fishing Lv2), and is not counted")
	for item: String in got.keys(): if got[item] == 0: got.erase(item)
	_check(got == _total(made), "the card's numbers are what collecting puts in the bag (%s, card %s)" % [got, _total(made)])

## Things ready before the mark are not counted again; under 30 minutes away, or with no mark, nothing.
func _since_the_mark() -> void:
	var rules := ParcelFarm.rules()
	var farm := _farm_state()
	var t := _total(Away.made(rules, farm, T0 + 3 * HOUR, T0 + 20 * HOUR))
	_check(not t.has("crop_carrot") and not t.has("crop_pumpkin") and not t.has("wheat_flour") and int(t.get("egg", 0)) == 2
		and int(t.get("fish_carp", 0)) == 2, "marked at 3 hours: the crops, the flour and the first egg were ready already (%s)" % t)
	_check(Away.made(rules, farm, T0 + HOUR - 29 * MIN, T0 + HOUR).is_empty(), "29 minutes away: nothing (the carrot ripe in them)")
	_check(_total(Away.made(rules, farm, T0 + 30 * MIN, T0 + HOUR)) == {"crop_carrot": 1},
		"30 minutes away: the carrot (the egg laid at the mark itself was there already)")
	_check(Away.made(rules, farm, -1, T0 + 20 * HOUR).is_empty(), "no mark (first time on this device): nothing")
	_check(Away.made(rules, farm, T0 + 10 * HOUR, T0 + 20 * HOUR).filter(func(r): return r[0] != "fruit_lemon").is_empty(),
		"with nothing becoming ready after the mark but the tree, only the tree")
	var job := {"id": 2, "type": "mill", "model": "mill", "x": 10, "y": 0, "width": 3, "depth": 3, "rotation": 0, "built_at": 0,
		"jobs": [{"recipe": "wheat_flour", "count": 5, "seconds": 180, "start_at": T0 - 6 * MIN, "items": {"crop_wheat": 3}}]}
	var half := ParcelFarm.empty_state()
	half.buildings = [job]
	_check(Away.made(rules, half, T0, T0 + 40 * MIN) == [["wheat_flour", 3]], "a batch half done at the mark: the three made after it")

## A bought parcel: its line made while away, as collect_line gives it; the pier's traps go with the person and are told on the
## first parcel only.
func _bought_parcel() -> void:
	var rules := ParcelFarm.rules()
	var s := ParcelFarm.empty_state()
	s.welcomed_at = T0 - 8 * 86400000
	s.bought = {"nth": 1, "at": T0 - 10 * 86400000, "cells": 200, "paid": {"coins": 0, "items": {}}, "line": "crab_pots", "line_at": T0 - 12 * HOUR,
		"carry": 40}
	s.traps = [{"set_at": T0 - HOUR, "fish": ["fish_carp", "fish_carp", "fish_mullet"]}]
	var farm := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(s)))
	var made := Away.made(rules, farm, T0, T0 + 20 * HOUR)
	_check(made.size() == 1 and made[0][0] == "crab" and int(made[0][1]) > 0, "a bought parcel: its crabs, no fish (%s)" % [made])
	var r := ParcelFarm.apply(rules, farm, [{"type": "collect_line"}], T0 + 20 * HOUR)
	_check(r.ok and not made.is_empty() and int(r.state.bag.get("crab", 0)) == int(made[0][1]), "collect_line gives the card's crabs")
	_check(Away.made(rules, farm, T0, T0 + 9 * HOUR).is_empty(), "the line's day not done: nothing")

## Past six items the sixth row is the rest's sum.
func _rows() -> void:
	var made := [["a", 5], ["b", 4], ["c", 3], ["d", 2], ["e", 2], ["f", 1], ["g", 1], ["h", 7]]
	_check(Away.rows(made) == [["a", 5], ["b", 4], ["c", 3], ["d", 2], ["e", 2], [Away.OTHER, 9]], "rows: five and Other items 9")
	_check(Away.rows(made.slice(0, 6)) == made.slice(0, 6), "rows: six as they are")

func _record() -> void:
	var path := "user://test_away_%d/away.json" % Time.get_ticks_usec()
	_check(Away.seen(path, "b1") == -1, "record: none yet")
	Away.mark(path, "b1", T0)
	Away.mark(path, "b2", T0 + 5)
	_check(Away.seen(path, "b1") == T0 and Away.seen(path, "b2") == T0 + 5, "record: per parcel")

## On the farm: entering, the app coming back and going to the background.
func _farm() -> void:
	var raw := Fixture.farm()
	var data := preload("res://modules/dynamic_farm/farm_data.gd").decode(raw)
	var dir := "user://test_away_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var block := _free_block(data)
	_check(block != Vector2i(-1, -1), "a free block on the fixture farm")
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.buildings = [{"id": 2, "type": "mill", "model": "mill", "x": block.x, "y": block.y, "width": 3, "depth": 3, "rotation": 0,
		"built_at": 0, "jobs": [{"recipe": "wheat_flour", "count": 3, "seconds": 180, "start_at": now - 40 * MIN, "items": {"crop_wheat": 3}},
			{"recipe": "corn_flour", "count": 1, "seconds": 300, "start_at": now - 20 * MIN, "items": {"crop_corn": 3}}]}]
	seeded.welcomed_at = now - 8 * 86400000
	seeded.bag = {"hoe_starter": 1}
	seeded.energy = {"value": 100, "at": now, "rested_on": null}
	seeded.grants = {"watering": now}
	seeded.level = 4
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 3, "farm": seeded}))
	file.close()
	# The scene's farm keeps its record in this test's directory (ParcelAway.record_path), marked two hours ago; the
	# device's own record (Away.PATH) is never touched.
	var record := dir.path_join("away.json")
	Away.record_path = record
	Away.mark(record, raw.block_id, now - 2 * HOUR)
	var store := LocalStore.new(raw.block_id, dir)
	var router := Router.new()
	RouterFixture.install(root, router)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	router.farm = scene
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 30.0), "own parcel opens")
	# SEN-C-812: the farm's day ambience loops from the moment the farm is up, at its row's level.
	var amb: SfxLoop = scene.ambience
	_check(amb != null and amb.get_parent() == scene and amb.sound == "amb_farm_day_loop" and amb.level == 1.0
		and amb.process_mode == Node.PROCESS_MODE_ALWAYS, "the farm up: its day ambience asked for, full")
	_check(amb != null and await _wait_for(func(): return amb.sounding() and amb.current() == 1.0, 2.0)
		and is_equal_approx(amb.get_child(0).volume_db, float(Sfx.row_of(&"amb_farm_day_loop").volume_db)),
		"the ambience sounds at the table's level")
	var farming: Node = scene.get_node("ParcelFarming")
	_check(farming.away_path == record, "the farm keeps its record where ParcelAway.record_path says")
	_check(await _wait_for(func(): return farming.loaded()), "the save is applied")
	_check(await _wait_for(func(): return farming.away_card != null), "two hours away: the card shows on entering")
	var card: UiRewardMoment = farming.away_card
	if card != null:
		_check(farming.energy_modal == "away" and card.event == "While you were away" and card.strip == "" and card.primary == "OK"
			and card.hero != null, "the card: While you were away, no subtitle (SEN-C-829#14), OK, the home over it")
		_check(card.rows.map(func(r): return [r.label, r.value]) == [["Wheat Flour", "×3"], ["Corn Flour", "×1"]] and card.rows[0].icon != null,
			"a row per item made, its icon and count (%s)" % [card.rows.map(func(r): return [r.label, r.value])])
		card.primary_pressed.emit()
		_check(farming.away_card == null and farming.energy_modal == "", "OK closes it")
		_check(int(farming.farm.bag.get("wheat_flour", 0)) == 0, "nothing is collected for the player")
	_check(absi(Away.seen(record, raw.block_id) - farming.server_now()) < 5000, "entering marks the time")
	# Back from the background 10 minutes after the mark: nothing; three hours after: the card again.
	Away.mark(record, raw.block_id, farming.server_now() - 10 * MIN)
	farming.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await process_frame
	_check(farming.away_card == null, "back from the background after 10 minutes: no card")
	Away.mark(record, raw.block_id, farming.server_now() - 3 * HOUR)
	farming.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await process_frame
	_check(farming.away_card != null, "back from the background after 3 hours: the card")
	farming.close_energy()
	Away.mark(record, raw.block_id, farming.server_now() - 3 * HOUR)
	farming.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(absi(Away.seen(record, raw.block_id) - farming.server_now()) < 5000, "going to the background marks the time")
	Away.mark(record, raw.block_id, farming.server_now() - 3 * HOUR)
	scene.suspend()
	_check(absi(Away.seen(record, raw.block_id) - farming.server_now()) < 5000, "another page over the farm marks the time")
	Away.mark(record, raw.block_id, farming.server_now() - 3 * HOUR)
	farming.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(farming.away_card == null, "the app coming back to another page over the farm: no card")
	_check(amb != null and amb.level == 0.0 and await _wait_for(func(): return not amb.sounding(), 2.0),
		"another page over the farm: the ambience fades out and stops")
	scene.resume()
	_check(amb != null and await _wait_for(func(): return amb.sounding() and amb.current() == 1.0, 2.0),
		"back on the farm: the ambience in again")
	farming.visiting = true
	Away.mark(record, raw.block_id, farming.server_now() - 3 * HOUR)
	farming.welcome_back()
	_check(farming.away_card == null, "on another's farm: never")
	farming.visiting = false
	scene.queue_free()
	await process_frame
	_check(not is_instance_valid(amb), "the farm gone: its ambience with it")
	await create_timer(0.1).timeout   # the audio server lets go of the stopped loop's playback
	Away.record_path = Away.PATH

func _free_block(data: Dictionary) -> Vector2i:
	var path := Space.protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 5:
			for dx in 3:
				var c := at + Vector2i(dx, dy - 2)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6: return at
	return Vector2i(-1, -1)

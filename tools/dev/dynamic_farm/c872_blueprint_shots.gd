extends SceneTree
## SEN-C-872 pictures: the bag's Blueprints page on a bought second parcel (no Cottage card: no Place, so no Build the
## server would refuse) and on the first parcel (its Cottage card placeable as before). Desktop frames by script, not
## device evidence; a 360 × 780 portrait window (fits a small desktop display).
##   godot --path . --resolution 360x780 --script res://tools/dev/dynamic_farm/c872_blueprint_shots.gd -- <empty dir>
## Writes C-872-blueprints-bought.png and C-872-blueprints-first.png, and prints each page's card types.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const BAG := {"hoe_starter": 1, "pail": 1, "rod_starter": 1, "seed_carrot": 3, "wood": 30, "stone": 30}

var out := ""

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("give <empty dir>")
		quit(2)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(300).timeout.connect(func():
		push_error("c872_blueprint_shots timed out")
		quit(1))
	UiMotion.reduced = true
	RouterFixture.install(root, Router.new())
	await _page("bought", true)
	await _page("first", false)
	quit(0)

## One parcel's save without a cottage (`bought`: a bought second parcel, SEN-C-779), its bag opened on Blueprints.
func _page(name: String, bought: bool) -> void:
	var raw := Fixture.farm()
	var dir := out.path_join("save-" + name)
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var store := LocalStore.new(raw.block_id, dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded: Dictionary = ParcelFarm.welcome(ParcelFarm.rules(), ParcelFarm.empty_state(), now - 86400000)
	seeded.bag = BAG.duplicate()
	seeded.level = 6
	seeded.coins = 5000
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	if bought:
		seeded.bought = {"nth": 1, "at": now - 86400000, "cells": 200, "paid": {"coins": 5000, "items": {}}, "line": "crab_pots",
			"line_at": now, "carry": 0}
	store._save(ParcelFarm.normalize(JSON.parse_string(JSON.stringify(seeded))), 3)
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
	farming.bag_seen_path = dir.path_join("bag_seen.json")
	farming.blueprints_seen_path = dir.path_join("blueprints_seen.json")
	print("C872 %s bought=%s cards=%s placeable=%d" % [name, ParcelFarm.bought(farming.farm),
		scene.book_entries().map(func(e): return "%s:%s" % [e.type, e.reason if e.reason != "" else "Place"]), scene.placeable_count()])
	scene.open_book()
	await _frames(40)
	await _shot(name)
	print("C872 %s cottage placement starts=%s" % [name, scene.begin_placement("cottage")])
	scene.queue_free()
	await _frames(4)

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null: image.save_png(out.path_join("C-872-blueprints-%s.png" % name))

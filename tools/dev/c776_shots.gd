extends SceneTree
## SEN-C-776 review captures, drawn by the product code against a local stand-in of the server's save (a scratch store;
## nothing goes to a server): Scott's greeting at Lv1 and Lv3 (the barn's and the pen's Take keys, Upgrade Farm, Expand
## Land), the land sheet ready at Lv2 and short at Lv3, every step bought, and in the farm scene the bag's Blueprints page
## (blueprints kept for good; the coop's second at ×1.25, `1 built`; the barn's Coins tile) and the arrange card (Move only).
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c776_shots.gd -- <out_dir>
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const T0 := 1795406400000
const H := 3600000
const PARCEL := "p-3512001"

var out := ""
var dir := "user://c776_shots_%d" % OS.get_process_id()
var Town: GDScript
var scene: Node

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c776_shots"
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

## A farm with the cottage at `level`, with `bag` and `coins`.
static func farm(level: int, bag: Dictionary, coins: int, extra := {}) -> Dictionary:
	var s := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": T0 - 86400000,
		"coins": 0, "sales": 3})
	s = ParcelFarm.apply(ParcelFarm.rules(), s, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	s.level = level
	s.bag = bag
	s.coins = coins
	s.merge(extra, true)
	return s

func _run() -> void:
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	await _scott("c776_scott_lv1", farm(1, {"wood": 20, "stone": 10}, 300), "")
	await _scott("c776_scott_lv3", farm(3, {"wood": 20, "stone": 10}, 700), "")
	await _scott("c776_land_lv2_ready", farm(2, {"wood": 20, "stone": 10}, 300), "land")
	await _scott("c776_land_lv3_short", farm(3, {"wood": 4, "stone": 10}, 120, {"land_steps": 1}), "land")
	await _scott("c776_land_all", farm(8, {}, 0, {"land_steps": 7}), "land")
	await _farm_scene()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	quit()

func _store(state: Dictionary) -> RefCounted:
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0 + H
	store._save(state, 4)
	return store

func _scott(name: String, state: Dictionary, sheet: String) -> void:
	var store := _store(state)
	var bg := ColorRect.new()
	bg.color = Color("#86a07a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var town: Control = Town.open(host, Town.CARPENTER, store, PARCEL, dir.path_join("met.json"))
	for i in 300:
		if not town.busy: break
		await process_frame
	await _frames(10)
	var keys: Array = town.keys.keys().map(func(k): return "%s(%s%s)" % [k, town.keys[k].text,
		", grey" if (town.keys[k] as UiCommandButton).is_unavailable() else ""])
	print("KEYS %s %s" % [name, keys])
	if sheet == "land": town.open_land()
	await create_timer(0.6).timeout
	await _frames(10)
	if town.land_sheet != null: print("LAND %s %s key=%s grey=%s" % [name, town.land_sheet.title.text, town.land_sheet.button.text,
		town.land_sheet.button.is_unavailable()])
	await _shot(name)
	town.close()
	host.queue_free()
	bg.queue_free()
	await _frames(4)
	for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))

## The fixture farm at Lv3 with the barn's blueprint claimed: the cottage, the coop and the well placed from the book; the
## bag's Blueprints page then shows the coop's second at ×1.25 (`1 built`), the barn with its Coins tile and the well; then
## the arrange mode's card for the well (Move only, no Store).
func _farm_scene() -> void:
	var raw: Dictionary = Fixture.farm()
	var store := LocalStore.new(raw.block_id, dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now, "barn_corn": now}
	seeded.level = 3
	seeded.coins = 300
	seeded.blueprints_claimed = {"barn": now}
	seeded.land_steps = 7
	seeded.bag = {"hoe_starter": 1, "pail": 1, "wood": 24, "stone": 14}
	store._save(seeded, 2)
	await _open(raw, store)
	var cleared := {}
	for anchor: Vector2i in scene.get_node("ParcelFarming")._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 3)
	await _close()
	await _open(raw, store)
	for type in ["cottage", "coop", "well"]: await _place(type)
	scene.open_book()
	await create_timer(1.0).timeout
	await _frames(20)
	for e: Dictionary in scene._book.entries:
		print("CARD %s count=%d reason=%s needs=%s" % [e.type, int(e.count), e.reason, e.materials.map(func(m): return "%s %d/%d" % [m.name, m.have, m.need])])
	await _shot("c776_blueprints_bag")
	scene._book.arrange_key.pressed.emit()
	await _frames(30)
	var arrange = scene._arrange
	var well := 0
	for b: Dictionary in scene.buildings_state():
		if b.type == "well": well = int(b.id)
	arrange.select(well)
	await _frames(30)
	print("ARRANGE demolish_key=%s move=%s" % [arrange.demolish_key != null, arrange.move_key != null])
	await _shot("c776_arrange_card")
	await _close()

func _open(raw: Dictionary, store: RefCounted) -> void:
	scene = (load("res://scenes/dynamic_farm/dynamic_farm.tscn") as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)

func _close() -> void:
	scene.queue_free()
	await _frames(4)

func _place(type: String) -> void:
	if not scene.book_open(): scene.open_book()
	await _frames(2)
	if scene._book == null or not scene._book.keys.has(type): return
	scene._book.keys[type].pressed.emit()
	await _frames(2)
	var p = scene._placement
	if p == null: return
	for i in 4:
		if p.reason == "": break
		p.turn()
	p._bar.confirmed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while (scene._placement != null or scene._sending) and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(5)

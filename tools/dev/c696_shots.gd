extends SceneTree
## SEN-C-696 review captures: the dynamic farm's Request Board with combo orders (2–8 kinds) and plain requests, drawn by
## the product code (parcel_town.gd → parcel_board.gd → UiBoardCard compact + UiNeedGrid) against a local stand-in of the
## server's save (a scratch store; nothing goes to a server):
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c696_shots.gd -- <out_dir>
## Each frame prints `ROW <frame> <request id> <height>` (logical px) and `COLS <frame> <grid width> <column width>`, and
## for every tile `TILE <frame> <name> <width> <stacked>`, to compare with the C-695 v7 design (attachment-8241 §4).

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const T0 := 1795406400000
const H := 3600000
const PARCEL := "p-3512001"

var out := ""
var dir := "user://c696_shots_%d" % OS.get_process_id()
var Town: GDScript

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c696_shots"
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

## A part of a combo order: template, item, count.
static func part(template: String, item: String, qty: int) -> Dictionary:
	return {"template": template, "item": item, "qty": qty}

const ALL8 := [["fresh_greens", "crop_carrot", 6], ["timber_run", "wood", 8], ["stone_order", "stone", 8], ["egg_basket", "egg", 4],
	["fresh_milk", "milk", 2], ["wool_bundle", "wool", 2], ["fresh_catch", "@common_fish", 5], ["home_cooking", "@dish_tier_1", 3]]
## The bag item standing for a part (fish and dishes: one of their group).
const STAND_IN := {"@common_fish": "fish_carp", "@dish_tier_1": "dish_herbal_tea"}

static func combo(kinds: Array, status: String) -> Dictionary:
	var parts := kinds.map(func(k): return part(k[0], k[1], k[2]))
	var total := 0
	for p in parts: total += int(p.qty)
	return {"id": 7, "template": "combo_order", "item": "@combo", "qty": total, "bonus": 40, "drawn_at": T0, "status": status, "parts": parts}

static func plain(id: int, template: String, item: String, qty: int, bonus: int, status: String) -> Dictionary:
	return {"id": id, "template": template, "item": item, "qty": qty, "bonus": bonus, "drawn_at": T0, "status": status}

## A farm with every building and both habits, its board `reqs` (top to bottom) and `bag`.
static func farm(reqs: Array, bag: Dictionary, today := {}) -> Dictionary:
	var s := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": T0})
	s.level = 4
	s.coins = 1240
	s.bag.merge(bag, true)
	s.buildings = [{"id": 2, "type": "coop", "model": "chicken_yard", "x": 10, "y": 10, "width": 7, "depth": 5, "rotation": 0, "built_at": T0,
		"animals": ["hen_white"]}]
	var slots := []
	for r in reqs: slots.append({"req": r, "refill_at": T0})
	s.board = {"slots": slots, "seq": 9, "day": null, "done_today": 0, "bonus_today": 0}
	s.board.merge(today, true)
	return s

## `have` of each kind: the first `full` kinds complete, the rest at `partial` of their count (rounded down).
static func bag_for(kinds: Array, full: int, partial := 0.5) -> Dictionary:
	var bag := {}
	for i in kinds.size():
		var k: Array = kinds[i]
		var item: String = STAND_IN.get(k[1], k[1])
		bag[item] = int(k[2]) if i < full else int(floor(float(k[2]) * partial))
	return bag

func _run() -> void:
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	var day := ParcelFarm.day_key(ParcelFarm.rules(), T0 + H)
	var milk := plain(3, "fresh_milk", "milk", 3, 20, "open")
	var frames := [
		["c696_n2_neither", farm([combo(ALL8.slice(0, 1) + ALL8.slice(3, 4), "accepted"), milk], {}), ""],
		["c696_n3_one", farm([combo(ALL8.slice(0, 3), "accepted"), milk], bag_for(ALL8.slice(0, 3), 1, 0.25)), ""],
		["c696_n4_open", farm([combo(ALL8.slice(0, 4), "open"), milk], bag_for(ALL8.slice(0, 4), 2)), ""],
		["c696_n5_all", farm([combo(ALL8.slice(0, 5), "accepted"), milk], bag_for(ALL8.slice(0, 5), 5)), ""],
		["c696_n6_capped", farm([plain(4, "fresh_catch", "@common_fish", 5, 10, "accepted"), combo(ALL8.slice(0, 6), "accepted")],
			bag_for(ALL8.slice(0, 6), 6).merged({"fish_carp": 3}), {"day": day, "done_today": 4, "bonus_today": 80}), ""],
		["c696_n7_some", farm([milk, combo(ALL8.slice(0, 7), "accepted")], bag_for(ALL8.slice(0, 7), 4)), ""],
		["c696_n8_some", farm([milk, combo(ALL8, "accepted")], bag_for(ALL8, 5)), ""],
		["c696_n8_max", farm([milk, combo(ALL8, "accepted")], bag_for(ALL8, 8)), ""],
		["c696_plain_long", farm([plain(4, "fresh_catch", "@common_fish", 5, 10, "accepted"), plain(5, "home_cooking", "@dish_tier_1", 3, 20, "open")],
			{"fish_carp": 3}), ""],
		["c696_plain_pair", farm([plain(1, "fresh_greens", "crop_carrot", 6, 10, "open"), plain(2, "egg_basket", "egg", 4, 20, "accepted")],
			{"crop_carrot": 6, "egg": 1}), ""],
		["c696_sheet_8", farm([milk, combo(ALL8, "accepted")], bag_for(ALL8, 5)), "7"],
		["c696_sheet_long", farm([plain(4, "fresh_catch", "@common_fish", 5, 10, "accepted"), milk], {"fish_carp": 3}), "4"],
	]
	for f in frames: await _frame(f[0], f[1], f[2])
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	quit()

func _frame(name: String, state: Dictionary, sheet: String) -> void:
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0 + H
	store._save(state, 4)
	var bg := ColorRect.new()
	bg.color = Color("#86a07a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var town: Control = Town.open(host, Town.BOARD, store, PARCEL, dir.path_join("met.json"))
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
		print("ROW %s %s %d" % [name, id, int(round(c.get_parent().size.y))])
	for g: UiNeedGrid in board.find_children("*", "UiNeedGrid", true, false):
		print("COLS %s %.1f %.1f" % [name, g.size.x, g.column_width()])
		for t: UiNeedTile in g.tiles():
			print("TILE %s %s %.1f %s" % [name, t.item_name, t.size.x, t.stacked()])
	await _shot(name)
	town.close()
	host.queue_free()
	bg.queue_free()
	await _frames(4)
	for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))

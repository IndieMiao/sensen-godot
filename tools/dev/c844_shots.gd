extends SceneTree
## SEN-C-844 review captures: the dynamic farm's Request Board with the day's daily order (`Daily Order`, owner SEN-Q-1363; the third row under
## the two slots' rows), drawn by the product code (parcel_town.gd → parcel_board.gd → UiBoardCard compact + UiNeedGrid) against a
## local stand-in of the server's save (a scratch store; nothing goes to a server). The daily orders are the ones the rules draw
## (ParcelFarm.view), not hand-written:
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c844_shots.gd -- <out_dir>
## Each frame prints `ROW <frame> <request id> <height>` and `ORDER <frame> <title> <reward> <key> <tiles>`.

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const T0 := 1795406400000
const H := 3600000
## Late morning of the 11-22 player day (it rolls over at T0 + 8 h), so the row reads `Ends in 13h`.
const NOW := T0 + 8 * H - 13 * H
const PARCEL := "p-3512001"

var out := ""
var dir := "user://c844_shots_%d" % OS.get_process_id()
var Town: GDScript

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c844_shots"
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

static func building(id: int, type: String) -> Dictionary:
	return {"id": id, "type": type, "model": type, "x": 4 + id * 4, "y": 30, "width": 3, "depth": 3, "rotation": 0, "built_at": NOW - 24 * H}

## A farm at `level` with `types` built (and a coop), the skills at `skill`, its board two plain requests; read as the server reads
## it at NOW, so the day's order is the rules' own draw.
static func farm(level: int, types: Array, skill: int) -> Dictionary:
	var rules := ParcelFarm.rules()
	var s := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": NOW - 24 * H})
	s.level = level
	s.coins = 1240
	s.buildings = [{"id": 2, "type": "coop", "model": "chicken_yard", "x": 10, "y": 10, "width": 7, "depth": 5, "rotation": 0, "built_at": NOW - 24 * H,
		"animals": ["hen_white"]}]
	for i in types.size(): s.buildings.append(building(5 + i, types[i]))
	if types.has("loom"): s.buildings.append({"id": 9, "type": "sheep_pen", "model": "sheep_pen", "x": 2, "y": 20, "width": 6, "depth": 6, "rotation": 0,
		"built_at": NOW - 24 * H, "animals": ["sheep"]})
	var xp := func(id: String) -> int: return 0 if skill <= 1 else int(rules.skills.list[id].xp[skill - 2])
	s.skills = {"xp": {"cooking": xp.call("cooking"), "crafting": xp.call("crafting"), "farming": xp.call("farming")}, "firsts": []}
	s.board = {"slots": [
		{"req": {"id": 1, "template": "fresh_greens", "item": "crop_carrot", "qty": 6, "bonus": 10, "drawn_at": NOW, "status": "open"}, "refill_at": NOW},
		{"req": {"id": 2, "template": "egg_basket", "item": "egg", "qty": 4, "bonus": 20, "drawn_at": NOW, "status": "accepted"}, "refill_at": NOW},
	], "seq": 2, "day": null, "done_today": 0, "bonus_today": 0}
	return ParcelFarm.view(rules, s, NOW)

## `have` of each of the daily order's kinds: the first `full` complete, the rest at half.
static func stock(s: Dictionary, full: int) -> Dictionary:
	var parts: Array = ParcelFarm.parts_of(s.board.daily_order.req)
	for i in parts.size():
		var p: Dictionary = parts[i]
		s.bag[p.item] = int(p.qty) if i < full else int(p.qty) / 2
	return s

func _run() -> void:
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	var day := ParcelFarm.day_key(ParcelFarm.rules(), NOW)
	var small := stock(farm(6, ["mill"], 1), 1)
	var big := stock(farm(8, ["mill", "oven", "loom"], 4), 99)
	big.bag["crop_carrot"] = 6
	big.board.merge({"day": day, "done_today": 6, "bonus_today": 100}, true)
	var tracked := stock(farm(6, ["mill"], 1), 99)
	tracked.board.daily_order.req.status = "accepted"
	var frames := [
		["c844_list_1kind", small, "", false],
		["c844_list_1kind_scrolled", small, "", true],
		["c844_list_3kinds_capped", big, "", true],
		["c844_sheet_daily_order", tracked, str(int(tracked.board.daily_order.req.id)), false],
	]
	for f in frames: await _frame(f[0], f[1], f[2], f[3])
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	quit()

func _frame(name: String, state: Dictionary, sheet: String, scrolled: bool) -> void:
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return NOW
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
	board.now_ms = func() -> int: return NOW
	if sheet != "":
		board.open_request(int(sheet))
		await _frames(10)
	if scrolled:
		var scroll := board.find_child("Scroll", true, false) as ScrollContainer
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
		await _frames(6)
	for id in board.cards:
		var c: UiBoardCard = board.cards[id]
		print("ROW %s %s %d" % [name, id, int(round(c.get_parent().size.y))])
	var w = board.farm.board.get("daily_order")
	if w is Dictionary and w.req != null and board.cards.has(int(w.req.id)):
		var d: Dictionary = board._shown[int(w.req.id)]
		print("ORDER %s %s | %s | %s grey=%s | %s" % [name, d.title, d.reward, d.command, d.reason != "",
			d.needs.map(func(n): return "%s %d/%d" % [n.name, n.have, n.need])])
	await _shot(name)
	town.close()
	host.queue_free()
	bg.queue_free()
	await _frames(4)
	for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))

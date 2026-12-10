extends SceneTree
## SEN-C-684 review pictures of Jasmine's counter and Scott's Animals / Kitchen Upgrades as the 336-wide modal panels of
## the SEN-C-682 design (D-1848: frames B–K for the counter, N–S for Scott's), drawn by the live code on the device stand-in
## save (no server, no map; the backdrop is the design's city-garden picture, not the outpost room). Each picture is
## 1080 × 2400 (360 × 800 logical, ×3; K, T and U are 360 × 640) with a caption strip under it naming the frame, the
## source and the commit. With no renderer (--headless) only the measurements are written. Not device evidence.
##   godot --path <project> --resolution 1080x2400 --script res://tools/dev/dynamic_farm/c684_shop_panel_shots.gd -- \
##     <empty out dir> <full commit SHA> "<source, e.g. desktop Godot 4.7.2 + xvfb>"
## Writes <out>/<frame>.png and <out>/measure.json (the panel's rect, hero, tag, ✕, rows and the toast, in logical px).
## SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-c684"
const T0 := 1795406400000
const SCALE := 3
const CAPTION_H := 96
const BAG := {"crop_carrot": 6, "crop_wheat": 10, "wood": 12, "stone": 8, "wild_herb": 3, "egg": 4, "fish_crucian": 2,
	"seed_carrot": 3, "hoe_starter": 1}
## SEN-C-688: three rows of sellable stacks in the counter's grid.
const BIG_BAG := {"crop_carrot": 6, "crop_wheat": 10, "crop_potato": 4, "crop_cabbage": 3, "crop_corn": 5, "crop_pumpkin": 2,
	"crop_pineapple": 1, "crop_sweet_potato": 3, "crop_strawberry": 4, "crop_melon": 1, "wood": 12, "wild_herb": 3, "stone": 8,
	"egg": 4, "milk": 2, "seed_carrot": 3}

var Town: GDScript
var out := ""
var sha := ""
var source := ""
var dir := ""
var met := ""
var view: SubViewport
var measures := {}
var rendering := true

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	sha = args[1] if args.size() > 1 else "(no SHA given)"
	source = args[2] if args.size() > 2 else "desktop Godot"
	rendering = DisplayServer.get_name() != "headless"
	dir = out.path_join("save")
	met = dir.path_join("met.json")
	DirAccess.make_dir_recursive_absolute(dir)
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	view = SubViewport.new()
	view.transparent_bg = false
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	_screen(800)
	var back := TextureRect.new()
	back.texture = load("res://assets/ui/backgrounds/city-garden.png")
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stage := Control.new()
	stage.name = "Stage"
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(back)
	view.add_child(stage)
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0
	var town: Control

	# B main: the shelf (seeds), the bag, the carrot picked; C a Sell All under way
	_save(store, {"bag": BAG})
	town = await _counter(stage, store)
	town.counter.grid.select("crop_carrot")
	await _wait(0.4)
	await _shot("B_main_carrot", town)
	town.sell("crop_carrot", 6)
	await _wait(0.18)
	await _shot("C_sold_all_in_flight", town)
	await _close(town)
	# D tackle on the shelf (after the pier), scrolled to it
	_save(store, {"bag": BAG.merged({"rod_starter": 1}), "level": 3, "coins": 640,
		"fishing": {"gifted_at": T0 - 86400000, "bought": {"day": ParcelFarm.day_key(ParcelFarm.rules(), T0), "counts": {"bait_worm": 12}}}})
	town = await _counter(stage, store)
	town.counter.shelf_scroll.scroll_vertical = 100000
	await _wait(0.2)
	await _shot("D_shelf_tackle", town)
	await _close(town)
	# E nothing to sell
	_save(store, {"bag": {"seed_carrot": 3, "hoe_starter": 1}})
	town = await _counter(stage, store)
	await _shot("E_nothing_to_sell", town)
	await _close(town)
	# F short of coins, a farm level's key
	_save(store, {"bag": BAG, "coins": 5, "level": 1})
	town = await _counter(stage, store)
	town.counter.grid.select("wood")
	town.counter.shelf_scroll.scroll_vertical = 58
	await _wait(0.4)
	await _shot("F_need_coins_level", town)
	await _close(town)
	# G bait sold out today
	_save(store, {"bag": BAG.merged({"rod_starter": 1, "rod_reed": 1}), "level": 4, "coins": 900,
		"fishing": {"gifted_at": T0 - 86400000, "bought": {"day": ParcelFarm.day_key(ParcelFarm.rules(), T0), "counts": {"bait_worm": 30}}}})
	town = await _counter(stage, store)
	town.counter.shelf_scroll.scroll_vertical = 100000
	await _wait(0.2)
	await _shot("G_sold_out_today", town)
	await _close(town)
	# H bought: the toast under the panel's foot, the row's Bag ×6, the coins rolled down
	_save(store, {"bag": BAG})
	town = await _counter(stage, store)
	town.buy("seed_carrot", 3)
	await _wait(1.0)
	await _shot("H_bought_seeds", town)
	await _close(town)
	# I the save changed; J any other failure (the toast over the picked card)
	_save(store, {"bag": BAG})
	town = await _counter(stage, ConflictStore.new(store))
	town.counter.grid.select("crop_carrot")
	await _wait(0.4)
	town.sell("crop_carrot", 1)
	await _wait(0.6)
	await _shot("I_farm_updated", town)
	await _close(town)
	_save(store, {"bag": BAG})
	town = await _counter(stage, DownStore.new(store))
	town.counter.grid.select("crop_carrot")
	await _wait(0.4)
	town.sell("crop_carrot", 6)
	await _wait(0.6)
	await _shot("J_didnt_work", town)
	await _close(town)
	# K a short screen (360 × 640): the shelf 2½ rows, the grid gives way, the card stays on the screen
	_screen(640)
	_save(store, {"bag": BAG})
	town = await _counter(stage, store)
	town.counter.grid.select("crop_carrot")
	await _wait(0.4)
	await _shot("K_short_640", town)
	await _close(town)
	# SEN-C-688: three bag rows (15 sellable stacks), nothing picked, a toast. T on 360 × 640: no room under the foot or over
	# the band, the toast over the band. U opened on 360 × 800, the screen then cut to 640: the top kept, the toast 8 above
	# the band.
	_save(store, {"bag": BIG_BAG, "coins": 640})
	town = await _counter(stage, store)
	town.buy("seed_wheat", 1)
	await _wait(1.0)
	await _shot("T_short_640_toast_over_band", town)
	await _close(town)
	_screen(800)
	_save(store, {"bag": BIG_BAG, "coins": 640})
	town = await _counter(stage, store)
	_screen(640)
	await _wait(0.3)
	town.buy("seed_wheat", 1)
	await _wait(1.0)
	await _shot("U_cut_640_toast_above_band", town)
	await _close(town)
	_screen(800)

	# Scott: Animals (N, O, P, Q, R) and Kitchen Upgrades (S)
	var built := [_coop(2), _barn(1), _pen(6)]
	_save(store, {"buildings": built, "bag": {"crop_carrot": 12, "crop_corn": 4, "wild_herb": 3, "wood": 14, "stone": 12}, "coins": 640, "level": 3})
	town = await _scott(stage, store, "open_animals")
	await _shot("N_animals", town)
	await _close(town)
	_save(store, {"buildings": [_coop(6)], "bag": {"crop_carrot": 12}, "coins": 90, "level": 3})
	town = await _scott(stage, store, "open_animals")
	await _shot("O_animals_full_none_built", town)
	await _close(town)
	_save(store, {"buildings": built, "bag": {"crop_carrot": 12, "crop_corn": 14, "wild_herb": 3}, "coins": 640, "level": 3})
	var slow := SlowStore.new(store)
	town = await _scott(stage, slow, "open_animals")
	slow.hold = true
	town.animals_sheet.keys.coop.activated.emit()
	await _wait(0.2)
	await _shot("P_animals_buying", town)
	slow.hold = false
	await _wait(1.0)
	await _shot("Q_animals_bought", town)
	await _close(town)
	_save(store, {"buildings": built, "bag": {"crop_carrot": 12, "crop_corn": 14, "wild_herb": 3}, "coins": 640, "level": 3})
	town = await _scott(stage, DownStore.new(store), "open_animals")
	town.animals_sheet.keys.coop.activated.emit()
	await _wait(1.0)
	await _shot("R_animals_failed", town)
	await _close(town)
	var kitchen_built := built + [{"id": 4, "type": "cottage", "model": "cottage", "x": 10, "y": 10, "width": 3, "depth": 3, "rotation": 0, "built_at": T0}]
	_save(store, {"buildings": kitchen_built, "bag": {"wood": 14, "stone": 6}, "coins": 640, "level": 3})
	town = await _scott(stage, store, "open_kitchen")
	await _shot("S_kitchen", town)
	await _close(town)

	var f := FileAccess.open(out.path_join("measure.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"sha": sha, "source": source, "logical_width": 360, "scale": SCALE, "frames": measures}, "\t"))
	f.close()
	print("C684_SHOTS done ", out, " rendering=", rendering)
	quit()

## The phone: 360 wide, `h` high (logical), drawn ×3.
func _screen(h: int) -> void:
	view.size = Vector2i(360 * SCALE, h * SCALE)
	view.size_2d_override = Vector2i(360, h)
	view.size_2d_override_stretch = true

func _save(store: RefCounted, extra: Dictionary) -> void:
	var raw := {"v": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": T0 - 86400000, "coins": 214, "sales": 3, "gathered": {}, "blueprints_claimed": {"coop": T0 - 3600000},
		"energy": {"value": 200, "at": T0, "rested_on": null}, "drops": [], "drop_seq": 0, "level": 2, "requests_done": 0}
	for k in extra: raw[k] = extra[k]
	store._save(ParcelFarm.normalize(raw), 1)

func _counter(stage: Control, store: RefCounted) -> Control:
	var town: Control = Town.open(stage, Town.MARKET, store, PARCEL, met)
	await _wait(0.5)
	town.open_counter()
	await _wait(0.8)   # the greeting's M-05, the panel's M-04 80 later, M-06
	return town

func _scott(stage: Control, store: RefCounted, open: StringName) -> Control:
	var town: Control = Town.open(stage, Town.CARPENTER, store, PARCEL, met)
	await _wait(0.5)
	town.call(open)
	await _wait(0.8)
	return town

func _close(town: Control) -> void:
	town.close()
	await _wait(0.2)

func _wait(secs: float) -> void:
	await create_timer(secs).timeout
	await process_frame

func _coop(n: int) -> Dictionary:
	return {"id": 1, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 1, "built_at": T0,
		"animals": ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown"].slice(0, n)}

func _barn(n: int) -> Dictionary:
	var herd: Array = []
	for i in n: herd.append("cow")
	return {"id": 2, "type": "barn", "model": "cow_barn", "x": 30, "y": 20, "width": 11, "depth": 6, "rotation": 0, "built_at": T0,
		"animals": herd, "cutouts": [[0, 0, 2, 2]]}

func _pen(n: int) -> Dictionary:
	var herd: Array = []
	for i in n: herd.append("sheep")
	return {"id": 3, "type": "sheep_pen", "model": "sheep_pen", "x": 20, "y": 30, "width": 6, "depth": 6, "rotation": 0, "built_at": T0,
		"animals": herd}

## The frame's picture with its caption strip, and its measurements (logical px).
func _shot(frame: String, town: Control) -> void:
	measures[frame] = _measure(town)
	if not rendering: return
	await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	var cap := await _caption("%s · %s · %s · %s" % ["SEN-C-688" if frame.begins_with("T_") or frame.begins_with("U_") else "SEN-C-684",
		frame, source, sha])
	var sheet := Image.create(img.get_width(), img.get_height() + cap.get_height(), false, Image.FORMAT_RGBA8)
	img.convert(Image.FORMAT_RGBA8)
	cap.convert(Image.FORMAT_RGBA8)
	sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	sheet.blit_rect(cap, Rect2i(Vector2i.ZERO, cap.get_size()), Vector2i(0, img.get_height()))
	sheet.save_png(out.path_join("%s.png" % frame))

func _caption(text: String) -> Image:
	var vp := SubViewport.new()
	vp.size = Vector2i(view.size.x, CAPTION_H)
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color("2b2823")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vp.add_child(bg)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", 22)
	l.add_theme_color_override(&"font_color", Color.WHITE)
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	l.position = Vector2(16, 8)
	l.size = Vector2(view.size.x - 32, CAPTION_H - 16)
	vp.add_child(l)
	root.add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img

func _measure(town: Control) -> Dictionary:
	var m := {}
	var panel: UiModalPanel = town.stack.drawer() as UiModalPanel
	if panel != null:
		var box: Rect2 = Rect2(panel.frame.position, panel.frame.size)
		m.panel = _r(box)
		m.hero = _r(Rect2(box.position + panel.hero_rect().position, panel.hero_rect().size))
		m.tag = _r(Rect2(box.position + panel.tag().position, panel.tag().size))
		m.tag_text = panel.tag().text
		m.close = _r(Rect2(box.position + panel.close_button().position, panel.close_button().size))
		m.body = _r(Rect2(panel.body.get_global_rect().position - panel.get_global_rect().position, panel.body.size))
	var c = town.counter
	if c != null and is_instance_valid(c):
		m.keeper_bar = _r(_local(c, c.keeper_bar))
		m.coins = _r(_local(c, c.coins))
		m.shelf = _r(_local(c, c.shelf_scroll))
		m.shelf_rows = c.shelf_rows(c.shelf_ids().size())
		m.row_h = c.ROW_H
		m.grid = _r(_local(c, c.scroll_part()))
		if c.sheet.is_visible_in_tree(): m.picked_card = _r(_local(c, c.sheet))
	if town.toast.current_text() != "":
		m.toast = _r(town.toast._panel.get_global_rect())
		m.toast_text = town.toast.current_text()
	return m

func _local(panel: Control, c: Control) -> Rect2:
	return Rect2(c.get_global_rect().position - panel.get_global_rect().position, c.size)

func _r(r: Rect2) -> Array:
	return [snappedf(r.position.x, 0.1), snappedf(r.position.y, 0.1), snappedf(r.size.x, 0.1), snappedf(r.size.y, 0.1)]

class SlowStore extends RefCounted:
	var inner: RefCounted
	var hold := false
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary: return inner.read()
	func send(base_version: int, commands: Array) -> Dictionary:
		var tree := Engine.get_main_loop() as SceneTree
		while hold: await tree.process_frame
		return inner.send(base_version, commands)

class DownStore extends RefCounted:
	var inner: RefCounted
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary: return inner.read()
	func send(_base_version: int, _commands: Array) -> Dictionary: return {"ok": false, "code": "NETWORK", "index": 0}

class ConflictStore extends RefCounted:
	var inner: RefCounted
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary: return inner.read()
	func send(_base_version: int, _commands: Array) -> Dictionary:
		var r: Dictionary = inner.read()
		return {"ok": false, "code": "VERSION_CONFLICT", "index": 0, "farm": r.get("farm"), "farm_version": r.get("farm_version")}

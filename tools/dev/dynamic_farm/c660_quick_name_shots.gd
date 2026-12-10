extends SceneTree
## SEN-C-660 review pictures and measurements of the farm's frosted quick bar (UiQuickBar(true)) with one- and two-line
## item names, drawn by the live UiItemCell at 360 logical wide ×3 (1080 px, the Android phones' width) on a plain grass
## backdrop. Not device evidence. Each row is the bar with four items; the sheet has a caption strip naming the source
## and the commit. Ink is measured per cell by drawing it with and without each part (icon, name, quantity).
##   godot --path <project> --resolution 1080x1200 --script res://tools/dev/dynamic_farm/c660_quick_name_shots.gd -- \
##     <empty out dir> <full commit SHA> "<source, e.g. desktop Godot 4.7.2 + xvfb>" [<an earlier out dir to compare>]
## Writes <out>/bars.png, <out>/cells/<n>.png (each slot, ×3), <out>/measure.json (logical px from the cell's surface
## top: icon box and ink, name ink and lines, quantity ink, the gaps between them) and, given an earlier out dir,
## <out>/compare.json: per slot, how many pixels differ from the same slot there.
## SENSEN_OFFLINE=1 keeps Net from signing in.
const SCALE := 3
const ROW_H := 100
const CAPTION_H := 96
const ROWS := [
	["hoe_starter", "pail", "crop_carrot", "crop_corn"],
	["wild_herb", "crop_sweet_potato", "seed_sweet_potato", "crop_strawberry"],
	["crop_wheat", "crop_potato", "seed_strawberry", "drink_coffee"],
	["zh:新手锄", "zh:野香草", "zh:甘薯", "zh:小萝卜种子"],
]
## The row whose first slot is drawn selected (the gold outline, the surface lifted 4).
const SELECTED_ROW := 1

var Items: GDScript
var view: SubViewport
var rendering := true

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var sha: String = args[1] if args.size() > 1 else "(no SHA given)"
	var source: String = args[2] if args.size() > 2 else "desktop Godot"
	var earlier: String = args[3] if args.size() > 3 else ""
	rendering = DisplayServer.get_name() != "headless"
	Items = load("res://modules/dynamic_farm/parcel_items.gd")
	DirAccess.make_dir_recursive_absolute(out.path_join("cells"))
	var h := ROW_H * ROWS.size()
	view = SubViewport.new()
	view.size = Vector2i(360 * SCALE, h * SCALE)
	view.size_2d_override = Vector2i(360, h)
	view.size_2d_override_stretch = true
	view.transparent_bg = false
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var stage := Control.new()
	stage.theme = UiKit.theme()
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("8fae6a")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(bg)
	view.add_child(stage)
	var cells: Array[UiItemCell] = []
	var keys: Array[String] = []
	for r in ROWS.size():
		var bar := UiQuickBar.new(true)
		bar.bag_icon = UiArt.bag_end()
		bar.position = Vector2((360 - UiTokens.SIZE_QUICK_BAR_W) * 0.5, r * ROW_H + 16)
		bar.size = Vector2(UiTokens.SIZE_QUICK_BAR_W, UiTokens.SIZE_QUICK_SLOT_H)
		stage.add_child(bar)
		var slots := []
		for key: String in ROWS[r]:
			var zh := key.begins_with("zh:")
			var id := "zh_%d" % slots.size() if zh else key
			var icon_id: String = ["hoe_starter", "wild_herb", "crop_sweet_potato", "seed_carrot"][slots.size()] if zh else key
			slots.append({"id": id, "title": key.trim_prefix("zh:") if zh else Items.name_of(key), "icon": Items.icon_of(icon_id), "quantity": 1})
			keys.append(key)
		bar.slots = slots
		if r == SELECTED_ROW: bar.selected = str(slots[0].id)
		cells.append_array(bar.cells())
	for _i in 6: await process_frame
	var m := {"source": source, "sha": sha, "scale": SCALE, "cells": {}}
	for i in cells.size():
		m.cells[keys[i]] = await _measure(cells[i], out.path_join("cells/%02d.png" % i))
	if rendering:
		await RenderingServer.frame_post_draw
		var img := view.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		var cap := await _caption("SEN-C-660 · farm quick bar, one- and two-line names · %s · %s" % [source, sha])
		var sheet := Image.create(img.get_width(), img.get_height() + cap.get_height(), false, Image.FORMAT_RGBA8)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
		sheet.blit_rect(cap, Rect2i(Vector2i.ZERO, cap.get_size()), Vector2i(0, img.get_height()))
		sheet.save_png(out.path_join("bars.png"))
	_write(out.path_join("measure.json"), m)
	if earlier != "" and rendering:
		var diff := {}
		for i in cells.size():
			var a := Image.load_from_file(out.path_join("cells/%02d.png" % i))
			var b := Image.load_from_file(earlier.path_join("cells/%02d.png" % i))
			diff[keys[i]] = _differing(a, b)
		_write(out.path_join("compare.json"), diff)
	quit()

func _measure(cell: UiItemCell, png: String) -> Dictionary:
	var surface: Panel = cell._surface
	var top := surface.position.y
	var icon: TextureRect = cell._icon
	var name_label: Label = cell._name
	var d := {"title": cell.title, "shown": name_label.text, "lines": name_label.get_line_count(),
		"quick_lines": UiItemCell.quick_lines(name_label.text), "style": String(name_label.theme_type_variation),
		"line_spacing": name_label.get_theme_constant(&"line_spacing"), "surface_top": top,
		"icon_box": [icon.position.y + _y(icon.get_parent(), surface), icon.position.y + icon.size.y + _y(icon.get_parent(), surface)]}
	if not rendering: return d
	var full := await _grab(cell)
	full.save_png(png)
	for part in ["icon", "name", "qty"]:
		var node: CanvasItem = icon if part == "icon" else name_label if part == "name" else cell._qty
		node.self_modulate.a = 0.0
		var without := await _grab(cell)
		node.self_modulate.a = 1.0
		var ink := _ink(full, without)
		if not ink.is_empty():
			ink[1] = snappedf(ink[1] - top, 0.01)
			ink[3] = snappedf(ink[3] - top, 0.01)
		d[part + "_ink"] = ink
	if d.name_ink.is_empty(): return d
	d.gap_icon_box_to_name = snappedf(d.name_ink[1] - d.icon_box[1], 0.01)
	if not d.icon_ink.is_empty(): d.gap_icon_ink_to_name = snappedf(d.name_ink[1] - d.icon_ink[3], 0.01)
	if not d.qty_ink.is_empty(): d.gap_name_to_qty = snappedf(d.qty_ink[1] - d.name_ink[3], 0.01)
	return d

## y of `node` in `surface`'s space.
static func _y(node: Control, surface: Control) -> float:
	var y := 0.0
	while node != surface and node != null:
		y += node.position.y
		node = node.get_parent() as Control
	return y

func _grab(cell: UiItemCell) -> Image:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var r := cell.get_global_rect()
	return view.get_texture().get_image().get_region(Rect2i(Vector2i(r.position * SCALE), Vector2i(r.size * SCALE)))

## [left, top, right, bottom] in logical px of the pixels that differ between the two pictures, [] when none do.
static func _ink(a: Image, b: Image) -> Array:
	var top := -1
	var bottom := -1
	var left := 1 << 20
	var right := -1
	for y in a.get_height():
		for x in a.get_width():
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.06:
				if top < 0: top = y
				bottom = y
				left = mini(left, x)
				right = maxi(right, x)
	if top < 0: return []
	return [snappedf(left / float(SCALE), 0.01), snappedf(top / float(SCALE), 0.01),
		snappedf((right + 1) / float(SCALE), 0.01), snappedf((bottom + 1) / float(SCALE), 0.01)]

static func _differing(a: Image, b: Image) -> int:
	if a == null or b == null or a.get_size() != b.get_size(): return -1
	var n := 0
	for y in a.get_height():
		for x in a.get_width():
			if a.get_pixel(x, y) != b.get_pixel(x, y): n += 1
	return n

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
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override(&"font_size", 26)
	l.add_theme_color_override(&"font_color", Color.WHITE)
	l.position = Vector2(24, 12)
	l.size = Vector2(view.size.x - 48, CAPTION_H - 24)
	vp.add_child(l)
	root.add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	vp.queue_free()
	return img

static func _write(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  "))
	f.close()

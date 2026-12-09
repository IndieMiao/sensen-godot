extends Node
## SEN-C-587：逐件量缩略图取景框有没有被粒子撑大，并把指定的件拍成对照图。
##
## 每个部件按 PartThumbnailer 的摆法上台（含穿上后的朝向、纯特效件的粒子面片），量两个包围盒：
## 只算网格的（mesh），和换装页一直用的、连粒子节点所在的点也算进去的（full）。取景只看包围盒 x/y 的长边，
## 所以写出两者长边之比 ratio，以及网格中心偏离画面中心多少（shift，以 full 取景半径为单位）。
## 输出 frames.csv（全部带粒子的件，不限槽位）；带 --sheet 时再把 --ids 点名的件（默认 ratio 超过
## PartThumbnailer.PARTICLE_STRETCH_LIMIT 的件）的换装页缩略图拼成一张 sheet.png，改前改后在两个提交上各跑一遍。
##
## 当主场景跑（AvatarRig 引用 autoload）。只量 CSV 可以 --headless；出图必须带窗口，Linux 无显示器时套 xvfb-run：
##   xvfb-run -a godot --path . --rendering-driver opengl3 res://tools/dev/thumb_frame_audit.tscn -- \
##     [--out=output/c587-frames] [--sheet] [--ids=backpack41,hairhat12]

const CELL := 128
const LABEL_H := 22
const COLS := 6

var _out := "output/c587-frames"
var _sheet := false
var _ids := PackedStringArray()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): _out = a.trim_prefix("--out=")
		elif a == "--sheet": _sheet = true
		elif a.begins_with("--ids="): _ids = a.trim_prefix("--ids=").split(",", false)
	if _sheet and DisplayServer.get_name() == "headless":
		printerr("--sheet needs a window: drop --headless (xvfb-run on Linux)")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var out_abs := ProjectSettings.globalize_path(_out) if _out.begins_with("res://") else _out
	DirAccess.make_dir_recursive_absolute(out_abs)
	var avatar: Node = get_node("/root/Avatar")
	var catalog: PartCatalog = avatar.catalog
	var rig: AvatarRig = avatar.create_rig()
	for c in rig.get_children():
		if c is RigActivity: c.free()
	add_child(rig)
	var thumber := PartThumbnailer.new()
	thumber.catalog = catalog
	add_child(thumber)
	await get_tree().process_frame
	thumber.skeleton = rig.skeleton

	var stage := Node3D.new()
	add_child(stage)
	var ids: Array = catalog.all_ids()
	ids.sort_custom(func(a, b): return String(a).naturalnocasecmp_to(String(b)) < 0)
	var csv := PackedStringArray(["slot,id,particles,mesh_long,full_long,ratio,shift,meshes_only"])
	var flagged := PackedStringArray()
	for id in ids:
		var meta: PartCatalog.AvatarPartMeta = catalog.part(id)
		var def := load(meta.res_path) as AvatarPartDef if meta != null else null
		if def == null: continue
		var node := thumber._build(def, thumber.slot_table.slot(meta.slot))
		if node == null: continue
		stage.add_child(node)
		await get_tree().process_frame
		PartThumbnailer.stand_in_effects(node)
		var particles := 0
		for p in node.find_children("*", "GeometryInstance3D", true, false):
			if (p is GPUParticles3D or p is CPUParticles3D) and (p as Node3D).is_visible_in_tree(): particles += 1
		if particles > 0:
			var full := PartThumbnailer.subject_box(stage)
			var mesh := PartThumbnailer.subject_box(stage, true)
			var full_long := maxf(full.size.x, full.size.y)
			var mesh_long := maxf(mesh.size.x, mesh.size.y)
			var shift := Vector2(mesh.get_center().x - full.get_center().x, mesh.get_center().y - full.get_center().y)
			var ratio := full_long / mesh_long if mesh_long > 0.0 else 0.0
			var used := thumber.frame_box(stage, meta.slot, String(id)).is_equal_approx(mesh) and not mesh.is_equal_approx(full)
			csv.append("%s,%s,%d,%.3f,%.3f,%.3f,%.3f,%s" % [meta.slot, id, particles, mesh_long, full_long, ratio,
				shift.length() / maxf(full_long * 0.5, 1e-6), used])
			if PartThumbnailer.particles_stretch(full, mesh): flagged.append(String(id))
		stage.remove_child(node)
		node.free()
	var f := FileAccess.open(out_abs.path_join("frames.csv"), FileAccess.WRITE)
	f.store_string("\n".join(csv) + "\n")
	f.close()
	print("%d parts with particles, %d stretched past %.2f: %s" % [csv.size() - 1, flagged.size(),
		PartThumbnailer.PARTICLE_STRETCH_LIMIT, ",".join(flagged)])
	if _sheet:
		await _write_sheet(thumber, catalog, _ids if not _ids.is_empty() else flagged, out_abs.path_join("sheet.png"))
	get_tree().quit(0)


## 换装页缩略图（透明底贴在浅底上），每格一件，标上部件 ID 和槽位。
func _write_sheet(thumber: PartThumbnailer, catalog: PartCatalog, ids: PackedStringArray, path: String) -> void:
	if ids.is_empty(): return
	var cells: Array[Image] = []
	for id in ids:
		var tex: Texture2D = await thumber.thumbnail(id)
		var img := Image.create_empty(CELL, CELL + LABEL_H, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.97, 0.96, 0.93))
		if tex != null:
			var t := tex.get_image()
			t.convert(Image.FORMAT_RGBA8)
			t.resize(CELL, CELL, Image.INTERPOLATE_BILINEAR)
			img.blend_rect(t, Rect2i(Vector2i.ZERO, t.get_size()), Vector2i(0, LABEL_H))
		var meta: PartCatalog.AvatarPartMeta = catalog.part(id)
		cells.append(await _label(img, "%s %s" % [id, meta.slot if meta else ""]))
	var rows := int(ceil(cells.size() / float(COLS)))
	var cols := mini(COLS, cells.size())
	var sheet := Image.create_empty(cols * CELL + (cols + 1) * 4, rows * (CELL + LABEL_H) + (rows + 1) * 4, false,
		Image.FORMAT_RGBA8)
	sheet.fill(Color(0.55, 0.55, 0.52))
	for i in cells.size():
		sheet.blit_rect(cells[i], Rect2i(Vector2i.ZERO, cells[i].get_size()),
			Vector2i(4 + (i % COLS) * (CELL + 4), 4 + (i / COLS) * (CELL + LABEL_H + 4)))
	sheet.save_png(path)
	print("sheet: %d parts -> %s" % [cells.size(), path])


func _label(cell: Image, text: String) -> Image:
	var vp := SubViewport.new()
	vp.size = Vector2i(cell.get_width(), LABEL_H)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var bg := ColorRect.new()
	bg.color = Color(0.97, 0.96, 0.93)
	bg.size = Vector2(vp.size)
	vp.add_child(bg)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(0.15, 0.17, 0.18))
	l.position = Vector2(4, 2)
	vp.add_child(l)
	add_child(vp)
	await RenderingServer.frame_post_draw
	var strip := vp.get_texture().get_image()
	strip.convert(Image.FORMAT_RGBA8)
	cell.blit_rect(strip, Rect2i(Vector2i.ZERO, strip.get_size()), Vector2i.ZERO)
	vp.queue_free()
	return cell

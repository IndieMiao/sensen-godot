extends Node
## SEN-C-570：逐件核对包类部件穿上后挂在身前还是身后，以及缩略图拍到的是哪一面。
##
## 每个部件一格、四张图：① 缩略图（PartThumbnailer 按槽位表取景，即换装页看到的）② 缩略图强制正面
## ③ 缩略图强制身后 ④ 穿在默认人物上从正面看 ⑤ 从背后看。另写一份 CSV：部件穿上后（静止姿势）包围盒中心相对
## Chest_M 的前后位置 dz（角色面朝 +Z，负数在身后），据此分出 front / back / middle。
## SEN-C-571 起三种缩略图都把部件按人物骨架上的挂法摆好再拍（PartThumbnailer.skeleton）；改前改后对照在两个提交上各跑一遍。
## 部件含资源包里未上架的件（换装页商店卖的就是它们），NPC 专用件和 denylist 不在目录里。
##
## 当主场景跑（--script 模式下脚本先于 autoload 编译，AvatarRig 引用的 AppRouter 还不存在）。
## 必须带窗口跑（headless 渲不出图）；Linux 无显示器时套 xvfb-run：
##   xvfb-run -a godot --path . --rendering-driver opengl3 res://tools/dev/bag_orientation_sheet.tscn -- \
##     [--slots=backpack,shoulderBag,pocketBag,messengerBag] [--out=output/c570-bags]

const CELL := 128
const LABEL_H := 22
const COLS := 3
## |dz| 小于这个值算贴着身体两侧/正中（斜挎在侧面的包），不判前后。
const MIDDLE_DZ := 0.05

var _slots: PackedStringArray = ["backpack", "shoulderBag", "pocketBag", "messengerBag"]
var _out := "output/c570-bags"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--slots="): _slots = a.trim_prefix("--slots=").split(",", false)
		elif a.begins_with("--out="): _out = a.trim_prefix("--out=")
	if DisplayServer.get_name() == "headless":
		printerr("needs a window: drop --headless (xvfb-run on Linux)")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var out_abs := ProjectSettings.globalize_path(_out) if _out.begins_with("res://") else _out
	DirAccess.make_dir_recursive_absolute(out_abs)
	var avatar: Node = get_node("/root/Avatar")
	var catalog: PartCatalog = avatar.catalog

	var thumber := PartThumbnailer.new()
	thumber.catalog = catalog
	add_child(thumber)
	var front := PartThumbnailer.new()
	front.catalog = catalog
	front.slot_table = AvatarSlotTable.new()   # 没有任何槽位标记：全部正面取景（改动前的样子）
	add_child(front)
	var back := PartThumbnailer.new()
	back.catalog = catalog
	var all_back := AvatarSlotTable.new()
	for s in _slots:
		var d := AvatarSlotDef.new()
		d.slot_name = StringName(s)
		d.thumb_from_back = true
		all_back.slots.append(d)
	back.slot_table = all_back
	add_child(back)

	var vp := SubViewport.new()
	vp.size = Vector2i(CELL, CELL)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.msaa_3d = Viewport.MSAA_4X
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.86, 0.87, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	# 前后各一盏，背面不至于全黑。
	for yaw in [30.0, 210.0]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-35.0, yaw, 0.0)
		vp.add_child(light)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	var rig: AvatarRig = avatar.create_rig()
	for c in rig.get_children():
		if c is RigActivity: c.free()
	rig.assembler = AvatarAssemblerDirect.new()   # 每个槽位单独一个节点，能单独量穿上后的位置
	vp.add_child(rig)
	await get_tree().process_frame
	for t in [thumber, front, back]:
		t.skeleton = rig.skeleton
	var chest_z := rig.skeleton.get_bone_global_rest(rig.skeleton.find_bone("Chest_M")).origin.z

	var csv := PackedStringArray(["slot,id,attach,pack,center_x,center_y,center_z,dz,side,thumb_side"])
	var failed := 0
	for slot in _slots:
		var ids: Array = []
		for id in catalog.all_ids():
			var meta: PartCatalog.AvatarPartMeta = catalog.part(id)
			if meta != null and meta.slot == StringName(slot): ids.append(String(id))
		ids.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
		if ids.is_empty():
			printerr("no parts for slot " + slot)
			continue
		var cells: Array[Image] = []
		var counts := {front = 0, back = 0, middle = 0, missing = 0}
		for id in ids:
			var meta: PartCatalog.AvatarPartMeta = catalog.part(id)
			var config: AvatarConfig = avatar.slot_table.default_config()
			config.slots[StringName(slot)] = id
			rig.apply_config(config)
			var waited := 0
			while rig.is_busy() and waited < 900:
				await get_tree().process_frame
				waited += 1
			await get_tree().process_frame
			var worn := rig.skeleton.get_node_or_null("socket_%s" % slot)
			if worn == null: worn = rig.skeleton.get_node_or_null("mesh_%s" % slot)
			var side := "missing"
			var center := Vector3.ZERO
			if worn != null:
				var box := DressingCamera.merged_aabb(worn)
				center = box.get_center()
				var dz := center.z - chest_z
				side = "middle" if absf(dz) < MIDDLE_DZ else ("back" if dz < 0.0 else "front")
			counts[side] += 1
			var thumb_side := "back" if thumber.shows_back(StringName(slot), id) else "front"
			csv.append("%s,%s,%s,%s,%.3f,%.3f,%.3f,%.3f,%s,%s" % [slot, id, meta.attach, meta.pack,
				center.x, center.y, center.z, center.z - chest_z, side, thumb_side])
			var views: Array[Image] = []
			for t in [thumber, front, back]:
				var tex: Texture2D = await t.thumbnail(id)
				views.append(_fit(tex.get_image() if tex != null else null))
			var focus := Vector3(0.0, clampf(center.y, 0.6, 1.5), 0.0)
			for z in [2.6, -2.6]:
				cam.look_at_from_position(focus + Vector3(0.0, 0.1, z), focus, Vector3.UP)
				vp.render_target_update_mode = SubViewport.UPDATE_ONCE
				await RenderingServer.frame_post_draw
				views.append(_fit(vp.get_texture().get_image()))
			var cell := Image.create_empty(CELL * views.size(), CELL + LABEL_H, false, Image.FORMAT_RGBA8)
			cell.fill(Color(0.97, 0.96, 0.93))
			for i in views.size():
				cell.blend_rect(views[i], Rect2i(Vector2i.ZERO, views[i].get_size()), Vector2i(i * CELL, LABEL_H))
			cells.append(await _label(cell, "%s  %s  worn:%s  thumb:%s" % [id, meta.attach, side, thumb_side]))
		var cw := cells[0].get_width()
		var ch := cells[0].get_height()
		var rows := int(ceil(cells.size() / float(COLS)))
		var sheet := Image.create_empty(COLS * cw + (COLS + 1) * 6, rows * ch + (rows + 1) * 6, false, Image.FORMAT_RGBA8)
		sheet.fill(Color(0.55, 0.55, 0.52))
		for i in cells.size():
			sheet.blit_rect(cells[i], Rect2i(Vector2i.ZERO, cells[i].get_size()),
				Vector2i(6 + (i % COLS) * (cw + 6), 6 + (i / COLS) * (ch + 6)))
		var path := out_abs.path_join("%s.png" % slot)
		if sheet.save_png(path) != OK: failed += 1
		print("%s: %d parts %s -> %s" % [slot, ids.size(), str(counts), path])
	var f := FileAccess.open(out_abs.path_join("bags.csv"), FileAccess.WRITE)
	f.store_string("\n".join(csv) + "\n")
	f.close()
	get_tree().quit(1 if failed > 0 else 0)


## 缩成一格大小，统一成 RGBA8（透明底的缩略图贴在浅底上）。
func _fit(img: Image) -> Image:
	var out := Image.create_empty(CELL, CELL, false, Image.FORMAT_RGBA8)
	out.fill(Color(1, 1, 1, 1))
	if img == null or img.is_empty(): return out
	img.convert(Image.FORMAT_RGBA8)
	if img.get_size() != Vector2i(CELL, CELL):
		img.resize(CELL, CELL, Image.INTERPOLATE_BILINEAR)
	out.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	return out


## 把说明文字写进格子顶上那一条（CPU 栅格：在单独的 SubViewport 里放一个 Label）。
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
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.15, 0.17, 0.18))
	l.position = Vector2(6, 1)
	vp.add_child(l)
	add_child(vp)
	await RenderingServer.frame_post_draw
	var strip := vp.get_texture().get_image()
	strip.convert(Image.FORMAT_RGBA8)
	cell.blit_rect(strip, Rect2i(Vector2i.ZERO, strip.get_size()), Vector2i.ZERO)
	vp.queue_free()
	return cell

extends SceneTree
## SEN-C-322 review pictures (desktop render, not device evidence): three looks saved one after another through
## Avatar.save_outfit, each photographed by the real AvatarPhoto renderer (offscreen SubViewport, the HUD portrait's
## stage), then shown where the dynamic farm shows it: the clay HUD avatar (UiHudAvatar) and the map's account-chip disc
## (MapUi.avatar), next to the PNG itself. A fourth row is a fresh AvatarPhoto reading the last PNG back from disk, as
## after a restart (no rendering).
##   xvfb-run -a godot --path <project> --resolution 720x960 --script res://tools/dev/dynamic_farm/avatar_photo_shots.gd -- <empty out dir>
## Writes C-322_sheet.png, C-322_look<N>.png (the photos as stored) and C-322_report.json.
const MapUiScript := "res://scenes/dynamic_farm/map_ui.gd"
const HudScript := "res://scenes/ui_kit/ui_hud_avatar.gd"
var out := ""
var report := {"looks": []}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(240).timeout.connect(func():
		push_error("avatar_photo_shots timed out")
		quit(1))
	var avatar: Node = root.get_node("Avatar")
	avatar.user_id = "c322_shots"
	var Photo: GDScript = load("res://modules/avatar/avatar_photo.gd")
	var photo: Node = Photo.service()
	photo.dir = out.path_join("user_avatar")
	photo.load_saved()
	await _until(func(): return not photo.capturing() and photo.texture != null)
	var looks: Array = [{}, {"hairHat": 3, "cloth": 5}, {"hairHat": 1, "cloth": 2, "shoes": 4}]
	var MapUi: GDScript = load(MapUiScript)
	var sheet := VBoxContainer.new()
	sheet.add_theme_constant_override("separation", 16)
	var bg := ColorRect.new()
	bg.color = Color("F1F0D2")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	sheet.position = Vector2(24, 24)
	root.add_child(sheet)
	for i in looks.size():
		var config: AvatarConfig = avatar.slot_table.default_config()
		for slot in looks[i]:
			var parts: Array = avatar.catalog.parts_for_slot(StringName(slot))
			if parts.size() > int(looks[i][slot]): config.slots[StringName(slot)] = str(parts[int(looks[i][slot])].id)
		var before: int = photo.captures
		avatar.save_outfit(config)
		await _until(func(): return photo.captures > before and not photo.capturing())
		var stored := out.path_join("C-322_look%d.png" % (i + 1))
		var f := FileAccess.open(stored, FileAccess.WRITE)
		f.store_buffer(photo.png)
		f.close()
		var image: Image = photo.texture.get_image()
		report.looks.append({"slots": config.slots.duplicate(), "png_bytes": photo.png.size(), "size": [image.get_width(), image.get_height()],
			"source": photo.source(), "sha256": Photo._sha(photo.png)})
		var row := _row(photo.texture, MapUi)
		sheet.add_child(row)
		_pin(row, photo.texture, photo)
	# After a restart: a new service object reads the last PNG without rendering.
	var reread: Node = Photo.new()
	reread.dir = photo.dir
	reread.load_saved()
	report.restart = {"texture": reread.texture != null, "same_png": reread.png == photo.png, "captures": reread.captures}
	var last := _row(reread.texture, MapUi)
	sheet.add_child(last)
	_pin(last, reread.texture, photo)
	reread.free()
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-322_sheet.png"))
	report.window = DisplayServer.window_get_size()
	report.renderer = RenderingServer.get_current_rendering_method()
	report.adapter = RenderingServer.get_video_adapter_name()
	var rf := FileAccess.open(out.path_join("C-322_report.json"), FileAccess.WRITE)
	rf.store_string(JSON.stringify(report, "\t"))
	rf.close()
	print("AVATAR_PHOTO_SHOTS ", JSON.stringify(report))
	quit(0)

## One look: the stored photo (128), the dynamic farm's clay HUD avatar (52) and the map chip's disc.
func _row(texture: Texture2D, MapUi: GDScript) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var raw := TextureRect.new()
	raw.custom_minimum_size = Vector2(128, 128)
	raw.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	raw.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	raw.texture = texture
	var frame := Panel.new()
	frame.custom_minimum_size = Vector2(128, 128)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(1, 1, 1, 0.5)
	box.border_color = Color(0, 0, 0, 0.15)
	box.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", box)
	frame.add_child(raw)
	row.add_child(frame)
	var hud: Button = load(HudScript).new()
	hud.set("clay", true)
	var hud_box := CenterContainer.new()
	hud_box.custom_minimum_size = Vector2(64, 128)
	hud_box.add_child(hud)
	row.add_child(hud_box)
	var chip_box := CenterContainer.new()
	chip_box.custom_minimum_size = Vector2(48, 128)
	var disc: Control = MapUi.avatar(texture)
	var holder := Control.new()
	holder.custom_minimum_size = disc.custom_minimum_size
	holder.add_child(disc)
	chip_box.add_child(holder)
	row.add_child(chip_box)
	return row

## Pins a row's HUD avatar to that row's photo (it otherwise follows the newest one, as in the game).
func _pin(row: Control, texture: Texture2D, photo: Node) -> void:
	var hud: Node = row.get_child(1).get_child(0)
	if photo.changed.is_connected(hud._show_photo): photo.changed.disconnect(hud._show_photo)
	if texture != null: hud._show_photo(texture)

func _until(done: Callable) -> void:
	for i in 2400:
		if done.call(): return
		await process_frame

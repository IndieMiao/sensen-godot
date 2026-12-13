extends "res://tools/dev/dynamic_farm/style_shots.gd"
## C-787 (SEN-C-764, the character style test): the dressing room's fixed review pictures both character rounds
## (SEN-C-788, SEN-C-789) are judged on. The product scene (dressing_room.tscn) with the player in the default look,
## facing the camera, from the room's own framings: the whole figure and the three close ones a tab opens (head and
## hair, the top, the lower legs and shoes). No server, no sign-in, no shop.
##   tools/dev/dynamic_farm/dressing_shots.sh <new empty dir>
## which runs
##   godot --path . --rendering-method mobile --script res://tools/dev/dynamic_farm/dressing_shots.gd -- <new empty dir>
## Writes dress_1_full.png, dress_2_head.png, dress_3_top.png, dress_4_feet.png (1080×2400, the UI hidden: the room's
## floor shows where the sheet stands, below the row shots.json gives as sheet_top_px) and shots.json (each camera, the
## framing's box and the figure's rect in the picture, each picture's SHA-256), and prints STYLE_SHOT lines. With --headless it builds the same scene and cameras and writes shots.json without pictures.
##
## Drawn as on a 1080×2400 phone: into a SubViewport of that size whose 2D runs at the project's stretch (360×640
## canvas_items, expand: 360×800 here), so the room lays out its sheet and frames the figure as there; the picture does
## not depend on the window's or the screen's size. Each framing is the one the room itself takes: entering (FULL), then
## the Hair, Outfits and Shoes tabs opened as a tap opens them (DressingCamera HEAD, TORSO, FEET); the camera is put at
## the framing's end rather than tweened there. The same pictures every run, as style_shots.gd's: the clock stands still
## from the first frame, the outfit store is the output's empty save directory (the default look; nothing from this
## machine's user:// comes in), the shop has no server (WardrobeShop without a client: no coins, no buy bar), and the
## player's parts are merged in slot order in the idle clip's first frame (_steady_rig). The light is the room's fixed
## one. Only the capture hides things: the room's UI layer (the top bar, the sheet, toasts); its paper and scenery
## behind the figure stay. Nothing in the scene, the rules or the save format changes.
const ROOM_SCENE := "res://scenes/dressing_room/dressing_room.tscn"
const WARDROBE_SHOP := "res://modules/avatar/wardrobe_shop.gd"
## Picture, the tab opened for it (none: the framing on entering) and the DressingCamera region it frames.
const DRESS_SHOTS := [
	{"name": "dress_1_full", "slot": &"", "region": "FULL"},
	{"name": "dress_2_head", "slot": &"hairHat", "region": "HEAD"},
	{"name": "dress_3_top", "slot": &"cloth", "region": "TORSO"},
	{"name": "dress_4_feet", "slot": &"shoes", "region": "FEET"},
]

var room: Node3D

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("dressing_shots: give a new empty output directory")
		quit(2)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	if not DirAccess.get_files_at(out).is_empty() or not DirAccess.get_directories_at(out).is_empty():
		printerr("dressing_shots: %s is not empty" % out)
		quit(2)
		return
	headless = DisplayServer.get_name() == "headless"
	report = {"scene": ROOM_SCENE, "shots": {}, "renderer": RenderingServer.get_current_rendering_method(),
		"adapter": RenderingServer.get_video_adapter_name()}
	view = SubViewport.new()
	view.name = "DressingShots"
	view.size = SIZE
	view.size_2d_override = _canvas_size(SIZE)
	view.size_2d_override_stretch = true
	view.own_world_3d = true
	view.msaa_3d = int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)) as Viewport.MSAA
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	report.size = [SIZE.x, SIZE.y]
	report.canvas = [view.size_2d_override.x, view.size_2d_override.y]
	report.msaa_3d = view.msaa_3d
	var avatar := root.get_node_or_null("Avatar")
	if avatar == null:
		printerr("dressing_shots: no Avatar service")
		quit(1)
		return
	avatar.store.base_dir = out.path_join("save/avatar")
	var ok := await _dress()
	var f := FileAccess.open(out.path_join("shots.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  ", false))
	f.close()
	print("STYLE_SHOTS ", "ok" if ok else "FAILED", " ", JSON.stringify(report.shots))
	quit(0 if ok else 1)

## The 2D size a phone of `px` pixels lays the UI out in: the project's base size, stretched (canvas_items, expand) by
## the smaller of the two scales, the other side widened.
static func _canvas_size(px: Vector2i) -> Vector2i:
	var base := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width", 360),
		ProjectSettings.get_setting("display/window/size/viewport_height", 640))
	var scale := minf(px.x / base.x, px.y / base.y)
	return Vector2i(roundi(px.x / scale), roundi(px.y / scale))

func _dress() -> bool:
	room = (load(ROOM_SCENE) as PackedScene).instantiate()
	room.shop = load(WARDROBE_SHOP).new()
	view.add_child(room)
	var rig: Node3D = room.rig
	for i in 900:
		if room._initial_ready and not rig.is_busy(): break
		await process_frame
	if not room._initial_ready or rig.is_busy():
		printerr("dressing_shots: the player did not finish dressing")
		return false
	for i in SETTLE_FRAMES: await process_frame
	if not await _steady_rig(rig): return false
	report.outfit = rig.current_config().slots.duplicate()
	(room.get_node("UI") as CanvasLayer).visible = false
	var ok := true
	for shot: Dictionary in DRESS_SHOTS:
		if shot.slot != &"": room.parts_panel._show_slot(shot.slot, true)
		# The room's own reframe (queued to the next frame, tweened for a tab), then its end at once.
		for i in 3: await process_frame
		room.cam.reframe(rig, room._view_size(), false)
		var region: int = DressingCamera.Region[shot.region]
		if room.cam.focus_region != region:
			printerr("dressing_shots: %s framed %d, not %s" % [shot.name, room.cam.focus_region, shot.region])
			return false
		ok = await _capture(shot.name, _dress_marks(shot.region)) and ok
	room.queue_free()
	for i in 3: await process_frame
	return ok

## What the camera has in frame: the framing's box (every corner inside the picture) and the figure's drawn box,
## projected (its rect in picture pixels, clipped to the picture); and the rows the room frames it between, the top
## bar's foot and the sheet's top (the sheet hidden, the floor behind it shows).
func _dress_marks(region_name: String) -> Dictionary:
	var cam: DressingCamera = room.cam
	var box := DressingCamera.region_box(DressingCamera.Region[region_name])
	var corners := 0
	for i in 8:
		if _in_frame(cam, box.get_endpoint(i)): corners += 1
	var figure := DressingCamera.merged_aabb(room.rig)
	var px := Vector2(SIZE) / view.get_visible_rect().size
	var rect := Rect2(cam.unproject_position(figure.get_endpoint(0)), Vector2.ZERO)
	for i in 8: rect = rect.expand(cam.unproject_position(figure.get_endpoint(i)))
	rect = rect.intersection(view.get_visible_rect())
	return {"region": region_name, "box": [_v(box.position), _v(box.end)], "box_corners": [corners, 8],
		"figure": [_v(figure.position), _v(figure.end)],
		"figure_px": [roundi(rect.position.x * px.x), roundi(rect.position.y * px.y), roundi(rect.end.x * px.x),
			roundi(rect.end.y * px.y)],
		"top_bar_px": roundi(cam.safe_margin_top * px.y),
		"sheet_top_px": roundi((view.get_visible_rect().size.y - cam.safe_margin_bottom - cam.drawer_height) * px.y)}

## Lets the draw settle and saves the viewport's pixels (style_shots.gd's _shoot without hiding every CanvasLayer:
## the room's paper and scenery are one).
func _capture(name: String, marks: Dictionary) -> bool:
	var cam: Camera3D = room.cam
	for i in SETTLE_FRAMES: await process_frame
	var shot := {"camera": {"origin": _v(cam.global_position), "rotation_deg": _v(cam.global_rotation_degrees),
		"fov": cam.fov, "v_offset": snappedf(cam.v_offset, 0.0001)}, "in_frame": marks}
	if not headless:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		var path := out.path_join(name + ".png")
		if image == null or image.save_png(path) != OK:
			printerr("dressing_shots: could not save ", path)
			return false
		shot.png = path.get_file()
		shot.size_px = [image.get_width(), image.get_height()]
		shot.sha256 = FileAccess.get_sha256(path)
	report.shots[name] = shot
	print("STYLE_SHOT %s %s" % [name, JSON.stringify(shot)])
	return true

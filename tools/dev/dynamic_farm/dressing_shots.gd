extends "res://tools/dev/dynamic_farm/style_shots.gd"
## C-787 (SEN-C-764, the character style test): the dressing room's fixed review pictures both character rounds
## (SEN-C-788, SEN-C-789) are judged on. The product scene (dressing_room.tscn) with the player in the default look,
## facing the camera: the whole figure as the room frames it on entering, and close on the three parts a tab frames
## (head and hair, the top, the lower legs and shoes). No server, no sign-in, no shop.
##   tools/dev/dynamic_farm/dressing_shots.sh <new empty dir> [--looks <looks list>]
## which runs
##   godot --path . --rendering-method mobile --script res://tools/dev/dynamic_farm/dressing_shots.gd -- <new empty dir>
##     [<looks list>]
## Writes dress_1_full.png (1080×2400), dress_2_head.png, dress_3_top.png, dress_4_feet.png (1080×1080) and shots.json
## (each camera, the framing's box and the figure's rect in the picture, each picture's SHA-256), and prints STYLE_SHOT
## lines. With --headless it builds the same scene and cameras and writes shots.json without pictures.
##
## SEN-C-801 (the owner, SEN-Q-1270: try the styles on changed parts, not only the default look): then the same four
## pictures of every look in the looks list (LOOKS unless one is given; parse_looks says what it holds), named
## dress_<look>_1_full.png and so on, each look entering the room as a player who saved it does (the look saved in the
## output's outfit store first, a new room and SubViewport). The default look always comes first, as before, so its four
## pictures stay what they were. Every look has the default look's cameras (the room frames a box that does not depend
## on the outfit, DressingCamera.reframe); a camera that differs fails the run, as does a figure not wearing its look.
## shots.json lists each look's parts under `looks`: the slots it changes and the whole outfit worn.
##
## dress_1_full is the phone's screen: the scene drawn into a 1080×2400 SubViewport whose 2D runs at the project's
## stretch (360×640 canvas_items, expand: 360×800 here), so the room lays out its sheet and frames the figure as there
## (FULL, entering), with the UI hidden: the room's floor shows where the sheet stands, below the row shots.json gives
## as sheet_top_px. The close pictures are square, the Hair, Outfits and Shoes tabs opened as a tap opens them; on screen
## the room frames their part (DressingCamera HEAD, TORSO, FEET) over the sheet with the figure's rest below it, so here
## the camera is the room's own fit of the part's whole box between two rows (DressingCamera.fit_between, the framing
## over the buy bar, SEN-C-615) with the whole picture as the strip, BAR_FIT_MARGIN clear at the top and foot and
## BAR_FIT_SIDE at the sides: the same lens and angle, the part filling the picture. Neither picture depends on the
## window's or the screen's size. The same pictures every run, as style_shots.gd's: the clock stands still
## from the first frame, the outfit store is the output's empty save directory (the default look; nothing from this
## machine's user:// comes in), the shop has no server (WardrobeShop without a client: no coins, no buy bar), and the
## player's parts are merged in slot order in the idle clip's first frame (_steady_rig). The light is the room's fixed
## one. Only the capture hides things: the room's UI layer (the top bar, the sheet, toasts); its paper and scenery
## behind the figure stay. Nothing in the scene, the rules or the save format changes.
const ROOM_SCENE := "res://scenes/dressing_room/dressing_room.tscn"
const WARDROBE_SHOP := "res://modules/avatar/wardrobe_shop.gd"
## The close pictures' size in pixels.
const CLOSE_SIZE := Vector2i(1080, 1080)
## Picture, the tab opened for it (none: the framing on entering) and the DressingCamera region it frames.
const DRESS_SHOTS := [
	{"name": "dress_1_full", "slot": &"", "region": "FULL"},
	{"name": "dress_2_head", "slot": &"hairHat", "region": "HEAD"},
	{"name": "dress_3_top", "slot": &"cloth", "region": "TORSO"},
	{"name": "dress_4_feet", "slot": &"shoes", "region": "FEET"},
]
## SEN-C-801: the looks pictured after the default one when no list is given.
const LOOKS := "res://tools/dev/dynamic_farm/dressing_looks.json"
## The look worn when nothing is saved; not a name in the list.
const DEFAULT_LOOK := "default"
## A look's name, part of its pictures' names: lower case letters and digits, words joined by single underscores.
const LOOK_NAME := "^[a-z][a-z0-9]*(_[a-z0-9]+)*$"

var room: Node3D
## Each picture's camera in the default look, by its DRESS_SHOTS name: the other looks' must be the same.
var cameras := {}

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
	var avatar := root.get_node_or_null("Avatar")
	if avatar == null:
		printerr("dressing_shots: no Avatar service")
		quit(1)
		return
	var looks_path: String = args[1] if args.size() > 1 else LOOKS
	if not FileAccess.file_exists(looks_path):
		printerr("dressing_shots: no looks list %s" % looks_path)
		quit(2)
		return
	var parsed := parse_looks(FileAccess.get_file_as_string(looks_path), avatar.catalog, avatar.slot_table)
	if parsed.has("error"):
		printerr("dressing_shots: %s: %s" % [looks_path, parsed.error])
		quit(2)
		return
	report = {"scene": ROOM_SCENE, "shots": {}, "renderer": RenderingServer.get_current_rendering_method(),
		"adapter": RenderingServer.get_video_adapter_name(), "looks_list": looks_path, "looks": []}
	var full_canvas := _canvas_size(SIZE)
	var close_canvas := _canvas_size(CLOSE_SIZE)
	report.size = {"full": [SIZE.x, SIZE.y], "close": [CLOSE_SIZE.x, CLOSE_SIZE.y]}
	report.canvas = {"full": [full_canvas.x, full_canvas.y], "close": [close_canvas.x, close_canvas.y]}
	report.msaa_3d = int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0))
	avatar.store.base_dir = out.path_join("save/avatar")
	var ok := await _dress({"name": DEFAULT_LOOK, "note": "", "parts": {}}, avatar)
	for look: Dictionary in parsed.looks:
		if not ok: break
		ok = await _dress(look, avatar)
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

## SEN-C-801: the looks list's looks, in its order, each {name, note, parts: {slot: part id}}; or {error}. The list:
##   {"looks": [{"name": "dark", "note": "what it is for", "parts": {"hairHat": "hairhat41", "cloth": "cloth28"}}]}
## A look is the default look with `parts` worn in their slots instead. Every part is one a player wears in this game
## without a download: in `catalog` (the denylist applied), of that slot in `slot_table`, neither NPC-only nor a pack
## part (the room here has no server and no packs). Each look changes at least one slot from the default look; its name
## (LOOK_NAME) is its own and not "default"; nothing else is in the list or a look. An empty list: the default look
## only.
static func parse_looks(text: String, catalog, slot_table) -> Dictionary:
	var data = JSON.parse_string(text)
	if not data is Dictionary or data.keys() != ["looks"] or not data.looks is Array:
		return {"error": "not a looks list ({\"looks\": [...]})"}
	var name_re := RegEx.create_from_string(LOOK_NAME)
	var defaults: Dictionary = slot_table.default_config().slots
	var names := {DEFAULT_LOOK: true}
	var looks := []
	for entry in data.looks:
		if not entry is Dictionary or not entry.get("name") is String:
			return {"error": "a look without a name: %s" % JSON.stringify(entry)}
		var name: String = entry.name
		if name_re.search(name) == null:
			return {"error": "look name \"%s\": lower case letters and digits, words joined by _" % name}
		if names.has(name): return {"error": "look name \"%s\" is taken" % name}
		names[name] = true
		for key in entry:
			if not key in ["name", "note", "parts"]: return {"error": "look %s: unknown key \"%s\"" % [name, key]}
		if not entry.get("note", "") is String: return {"error": "look %s: the note is not text" % name}
		if not entry.get("parts") is Dictionary or entry.parts.is_empty():
			return {"error": "look %s: no parts" % name}
		var parts := {}
		for key in entry.parts:
			var slot := StringName(key)
			if slot_table.slot(slot) == null: return {"error": "look %s: no slot \"%s\"" % [name, key]}
			var id = entry.parts[key]
			var meta = catalog.part(id) if id is String else null
			if meta == null or meta.slot != slot:
				return {"error": "look %s: %s is not a %s part" % [name, JSON.stringify(id), key]}
			if meta.npc_only or meta.unreleased:
				return {"error": "look %s: %s is not a part a player wears without a download" % [name, id]}
			parts[slot] = id
		if parts.keys().all(func(slot): return defaults.get(slot, "") == parts[slot]):
			return {"error": "look %s is the default look" % name}
		looks.append({"name": name, "note": entry.get("note", ""), "parts": parts})
	return {"looks": looks}

## A picture's file name without .png: the default look's as before SEN-C-801 (dress_1_full), another look's with its
## name after dress_ (dress_dark_1_full).
static func picture_name(look: String, shot: String) -> String:
	return shot if look == DEFAULT_LOOK else "dress_%s_%s" % [look, shot.trim_prefix("dress_")]

## The look `look` (parse_looks) in its four pictures: saved for the room to start from (the default look: nothing
## saved), then a new SubViewport and room. The figure must wear it, and every camera be the default look's.
func _dress(look: Dictionary, avatar: Node) -> bool:
	var config: AvatarConfig = avatar.slot_table.default_config()
	for slot in look.parts: config.slots[slot] = look.parts[slot]
	if look.name != DEFAULT_LOOK and avatar.store.save_outfit(avatar.user_id, config) != OK:
		printerr("dressing_shots: could not save the look %s" % look.name)
		return false
	view = SubViewport.new()
	view.name = "DressingShots"
	view.size = SIZE
	view.size_2d_override = _canvas_size(SIZE)
	view.size_2d_override_stretch = true
	view.own_world_3d = true
	view.msaa_3d = int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)) as Viewport.MSAA
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var ok := await _dress_room(look, config)
	view.queue_free()
	for i in 3: await process_frame
	return ok

func _dress_room(look: Dictionary, config: AvatarConfig) -> bool:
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
	var worn: AvatarConfig = rig.current_config()
	if not config.changed_slots(worn).is_empty():
		printerr("dressing_shots: the look %s wore %s, not %s"
			% [look.name, JSON.stringify(worn.slots), JSON.stringify(config.slots)])
		return false
	var changed := {}
	for slot in look.parts: changed[String(slot)] = look.parts[slot]
	var entry := {"name": look.name, "note": look.note, "changed": changed, "outfit": worn.slots, "pictures": []}
	report.looks.append(entry)
	(room.get_node("UI") as CanvasLayer).visible = false
	var ok := true
	for shot: Dictionary in DRESS_SHOTS:
		var full: bool = shot.region == "FULL"
		if not full and view.size != CLOSE_SIZE:
			view.size = CLOSE_SIZE
			view.size_2d_override = _canvas_size(CLOSE_SIZE)
		if not full: room.parts_panel._show_slot(shot.slot, true)
		# The room's own reframes (queued to the next frame, tweened for a tab) run first.
		for i in 3: await process_frame
		var cam: DressingCamera = room.cam
		var region: int = DressingCamera.Region[shot.region]
		if cam.focus_region != region:
			printerr("dressing_shots: %s framed %d, not %s" % [shot.name, cam.focus_region, shot.region])
			return false
		if cam._tween != null and cam._tween.is_valid(): cam._tween.kill()
		var marks := {}
		if full:
			# The room's framing, at its end at once.
			cam.reframe(rig, room._view_size(), false)
			marks = _dress_marks(shot.region)
			marks.top_bar_px = roundi(cam.safe_margin_top * _px_scale().y)
			marks.sheet_top_px = roundi((room._view_size().y - cam.safe_margin_bottom - cam.drawer_height) * _px_scale().y)
		elif not _fit_close(cam, region):
			printerr("dressing_shots: no camera fits %s in the picture" % shot.region)
			return false
		else:
			marks = _dress_marks(shot.region)
		var at := Vector4(cam.position.x, cam.position.y, cam.position.z, cam.v_offset)
		var name := picture_name(look.name, shot.name)
		ok = await _capture(name, look.name, marks) and ok
		if Vector4(cam.position.x, cam.position.y, cam.position.z, cam.v_offset) != at:
			printerr("dressing_shots: the room moved the camera while %s was drawn" % name)
			return false
		var lens := [cam.global_transform, cam.fov, cam.v_offset]
		if look.name == DEFAULT_LOOK: cameras[shot.name] = lens
		elif lens != cameras.get(shot.name):
			printerr("dressing_shots: %s's camera is not the default look's %s" % [name, shot.name])
			return false
		entry.pictures.append(name)
	room.queue_free()
	for i in 3: await process_frame
	return ok

## Puts `cam` where the room's fit (DressingCamera.fit_between, as over the buy bar) shows every corner of `region`'s
## box with the whole picture as the strip. False when no camera fits.
func _fit_close(cam: DressingCamera, region: int) -> bool:
	var box := DressingCamera.region_box(region)
	var size := view.get_visible_rect().size
	var fit := DressingCamera.fit_between(box, size, DressingCamera.BAR_FIT_MARGIN, size.y - DressingCamera.BAR_FIT_MARGIN,
		DressingCamera.BAR_FIT_SIDE, 0.0, 100.0)
	if fit.x <= 0.0: return false
	var center := box.get_center()
	cam.fov = DressingCamera.FOV_DEG
	cam.rotation = Vector3.ZERO
	cam.position = Vector3(center.x, center.y, fit.x)
	cam.v_offset = fit.y - center.y
	return true

## Picture pixels per viewport unit.
func _px_scale() -> Vector2:
	return Vector2(view.size) / view.get_visible_rect().size

## What the camera has in frame: the framing's box (every corner inside the picture) and the figure's drawn box,
## projected (its rect in picture pixels, clipped to the picture).
func _dress_marks(region_name: String) -> Dictionary:
	var cam: DressingCamera = room.cam
	var box := DressingCamera.region_box(DressingCamera.Region[region_name])
	var corners := 0
	for i in 8:
		if _in_frame(cam, box.get_endpoint(i)): corners += 1
	var figure := DressingCamera.merged_aabb(room.rig)
	var px := _px_scale()
	var rect := Rect2(cam.unproject_position(figure.get_endpoint(0)), Vector2.ZERO)
	for i in 8: rect = rect.expand(cam.unproject_position(figure.get_endpoint(i)))
	rect = rect.intersection(view.get_visible_rect())
	return {"region": region_name, "box": [_v(box.position), _v(box.end)], "box_corners": [corners, 8],
		"figure": [_v(figure.position), _v(figure.end)],
		"figure_px": [roundi(rect.position.x * px.x), roundi(rect.position.y * px.y), roundi(rect.end.x * px.x),
			roundi(rect.end.y * px.y)]}

## Lets the draw settle and saves the viewport's pixels (style_shots.gd's _shoot without hiding every CanvasLayer:
## the room's paper and scenery are one).
func _capture(name: String, look: String, marks: Dictionary) -> bool:
	var cam: Camera3D = room.cam
	for i in SETTLE_FRAMES: await process_frame
	var shot := {"look": look, "camera": {"origin": _v(cam.global_position),
		"rotation_deg": _v(cam.global_rotation_degrees), "fov": cam.fov, "v_offset": snappedf(cam.v_offset, 0.0001)},
		"in_frame": marks}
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

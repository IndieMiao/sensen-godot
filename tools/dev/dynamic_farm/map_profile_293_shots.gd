extends SceneTree
## C-293 review pictures (desktop render, not device evidence): the dynamic farm map signed in with a home (the account
## chip, the locate and My home keys), Back's question, the profile from the chip, the foot of its Settings, the Sign out
## question and the dressing room, on the in-memory claim stand-in (no server, no native map: a still of the map art
## stands behind the UI). Runs on the revision before C-293 too (what it lacks is skipped), for the before / after:
##   SENSEN_OFFLINE=1 xvfb-run -s "-screen 0 360x780x24" godot --path <project> --resolution 360x780 \
##     --rendering-driver opengl3 --script res://tools/dev/dynamic_farm/map_profile_293_shots.gd -- <empty out dir>
## The outfit is read from a scratch user directory, never the player's.
const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const ClaimApi := preload("res://modules/dynamic_farm/map/claim_api.gd")
const Selection := preload("res://modules/dynamic_farm/map/selection_controller.gd")
const FakeServer := preload("res://modules/dynamic_farm/map/fake_parcel_server.gd")
const CameraInput := preload("res://modules/dynamic_farm/map/geo_native_camera.gd")
const OWN_FARM := "sensen/dynamic_farm/own_farm"
const MAP_STILL := "res://assets/ui/backgrounds/map-social.png"

class Selector extends Node:
	signal changed
	var selection := {}
	var busy := false
	var map_ready := true
	var generation := 4
	var message := Selection.PROMPT
	var manifest := {"native_map": {"minzoom": 16, "center": [-122.41, 37.78], "initial_zoom": 17.5}}
	var _options: Array = []
	func open_farm() -> void: pass
	func pause() -> void: pass
	func activate() -> void: pass
	func choose(_id: String) -> void: pass

var out := ""

func _initialize() -> void:
	_run.call_deferred()

func _free_id() -> String:
	var i := 0
	while true:
		i += 1
		var id := "p-%d" % (3139000 + i)
		if id.hash() % 3 != 0: return id
	return ""

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(360, 780)
	var avatar: Node = root.get_node_or_null("Avatar")
	if avatar != null:
		avatar.store.base_dir = "user://map_profile_293_shots"
		avatar.user_id = "c293"
	ProjectSettings.set_setting(OWN_FARM, true)
	var net = root.get_node_or_null("Net")
	if net != null: # signed in as "Lin" for the account chip
		net.account.token = "fake-a"; net.account.user_id = "u-lin"; net.account.display_name = "Lin"
	var still := TextureRect.new()
	still.name = "MapStill"
	still.texture = load(MAP_STILL)
	still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	still.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	still.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	current_scene = page
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera); page.move_child(page._camera, 0)
	page.add_child(still); page.move_child(still, 1) # over the camera's backdrop, under the UI
	page._framed = true; page._area_generation = selector.generation
	var server := FakeServer.new() # kept: its client does not hold it
	var claims := Claims.new(); claims.api = ClaimApi.new(server.client("fake-a")); claims.bridge = MapBridge.new()
	root.add_child(claims)
	page._claims = claims; claims.changed.connect(page._render)
	await claims.start()
	# A home: claimed on the stand-in, then nothing selected (the map as the player sees it most).
	selector.selection = {"block_id": _free_id(), "name": "1200 MARKET ST", "core_cell_count": 412, "extension_cell_count": 96, "center": [-122.41, 37.78]}
	page._render()
	page._claim_selection()
	for i in 300:
		if claims.has_home(): break
		await process_frame
	if not claims.has_home(): push_error("the stand-in claim did not go through: %s" % claims.message)
	selector.selection = {}
	page._render()
	await _shot("01_map_home")
	if "_quit_confirm" in page:
		page.is_back_navigation_locked() # the map is the first page here: no router has pushed it
		await _shot("02_back_quit_confirm")
		page.is_back_navigation_locked()
		await _frames(10)
	# The profile from the account chip (after C-293), from the profile key before it.
	page.profile_wait_seconds = 1.0
	if "_profile_button" in page: page._open_profile()
	else: page._account_action()
	for i in 600:
		if page._profile != null: break
		await process_frame
	var host: Control = page._profile
	if host == null:
		push_error("the profile did not open"); quit(1); return
	var profile: Control = host.top()
	if profile.preview != null and profile.preview.rig != null: await _idle(profile.preview.rig)
	await _shot("03_profile")
	profile.settings_pressed.emit()
	await process_frame
	var settings: Control = host.top()
	for scroll in settings.find_children("*", "ScrollContainer", true, false):
		await process_frame
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
	await _shot("04_settings_foot")
	if host.has_method("confirm_sign_out"):
		host.confirm_sign_out()
		await _shot("05_sign_out_confirm")
		host.back()
		await _frames(5)
	host.back(); await process_frame # Settings → the profile
	var room: Node = host.edit_look()
	# The stand-in still and the camera's desktop-only backdrop (geo_native_camera.gd, drawn without a native map) are
	# canvas layer 0, over the room's own backdrop layer and its 3D figure; on a phone neither is drawn.
	still.hide(); page._camera.hide()
	if room != null:
		await _idle(room.rig)
		await _shot("06_dressing_room")
		room._on_back()
		await _frames(30)
	quit(0)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _idle(rig: Node) -> void:
	for i in 900:
		if not rig.is_busy(): return
		await process_frame

func _shot(name: String) -> void:
	await _frames(40) # past the panels' motion
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(out.path_join(name + ".png"))
	print("SHOT ", name)

extends SceneTree
## C-188: the avatar's trip on the dynamic farm map (map_travel.gd) after C-187's design v2 (D-437): the config against the
## motion spec's table, the route's geometry, the timeline (exit, framing, walk, arrival, iris, way back), skip, Back,
## the farm wait and reduced motion; then the map's wiring: Go walks to Washington Square before the room opens, the
## room's loading layer stands on the iris colour, the way back opens the iris from the pin, a room that fails sends the
## avatar home, Back while walking calls the trip off, a tap skips it, Enter my farm walks home and opens the farm.
## SEN-C-598: the map's phone button (its column, its yielding, Back) and the home's save handed to the spaces it opens.
## Time is stepped by hand (the layer's own _process is off), so every phase is checked at a known moment.
const MapTravel := preload("res://scenes/dynamic_farm/map_travel.gd")
const TownEntry := preload("res://scenes/dynamic_farm/town_entry.gd")
const Android := preload("res://scenes/map_poc/map_bridge_android.gd")
const RouterFixture := preload("res://tests/dynamic_farm/app_router_fixture.gd")
const LoadingLayer := preload("res://modules/ui/loading_overlay.gd")
const PhoneKey := preload("res://scenes/dynamic_farm/phone_key.gd")
const Geo := preload("res://modules/dynamic_farm/map/geo_math.gd")
const OWN_FARM := "sensen/dynamic_farm/own_farm"
const FAKE_CLAIMS := "sensen/dynamic_farm/fake_claims"
## Home about 0.25 km south-east of the Washington Square pin.
const HOME_GEO := [-122.4085, 37.7990]
const STEP := 0.01
## C-289: the longest wait for the farm scene's threaded load (or for it to leave the cache).
const VIEW_LOAD_WAIT_MS := 60000

## A flat Web Mercator camera (512 px tiles, as the desktop map). A flight lands at once, or stays in the air while
## `airborne` is on; a jump (frame_center) is recorded apart.
class FakeCamera extends Control:
	var center := PackedFloat64Array([-122.4094, 37.7999])
	var zoom := 17.0
	var flights: Array = []
	var jumps: Array = []
	var airborne := false
	var moves := false
	func scale_pixels() -> float: return 512.0 * pow(2.0, zoom)
	func geo_screen(lon: float, lat: float) -> Vector2:
		return Geo.project(lon, lat, center, size, scale_pixels())
	func fly_to(lon: float, lat: float, level: float) -> void:
		flights.append([lon, lat, level]); center = PackedFloat64Array([lon, lat]); zoom = level
	func frame_center(lon: float, lat: float, level: float) -> void:
		jumps.append([lon, lat, level]); center = PackedFloat64Array([lon, lat]); zoom = level
	func flying() -> bool: return airborne
	func moving() -> bool: return moves
	func stop() -> void: pass
	func _changed() -> void: pass
	var input_enabled := true
class FakePin extends Node:
	var pin := UiMapDestination.new()
	var poses: Array = []
	func _init() -> void: add_child(pin)
	func set_travel_pose(lift: float, pop: float) -> void:
		poses.append([lift, pop]); pin.focus = pop
class Plugin extends Node:
	func has_java_method(method: String) -> bool:
		return method in ["setMapOcclusionColor", "getMapVisibilityState", "setMapVisible", "setGodotSurfaceOpaque"]
	func setMapOcclusionColor(_rgb: String) -> void: pass
	func setGodotSurfaceOpaque(_value: bool) -> void: pass
	func setMapVisible(_value: bool) -> void: pass
	func getMapVisibilityState() -> String: return "{}"
class Selector extends Node:
	signal changed
	var busy := false
	var manifest := {"dataset_version": "r8"}
	var selection := {"block_id": "p-home"}
	var taps := 0
	var farms := 0
	func tap(_point: Vector2, _zoom: float) -> void: taps += 1
	func open_farm(_release := "") -> void: farms += 1; busy = true
	func pause() -> void: pass
	func activate() -> void: pass
	func home_release(v: String) -> String: return v
class Claims extends Node:
	var mine := {"parcel_id": "p-home", "center": HOME_GEO, "dataset_version": "r8"}
	var busy := false
	var mine_known := true # SEN-C-721: the home was read
	var signed_out := false
	func has_home() -> bool: return not mine.is_empty()
	func home_failed() -> bool: return false
	func status(id: String) -> String: return "mine" if id == "p-home" else "none"
	func bought(_id: String) -> bool: return false # SEN-C-779: no second parcel here
	func plot_row(_id: String) -> Dictionary: return {}
	func buyable(_id: String) -> bool: return false
	var repick := false # SEN-C-805: no re-pick after the farm wipe here
	var repicking := false
	func movable(_id: String) -> bool: return false
	func start() -> void: pass
	func pause() -> void: pass
class Router extends Node:
	var sync_loads := true
	var top: Node
	var page: Node
	var opened: Array = []
	var push := true
	func top_instance() -> Node: return top
	## SEN-C-878: whether the map's hold held its load back as it asked (AppRouter: under the loading layer meanwhile).
	var holds: Array = []
	## SEN-C-880: the hold last given (the map's: ProfileWarmup's own, not one on the map that goes with it).
	var hold_given := Callable()
	func open_instance(path: String, args: Dictionary, hold := Callable()) -> void:
		opened.append([path, args])
		holds.append(hold.is_valid() and hold.call())
		hold_given = hold
		await get_tree().process_frame
		if push: top = Node.new(); add_child(top); page.suspend()
	func back() -> void:
		top.queue_free(); top = null; page.resume()
	## Loads the map hands over (C-125), taken by the test once done (C-301: also under sync_loads now).
	var adopted: Array[String] = []
	func adopt_threaded_load(path: String) -> void: adopted.append(path)
## SEN-C-878: the profile's script's threaded load (profile_warmup.gd) held on the loader's thread until `gate` is posted,
## as on a phone's first run, where it took up to 6 s (V-3160); then an empty script.
class HeldProfileLoader extends ResourceFormatLoader:
	const PATH := "res://scenes/dynamic_farm/parcel_profile.gd"
	var gate := Semaphore.new()
	func _get_recognized_extensions() -> PackedStringArray: return PackedStringArray(["gd"])
	func _recognize_path(path: String, _type: StringName) -> bool: return path == PATH
	func _handles_type(type: StringName) -> bool: return type == &"GDScript"
	func _get_resource_type(path: String) -> String: return "GDScript" if path == PATH else ""
	func _load(_path: String, _original: String, _sub_threads: bool, _cache_mode: int) -> Variant:
		gate.wait()
		return GDScript.new()
## The real map's UI, travel and handlers on fakes; its render only places the pin and the avatar.
class MapPage extends "res://scenes/dynamic_farm/dynamic_farm_map.gd":
	func _ready() -> void:
		_build_ui()
		_camera = FakeCamera.new(); _camera.size = Vector2(400, 800); add_child(_camera); move_child(_camera, 0)
		_hud.size = Vector2(400, 800); _travel.size = _hud.size; _entry.size = _hud.size
		_travel.process_mode = Node.PROCESS_MODE_DISABLED
	func _render() -> void:
		if _selector == null: return
		_render_entry(); _render_travel()
		_card.visible = not _travel_card
		if not _selector.busy and _travel.heading(MapTravel.HOME) and _travel.phase != MapTravel.Phase.CLOSED and _farm_waiting.is_empty():
			_travel.cancel.call_deferred(false)

var checks := 0
var failures := 0

func _initialize() -> void: _run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
	print("PASS " if ok else "FAIL ", label)

func _run() -> void:
	_config()
	_geometry()
	await _timeline()
	await _map()
	await _loading_backdrop()
	await _farm_view_preload()
	await _farm_layout_ahead()
	await _trips_beside_profile()
	print("MAP_TRAVEL checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## Table 4 of the motion spec (attachment-1658) and the PM's anchors (C-188#13), all in the config.
func _config() -> void:
	var c := MapTravel.settings()
	_check(not c.is_empty(), "the trip's config reads (%s)" % MapTravel.CONFIG)
	var spec := {"card_exit_ms": 160, "route_draw_ms": 360, "route_bulge": 0.18, "route_dash_px": 9, "route_gap_px": 6,
		"route_under_px": 7, "route_px": 3, "walk_base_s": 0.9, "walk_per_km_s": 0.8, "walk_min_s": 1.2, "walk_max_s": 2.4,
		"arrive_scale": 1.18, "arrive_pop_ms": 220, "ripple_ms": 420, "ripple_scale": 1.8,
		"iris_close_ms": 380, "iris_open_ms": 320, "token_pop_ms": 160,
		"token_pop_scale": 1.1, "token_lift_px": 6, "dest_bob_ms": 800, "dest_bob_px": 2, "iris_delay_ms": 120,
		"top_fade_ms": 120, "land_pop_ms": 160, "land_from_scale": 0.6, "skip_ms": 120, "cancel_ms": 200, "reduced_fade_ms": 120}
	for key in spec: _check(is_equal_approx(float(c.get(key, -1)), float(spec[key])), "config %s = %s (D-437)" % [key, spec[key]])
	# C-624 (owner on SEN-C-621): the avatar does not float, standing or walking; the destination pin's float stays.
	for key in ["hop_hz", "hop_px", "token_idle_ms", "token_idle_px"]: _check(not c.has(key), "no avatar float or hop: %s is gone (C-624)" % key)
	_check(Color(str(c.iris_color)) == Color("E7F0DF"), "the iris is the map's occlusion colour #E7F0DF")
	_check(Color(str(c.route_color)) == Color("7DAA32") and absf(Color(str(c.route_under_color)).a - 0.9) < 0.01, "route: #7DAA32 over 90 % white")
	_check(c.fit_padding == {"top": 140.0, "bottom": 160.0, "left": 48.0, "right": 48.0} and c.fit_zoom == [11.0, 18.0], "framing: 140/160/48 padding, zoom 11–18 (C-605, Q-961)")
	_check(float(c.get("frame_hold_ms", -1)) == 400.0 and float(c.get("reduced_frame_hold_ms", -1)) == 300.0, "C-605: framed, a 400 ms hold (300 ms with reduced motion)")
	for key in ["token_offset_pin", "token_offset_home", "iris_center_pin"]: _check(c.get(key) is Array and c[key].size() == 2, "anchor %s is configurable" % key)
	var source := FileAccess.get_file_as_string("res://scenes/dynamic_farm/map_travel.gd")
	var used := RegEx.create_from_string("cfg\\.([a-z_]+)|_ms\\(\"([a-z_]+)\"\\)|_vec\\(\"([a-z_]+)\"\\)")
	var missing: Array = []
	for m in used.search_all(source):
		var key := m.get_string(1) + m.get_string(2) + m.get_string(3)
		if key != "get" and key != "is_empty" and not c.has(key) and key not in missing: missing.append(key)
	_check(missing.is_empty(), "every key the layer reads is in the config (missing %s)" % [missing])

func _geometry() -> void:
	var c := MapTravel.settings()
	_check(is_equal_approx(MapTravel.walk_ms(c, 0.3), 1200.0), "0.3 km walks 1.2 s (0.9 + 0.24, at least 1.2)")
	_check(is_equal_approx(MapTravel.walk_ms(c, 1.0), 1700.0), "1 km walks 1.7 s")
	_check(is_equal_approx(MapTravel.walk_ms(c, 5.0), 2400.0), "far walks at most 2.4 s")
	for pair in [[Vector2(0, 100), Vector2(200, 100)], [Vector2(200, 100), Vector2(0, 100)], [Vector2(0, 0), Vector2(100, 300)], [Vector2(100, 300), Vector2(0, 0)]]:
		var cp := MapTravel.control_point(pair[0], pair[1], 0.18)
		var mid: Vector2 = (pair[0] + pair[1]) * 0.5
		_check(cp.y <= mid.y and is_equal_approx(cp.distance_to(mid), 0.18 * pair[0].distance_to(pair[1])), "the arc bulges 0.18 × its length towards the top (%s → %s)" % pair)
	var straight := PackedVector2Array([Vector2.ZERO, Vector2(60, 0)])
	var pieces := MapTravel.dashes(straight, 9.0, 6.0)
	_check(pieces.size() == 4 and is_equal_approx(pieces[0][-1].x, 9.0) and is_equal_approx(pieces[1][0].x, 15.0), "dashes 9 apart by 6 (%d)" % pieces.size())
	var screen := Vector2(400, 800)
	var safe := MapTravel.safe_rect(c, screen)
	_check(safe == Rect2(48, 140, 304, 500), "the safe area leaves the top bar and the card")
	# C-605: frame_view. Two ends 2 × the safe width apart (seen at zoom 17), no avatar offsets: one zoom level out.
	var scale := 512.0 * pow(2.0, 17.0)
	var ga := [-122.41, 37.80]; var gb := [-122.41 + 608.0 / scale * 360.0, 37.80]
	var view := MapTravel.frame_view(c, screen, 17.0, scale, ga, gb, Vector2.ZERO, Vector2.ZERO)
	_check(is_equal_approx(view.zoom, 16.0), "two ends 2 × the safe width apart: one zoom level out (%s)" % view.zoom)
	_check(MapTravel.frame_view(c, screen, 17.0, scale, ga, ga, Vector2.ZERO, Vector2.ZERO).zoom == 18.0, "one point: as close as fit_zoom allows (18)")
	_check(MapTravel.frame_view(c, screen, 20.0, 512.0 * pow(2.0, 20.0), ga, [-122.4102, 37.8001], Vector2.ZERO, Vector2.ZERO).zoom == 18.0,
		"close ends seen from 20: framed at 18 at most")
	_check(MapTravel.frame_view(c, screen, 17.0, scale, [-122.53, 37.70], [-122.34, 37.84], Vector2.ZERO, Vector2.ZERO).zoom == 11.0,
		"ends across the camera's whole box: out to fit_zoom's floor, 11")
	# The avatars (ends plus their pixel offsets) inside the safe area, their middle at its centre, near and far.
	var oa := Vector2(12, -35); var ob := Vector2(16, -52)
	# Q-961: the farthest homes (Ocean Beach, the south-west corner, the Outer Richmond) to the pier fit at 11.
	for pair in [[[-122.4085, 37.7990], [-122.4103, 37.8008]], [[-122.4180, 37.7600], [-122.4103, 37.8008]], [[-122.4103, 37.8008], [-122.4085, 37.7990]],
			[[-122.5050, 37.7550], [-122.4242, 37.8066]], [[-122.5050, 37.7100], [-122.4242, 37.8066]], [[-122.4242, 37.8066], [-122.5050, 37.7780]]]:
		var v := MapTravel.frame_view(c, screen, 17.0, scale, pair[0], pair[1], oa, ob)
		var s := 512.0 * pow(2.0, float(v.zoom))
		var a: Vector2 = Geo.project(pair[0][0], pair[0][1], [v.lon, v.lat], screen, s) + oa
		var b: Vector2 = Geo.project(pair[1][0], pair[1][1], [v.lon, v.lat], screen, s) + ob
		_check(safe.grow(0.5).has_point(a) and safe.grow(0.5).has_point(b) and ((a + b) * 0.5).distance_to(safe.get_center()) < 0.5 and v.zoom >= 11.0 and v.zoom <= 18.0,
			"framed: both avatars in the safe area, centred (zoom %.2f, %s, %s)" % [v.zoom, a, b])
	_check(is_equal_approx(MapTravel.arc(0.5), 0.5) and MapTravel.pop_curve(0.5) > 1.0 and is_equal_approx(MapTravel.standard(1.0), 1.0), "the v3 curves")

func _step(t: Control, ms: float) -> void:
	var n := ceili(ms / (STEP * 1000.0))
	for i in n: t._process(STEP)

## Steps the trip until it reaches `phase` (at most `limit_ms`).
func _until(t: Control, phase: int, limit_ms: float) -> void:
	var left := limit_ms
	while t.phase != phase and left > 0.0: _step(t, STEP * 1000.0); left -= STEP * 1000.0

func _travel_on(camera: Control, town: Node) -> Control:
	var t := MapTravel.new()
	t.process_mode = Node.PROCESS_MODE_DISABLED
	t.size = Vector2(400, 800)
	root.add_child(t)
	t.add_child(t.make_iris())
	t.iris.size = t.size
	t.camera = camera
	t.places = {"home": {"geo": HOME_GEO, "pin": null}, "town": {"geo": [TownEntry.LON, TownEntry.LAT], "pin": town}}
	t.shown = true
	return t

func _timeline() -> void:
	var camera := FakeCamera.new(); camera.size = Vector2(400, 800); root.add_child(camera)
	var town := FakePin.new(); root.add_child(town)
	MapTravel.at = MapTravel.HOME
	var t := _travel_on(camera, town)
	var top := Control.new(); root.add_child(top); t.fade_in.assign([top])
	var log: Array = []
	t.closed.connect(func(p): log.append(["closed", p]))
	t.cancelled.connect(func(p): log.append(["cancelled", p]))
	t.card_gone.connect(func(): log.append(["card"]))
	_step(t, 50)
	var idle_tip: Vector2 = camera.geo_screen(HOME_GEO[0], HOME_GEO[1]) + Vector2(12, -35)
	var still := true
	for i in 20:
		_step(t, 100)
		still = still and t.token.position.is_equal_approx(idle_tip - Vector2(17, 17))
	_check(t.token.visible and still, "the avatar stands still at the top right of home: no idle float over 2 s (C-624)")
	camera.moves = true
	_step(t, 400)
	_check(t.token.position.is_equal_approx(idle_tip - Vector2(17, 17)), "it holds still while the map moves")
	camera.moves = false
	var card := Control.new(); root.add_child(card)
	for i in 3: await process_frame # past the first frames, whose tweens do not advance yet
	_check(t.depart("town", card), "Go sets off from home to Washington Square")
	_check(t.walking() and t.heading("town") and not t.depart("home"), "one trip at a time")
	_step(t, 100)
	await create_timer(0.12).timeout
	_check(card.modulate.a < 1.0 and log.is_empty(), "the card fades out first (card_exit_ms)")
	_step(t, 70)
	_check(log == [["card"]] and t.phase == MapTravel.Phase.FRAME and camera.flights.size() == 1, "C-605: then frames both ends, though both were on screen")
	var safe := MapTravel.safe_rect(t.cfg, camera.size).grow(0.5)
	_check(safe.has_point(t._token_center("home")) and safe.has_point(t._token_center("town")) and camera.zoom >= 11.0 and camera.zoom <= 18.0,
		"both ends' avatars in the safe area (zoom %.2f)" % camera.zoom)
	_check(t.token.visible and t.token.position.is_equal_approx(t._token_center("home") - Vector2(17, 17)), "the avatar waits at home meanwhile")
	_step(t, 380)
	_check(t.phase == MapTravel.Phase.FRAME, "and holds the framed view (frame_hold_ms)")
	_step(t, 20)
	_check(t.phase == MapTravel.Phase.WALK and camera.flights.size() == 1, "400 ms later it walks")
	var home_tip: Vector2 = t._token_center("home")
	_step(t, 120)
	_check(t.token.scale.x > 1.05, "the avatar pops to 1.1 before it walks")
	# C-624: past the pop, the avatar rides the route itself, token_lift_px above it, without a hop (sampled each 50 ms).
	var no_hop := true
	for i in 12:
		_step(t, 50)
		var lift := 6.0 * MapTravel.pop_curve(clampf(t._t / 160.0, 0.0, 1.0))
		var on_route: Vector2 = t._point_on_route(t._wk) - Vector2(0, 17.0 + 6.0 + lift)
		no_hop = no_hop and t.phase == MapTravel.Phase.WALK and (t.token.position + Vector2(17, 17)).distance_to(on_route) < 0.01
	_check(no_hop, "walking: the avatar does not hop, it stays token_lift_px over the route (C-624)")
	var at_mid: Vector2 = t.token.position
	var start := home_tip - Vector2(17, 17)
	var pin_at: Vector2 = camera.geo_screen(TownEntry.LON, TownEntry.LAT)
	_check(at_mid.distance_to(start) > 40.0 and at_mid.distance_to(pin_at) > 40.0, "half way it is between home and the pin")
	var a := home_tip + Vector2(0, 23); var b := pin_at + Vector2(16, -52) + Vector2(0, 23)
	var mid := (a + b) * 0.5
	_check((at_mid + Vector2(17, 17)).y < mid.y, "on an arc above the straight line")
	_check(town.poses.any(func(p): return absf(p[0]) > 0.5 and p[1] == 1.0), "the pin floats while it waits")
	await process_frame
	_check(t._route_left, "the dashed route is drawn")
	_step(t, 700)
	_check(t.phase == MapTravel.Phase.ARRIVE, "it arrives after token_pop_ms + 1.2 s")
	_check(not t.iris.visible, "the iris waits iris_delay_ms")
	_step(t, 100)
	_check(town.poses[-1][1] > 1.1, "the pin pops at the arrival")
	_step(t, 200)
	_check(t.iris.visible and (t.iris.material as ShaderMaterial).get_shader_parameter("radius") > 0.0, "then closes on the pin")
	_check(is_equal_approx((t.iris.material as ShaderMaterial).get_shader_parameter("center").distance_to(pin_at + Vector2(0, -20)), 0.0), "centred on the pin's disc")
	_step(t, 320)
	_check(log[-1] == ["closed", "town"] and MapTravel.at == "town" and t.phase == MapTravel.Phase.CLOSED, "closed: the room may open; the avatar is at the pin")
	_check(town.poses[-1] == [0.0, 1.0], "the pin is back to its own size")
	_check(not t.token.visible, "nothing of the map shows under the closed iris")
	# The way back (R-01..R-03).
	t.come_back("town", "town")
	_check(t.iris.visible and top.modulate.a == 0.0 and not t.token.visible, "back on the map: the iris covers it, the top bar is hidden")
	_step(t, 250)
	_check(top.modulate.a > 0.0 and top.modulate.a < 1.0, "the top bar fades in at the end of the iris")
	_step(t, 100)
	_check(not t.iris.visible and t.token.visible and t.token.scale.x < 1.0, "the avatar lands after the iris (from 0.6)")
	_step(t, 200)
	_check(t.phase == MapTravel.Phase.IDLE and top.modulate.a == 1.0 and t.token.scale.x == 1.0, "and stands at the pin")
	var town_tip: Vector2 = pin_at + Vector2(16, -52)
	_check(t.token.position.distance_to(town_tip - Vector2(17, 17)) <= 2.01, "the avatar's anchor is the pin's top right (token_offset_pin)")
	# A tap while walking: the end in skip_ms.
	_check(t.depart("home"), "home again")
	_step(t, 600)
	t.skip()
	_check(t.phase == MapTravel.Phase.SKIP, "a tap skips")
	_step(t, 130)
	_check(t.phase == MapTravel.Phase.ARRIVE, "and it is there skip_ms later")
	_step(t, 600)
	_check(log[-1] == ["closed", "home"] and MapTravel.at == "home", "the iris closes on home")
	# Long frames back on the map (the scene switch, a slow phone): shut for open_hold_frames, then max_step_ms a frame.
	t.come_back("home", "home")
	t._process(1.0)
	_check(t.phase == MapTravel.Phase.OPEN and (t.iris.material as ShaderMaterial).get_shader_parameter("radius") == 0.0, "the first frames back keep the iris shut (open_hold_frames)")
	t._process(1.0); t._process(1.0)
	_check(t.phase == MapTravel.Phase.OPEN and is_equal_approx(t._t, 100.0), "a 1 s frame moves the iris on by max_step_ms only")
	_step(t, 600)
	# Back while walking: back where it left.
	_check(t.depart("town"), "out again")
	_step(t, 1300)
	_check(t.cancel(), "Back while walking calls it off")
	_check(t.phase == MapTravel.Phase.CANCEL, "the avatar walks back")
	_step(t, 210)
	_check(t.phase == MapTravel.Phase.IDLE and MapTravel.at == "home" and log[-1] == ["cancelled", "home"], "home again, the trip cancelled")
	await process_frame
	_check(not t.iris.visible and not t._route_left, "no iris, no route left")
	# The farm wait (Enter my farm): held at the arrival until the farm is read; Back still cancels then.
	t.depart("home"); t.hold = true
	_step(t, 170)
	_check(t.phase == MapTravel.Phase.ARRIVE, "setting off where it stands goes straight to the iris")
	_step(t, 1000)
	_check(t.phase == MapTravel.Phase.ARRIVE and not t.iris.visible, "held: the iris waits for the farm")
	t.hold = false
	_step(t, 400)
	_check(log[-1] == ["closed", "home"], "the farm read: the iris closes on home (iris_close_ms)")
	t.come_back("home", "home"); _step(t, 600)
	MapTravel.at = "town"
	t.depart("home"); t.hold = true
	_step(t, 3000)
	_check(t.phase == MapTravel.Phase.ARRIVE and t.cancel() and MapTravel.at == "town", "Back while the farm loads: back where it left")
	# Framing (C-605): an end far off screen; the hold waits for the flight to land.
	MapTravel.at = "home"
	camera.center = PackedFloat64Array([TownEntry.LON + 0.02, TownEntry.LAT]); camera.zoom = 18.0
	camera.flights.clear(); camera.airborne = true
	t.depart("town"); _step(t, 170)
	_check(camera.flights.size() == 1 and camera.flights[0][2] >= 11.0 and camera.flights[0][2] <= 18.0, "an end off screen: fly_to frames both (%s)" % [camera.flights])
	_step(t, 1500)
	_check(t.phase == MapTravel.Phase.FRAME and t.token.position.is_equal_approx(t._token_center("home") - Vector2(17, 17)), "the avatar waits at home while the camera flies")
	camera.airborne = false
	_step(t, 390)
	_check(t.phase == MapTravel.Phase.FRAME, "the hold counts from the landing")
	_step(t, 20)
	_check(t.phase == MapTravel.Phase.WALK, "then it walks")
	t.cancel(false)
	_check(MapTravel.at == "home" and t.phase == MapTravel.Phase.IDLE, "a cancel without its walk back")
	# A far destination (the Mission to Washington Square, about 4.5 km): framed whole, zoomed out under 15.
	var far := {"geo": [-122.4180, 37.7600], "pin": null}
	t.places["far"] = far
	camera.center = PackedFloat64Array([-122.4094, 37.7999]); camera.zoom = 17.0; camera.flights.clear()
	MapTravel.at = "far"
	t.depart("town"); _step(t, 170)
	_check(camera.flights.size() == 1 and camera.zoom < 15.0 and camera.zoom >= 11.0, "far: the camera zooms out past the old floor of 15 (%.2f)" % camera.zoom)
	_check(safe.has_point(t._token_center("far")) and safe.has_point(t._token_center("town")), "far: both avatars in the safe area")
	_step(t, 400)
	for i in 60:
		_step(t, 50)
		var on_screen := Rect2(Vector2.ZERO, t.size).has_point(t.token.position + Vector2(17, 17))
		if t.phase == MapTravel.Phase.WALK and not on_screen: _check(false, "far: the avatar left the screen mid-walk at %s" % t.token.position); break
	_check(t.phase in [MapTravel.Phase.ARRIVE, MapTravel.Phase.CLOSED], "far: the whole walk stayed on screen and arrived")
	_step(t, 600)
	t.come_back("town", "town"); _step(t, 600)
	t.places.erase("far")
	# A tap while framing skips; Back while framing calls it off.
	MapTravel.at = "town"
	t.depart("home"); _step(t, 300)
	_check(t.phase == MapTravel.Phase.FRAME, "framing")
	t.skip()
	_check(t.phase == MapTravel.Phase.SKIP, "a tap while framing skips to the end")
	_step(t, 1000)
	t.come_back("home", "home"); _step(t, 600)
	t.depart("town"); _step(t, 300)
	_check(t.phase == MapTravel.Phase.FRAME and t.cancel() and t.phase == MapTravel.Phase.IDLE and MapTravel.at == "home", "Back while framing: called off, at home")
	camera.center = PackedFloat64Array([-122.4094, 37.7999]); camera.zoom = 17.0
	# Reduced motion (C-605): the camera jumps to the framed view (no flight), holds 300 ms, then a 120 ms fade.
	UiMotion.reduced = true
	camera.flights.clear(); camera.jumps.clear()
	t.depart("town"); _step(t, 170)
	_check(t.phase == MapTravel.Phase.FRAME and camera.flights.is_empty() and camera.jumps.size() == 1, "reduced: a jump to the framed view, no flight")
	_check(safe.has_point(t._token_center("home")) and safe.has_point(t._token_center("town")), "reduced: both avatars in the safe area")
	_step(t, 280)
	_check(t.phase == MapTravel.Phase.FRAME and not t._route_left, "reduced: held (reduced_frame_hold_ms), no route")
	_step(t, 20)
	_check(t.phase == MapTravel.Phase.ARRIVE, "reduced: then straight to the end, no walk")
	_step(t, 60)
	_check(t.iris.visible and t.iris.modulate.a > 0.2 and t.iris.modulate.a < 0.8, "reduced: the cover fades in")
	_step(t, 80)
	_check(log[-1] == ["closed", "town"], "reduced: 120 ms later the room may open")
	t.come_back("town", "town"); _step(t, 60)
	_check(t.iris.modulate.a < 0.8 and top.modulate.a == 1.0, "reduced: the cover fades out, the top bar is there")
	_step(t, 100)
	_check(t.phase == MapTravel.Phase.IDLE and t.token.visible and t.token.scale.x == 1.0, "reduced: the avatar is simply there")
	# Reduced: a tap while held goes to the fade; Back calls it off.
	t.depart("home"); _step(t, 250)
	t.skip()
	_check(t.phase == MapTravel.Phase.ARRIVE, "reduced: a tap while held: straight to the fade")
	_step(t, 200)
	t.come_back("home", "home"); _step(t, 200)
	t.depart("town"); _step(t, 250)
	_check(t.phase == MapTravel.Phase.FRAME and t.cancel() and MapTravel.at == "home" and t.phase == MapTravel.Phase.IDLE, "reduced: Back while held calls it off")
	UiMotion.reduced = false
	t.shown = false; _step(t, 20)
	_check(not t.token.visible, "no home (or no own farm): no avatar")
	for n in [t, camera, town, top, card]: n.queue_free()
	await process_frame

func _map() -> void:
	ProjectSettings.set_setting(OWN_FARM, true)
	ProjectSettings.set_setting(FAKE_CLAIMS, true)
	MapTravel.at = MapTravel.HOME; MapTravel.home_parcel = ""
	var plugin := Plugin.new(); root.add_child(plugin)
	var bridge := Android.new(); bridge._plugin = plugin
	var router := Router.new(); var real_router := RouterFixture.install(root, router)
	var page := MapPage.new(); root.add_child(page)
	router.page = page
	var selector := Selector.new(); page.add_child(selector)
	var claims := Claims.new(); page.add_child(claims)
	page._selector = selector; page._claims = claims; page._bridge = bridge
	page._render()
	var t: Control = page._travel
	_check(t.get_parent() == page._hud and t.get_index() > page._entry.get_index(), "the avatar draws over the pins")
	_check(t.iris.get_parent() == page._hud and t.iris.get_index() == page._hud.get_child_count() - 1, "the iris covers the map's panels and keys")
	_check(t.shown and MapTravel.home_parcel == "p-home" and t.places.has("home") and t.places.has(page.TOWN), "home and the pin are the avatar's places")
	# Go on the Washington Square card.
	page._entry.open_card()
	page._open_town()
	_check(t.heading(page.TOWN) and router.opened.is_empty(), "Go walks to the pin before the room opens")
	page._on_map_tap(Vector2(0.5, 0.5))
	_check(selector.taps == 0 and t.phase == MapTravel.Phase.SKIP, "a tap while walking skips instead of picking a building")
	_step(t, 200)
	_check(not page._entry.is_open(), "the place card closed as the trip set off")
	_check(page.is_back_navigation_locked() and t.phase == MapTravel.Phase.ARRIVE, "Back past the arrival waits for the room")
	_step(t, 600)
	await process_frame
	_check(router.opened.size() == 1 and router.opened[0][0] == page.ROOM, "the iris closed: the room opens")
	var args: Dictionary = router.opened[0][1]
	_check(args.get(LoadingLayer.BACKDROP) == Color(page.OCCLUSION_COLOR), "its loading layer stands on the iris colour")
	await process_frame
	await process_frame
	_check(page._suspended and page._inside == page.TOWN and MapTravel.at == page.TOWN, "the room is up; the avatar is at the pin")
	router.back()
	_check(t.phase == MapTravel.Phase.OPEN and page._inside.is_empty(), "back from the room: the iris opens from the pin")
	_step(t, 600)
	_check(t.phase == MapTravel.Phase.IDLE and t.token.visible and MapTravel.at == page.TOWN, "the avatar stays at the pin")
	# Enter my farm from the pin: the walk home, then the farm once read.
	page._enter_farm()
	_check(selector.farms == 1 and t.heading(MapTravel.HOME) and t.hold, "Enter my farm reads the farm and walks home meanwhile")
	_step(t, 2500)
	_check(t.phase == MapTravel.Phase.ARRIVE and router.opened.size() == 1, "home before the farm is read: it waits")
	selector.busy = false
	page._open_host({"dataset_version": "r8", "block_id": "p-home"})
	_step(t, 600)
	await process_frame
	_check(router.opened.size() == 2 and router.opened[1][0] == page.HOST and router.opened[1][1].get("own_parcel") == true, "the iris closed on home: the own farm opens")
	_check(not router.opened[1][1].has(LoadingLayer.BACKDROP), "C-289: the farm loads on the map picture, not the iris colour")
	await process_frame
	await process_frame
	# SEN-C-629 (V-2237): the farm's Energy card asked for Jasmine (`Show on map`) as it left.
	TownEntry.request_focus()
	page._camera.center = PackedFloat64Array([-122.4300, 37.7800]) # the map left looking elsewhere: the pin off screen
	var before_back: int = page._camera.flights.size()
	router.back()
	await process_frame
	_check(t.phase == MapTravel.Phase.OPEN and not page._entry.is_open() and TownEntry.focus_asked(),
		"SEN-C-629: back from the farm the iris opens first; Washington Square's card waits, the ask kept")
	_step(t, 600)
	_check(MapTravel.at == MapTravel.HOME and t.phase == MapTravel.Phase.IDLE, "back from the farm, at home")
	await process_frame
	_check(page._entry.is_open() and not TownEntry.focus_asked(), "SEN-C-629: the iris open, Washington Square's card opens; the ask taken")
	_check(page._camera.flights.size() > before_back and page._camera.flights.back() == [TownEntry.LON, TownEntry.LAT, page._camera.zoom],
		"SEN-C-629: …the map flies to its pin (%s)" % [page._camera.flights.slice(before_back)])
	_check(MapTravel.at == MapTravel.HOME and router.opened.size() == 2, "SEN-C-629: nothing walks or opens")
	page._entry.close_card()
	await process_frame
	# Back while walking.
	page._entry.open_card(); page._open_town()
	var flights: int = page._camera.flights.size()
	_until(t, MapTravel.Phase.FRAME, 1000)
	_check(page._camera.flights.size() == flights + 1, "C-605: Go on the card: the map's camera flies to frame both ends")
	_until(t, MapTravel.Phase.WALK, 3000)
	var framed := MapTravel.safe_rect(t.cfg, page._camera.size).grow(1.0)
	_check(framed.has_point(t._token_center(MapTravel.HOME)) and framed.has_point(t._token_center(page.TOWN)),
		"C-605: landed, both ends' avatars in the safe area before the walk (zoom %.2f)" % page._camera.zoom)
	_step(t, 300)
	_check(page.is_back_navigation_locked() and t.phase == MapTravel.Phase.CANCEL, "Back while walking calls the trip off")
	_step(t, 250)
	_check(MapTravel.at == MapTravel.HOME and router.opened.size() == 2 and page._preloading.is_empty(), "nothing opened, the avatar is home")
	# A room that cannot open: the iris opens again and the avatar goes home.
	router.push = false
	page._entry.open_card(); page._open_town()
	_step(t, 2500)
	await process_frame
	await process_frame
	_check(router.opened.size() == 3 and not page._suspended and t.phase == MapTravel.Phase.OPEN and MapTravel.at == MapTravel.HOME,
		"the room failed: the iris opens, the avatar is back home")
	_step(t, 600)
	# A farm read that fails calls the trip home off.
	router.push = true
	MapTravel.at = page.TOWN
	page._enter_farm()
	_step(t, 300)
	selector.busy = false; page._render()
	await process_frame
	_check(MapTravel.at == page.TOWN and t.phase == MapTravel.Phase.IDLE and not page._travel_card, "the farm read failed: back at the pin, the card back")
	# The app leaves for the background mid-walk.
	MapTravel.at = MapTravel.HOME
	page._entry.open_card(); page._open_town()
	_step(t, 500)
	var opened := router.opened.size()
	page._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(t.phase == MapTravel.Phase.IDLE and MapTravel.at == MapTravel.HOME, "a walk left for the background is called off")
	page._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_step(t, 600)
	await process_frame
	var walk_back := [t.phase, MapTravel.at, t.iris.visible, t.token.visible, page._travel_card, router.opened.size()]
	_check(walk_back == [MapTravel.Phase.IDLE, MapTravel.HOME, false, true, false, opened], "back from the background: home, nothing opened (%s)" % [walk_back])
	# C-207: the same between the arrival and the iris closed (ARRIVE).
	page._entry.open_card(); page._open_town()
	_until(t, MapTravel.Phase.ARRIVE, 5000); _step(t, 200)
	_check(t.phase == MapTravel.Phase.ARRIVE and t.iris.visible, "at the pin, the iris closing")
	page._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(t.phase == MapTravel.Phase.IDLE and MapTravel.at == MapTravel.HOME and not t.iris.visible, "an arrival left for the background is called off")
	page._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_step(t, 600)
	await process_frame
	var arrive_back := [t.phase, MapTravel.at, t.iris.visible, t.token.visible, page._travel_card, router.opened.size()]
	_check(arrive_back == walk_back, "back from the background: as after a walk (%s)" % [arrive_back])
	# Held at home for the farm read (Enter my farm): called off too; the read that lands later opens nothing.
	MapTravel.at = page.TOWN
	selector.busy = false
	page._enter_farm()
	_step(t, 2500)
	_check(t.phase == MapTravel.Phase.ARRIVE and t.hold and selector.busy, "held at home for the farm")
	page._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(t.phase == MapTravel.Phase.IDLE and MapTravel.at == page.TOWN and page._drop_farm, "the wait left for the background is called off")
	page._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	selector.busy = false
	page._open_host({"dataset_version": "r8", "block_id": "p-home"})
	_step(t, 600)
	await process_frame
	_check(router.opened.size() == opened and MapTravel.at == page.TOWN and t.phase == MapTravel.Phase.IDLE and not page._drop_farm,
		"back from the background: at the pin, the late farm read opens nothing")
	# C-232: the Aquatic Park pin is a place too; Go walks there and the pier opens (as Washington Square's room).
	_check(t.places.has(page.PIER) and page._pier.visible and t.get_index() > page._pier.get_index(), "the pier's pin is a place, under the avatar")
	page._pier.open_card()
	_check(page._pier.is_open() and not page._entry.is_open(), "the pier's card opens")
	page._entry.open_card()
	_check(page._entry.is_open() and not page._pier.is_open(), "one place card at a time")
	page._entry.close_card()
	page._pier.open_card(); page._open_pier()
	_check(t.heading(page.PIER), "Go walks to the pier")
	_step(t, 2500)
	_step(t, 1000)
	await process_frame
	await process_frame
	_check(router.opened.back()[0] == page.PIER_ROOM and router.opened.back()[1].get("parcel_id") == "p-home", "the iris closed: the pier opens on the home's save")
	await process_frame
	await process_frame
	_check(page._inside == page.PIER and MapTravel.at == page.PIER, "the avatar is at the pier")
	router.back()
	_step(t, 600)
	_check(t.phase == MapTravel.Phase.IDLE and MapTravel.at == page.PIER, "back from the pier, the avatar stays there")
	# C-438: at Lv2 the North Beach Pizzeria's pin is a place too; Go walks there and the pizzeria opens on the home's save.
	page.home_farm = {"level": 2}; page._farm_parcel = "p-home"
	page._render()
	_check(t.places.has(page.PIZZERIA) and page._pizza.visible and t.get_index() > page._pizza.get_index(),
		"the pizzeria's pin is a place, under the avatar")
	page._pizza.open_card(); page._open_pizzeria()
	_check(t.heading(page.PIZZERIA), "Go walks to the pizzeria")
	_step(t, 2500)
	_step(t, 1000)
	await process_frame
	await process_frame
	_check(router.opened.back()[0] == page.PIZZERIA_ROOM and router.opened.back()[1].get("parcel_id") == "p-home",
		"the iris closed: the pizzeria opens on the home's save")
	await process_frame
	await process_frame
	_check(page._inside == page.PIZZERIA and MapTravel.at == page.PIZZERIA, "the avatar is at the pizzeria")
	var pier_args: Array = router.opened.filter(func(o: Array) -> bool: return o[0] == page.PIER_ROOM)
	_check(not pier_args.is_empty() and pier_args.back()[1].has(PhoneKey.ARG) and not router.opened.back()[1].has(PhoneKey.ARG),
		"SEN-C-598: the pier is handed the home's save for its phone button, the pizzeria is not (SEN-C-591#4)")
	router.back()
	_step(t, 600)
	_check(t.phase == MapTravel.Phase.IDLE and MapTravel.at == page.PIZZERIA, "back from the pizzeria, the avatar stays there")
	await _phone(page)
	page.queue_free(); plugin.queue_free()
	await process_frame
	for path in router.adopted: ResourceLoader.load_threaded_get(path)
	RouterFixture.restore(root, router, real_router)
	ProjectSettings.set_setting(OWN_FARM, null)
	ProjectSettings.set_setting(FAKE_CLAIMS, null)

## SEN-C-598 (design SEN-C-597 D-1630 frames 1, 2): the phone button on the home's save as last read, in the side keys'
## column at the farm's height, 8 over My home when a raised card lifts it higher; under a place card as the side keys;
## Back closes its phone first.
func _phone(page: Control) -> void:
	var key: Control = page.phone_key
	page._render_phone()   # this file's map renders only the pin and the avatar
	_check(key.get_parent() == page._hud and key.visible, "the phone button shows with the home's save")
	page._pizza.open_card()
	_check(not key.visible, "a place card open: no phone button, as no side keys")
	page._pizza.close_card()
	_check(key.visible, "the card closed: back")
	page._farm_parcel = "p-other"; page._render_phone()
	_check(not key.visible and page._phone_save().is_empty(), "another parcel's save (or none): no phone button, nothing handed on")
	page._farm_parcel = "p-home"; page._render_phone()
	key.seen_path = "user://test_map_travel_phone_%d.json" % OS.get_process_id()
	key.show_save("p-home", page.home_farm, page.farm_now())
	await process_frame
	var size: Vector2 = key.size
	page._home.show()
	page._home.position = Vector2(size.x - 52.0, 150.0)
	key._place()
	var glass: Rect2 = key.button.get_global_rect().grow(-PhoneKey.INSET)
	_check(absf(page.side_keys_top() - 154.0) < 0.1 and absf(glass.end.y - 146.0) < 0.5 and key.button.get_global_rect().end.y == 150.0,
		"My home lifted by a raised card: the glass 8 over its glass, the hit areas stacked (D-1630 frame 2)")
	page._home.position = Vector2(size.x - 52.0, size.y - 120.0)
	key._place()
	_check(key.button.get_global_rect().is_equal_approx(Rect2(size.x - 52.0, size.y - PhoneKey.FARM_BOTTOM - 44.0, 44.0, 44.0)),
		"the side keys low: the farm's height, in their column (D-1630 frame 1)")
	key.open_phone()
	_check(key.phone_open() and page.is_back_navigation_locked() and not key.phone_open() and not page._quit_confirm.visible,
		"Back closes the phone first, not the quit question")
	DirAccess.remove_absolute(key.seen_path)

## The room's loading layer after a trip (AppRouter's default one, given the backdrop): Loading on the iris colour, no
## paper or map picture; without it the layer is as it was.
func _loading_backdrop() -> void:
	for case in [[Color("E7F0DF"), Color("E7F0DF"), false], [null, GameUi.PAPER, true]]:
		var layer: CanvasLayer = LoadingLayer.new()
		layer.english = true
		if case[0] != null: layer.backdrop = case[0]
		root.add_child(layer)
		var background: ColorRect = layer.get_child(0)
		var picture: TextureRect = background.get_child(0)
		_check(background.color == case[1] and picture.visible == case[2] and layer.message.text == "Loading...",
			"the loading layer on %s: picture %s" % [case[1].to_html(false), case[2]])
		layer.queue_free()
	await process_frame

## C-289: the parcel's own scene starts loading on the loader's threads as the farm is asked for (Enter, Preview), held
## from the farm's opening until back on the map; also where the router loads on the main thread (C-301: sync_loads).
func _farm_view_preload() -> void:
	var router := Router.new(); var real_router := RouterFixture.install(root, router)
	var page := MapPage.new(); root.add_child(page)
	page._preload_farm_view()
	await _warm_done(page)
	_check(router.sync_loads and page._view_loading,
		"C-289: Enter starts loading the farm's scene at once (C-300: once the layout's scripts are in; C-301: under sync_loads too)")
	await _view_load_done(page)
	page._settle_farm_view(true)
	_check(not page._view_loading and page._farm_view != null, "C-289: the farm opening takes it and holds it")
	_check(ResourceLoader.load_threaded_request(page.FARM_VIEW, "PackedScene") == OK
		and ResourceLoader.load_threaded_get_status(page.FARM_VIEW) == ResourceLoader.THREAD_LOAD_LOADED,
		"C-289: the host's own request finds it loaded")
	ResourceLoader.load_threaded_get(page.FARM_VIEW)
	page.resume()
	_check(page._farm_view == null, "C-289: back on the map it is let go")
	# The farm opens before the early load is done: kept here until the host has asked for it, then handed to AppRouter.
	# Once the scene let go has left the cache: still cached, the next request would find it loaded at once.
	var until := Time.get_ticks_msec() + VIEW_LOAD_WAIT_MS
	while ResourceLoader.has_cached(page.FARM_VIEW) and Time.get_ticks_msec() < until:
		await process_frame
	page._preload_farm_view()
	await _warm_done(page)
	page._settle_farm_view(true, false)
	_check(page._view_loading and page._farm_view == null, "C-289: a load still under way is kept while the host opens")
	await _view_load_done(page)
	page._settle_farm_view(true)
	_check(not page._view_loading and page._farm_view != null, "C-289: and taken once the host is up")
	page._settle_farm_view(false)
	_check(page._farm_view == null, "C-289: called off, it is let go")
	page.queue_free(); await process_frame
	RouterFixture.restore(root, router, real_router)

## C-300: the parcel's layout starts on a worker thread as soon as its data is read (the map's _open_host), none under
## sync_loads; the map drops it when the parcel does not open from here (the trip called off, the host never up).
func _farm_layout_ahead() -> void:
	var Job: GDScript = load("res://modules/dynamic_farm/farm_layout_job.gd")
	var farm = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/r4/p-5402049.json"))
	var router := Router.new(); var real_router := RouterFixture.install(root, router)
	var page := MapPage.new(); root.add_child(page)
	page._lay_out_ahead(farm)
	_check(Job.waiting() == 0 and page._ahead_farm.is_empty(), "C-300: no layout ahead under sync_loads")
	router.sync_loads = false
	# V-1294: the layout's scripts are never loaded alongside the parcel's scene (the loader deadlocked on an emulator):
	# Enter loads them first, on their own, the scene only then; the layout asked for meanwhile starts once they are in,
	# alongside the scene's load.
	Job.release() # the script an earlier warm gave (nothing waits for it)
	var until := Time.get_ticks_msec() + VIEW_LOAD_WAIT_MS
	while ResourceLoader.has_cached(page.FARM_VIEW) and Time.get_ticks_msec() < until:
		await process_frame
	page._preload_farm_view()
	# Still cached from the tests before (scripts outlive their scenes here), nothing loads first: a fresh process,
	# test_layout_warm.gd.
	var warmed: bool = Job.warming()
	_check(warmed == page._view_queued and (not warmed or not page._view_loading
		and ResourceLoader.load_threaded_get_status(page.FARM_VIEW) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE),
		"C-300: Enter loads the layout's scripts first (when not loaded already), the parcel's scene not yet")
	page._lay_out_ahead(farm)
	_check(Job.waiting() == 1 and page._ahead_farm == farm, "C-300: the parcel's data read, its layout is asked for at once")
	_check(not warmed or Job.pending() == 1, "C-300: the layout's scripts still loading, the layout waits for them")
	until = Time.get_ticks_msec() + VIEW_LOAD_WAIT_MS
	while Job.warming() and Time.get_ticks_msec() < until: await process_frame
	await process_frame
	_check(not page._view_queued and page._view_loading and Job.waiting() == 1,
		"C-300: the scripts in, the parcel's scene starts loading (%s %s %d)" % [page._view_queued, page._view_loading, Job.waiting()])
	_check(Job.pending() == 0 and Job._script != null,
		"C-300: and the layout starts alongside it, with the script warm gave (pending %d, script %s)" % [Job.pending(), Job._script != null])
	await _view_load_done(page)
	await process_frame
	await process_frame
	_check(Job.waiting() == 1 and Job.pending() == 0, "C-300: the parcel's scene loaded, its layout has started either way")
	page._settle_farm_view(false)
	page._drop_preload()
	_check(Job.waiting() == 0 and page._ahead_farm.is_empty(), "C-300: the trip called off, it is dropped")
	page._lay_out_ahead(farm)
	page._exit_tree()
	_check(Job.waiting() == 0, "C-300: the map gone, it is dropped")
	page.queue_free(); await process_frame
	until = Time.get_ticks_msec() + VIEW_LOAD_WAIT_MS
	while Job.orphans() > 0 and Time.get_ticks_msec() < until: await process_frame
	_check(Job.orphans() == 0, "C-300: the dropped layouts finish and are freed")
	RouterFixture.restore(root, router, real_router)

## C-300: waits (by the clock) for the layout's scripts Enter loads first; the farm's scene is asked for then.
func _warm_done(page: Node) -> void:
	var until := Time.get_ticks_msec() + VIEW_LOAD_WAIT_MS
	while page._view_queued and Time.get_ticks_msec() < until:
		await process_frame

## Waits for the farm scene's threaded load by the clock, not a frame count: headless frames are short, and on a slower
## runner the scene (heavier with each new model) outlasted 600 of them.
func _view_load_done(page: Node) -> void:
	var until := Time.get_ticks_msec() + VIEW_LOAD_WAIT_MS
	while ResourceLoader.load_threaded_get_status(page.FARM_VIEW) == ResourceLoader.THREAD_LOAD_IN_PROGRESS \
			and Time.get_ticks_msec() < until:
		await process_frame

## SEN-C-878: a trip (Washington Square, the pier, Enter my farm) ending while the profile's script is still on its loader
## thread (SEN-C-871: no scene's load beside it, V-1294) hands its scene to AppRouter at once, the iris closed: the load
## held back there under its loading layer (test_app_router_stack.gd), not on the map with nothing over it. Before, the
## map itself waited for the script, frame by frame, and only then asked AppRouter for the scene.
func _trips_beside_profile() -> void:
	const Warm := preload("res://scenes/dynamic_farm/profile_warmup.gd")
	ProjectSettings.set_setting(OWN_FARM, true)
	ProjectSettings.set_setting(FAKE_CLAIMS, true)
	MapTravel.at = MapTravel.HOME; MapTravel.home_parcel = ""
	var plugin := Plugin.new(); root.add_child(plugin)
	var bridge := Android.new(); bridge._plugin = plugin
	var router := Router.new(); var real_router := RouterFixture.install(root, router)
	var page := MapPage.new(); root.add_child(page)
	router.page = page
	var selector := Selector.new(); page.add_child(selector)
	var claims := Claims.new(); page.add_child(claims)
	page._selector = selector; page._claims = claims; page._bridge = bridge
	page._render()
	var t: Control = page._travel
	var loader := HeldProfileLoader.new()
	ResourceLoader.add_resource_format_loader(loader, true)
	var made_file: String = Warm.made_file
	Warm.made_file = "user://test_map_travel_profile_%d.cfg" % OS.get_process_id()
	_check(not ResourceLoader.has_cached(loader.PATH) and ResourceLoader.load_threaded_request(loader.PATH, "GDScript") == OK,
		"SEN-C-878: the profile's script asked for on a loader thread")
	Warm._warming = true; Warm._loading = true   # as its warm-up does (profile_warmup.gd _process)
	_check(Warm.loading(), "SEN-C-878: held there: the profile's warm-up loading")
	# Washington Square.
	page._entry.open_card(); page._open_town()
	_until(t, MapTravel.Phase.CLOSED, 6000)
	_check(t.phase == MapTravel.Phase.CLOSED and router.opened.size() == 1 and router.opened[0][0] == page.ROOM
			and router.holds == [true] and router.opened[0][1].get(LoadingLayer.BACKDROP) == Color(page.OCCLUSION_COLOR),
		"SEN-C-878: the iris closed on Washington Square: the room handed to AppRouter at once, its load held back under its loading layer (%s)" % [router.holds])
	_check(page._preloading.is_empty(), "SEN-C-878: …no load of the room's beside the profile's")
	await process_frame
	await process_frame
	_check(page._suspended and page._inside == page.TOWN, "SEN-C-878: the room up")
	router.back()
	_step(t, 600)
	# The pier.
	page._pier.open_card(); page._open_pier()
	_until(t, MapTravel.Phase.CLOSED, 6000)
	_check(router.opened.size() == 2 and router.opened[1][0] == page.PIER_ROOM and router.holds == [true, true],
		"SEN-C-878: the iris closed on the pier: handed to AppRouter at once, held back there (%s)" % [router.holds])
	await process_frame
	await process_frame
	router.back()
	_step(t, 600)
	# Enter my farm.
	page._enter_farm()
	_step(t, 2500)
	selector.busy = false
	page._open_host({"dataset_version": "r8", "block_id": "p-home"})
	_until(t, MapTravel.Phase.CLOSED, 2000)
	_check(router.opened.size() == 3 and router.opened[2][0] == page.HOST and router.holds == [true, true, true],
		"SEN-C-878: the iris closed on home: the farm handed to AppRouter at once, held back there (%s)" % [router.holds])
	await process_frame
	await process_frame
	router.back()
	_step(t, 600)
	# The script in: nothing held any more.
	loader.gate.post()
	var until := Time.get_ticks_msec() + 10000
	while Warm.loading() and Time.get_ticks_msec() < until: await process_frame
	_check(not Warm.loading() and router.hold_given.is_valid() and router.hold_given.get_object() == Warm
			and router.hold_given.call() == false,
		"SEN-C-878: the script in, the map's hold lets go; SEN-C-880: ProfileWarmup's own, not the map's")
	page._entry.open_card(); page._open_town()
	_until(t, MapTravel.Phase.CLOSED, 6000)
	_check(router.opened.size() == 4 and router.holds == [true, true, true, false], "SEN-C-878: a later trip's scene is not held (%s)" % [router.holds])
	await process_frame
	await process_frame
	router.back()
	_step(t, 600)
	page.queue_free(); plugin.queue_free()
	await process_frame
	for path in router.adopted: ResourceLoader.load_threaded_get(path)
	RouterFixture.restore(root, router, real_router)
	ResourceLoader.remove_resource_format_loader(loader)
	Warm.forget()
	DirAccess.remove_absolute(Warm.made_file)
	Warm.made_file = made_file
	ProjectSettings.set_setting(OWN_FARM, null)
	ProjectSettings.set_setting(FAKE_CLAIMS, null)

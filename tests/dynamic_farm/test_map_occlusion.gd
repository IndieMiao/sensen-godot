extends SceneTree
const Android := preload("res://scenes/map_poc/map_bridge_android.gd")
const RouterFixture := preload("res://tests/dynamic_farm/app_router_fixture.gd")
const OWN_FARM := "sensen/dynamic_farm/own_farm"
class Plugin extends Node:
	var supported := true
	var surface_supported := true
	var calls: Array = []
	var shown := true
	var opaque := false
	func has_java_method(method: String) -> bool:
		if method == "setGodotSurfaceOpaque": return supported and surface_supported
		return supported and method in ["setMapOcclusionColor", "getMapVisibilityState", "setMapVisible"]
	func setMapOcclusionColor(rgb: String) -> void: calls.append(["color", rgb])
	func setGodotSurfaceOpaque(value: bool) -> void:
		opaque = value; calls.append(["surface", value])
	func setMapVisible(value: bool) -> void:
		shown = value; calls.append(["visible", value])
	func getMapVisibilityState() -> String:
		return JSON.stringify({"scene_visible": shown, "sample_uptime_ms": 123})
class Selector extends Node:
	var bridge: MapBridge
	var activations := 0
	func pause() -> void: bridge.set_map_visible(false)
	func activate() -> void: activations += 1
class Claims extends Node:
	var state := "none"
	func status(_id: String) -> String: return state
class TestCamera extends Control:
	var center := [-122.45, 37.73]
	var zoom := 17.5
	var updates := 0
	var stops := 0
	func _changed() -> void: updates += 1
	func stop() -> void: stops += 1
class MapPage extends "res://scenes/dynamic_farm/dynamic_farm_map.gd":
	func _ready() -> void:
		_hud = Control.new(); add_child(_hud)
		_message = Label.new(); _hud.add_child(_message)
		_camera = TestCamera.new(); add_child(_camera)
	func _render() -> void: pass
class Router extends Node:
	signal load_failed
	var bridge: MapBridge
	var top: Node
	var opened := 0
	var received: Dictionary = {}
	var hold_loading := false
	func top_instance() -> Node: return top
	func open_instance(_path: String, args: Dictionary, _hold := Callable()) -> void:
		opened += 1; received = args
		if hold_loading: await load_failed
var checks := 0
var failures := 0
func _initialize() -> void: _run.call_deferred()
func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)
func _run() -> void:
	var plugin := Plugin.new(); root.add_child(plugin)
	var bridge := Android.new(); bridge._plugin = plugin
	var selector := Selector.new(); selector.bridge = bridge
	var page := MapPage.new(); root.add_child(page); page.add_child(selector)
	page._bridge = bridge; page._selector = selector
	page._presentation_settle_s = 0.3
	var router := Router.new(); var real_router := RouterFixture.install(root, router)
	verify(root.get_node_or_null("AppRouter") == router, "fixture router is the one the map resolves")
	var farm := {"dataset_version":"sf-dynamic-farm-20261118-r4", "block_id":"p-A"}
	await page._open_host(farm)
	verify(plugin.calls == [["color", "#E7F0DF"]] and router.opened == 1, "opaque scene color is supplied before Router may suspend the map")
	verify(router.received.preview_only and router.received.farm == farm, "preview payload keeps identity and presentation-only semantics")
	verify(router.received.get("english_ui") == true, "the map asks for its scene's loading layer in English (C-144)")
	verify(not plugin.opaque, "cancelled loading before Router suspension never makes the still-visible map opaque")
	# C-34 Q-72: only an internal package opens the player's own parcel for farming, and only from "Enter my farm".
	var claims := Claims.new(); page._claims = claims
	for case in [[false, "p-A", "mine", false, "release package: 'Enter my farm' still opens the read-only preview"],
			[true, "p-A", "mine", true, "internal package: 'Enter my farm' opens the own parcel for farming"],
			[true, "", "mine", false, "internal package: 'Preview in 3D' stays read-only"],
			[true, "p-A", "other", false, "internal package: a parcel that is not the player's stays read-only"],
			[true, "p-B", "mine", false, "internal package: an entry started for another parcel stays read-only"]]:
		ProjectSettings.set_setting(OWN_FARM, case[0]); claims.state = case[2]; page._entering = case[1]
		await page._open_host(farm)
		var own: bool = router.received.get("own_parcel", false) == true
		verify(own == case[3] and router.received.get("preview_only", false) != case[3] and page._entering.is_empty(), case[4])
	# C-113 Q-172: a home claimed on r6 opens its r6 farm while the map is on r8; the farm scene saves against r6.
	ProjectSettings.set_setting(OWN_FARM, true); claims.state = "mine"; page._entering = "p-A"
	var r6_farm := {"dataset_version":"sf-dynamic-farm-20261124-r6", "block_id":"p-A"}
	await page._open_host(r6_farm)
	verify(router.received.get("own_parcel", false) == true and router.received.dataset == "sf-dynamic-farm-20261124-r6" and router.received.farm == r6_farm, "an r6 home enters as its own r6 farm")
	ProjectSettings.set_setting(OWN_FARM, null); page._claims = null; claims.free()
	plugin.calls.clear()
	router.hold_loading = true
	page._open_host(farm)
	await process_frame
	verify(page._opening, "actual open-host coroutine remains pending while Router loads")
	page._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	verify(not plugin.opaque and not page._surface_opaque_requested, "Activity pause during pending 3D load does not commit opaque mode")
	verify(not plugin.calls.any(func(call: Array): return call[0] == "surface"), "pending-load pause makes no native format request")
	router.load_failed.emit() # Loading failed/cancelled without ever pushing a host.
	await process_frame
	router.hold_loading = false
	verify(not page._opening and router.top_instance() == null, "failed loading retires the actual pending coroutine without a host")
	page._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	verify(not plugin.opaque and plugin.shown, "failed or cancelled background load returns to a transparent map")
	plugin.calls.clear(); root.transparent_bg = true
	page._opening = true # Router is now committing the 3D transition.
	page.suspend()
	page._opening = false
	verify(plugin.calls == [["color", "#E7F0DF"], ["surface", true], ["visible", false]], "3D suspension sets scene color and opaque Surface before native hide")
	verify(page._camera.stops > 0, "leaving the map ends its inertia, zoom and flight (C-112)")
	verify(not root.transparent_bg and page._suspended, "Godot viewport becomes opaque while map is covered")
	verify(plugin.opaque and page._surface_opaque_requested, "3D transition explicitly requests the no-alpha Surface mode")
	verify(not plugin.shown, "native hide request reaches the existing visibility API")
	router.top = Node3D.new(); root.add_child(router.top)
	var previous_activations := selector.activations
	page._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	verify(not plugin.shown and selector.activations == previous_activations, "foreground while 3D is top cannot reactivate the map")
	verify(plugin.opaque, "3D foreground preserves the explicit opaque mode")
	await create_timer(0.25).timeout
	verify(not plugin.shown, "diagnostic cache polling never changes presentation state")
	verify(page._last_presentation.get("stage") == "covered_foreground", "foreground under a 3D scene writes its presentation line")
	router.top.queue_free(); router.top = null
	page._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	verify(plugin.shown and root.transparent_bg and selector.activations == previous_activations + 1, "foreground root map restores native visibility and transparent viewport")
	verify(not plugin.opaque and not page._surface_opaque_requested, "returning map restores the transparent native Surface mode")
	verify(page._camera.updates == previous_activations + 1, "restored map reapplies its saved camera")
	var snapshot: Dictionary = JSON.parse_string(bridge.map_visibility_state())
	verify(snapshot.scene_visible and snapshot.sample_uptime_ms == 123, "bridge preserves snapshot freshness fields without treating cache as an ACK")
	plugin.calls.clear()
	page.suspend()
	verify(not plugin.opaque and not plugin.calls.any(func(call: Array): return call[0] == "surface"), "ordinary map Activity pause does not request a 3D Surface format")
	page.resume()
	# C-451: under a 3D scene the presentation line comes once more after it settles; not after the map is back.
	page._opening = true; page.suspend(); page._opening = false
	await create_timer(0.3).timeout
	verify(page._last_presentation.get("stage") == "covered" and page._last_presentation.native.scene_visible == false, "entering 3D writes the covered line with the plugin's state")
	await create_timer(1.0).timeout # settled at about 0.2 + 0.3 + 0.2 s
	verify(page._last_presentation.get("stage") == "covered_settled" and page._last_presentation.has("native"), "the covered line is written again once the 3D scene has settled")
	await create_timer(0.8).timeout
	verify(page._last_presentation.get("stage") == "covered_settled", "the settled line is written once, not again and again")
	page.suspend()
	page.resume()
	await create_timer(0.3).timeout
	var after_return: String = page._last_presentation.get("stage")
	await create_timer(0.5).timeout
	verify(after_return == "map" and page._last_presentation.get("stage") == "map", "a settled line is not written once the map is back")
	# C-451: Android keeps 1024 bytes of a log line; every part of a snapshot is its own line under that.
	var chain: Array = []
	for level in 9: chain.append("FrameLayout alpha=1.0 transition=1.0 visibility=0 shown=true layer=0")
	var big := {"stage": "covered_settled", "viewport_transparent": false, "surface_opaque_requested": true,
		"host": {"state": "ready", "note": "水".repeat(400)},
		"native": {"godot_composite_alpha": 1.0, "window": {"alpha": 1.0, "dim_amount": 0.0, "dim_behind": false},
			"godot_view_chain": chain, "surfaces": [{"visibility": 0, "shown": true, "surface_valid": true}]}}
	var lines: Array[String] = page.presentation_lines(big)
	verify(lines.all(func(line: String): return line.begins_with("DYNAMIC_MAP_PRESENTATION ") and line.to_utf8_buffer().size() <= 1000), "every presentation line fits Android's 1024-byte log entry")
	var by_part := {}
	var pieces := ""
	for line in lines:
		var rest := line.trim_prefix("DYNAMIC_MAP_PRESENTATION ")
		var head := rest.get_slice(" ", 0)
		if head.contains("/"): pieces += rest.substr(head.length() + 1) # the summary, cut for its length
		elif rest.begins_with("{"): by_part[""] = JSON.parse_string(rest)
		else: by_part[head] = JSON.parse_string(rest.substr(head.length() + 1))
	var summary = JSON.parse_string(pieces)
	verify(summary is Dictionary and summary.stage == "covered_settled" and summary.host.note.length() == 400 and not summary.has("native"), "a summary too long for one line is cut into pieces that join back")
	verify(by_part.has("native") and by_part.native.window.dim_amount == 0.0 and by_part.native.stage == "covered_settled" and not by_part.native.has("godot_view_chain"), "the plugin's state, window dim included, is its own line")
	verify(by_part.has("godot_view_chain") and by_part.godot_view_chain.godot_view_chain.size() == 9 and by_part.has("surfaces"), "the Godot views and the map's surfaces are their own lines")
	var small: Array[String] = page.presentation_lines({"stage": "map", "native": {}})
	verify(small.size() == 2 and small[0] == "DYNAMIC_MAP_PRESENTATION {\"stage\":\"map\"}", "a short snapshot keeps the summary line as before")
	plugin.surface_supported = false
	var before_missing := router.opened
	await page._open_host(farm)
	verify(router.opened == before_missing and not plugin.opaque, "a native build without the Surface-mode API cannot enter 3D")
	plugin.surface_supported = true
	plugin.supported = false
	var calls := plugin.calls.size()
	await page._open_host(farm)
	verify(router.opened == before_missing and plugin.calls.size() == calls, "old native capability cannot enter 3D with unsupported hiding")
	verify(page._message.text.contains("latest"), "missing native capability gives actionable update feedback")
	verify(bridge.map_visibility_state() == "{}", "unsupported diagnostics returns empty data")
	var host = load("res://scenes/dynamic_farm/dynamic_farm_host.tscn").instantiate(); root.add_child(host)
	host._view = Node3D.new(); host.add_child(host._view)
	var environment := WorldEnvironment.new(); environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.906, 0.941, 0.875, 1.0)
	host._view.add_child(environment)
	var actual: Dictionary = host.presentation_state()
	verify(actual.environment_mode == Environment.BG_COLOR and actual.background_rgba == "e7f0dfff", "host diagnostics reads actual environment mode and opaque scene color")
	verify(not actual.viewport_transparent, "host readiness enforces opaque viewport")
	host.queue_free(); page.queue_free(); plugin.queue_free()
	await process_frame
	RouterFixture.restore(root, router, real_router)
	print("DYNAMIC MAP OCCLUSION ", checks - failures, "/", checks)
	quit(1 if failures else 0)

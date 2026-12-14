extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## C-376: the pier's fishing kit drawn while the map shows (PierKitWarmup, pier_kit_warmup.gd), on helpers of
## test_parcel_pier.gd:
##   fresh    (first, before anything loads the fishing scripts) V-1384: start() and done() leave the presentation's script
##            unloaded (the map's _ready); the first quiet frame has it loaded on a loader thread, and the kit is made once
##            it is in;
##   map      under a stand-in map: nothing while the map is busy or FarmWarmup still runs; then the kit's parts made one
##            a frame, a world of its own set up as the pier's (its environment and sun, the root viewport's 3D settings),
##            and KitWarm's four steps GAP frames apart, the pier's own pieces; nothing while the map is put away (its
##            processing disabled) or just touched; then marked as the pier's finished drawing is, and gone;
##   ready    (Forward Mobile) a visit after it is hot with no mark: the map's very objects drawn whole on the way in, gone two frames on,
##            nothing of the kit drawn or made once ready, nothing marked; every cast built from those objects, the next
##            cast's presentation built ahead as a hot visit's and a cast opened in the frame after the tap;
##   ready_gl (GL Compatibility) a visit after it draws none of the kit, on the way in or after; its drawing, with no
##            step left, goes once ready; the next cast's presentation is built ahead from the map's objects;
##   partial  a map put away two steps in: a cold visit draws only the steps left (once ready, GAP apart), a hot one the
##            whole kit on the way in, with the map's kit; the map's warm-up, back, draws nothing more and goes; a later
##            visit is ready (hot).
##   godot --headless --path . --script res://tests/dynamic_farm/test_pier_kit_warmup.gd

const KitWarmup = preload("res://scenes/dynamic_farm/pier_kit_warmup.gd")
const FarmWarmup = preload("res://modules/dynamic_farm/farm_warmup.gd")
const PRESENTATION := "res://modules/fishing/fishing_presentation.gd"

## A stand-in for the map: idle while `busy` is false.
class Map extends Node:
	var busy := false
	func idle() -> bool: return not busy

func _run() -> void:
	summary = "PIER_KIT_WARMUP"
	_clean()
	_start = Time.get_ticks_msec()
	await _fresh()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	_slow_frames()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	await _map()
	await _ready_visit()
	await _ready_gl()
	await _partial(false)
	await _partial(true)
	_finish(router, real_router)

## A mark file, none there yet. C-672: in this run's own DIR (one per process; _finish removes it), not loose in the
## user dir every checkout of the project on a machine shares, where another run removed or wrote it mid-check.
func _no_mark(file: String) -> String:
	var mark := ProjectSettings.globalize_path(DIR).path_join(file)
	if FileAccess.file_exists(mark): DirAccess.remove_absolute(mark)
	return mark

## The names of `warm`'s pieces not in `seen` (marked seen), sorted.
func _new_pieces(warm, seen: Dictionary) -> Array:
	var now: Array = []
	if not is_instance_valid(warm): return now
	for piece in warm.get_children():
		if seen.has(piece): continue
		seen[piece] = true
		now.append(str(piece.name))
	now.sort()
	return now

func _ovals() -> Array:
	var roles: Array = load(PRESENTATION).OVAL_COLORS.keys()
	roles.sort()
	return roles

## Whether `view` draws its rod, line and every oval with `kit`'s own objects (test_parcel_pier_splash's).
func _built_from_kit(view: Node3D, kit: Dictionary) -> bool:
	if kit.is_empty() or view._rod_material != kit.rod or view._line_material != kit.line: return false
	var ovals := 0
	for parent: Node3D in [view._bobber, view._reel, view._crank, view._catch]:
		for child in parent.get_children():
			if not child is MeshInstance3D: continue
			if child.mesh != kit.sphere or not kit.ovals.values().has(child.material_override): return false
			ovals += 1
	return ovals == kit.ovals.size()

## Every stored property of `a` and `b` alike.
func _same(a: Resource, b: Resource) -> bool:
	if a == null or b == null or a.get_class() != b.get_class(): return false
	for prop in a.get_property_list():
		if not prop.usage & PROPERTY_USAGE_STORAGE or prop.name in ["resource_name", "resource_path", "resource_local_to_scene"]: continue
		if a.get(prop.name) != b.get(prop.name): return false
	return true

## V-1384 (C-376#28): loaded in the map's _ready, the presentation's script cost a phone's map 0.39-0.41 s every run.
func _fresh() -> void:
	KitWarmup.forget()
	var cached_before := ResourceLoader.has_cached(PRESENTATION)
	var map := Map.new()
	map.name = "FreshMap"
	map.busy = true
	root.add_child(map)
	var node: Node = KitWarmup.start(map, map.idle)
	_check(not cached_before and node != null and not KitWarmup.done() and not ResourceLoader.has_cached(PRESENTATION),
		"fresh: start() and done() leave the fishing presentation's script unloaded (before %s, after %s)"
		% [cached_before, ResourceLoader.has_cached(PRESENTATION)])
	node.mark_file = _no_mark("c376_fresh_mark.txt")
	for i in 5: await process_frame
	_check(not node._loading and not ResourceLoader.has_cached(PRESENTATION) and KitWarmup.kit.is_empty(),
		"fresh: nor while the map is busy")
	map.busy = false
	await process_frame
	var threaded: bool = node._loading
	var frames := 1
	while KitWarmup.kit.is_empty() and frames < 600:
		await process_frame
		frames += 1
	_check(threaded and node._presentation == load(PRESENTATION) and KitWarmup.kit.has("rod") and not node._load_failed,
		"fresh: once quiet it is loaded on a loader thread, then the kit made (%d frames)" % frames)
	map.free()   # before a step is drawn: nothing drawn for the process
	_check(KitWarmup.steps_done == 0, "fresh: put away before drawing, no step counts as drawn")
	KitWarmup.forget()

func _map() -> void:
	KitWarmup.forget()
	var mark := _no_mark("c376_map_mark.txt")
	var map := Map.new()
	map.name = "StandInMap"
	map.busy = true
	root.add_child(map)
	var node: Node = KitWarmup.start(map, map.idle)
	node.mark_file = mark
	_check(node != null and node.get_parent() == map, "map: the warm-up stands under the map")
	FarmWarmup.start()
	var farm_first := FarmWarmup.pending()
	var made_early := 0
	for i in 12:
		await process_frame
		if not KitWarmup.kit.is_empty() or node.view != null: made_early += 1
	_check(made_early == 0, "map: nothing made while the map is busy")
	map.busy = false
	var during_farm := 0
	while FarmWarmup.pending():
		await process_frame
		if not KitWarmup.kit.is_empty(): during_farm += 1
	_check(during_farm == 0, "map: nothing made while FarmWarmup still runs (it ran: %s)" % farm_first)
	# The parts, one a frame, in KIT_PARTS order; then the world; then the drawing.
	var parts: Array = []
	for i in 3:
		await process_frame
		parts.append(KitWarmup.kit.keys().filter(func(k: String) -> bool: return k != "sphere"))
	_check(parts == [["rod"], ["rod", "ovals"], ["rod", "ovals", "line"]] and node.view == null,
		"map: once idle the kit's parts are made one a frame, nothing drawn yet (%s)" % [parts])
	var kit: Dictionary = KitWarmup.kit
	var rod: Material = kit.rod
	await process_frame
	var view: SubViewport = node.view
	var root_view := root as Viewport
	_check(view != null and view.own_world_3d and not view.transparent_bg and view.msaa_3d == root_view.msaa_3d
		and view.screen_space_aa == root_view.screen_space_aa and view.use_taa == root_view.use_taa
		and view.use_debanding == root_view.use_debanding and view.use_hdr_2d == root_view.use_hdr_2d
		and view.scaling_3d_mode == root_view.scaling_3d_mode and is_equal_approx(view.scaling_3d_scale, root_view.scaling_3d_scale),
		"map: then a world of its own, opaque, with the root viewport's 3D settings (msaa %d)" % root_view.msaa_3d)
	var env: WorldEnvironment = view.find_children("*", "WorldEnvironment", false, false)[0] if view != null else null
	var sun: DirectionalLight3D = view.find_children("*", "DirectionalLight3D", false, false)[0] if view != null else null
	_check(env != null and _same(env.environment, KitWarmup.environment()) and sun != null
		and sun.shadow_enabled == (RenderingServer.get_current_rendering_method() != "gl_compatibility")
		and sun.rotation_degrees.is_equal_approx(Vector3(-43, 34, 0)) and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_ORTHOGONAL,
		"map: lit as the pier is: its environment and its sun")
	# The drawing: KitWarm's steps GAP frames apart, put away and touched in between.
	var steps: Array = []
	var at: Array = []
	var seen := {}
	var frame := 0
	var warm: Node3D = null
	var gone: WeakRef = weakref(node)
	while steps.size() < 2 and frame < 60:
		await process_frame
		frame += 1
		if warm == null: warm = node.warm
		var now := _new_pieces(warm, seen)
		if not now.is_empty():
			steps.append(now)
			at.append(frame)
	_check(warm != null and warm.get_parent() == node.camera and warm.gap == KitWarmup.GAP, "map: the pier's KitWarm, under the world's camera")
	map.process_mode = Node.PROCESS_MODE_DISABLED   # as the map is put away (dynamic_farm_map._suspend_map)
	var while_away := 0
	for i in 30:
		await process_frame
		if not _new_pieces(warm, seen).is_empty(): while_away += 1
	_check(while_away == 0 and warm.step == 2 and KitWarmup.steps_done == 2,
		"map: nothing drawn while the map is put away; two steps done (%d)" % KitWarmup.steps_done)
	map.process_mode = Node.PROCESS_MODE_INHERIT
	node.touched()
	var touched_at := Time.get_ticks_msec()
	var while_touched := 0
	while Time.get_ticks_msec() - touched_at < KitWarmup.IDLE_MS - 200:
		await process_frame
		if not _new_pieces(warm, seen).is_empty(): while_touched += 1
	_check(while_touched == 0, "map: nor for %d ms after a touch or a camera move" % KitWarmup.IDLE_MS)
	map.busy = true
	for i in 30: await process_frame
	_check(_new_pieces(warm, seen).is_empty(), "map: nor while it is busy (opening, travelling, something over it)")
	map.busy = false
	var resumed_at := frame
	while gone.get_ref() != null and frame < resumed_at + 200:
		await process_frame
		frame += 1
		var now := _new_pieces(warm, seen)
		if not now.is_empty():
			steps.append(now)
			at.append(frame)
	var even: bool = at.size() == 4 and at[1] - at[0] == KitWarmup.GAP and at[3] - at[2] == KitWarmup.GAP
	_check(steps == [["Rod"], _ovals(), ["OvalShadow"], ["FishingLine"]] and even,
		"map: the rod, the ovals, their shadow, the line, %d frames apart (%s at %s)" % [KitWarmup.GAP, steps, at])
	_check(gone.get_ref() == null and KitWarmup.done() and KitWarmup.kit == kit and kit.rod == rod and kit.ovals.size() == 8,
		"map: then it goes, the whole kit drawn and held for the process")
	_check(FileAccess.get_file_as_string(mark) == KitWarmup.key(), "map: marked as the pier's finished drawing is (this build, renderer, driver)")
	_check(KitWarmup.start(map, map.idle) == null, "map: a later map's start does nothing")
	map.free()
	DirAccess.remove_absolute(mark)

## A visit after the map drew the kit: none of it drawn; casts from the map's very objects; the next cast's presentation
## ahead NEXT_VIEW_FRAMES after ready; a cast opens the frame after its tap.
func _ready_visit() -> void:
	var mark := _no_mark("c376_ready_mark.txt")
	var kit: Dictionary = KitWarmup.kit
	var held := [kit.rod, kit.line, kit.sphere, kit.ovals.float]
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("ready"), "parcel_id": PARCEL})
	pier.splash_fx = false
	pier.render_method = "mobile"
	pier.kit_mark_path = mark
	pier.read_retry_s = 0.05
	root.add_child(pier)
	pier.panel.auto_play = true
	var warm: Node3D = pier.cam.get_node_or_null("FishingKitWarm")
	var right := warm != null and warm.get_child_count() == 11
	if warm != null:
		for piece: MeshInstance3D in warm.get_children():
			var role := str(piece.name)
			var want = kit.rod if role == "Rod" else kit.line if role == "FishingLine" else kit.ovals.values()[0] if role == "OvalShadow" \
				else kit.ovals.get(role)
			right = right and want != null and piece.material_override == _drawn(want)
	_check(pier.kit_ready and pier.kit_hot and pier._kit_warm_due() and pier.fishing_kit == kit and right,
		"ready: no mark here, yet hot: the map's very kit drawn whole on the way in (its 11 pieces)")
	var gone: WeakRef = weakref(warm)
	var gone_at := -1
	var after_ready := 0
	var ready_at := -1
	var built_at := -1
	var frame := 0
	while built_at < 0 and frame < 200:
		await process_frame
		frame += 1
		if gone_at < 0 and gone.get_ref() == null: gone_at = frame
		if ready_at < 0 and pier._settled: ready_at = frame
		if ready_at >= 0 and pier.find_children("FishingKitWarm", "", true, false).size() > 0: after_ready += 1
		if is_instance_valid(pier.next_view): built_at = frame
	_check(gone_at >= 0 and gone_at <= 2 and after_ready == 0 and held == [kit.rod, kit.line, kit.sphere, kit.ovals.float],
		"ready: its drawing gone %d frame(s) on; nothing of the kit drawn or made once ready" % gone_at)
	_check(ready_at >= 0 and built_at - ready_at == pier.NEXT_VIEW_FRAMES and not pier.next_view.visible
		and _built_from_kit(pier.next_view, kit) and held == [kit.rod, kit.line, kit.sphere, kit.ovals.float],
		"ready: the next cast's presentation built ahead, hidden, %d frames after ready, from the map's very objects (%d)" % [pier.NEXT_VIEW_FRAMES, built_at - ready_at])
	var ahead: Node3D = pier.next_view
	var plan: Dictionary = pier.cast_plan(Vector3(12.7, pier.water_y, 4.65), Vector3(14.2, 0, 2.8))
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	await process_frame
	pier.plan = plan
	pier._begin_fishing()
	await process_frame
	_check(pier.view == ahead and ahead.visible and pier.panel.visible and pier.panel.phase == "casting" and not pier._opening,
		"ready: a cast opens in the frame after its tap, no drawing to wait for")
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	_check(pier.panel.phase == "result" and _built_from_kit(pier.view, kit), "ready: and comes back, the kit's throughout")
	await _until(func() -> bool: return not pier.panel.visible, REPLY_S)
	_check(not FileAccess.file_exists(mark), "ready: the pier marks nothing (no stepped drawing)")
	await _drop(pier)

## GL Compatibility: the map's programs serve the pier: nothing of the kit drawn, its drawing gone after ready.
func _ready_gl() -> void:
	var mark := _no_mark("c376_ready_gl_mark.txt")
	var kit: Dictionary = KitWarmup.kit
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("ready_gl"), "parcel_id": PARCEL})
	pier.splash_fx = false
	pier.render_method = "gl_compatibility"
	pier.kit_mark_path = mark
	root.add_child(pier)
	var warm: Node3D = pier.cam.get_node_or_null("FishingKitWarm")
	_check(pier.kit_ready and not pier.kit_hot and warm != null and warm.get_child_count() == 0 and pier.fishing_kit == kit,
		"ready_gl: nothing of the map's kit drawn on the way in")
	var gone: WeakRef = weakref(warm)
	var pieces := 0
	var ready_at := -1
	var gone_at := -1
	var built_at := -1
	var frame := 0
	while built_at < 0 and frame < 200:
		await process_frame
		frame += 1
		var w = gone.get_ref()
		if w != null: pieces = maxi(pieces, (w as Node).get_child_count())
		elif gone_at < 0: gone_at = frame
		if ready_at < 0 and pier._settled: ready_at = frame
		if is_instance_valid(pier.next_view): built_at = frame
	_check(pieces == 0 and ready_at >= 0 and gone_at > ready_at, "ready_gl: nor after; its drawing, nothing left, goes once ready (%d, ready %d)" % [gone_at, ready_at])
	_check(built_at > gone_at and _built_from_kit(pier.next_view, kit), "ready_gl: the next cast's presentation built ahead from the map's objects")
	await _until_read(pier)
	await _drop(pier)
	if FileAccess.file_exists(mark): DirAccess.remove_absolute(mark)

## A map put away two steps into its drawing, then a visit: cold (no mark) or hot (`hot`, the mark there).
func _partial(hot: bool) -> void:
	var tag := "hot" if hot else "cold"
	KitWarmup.forget()
	var map_mark := _no_mark("c376_partial_map_%s.txt" % tag)
	var mark := _no_mark("c376_partial_%s.txt" % tag)
	if hot: KitWarmup.mark(mark, "gl_compatibility")
	var map := Map.new()
	root.add_child(map)
	var node: Node = KitWarmup.start(map, map.idle)
	node.mark_file = map_mark
	await _until(func() -> bool: return KitWarmup.steps_done == 2 or (node.warm != null and node.warm.step == 2), 10.0)
	await process_frame
	map.process_mode = Node.PROCESS_MODE_DISABLED
	var map_warm: Node3D = node.warm
	var map_pieces := map_warm.get_child_count()
	var rod: Material = KitWarmup.kit.rod
	_check(KitWarmup.steps_done == 2 and map_pieces == 9, "%s: the map put away two steps in (%d pieces)" % [tag, map_pieces])
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("partial_" + tag), "parcel_id": PARCEL})
	pier.splash_fx = false
	pier.render_method = "gl_compatibility"
	pier.kit_mark_path = mark
	root.add_child(pier)
	var warm: Node3D = pier.cam.get_node_or_null("FishingKitWarm")
	_check(not pier.kit_ready and pier.kit_hot == hot and warm != null and pier.fishing_kit == KitWarmup.kit
		and pier.fishing_kit.rod == rod, "%s: the visit goes on with the map's kit" % tag)
	var steps: Array = []
	var at: Array = []
	var seen := {}
	if hot:
		steps.append(_new_pieces(warm, seen))
		at.append(0)
	var gone: WeakRef = weakref(warm)
	var frame := 0
	var ready_at := -1
	while gone.get_ref() != null and frame < 200:
		await process_frame
		frame += 1
		if ready_at < 0 and pier._settled: ready_at = frame
		var now := _new_pieces(gone.get_ref(), seen)
		if not now.is_empty():
			steps.append(now)
			at.append(frame)
	if hot:
		var all: Array = ["FishingLine", "OvalShadow", "Rod"] + _ovals()
		all.sort()
		_check(steps == [all], "hot: the whole kit on the way in, as a hot visit's (%s)" % [steps])
	else:
		_check(steps == [["OvalShadow"], ["FishingLine"]] and at[0] > ready_at and at[1] - at[0] == pier.KIT_WARM_GAP,
			"cold: only the steps left, once ready, %d frames apart (%s at %s, ready %d)" % [pier.KIT_WARM_GAP, steps, at, ready_at])
		_check(FileAccess.get_file_as_string(mark) == pier.kit_warm_key(), "cold: then marked")
	_check(KitWarmup.done(), "%s: the kit drawn whole for the process" % tag)
	await _until_read(pier)
	await _drop(pier)
	# The map back: it draws nothing more and goes.
	var map_gone: WeakRef = weakref(node)
	map.process_mode = Node.PROCESS_MODE_INHERIT
	var more := 0
	for i in KitWarmup.GAP + 4:
		await process_frame
		if map_gone.get_ref() != null and is_instance_valid(map_warm) and map_warm.get_child_count() != map_pieces: more += 1
	_check(more == 0 and map_gone.get_ref() == null, "%s: the map's warm-up, back, draws nothing more and goes" % tag)
	var again: Node3D = (load(SCENE) as PackedScene).instantiate()
	again.setup({"store": _flaky("again_" + tag), "parcel_id": PARCEL})
	again.splash_fx = false
	again.render_method = "mobile"   # C-842: as every visit here (a ready GL visit draws none: _ready_gl)
	again.kit_mark_path = _no_mark("c376_again_%s.txt" % tag)
	root.add_child(again)
	_check(again.kit_ready and again.kit_hot and again.fishing_kit.rod == rod, "%s: a later visit is ready (hot), with the same kit" % tag)
	await _until_read(again)
	await _drop(again)
	map.free()
	for file in [map_mark, mark]: if FileAccess.file_exists(file): DirAccess.remove_absolute(file)

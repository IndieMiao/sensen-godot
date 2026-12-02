extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## C-351 (the owner on SEN-Q-534 ③; SEN-C-298 §2.4): the pier's fishing plays SEN-C-349's splash at the float, with the
## game's own sounds, through real casts on the local parcel save (on helpers of test_parcel_pier.gd):
##   landed   a new account's sure bite: the WAIT rings while the float waits, BITE at the bite, LIFT as the reel starts,
##            then REEL (full while held, 60 % let go), BREACH where the fish leaves the water; each one-off's sound;
##            the gauge clear of the reel's rings; the breach plays out after the panel stows, then goes;
##   escaped  a plain bite reeled the wrong way (the band kept away from the fish): ESCAPE, no BREACH;
##   missed   a plain bite left untapped: BITE, then ESCAPE (no LIFT, no REEL);
##   stopped  a Stop while waiting: the rings go, no one-off.
## The splash's own clock (V-1176 on SEN-C-349): a loop left on for long winds back by whole intervals.
## C-359: warm() draws both parts unseen for a couple of frames, then stops (a later play() is as ever); the pier warms one
## emitter and one landing ring on the way in, then hands every cast the scene and ring material it holds, so their shaders
## outlive each cast; a pier with its splash off (a measurement's control) does none of it.
## C-368: the pier holds one kit (the rod's, line's and every oval's material and the ovals' sphere), draws it unseen once
## ready, one shader at a time, then lets the drawing go; it builds the next cast's
## presentation ahead, hidden, and every cast is built from that kit's very objects. A presentation with no kit builds its
## own, and the kit's are the same materials. The fishing spots (on a worker from the way in), the walk field (flat grid,
## searched only as far as a tap needs, kept for the same start) and every cast's plan are the old search's exactly.
## Off by default: a FishingPresentation elsewhere (P0's pond, Journey, remote players) has no splash.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_splash.gd

const SPLASH := "res://assets/dynamic_farm/fishing_splash/fishing_splash.tscn"
const SplashScript = preload("res://assets/dynamic_farm/fishing_splash/fishing_splash.gd")

func _run() -> void:
	summary = "PARCEL_PIER_SPLASH"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	_slow_frames()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	await _splash_clock()
	_splash_warm()
	await _warm_off()
	_kit_alone()
	await _kit_warm()
	var plain: Node3D = load("res://modules/fishing/fishing_presentation.gd").new()
	_check(not plain.splash_fx, "the splash is off unless asked for (P0, Journey, remote players)")
	plain.free()
	await _landed()
	await _escaped()
	await _missed()
	await _stopped()
	_finish(router, real_router)

## The log's entries in `want` order (others may come between).
func _in_order(log: Array, want: Array) -> bool:
	var at := 0
	for entry in log:
		if at < want.size() and entry == want[at]: at += 1
	return at == want.size()

func _splash_clock() -> void:
	var fx: Node3D = (load(SPLASH) as PackedScene).instantiate()
	root.add_child(fx)
	for effect in [SplashScript.Effect.WAIT, SplashScript.Effect.REEL]:
		fx.play(effect)
		var interval: float = SplashScript.LAPS[effect].x
		fx._process(SplashScript.LOOP_WRAP_S + 0.3)
		var age: float = fx._age
		_check(age < SplashScript.LOOP_WRAP_S and age >= 3.0 * interval and is_equal_approx(fmod(age, interval), fmod(SplashScript.LOOP_WRAP_S + 0.3, interval)),
			"a %s loop's clock winds back by whole intervals past %.0f s (%.3f)" % [SplashScript.Effect.keys()[effect], SplashScript.LOOP_WRAP_S, age])
		fx._process(0.1)
		_check(fx.visible and is_equal_approx(fx._age, age + 0.1), "and runs on from there")
	fx.play(SplashScript.Effect.BREACH)
	fx._process(0.5)
	_check(fx.visible and is_equal_approx(fx._age, 0.5), "a one-off keeps its own clock")
	fx.free()

## C-359: warm() shows both parts at no opacity and no power for its frames, then stops and says so; play() after it, or
## during it, is the effect's own.
func _splash_warm() -> void:
	var fx: Node3D = (load(SPLASH) as PackedScene).instantiate()
	root.add_child(fx)
	var warmed := [0]
	fx.warmed.connect(func() -> void: warmed[0] += 1)
	var surface: ShaderMaterial = fx.get_node("Laps").material_override
	var plume: ShaderMaterial = fx.get_node("Spindrift").material_override
	fx.warm(2)
	_check(fx.visible and fx.get_node("Spindrift").visible and fx.get_node("Laps").visible, "warm: both parts drawn")
	_check(is_zero_approx(float(surface.get_shader_parameter("opacity"))) and is_zero_approx(float(plume.get_shader_parameter("power")))
		and is_zero_approx(float(plume.get_shader_parameter("age"))) and not bool(plume.get_shader_parameter("looping")),
		"warm: unseen (the rings at no opacity, the spray at no power and age 0)")
	_check(fx.get_node("Spindrift").multimesh.visible_instance_count != 0, "warm: the spray's instances are drawn")
	fx._process(0.016)
	_check(fx.visible and warmed[0] == 0, "warm: still drawn after one frame")
	fx._process(0.016)
	_check(not fx.visible and warmed[0] == 1 and not fx.is_processing(), "warm: stopped and warmed after its frames")
	fx.play(SplashScript.Effect.WAIT)
	_check(is_equal_approx(float(surface.get_shader_parameter("opacity")), 0.63) and not fx.get_node("Spindrift").visible,
		"warm: a WAIT after it is the WAIT as ever")
	fx.play(SplashScript.Effect.BITE)
	_check(is_equal_approx(float(plume.get_shader_parameter("power")), 1.0) and is_equal_approx(float(surface.get_shader_parameter("opacity")), 1.0),
		"warm: a BITE after it at full power")
	fx.warm(2)
	fx.play(SplashScript.Effect.REEL)
	for i in 3: fx._process(0.016)
	_check(fx.visible and fx._effect == SplashScript.Effect.REEL and warmed[0] == 1, "warm: a play() during it plays on (no stop, no warmed)")
	fx.free()

## C-359: a pier with its splash off (the control of a measurement) warms nothing and holds no splash.
func _warm_off() -> void:
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("splash_off"), "parcel_id": PARCEL})
	pier.splash_fx = false
	root.add_child(pier)
	_check(pier.cam.get_node_or_null("FishingWarm") == null and pier.splash_scene == null and pier.ring_material == null,
		"off: no warming, no splash scene or ring held")
	await _until_read(pier)
	await _drop(pier)

## C-368: whether `view` draws its rod, line and every oval with `kit`'s own objects.
func _built_from_kit(view: Node3D, kit: Dictionary) -> bool:
	if kit.is_empty() or view._rod_material != kit.rod or view._line_material != kit.line: return false
	if view.get_node("Rod").material_override != kit.rod or view.get_node("FishingLine").material_override != kit.line: return false
	var ovals := 0
	for parent: Node3D in [view._bobber, view._reel, view._crank, view._catch]:
		for child in parent.get_children():
			if not child is MeshInstance3D: continue
			if child.mesh != kit.sphere or not kit.ovals.values().has(child.material_override): return false
			ovals += 1
	return ovals == kit.ovals.size()

## C-368: the kit's materials and sphere are a cast's own (as built before C-368: each property the same); a presentation
## with no kit (P0's pond, Journey, remote players) builds its own.
func _kit_alone() -> void:
	var Presentation: GDScript = load("res://modules/fishing/fishing_presentation.gd")
	var ink := Color("#2F3A33B3")
	var kit: Dictionary = Presentation.fishing_kit(ink)
	var rod := StandardMaterial3D.new()
	rod.vertex_color_use_as_albedo = true
	rod.roughness = 0.65
	var line := StandardMaterial3D.new()
	line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line.albedo_color = ink
	line.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line.cull_mode = BaseMaterial3D.CULL_DISABLED
	_check(_same_resource(kit.rod, rod) and _same_resource(kit.line, line), "kit: the rod's and the line's materials are a cast's own")
	var colors := {"float": "fff2d1", "float_cap": "db654f", "reel": "706c52", "reel_drum": "c5aa6d", "crank": "414e44",
		"fish": "a7c1a5", "fin": "91b8aa", "eye": "233f3d"}
	var ovals_same: bool = kit.ovals.size() == colors.size()
	for role: String in colors:
		var oval := StandardMaterial3D.new()
		oval.albedo_color = Color(colors[role])
		oval.roughness = 0.65
		ovals_same = ovals_same and kit.ovals.has(role) and _same_resource(kit.ovals[role], oval)
	_check(ovals_same, "kit: each of the 8 ovals' materials is a cast's own, in its colour")
	_check(kit.ovals.values().all(func(m: StandardMaterial3D) -> bool: return not m.vertex_color_use_as_albedo),
		"kit: the ovals draw no vertex colour (GlesAlbedo leaves them as they are)")
	var sphere := SphereMesh.new()
	sphere.radius = 1
	sphere.height = 2
	sphere.radial_segments = 12
	sphere.rings = 6
	_check(_same_resource(kit.sphere, sphere), "kit: the ovals' sphere is a cast's own")
	var plain: Node3D = Presentation.new()
	_check(plain.kit.is_empty(), "kit: none unless the host hands one in (P0, Journey, remote players)")
	plain.free()

## Every stored property of `a` and `b` alike.
func _same_resource(a: Resource, b: Resource) -> bool:
	if a == null or b == null or a.get_class() != b.get_class(): return false
	for prop in a.get_property_list():
		if not prop.usage & PROPERTY_USAGE_STORAGE or prop.name in ["resource_name", "resource_path", "resource_local_to_scene"]: continue
		if a.get(prop.name) != b.get(prop.name):
			push_error("differs: %s %s vs %s" % [prop.name, a.get(prop.name), b.get(prop.name)])
			return false
	return true

## C-368: the pier's kit and its unseen drawing on the way in (with the splash off too: the kit is not the splash's); then
## the spots, walk field and plans against the old search.
func _kit_warm() -> void:
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("kit_warm"), "parcel_id": PARCEL})
	pier.splash_fx = false
	root.add_child(pier)
	var kit: Dictionary = pier.fishing_kit
	_check(kit.has("rod") and kit.has("line") and kit.ovals.size() == 8 and kit.sphere is SphereMesh, "kit: the pier holds one, with its splash off too")
	var warm: Node3D = pier.cam.get_node_or_null("FishingKitWarm")
	var pieces: Array = warm.get_children() if warm != null else []
	var right := pieces.size() == 10
	for piece in pieces:
		var role := str(piece.name)
		var want = kit.rod if role == "Rod" else kit.line if role == "FishingLine" else kit.ovals.get(role)
		right = right and piece.material_override == want and want != null and piece.scale.is_equal_approx(Vector3.ONE * load("res://modules/fishing/fishing_presentation.gd").WARM_SCALE) \
			and (piece.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) == (role in ["Rod", "FishingLine"]) \
			and (role in ["Rod", "FishingLine"] or piece.mesh == kit.sphere)
	_check(warm != null and right, "kit: on the way in, the kit's own materials wait in front of the camera, far under a pixel (ovals on its sphere, casting shadows)")
	_check(pieces.all(func(n: Node3D) -> bool: return not n.visible), "kit: none drawn in the frame the pier comes in")
	_check(not is_instance_valid(pier.next_view), "kit: no next presentation built in the frame the pier comes in")
	# Nothing drawn and nothing built ahead while the save is still being read (V-1325: the way in's frames stay as they were).
	var early := 0
	var gone: WeakRef = weakref(warm)
	var gap: int = pier.KIT_WARM_GAP
	await process_frame
	while pier._reading or pier.busy or pier.farm.is_empty():
		if pieces.any(func(n: Node3D) -> bool: return n.visible) or is_instance_valid(pier.next_view): early += 1
		await process_frame
	_check(early == 0, "kit: nothing drawn or built ahead before the pier is ready (%d frames)" % early)
	var order: Array = []
	var at_frame: Array = []
	var shown := {}
	var built_at := -1
	for i in 60:
		await process_frame
		if built_at < 0 and is_instance_valid(pier.next_view): built_at = i
		if gone.get_ref() == null: continue
		var now: Array = []
		for piece in pieces:
			if piece.visible and not shown.has(piece.name):
				shown[piece.name] = true
				now.append(str(piece.name))
		if not now.is_empty():
			now.sort()
			order.append(now)
			at_frame.append(i)
	var ovals: Array = kit.ovals.keys()
	ovals.sort()
	_check(order == [["Rod"], ovals, ["FishingLine"]] and at_frame.size() == 3 and at_frame[1] - at_frame[0] == gap and at_frame[2] - at_frame[1] == gap,
		"kit: once ready, one shader every %d frames: the rod, the ovals, the line (%s at %s)" % [gap, order, at_frame])
	_check(gone.get_ref() == null, "kit: then the drawing goes")
	_check(pier.fishing_kit.rod == kit.rod and is_instance_valid(kit.rod), "kit: the pier still holds the same kit")
	_check(built_at >= 0 and is_instance_valid(pier.next_view) and not pier.next_view.visible and pier.next_view._built
		and _built_from_kit(pier.next_view, kit), "kit: the next cast's presentation is built ahead from the kit, hidden (frame %d)" % built_at)
	await _until_read(pier)
	_walk_same(pier)
	await _drop(pier)

## C-368: fish_spots (the worker's) and walk_field / cast_plan (flat grid, kept) against the search before C-368.
func _walk_same(pier: Node3D) -> void:
	var spots: Array[Vector2] = pier.fish_spots()
	var old_spots := _old_spots(pier)
	_check(spots.size() > 300 and spots == old_spots, "kit: the worker's %d spots are the old search's, in its order" % spots.size())
	var starts := [pier.actor.position, Vector3(14.2, 0, 2.8), Vector3(14.0, 0, 0), Vector3(14.0, 0, 0), Vector3(30.0, 0, 9.0), pier.actor.position]
	for from: Vector3 in starts:
		var old := _old_walk_field(pier, from)
		var now: Dictionary = pier.walk_field(from)
		var same := now.size() == old.size()
		for c in old: same = same and now.has(c) and now[c] == old[c]
		_check(same and old.size() > 300, "kit: from %s the walk is the old one to the last bit (%d cells)" % [from, old.size()])
	var taps := [[Vector3(20.0, pier.water_y, 0.0), pier.actor.position], [Vector3(14.0, pier.water_y, -6.5), Vector3(14.0, 0, 0)],
		[Vector3(14.0, pier.water_y, 6.0), Vector3(14.0, 0, 0)], [Vector3(12.7, pier.water_y, 4.65), Vector3(14.2, 0, 2.8)],
		[Vector3(12.7, pier.water_y, 4.65), Vector3(14.2, 0, 2.8)]]
	for tap: Array in taps:
		var want := _old_cast_plan(pier, tap[0], tap[1])
		_check(not want.is_empty() and pier.cast_plan(tap[0], tap[1]) == want, "kit: a tap at %s from %s plans as before (%s)" % [tap[0], tap[1], want.get("spot")])

## fish_spots before C-368.
func _old_spots(pier: Node3D) -> Array[Vector2]:
	var bp = pier.bp
	var rule: Dictionary = pier.pier_rules()
	var out: Array[Vector2] = []
	for j in bp.grid.y:
		for i in bp.grid.x:
			var cell: Vector2i = bp.grid_origin + Vector2i(i, j)
			if not bp.is_walkable(cell): continue
			var w: Vector3 = bp.cell_to_world(cell)
			var at := Vector2(snappedf(w.x, 0.01), snappedf(w.z, 0.01))
			if bp.world_to_cell(Vector3(at.x, 0, at.y)) == cell and Fishing.fishable_spot(rule, at.x, at.y): out.append(at)
	return out

## walk_field before C-368.
func _old_walk_field(pier: Node3D, from: Vector3) -> Dictionary:
	var bp = pier.bp
	var start: Vector2i = bp.world_to_cell(pier.walkable_point(from))
	var dist := {start: 0.0}
	var heap := [[0.0, start]]
	var steps := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	while not heap.is_empty():
		var top: Array = heap[0]
		var last: Array = heap.pop_back()
		if not heap.is_empty():
			var i := 0
			var n := heap.size()
			while true:
				var child := 2 * i + 1
				if child >= n: break
				if child + 1 < n and float(heap[child + 1][0]) < float(heap[child][0]): child += 1
				if float(heap[child][0]) >= float(last[0]): break
				heap[i] = heap[child]
				i = child
			heap[i] = last
		var d: float = top[0]
		var c: Vector2i = top[1]
		if d > float(dist.get(c, INF)): continue
		for step: Vector2i in steps:
			var n := c + step
			if not bp.is_walkable(n): continue
			if step.x != 0 and step.y != 0 and not (bp.is_walkable(c + Vector2i(step.x, 0)) and bp.is_walkable(c + Vector2i(0, step.y))): continue
			var nd: float = d + pier.CELL_M * (pier.DIAGONAL if step.x != 0 and step.y != 0 else 1.0)
			if nd < float(dist.get(n, INF)):
				dist[n] = nd
				var item := [nd, n]
				heap.append(item)
				var i := heap.size() - 1
				while i > 0:
					var up := (i - 1) / 2
					if float(heap[up][0]) <= nd: break
					heap[i] = heap[up]
					i = up
				heap[i] = item
	return dist

## cast_plan before C-368 (on the old walk field and spots).
func _old_cast_plan(pier: Node3D, tap: Vector3, from: Vector3) -> Dictionary:
	var t := Vector2(tap.x, tap.z)
	if not Geometry2D.is_point_in_polygon(t, pier.water_polygon): return {}
	var rule: Dictionary = pier.pier_rules()
	var field := _old_walk_field(pier, from)
	var ranked := []
	for at: Vector2 in _old_spots(pier):
		var c: Vector2i = pier.bp.world_to_cell(Vector3(at.x, 0, at.y))
		if not field.has(c): continue
		ranked.append([float(field[c]) + float(rule.tap_weight) * at.distance_to(t), at])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and (a[1].x < b[1].x or (a[1].x == b[1].x and a[1].y < b[1].y))))
	for r: Array in ranked:
		var at: Vector2 = r[1]
		var land: Vector2 = pier._landing(at, t, rule)
		if land.is_finite():
			return {"origin": Vector3(at.x, 0, at.y), "target": Vector3(land.x, pier.water_y, land.y), "spot": [at.x, at.y]}
	return {}

## Fishes one cast on a new account's sure bite and watches the splash, frame by frame.
func _landed() -> void:
	var size := root.size
	root.size = Vector2i(360, 800)   # a 20:9 phone (1080×2400) in the game's 360-wide view
	var store := _flaky("splash_landed")
	var pier := _open_pier(store)
	var warm: Node3D = pier.cam.get_node_or_null("FishingWarm")
	_check(warm != null and warm.get_node("Splash").visible and warm.get_node("Ring").material_override == pier.ring_material,
		"landed: on the way in an emitter and the held ring material are drawn in front of the camera")
	_check(pier.splash_scene == load(SPLASH) and pier.ring_material != null, "landed: the pier holds the splash's scene and a ring material")
	await _until_read(pier)
	await _until(func() -> bool: return pier.cam.get_node_or_null("FishingWarm") == null, 0.5)
	_check(pier.cam.get_node_or_null("FishingWarm") == null, "landed: the warming emitter and ring go once drawn")
	for moment: String in pier.SPLASH_SOUNDS:
		_check(load("res://modules/dynamic_farm/gather_fx.gd").sound(str(pier.SPLASH_SOUNDS[moment])) != null,
			"the %s sound is one of the game's own files (%s)" % [moment, pier.SPLASH_SOUNDS[moment]])
	# A phone's portrait; the tap on the bay below the island, a third of the way across (test_parcel_pier's island front),
	# so the float lands where the gauge has room beside it.
	for i in 2: await physics_frame
	var screen: Vector2 = pier.get_viewport().get_visible_rect().size * Vector2(0.35, 0.9)
	_check(pier.tap_scene(screen), "landed: a tap on the water")
	await _until(func() -> bool: return pier.panel.visible, WALK_S)
	var P = pier.panel
	var seen := {"wait_on_float": 0, "wait_off": 0, "held": 0, "let_go": 0, "power_wrong": 0, "gauge_clear": 0, "gauge_over": 0,
		"lift_toward_rod": false, "avoid": 0, "not_held": 0, "kit_frames": 0, "kit_not_held": 0}
	var watch := func() -> void:
		var view: Node3D = pier.view
		if not is_instance_valid(view) or view._fx == null: return
		var fx: Node3D = view._fx
		if view.splash_scene != pier.splash_scene or view._splash_material != pier.ring_material: seen.not_held += 1
		seen.kit_frames += 1
		if not _built_from_kit(view, pier.fishing_kit): seen.kit_not_held += 1
		if view._fx_effect == SplashScript.Effect.WAIT and P.phase == "waiting":
			var on := Vector2(fx.global_position.x - view.bobber_position.x, fx.global_position.z - view.bobber_position.z).length() < 0.05
			if on and is_equal_approx(fx.global_position.y, pier.water_y): seen.wait_on_float += 1
			else: seen.wait_off += 1
		if view._fx_effect == SplashScript.Effect.LIFT:
			var toward: Vector3 = (pier.actor.global_position - fx.global_position) * Vector3(1, 0, 1)
			seen.lift_toward_rod = fx.global_basis.x.normalized().dot(toward.normalized()) > 0.95
		if view._fx_effect == SplashScript.Effect.REEL and P.phase == "playing":
			if is_equal_approx(fx._target_power, 1.0 if P.held else 0.6):
				seen["held" if P.held else "let_go"] += 1
			else: seen.power_wrong += 1
		if P._gauge.visible and P.phase == "playing":
			# The rings as drawn round the float now: their reach on the water line, on screen.
			var c := Vector3(view.bobber_position.x, pier.water_y, view.bobber_position.z)
			var r: float = SplashScript.LAPS[SplashScript.Effect.REEL].z
			var rings := Rect2(pier.cam.unproject_position(c), Vector2.ZERO)
			for k in 16: rings = rings.expand(pier.cam.unproject_position(c + Vector3(cos(TAU * k / 16.0), 0, sin(TAU * k / 16.0)) * r))
			var g: Rect2 = P._gauge.get_global_rect()
			if P.gauge_avoid.has_area(): seen.avoid += 1
			if not g.intersects(rings): seen.gauge_clear += 1
			else:
				seen.gauge_over += 1
				if seen.gauge_over % 200 == 1: print("over: rings %s gauge %s player %s avoid %s root %s rows %s" % [rings, g, P.player_rect, P.gauge_avoid, P._root.get_global_rect(), P._gauge_rows()])
	await _until(func() -> bool: return P.phase == "result", REEL_S, watch)
	await process_frame
	var log: Array = pier.fishing_fx_log
	var fs := Fishing.fishing_of(pier.farm.fishing)
	_check(fs.last is Dictionary and str(fs.last.result) == "landed", "landed: the sure bite lands (%s)" % [fs.last])
	_check(_in_order(log, ["splash wait", "splash bite", "sound bite", "splash lift", "sound lift", "splash reel", "splash breach", "sound breach"]),
		"landed: wait → bite → lift → reel → breach, each one-off with its sound (%s)" % [log])
	_check(not "splash escape" in log, "landed: no escape splash")
	_check(seen.wait_on_float > 0 and seen.wait_off == 0, "landed: the waiting rings sit at the float on the water line (%d, off %d)" % [seen.wait_on_float, seen.wait_off])
	_check(seen.lift_toward_rod, "landed: the lift throws toward the rod")
	_check(seen.held > 0 and seen.let_go > 0 and seen.power_wrong == 0,
		"landed: the reel's splash is full held, 60 %% let go (%d held, %d let go, %d wrong)" % [seen.held, seen.let_go, seen.power_wrong])
	_check(seen.gauge_clear > 0 and seen.gauge_over == 0 and seen.avoid == seen.gauge_clear,
		"landed: the gauge stands clear of the reel's rings (%d clear, %d over)" % [seen.gauge_clear, seen.gauge_over])
	var view: Node3D = pier.view
	_check(is_instance_valid(view) and view._fx_effect == SplashScript.Effect.BREACH
		and Vector2(view._fx.global_position.x, view._fx.global_position.z).is_equal_approx(Vector2(view._landing.x, view._landing.z)),
		"landed: the breach is where the fish leaves the water")
	await _until(func() -> bool: return not P.visible, REPLY_S)
	_check(not P.gauge_avoid.has_area(), "landed: the gauge has nothing to keep off once the reel is over")
	var kept: Node = pier.get_node_or_null("Splash")
	_check(kept != null and kept.visible, "landed: the breach plays out after the panel stows")
	await _until(func() -> bool: return false, 0.5)
	_check(pier.get_node_or_null("Splash") == null, "landed: then it goes")
	_check(seen.not_held == 0, "landed: the cast plays the pier's own splash scene and ring material (%d frames not)" % seen.not_held)
	_check(seen.kit_frames > 0 and seen.kit_not_held == 0,
		"landed: the cast's rod, line and ovals are the pier's kit's own materials and sphere (%d of %d frames not)" % [seen.kit_not_held, seen.kit_frames])
	_check(ResourceLoader.has_cached(SPLASH) and ResourceLoader.has_cached("res://assets/dynamic_farm/fishing_splash/surface.gdshader")
		and ResourceLoader.has_cached("res://assets/dynamic_farm/fishing_splash/plume.gdshader"),
		"landed: the splash's scene and shaders outlive the cast (built once, not again at the next)")
	await _drop(pier)
	root.size = size

## A plain-bite save (past the two sure bites) at the pier, a tap on the water, waiting for the bite.
func _plain(tag: String) -> Node3D:
	var store := _flaky(tag)
	var inner: RefCounted = store.inner
	var farm: Dictionary = inner._load().farm
	farm.bag["rod_starter"] = 1
	farm["fishing"] = {"cast": null, "casts": 2, "caught": {}, "landed_at": null, "gifted_at": T0 - 86400000,
		"bought": {"day": null, "counts": {}}, "last": null, "bites": 2}
	inner._save(farm, 4)
	var pier := _open_pier(store)
	await _until_read(pier)
	pier.panel.auto_play = false
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "%s: a tap on the water" % tag)
	return pier

func _escaped() -> void:
	var pier := await _plain("splash_escaped")
	var P = pier.panel
	await _until(func() -> bool: return P.phase == "hook", WALK_S + REEL_S)
	P._action()
	# The band kept away from the fish (away_from, C-361): it gets away whatever the cast's seed.
	var against := func() -> void:
		var m: Dictionary = P.model
		if P.phase == "playing" and m.has("fish"): P.held = away_from(m)
	await _until(func() -> bool: return P.phase == "result", REEL_S, against)
	await process_frame
	var log: Array = pier.fishing_fx_log
	_check(_in_order(log, ["splash wait", "splash bite", "splash lift", "splash reel", "splash escape", "sound escape"]) and not "splash breach" in log,
		"escaped: the fish gets away: an escape splash and its sound, no breach (%s)" % [log])
	await _until(func() -> bool: return not P.visible, REPLY_S)
	await _drop(pier)

func _missed() -> void:
	var pier := await _plain("splash_missed")
	var P = pier.panel
	await _until(func() -> bool: return P.phase == "result", WALK_S + REEL_S)
	await process_frame
	var log: Array = pier.fishing_fx_log
	_check(_in_order(log, ["splash wait", "splash bite", "sound bite", "splash escape", "sound escape"])
		and not "splash lift" in log and not "splash reel" in log, "missed: bite, then escape; no lift or reel (%s)" % [log])
	await _until(func() -> bool: return not P.visible, REPLY_S)
	await _drop(pier)

func _stopped() -> void:
	var pier := await _plain("splash_stopped")
	var P = pier.panel
	await _until(func() -> bool: return P.phase == "waiting" and is_instance_valid(pier.view) and pier.view._fx_effect == SplashScript.Effect.WAIT, WALK_S + REPLY_S)
	_check(P.phase == "waiting" and pier.view._fx_effect == SplashScript.Effect.WAIT, "stopped: the rings while it waits")
	await P.close()
	await _until(func() -> bool: return not P.busy, REPLY_S)
	await _until(func() -> bool: return false, 0.3)
	var log: Array = pier.fishing_fx_log
	_check(not is_instance_valid(pier.view) and pier.get_node_or_null("Splash") == null
		and not ("splash escape" in log or "splash breach" in log or "splash bite" in log), "stopped: the rings go with it, no one-off (%s)" % [log])
	await _drop(pier)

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
## C-368: the pier holds one kit (the rod's, line's and every oval's material and the ovals' sphere), made and drawn unseen
## (Q-619: cold, with no mark of it for this build, renderer and driver, once ready, one shader pass at a time, then marked;
## hot, all of it in the way in's frame; a cast begun before a cold drawing is done waits for it), then lets the drawing
## go; it builds the next cast's
## presentation ahead, hidden, and every cast is built from that kit's very objects. A presentation with no kit builds its
## own, and the kit's are the same materials. The fishing spots (on a worker from the way in), the walk field (flat grid,
## searched only as far as a tap needs, kept for the same start) and every cast's plan are the old search's exactly.
## Off by default: a FishingPresentation elsewhere (P0's pond, Journey, remote players) has no splash.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_splash.gd

const SPLASH := "res://assets/dynamic_farm/fishing_splash/fishing_splash.tscn"
const SplashScript = preload("res://assets/dynamic_farm/fishing_splash/fishing_splash.gd")
## C-376: the process's kit (each kit test below starts as a new process: nothing drawn on the map).
const KitWarmup = preload("res://scenes/dynamic_farm/pier_kit_warmup.gd")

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
	_kit_digest()
	await _kit_warm()
	await _hurried()
	await _staged()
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
	_own_kit_mark(pier)
	root.add_child(pier)
	_check(pier.cam.get_node_or_null("FishingWarm") == null and pier.splash_scene == null and pier.ring_material == null,
		"off: no warming, no splash scene or ring held")
	await _until_read(pier)
	await _drop(pier)

## C-368: whether `view` draws its rod, line and every oval with `kit`'s own objects.
func _built_from_kit(view: Node3D, kit: Dictionary) -> bool:
	if kit.is_empty() or view._rod_material != kit.rod or view._line_material != kit.line: return false
	# C-842: as drawn (_drawn: under GL Compatibility the rod's is GlesAlbedo's matte of the kit's, every cast's the same)
	if view.get_node("Rod").material_override != _drawn(kit.rod) or view.get_node("FishingLine").material_override != _drawn(kit.line): return false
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

## C-381 (C-368#126): the kit's digest (in parcel_pier's kit_warm_key) reads all the kit's materials set: each material of
## the pier's kit differs from a new StandardMaterial3D in its look's settings (FishingPresentation.kit_looks) and in no
## other stored property; another setting, colour or drawing step gives another digest.
func _kit_digest() -> void:
	var Kit: GDScript = load("res://modules/fishing/fishing_presentation.gd")
	var ink: Color = Pier.LINE_INK
	var kit: Dictionary = Kit.fishing_kit(ink)
	var looks: Dictionary = Kit.kit_looks(ink)
	var pairs := [[kit.rod, looks.rod], [kit.line, looks.line]]
	for role: String in kit.ovals: pairs.append([kit.ovals[role], looks.ovals.get(role, {})])
	var whole: bool = looks.ovals.size() == kit.ovals.size()
	var fresh := StandardMaterial3D.new()
	for pair: Array in pairs:
		var set_names: Array = []
		for prop in fresh.get_property_list():
			if prop.usage & PROPERTY_USAGE_STORAGE and pair[0].get(prop.name) != fresh.get(prop.name): set_names.append(prop.name)
		var look_names: Array = pair[1].keys()
		set_names.sort()
		look_names.sort()
		if set_names != look_names: push_error("kit material sets %s, its look %s" % [set_names, look_names])
		whole = whole and set_names == look_names
	_check(whole, "digest: every kit material sets its look's settings and nothing else (%d materials)" % pairs.size())
	var digest: String = Kit.kit_digest(ink)
	var rough: Dictionary = looks.duplicate()
	rough.rod = looks.rod.merged({"roughness": 0.5}, true)
	var opaque: Dictionary = Kit.kit_looks(Color(ink, 1.0))
	var steps: Dictionary = looks.duplicate()
	steps.steps = looks.steps.slice(0, 3)
	_check(digest == Kit.digest_of(looks) and digest.length() == 16 and digest == Kit.kit_digest(ink)
		and Kit.digest_of(rough) != digest and Kit.digest_of(opaque) != digest
		and Kit.digest_of(steps) != digest,
		"digest: the same kit the same (%s); another for a changed setting, an opaque line, or a step fewer" % digest)

## Every stored property of `a` and `b` alike.
func _same_resource(a: Resource, b: Resource) -> bool:
	if a == null or b == null or a.get_class() != b.get_class(): return false
	for prop in a.get_property_list():
		if not prop.usage & PROPERTY_USAGE_STORAGE or prop.name in ["resource_name", "resource_path", "resource_local_to_scene"]: continue
		if a.get(prop.name) != b.get(prop.name):
			push_error("differs: %s %s vs %s" % [prop.name, a.get(prop.name), b.get(prop.name)])
			return false
	return true

## C-368: the pier's kit and its unseen drawing (with the splash off too: the kit is not the splash's); then the spots,
## walk field and plans against the old search. V-1347 (a cold visit, Q-619): on the way in the kit is empty and its
## drawing holds nothing; once the pier is ready each step makes its part and its pieces in its own frame, the ovals'
## shadow pass a step of its own; then the visit is marked for this build, renderer and driver.
func _kit_warm() -> void:
	var mark := _no_mark("c368_kit_warm.txt")
	KitWarmup.forget()   # C-376: a new process's (nothing drawn on the map)
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("kit_warm"), "parcel_id": PARCEL})
	pier.splash_fx = false
	pier.render_method = "mobile"
	pier.kit_mark_path = mark
	root.add_child(pier)
	_check(not pier.kit_hot, "kit: with no mark the visit is cold")
	var warm: Node3D = pier.cam.get_node_or_null("FishingKitWarm")
	_check(warm != null and warm.get_child_count() == 0 and pier.fishing_kit.is_empty(),
		"kit: on the way in its drawing waits in front of the camera, empty, and no material of the kit is made yet")
	_check(not is_instance_valid(pier.next_view), "kit: no next presentation built in the frame the pier comes in")
	var kit: Dictionary = pier.fishing_kit
	# Nothing made, drawn or built ahead while the save is still being read (V-1325, V-1347: the way in's frames stay as they were).
	var early := 0
	var gone: WeakRef = weakref(warm)
	var gap: int = pier.KIT_WARM_GAP
	await process_frame
	while pier._reading or pier.busy or pier.farm.is_empty():
		if warm.get_child_count() > 0 or not kit.is_empty() or is_instance_valid(pier.next_view): early += 1
		await process_frame
	_check(early == 0, "kit: nothing made, drawn or built ahead before the pier is ready (%d frames)" % early)
	var steps: Array = []
	var at_frame: Array = []
	var parts_at: Array = []
	var seen := {}
	var right := true
	var built_at := -1
	var warm_done := -1
	var rod_drawn: Material = null
	for i in 80:
		await process_frame
		if built_at < 0 and is_instance_valid(pier.next_view): built_at = i
		if gone.get_ref() == null:
			if warm_done < 0: warm_done = i
			continue
		var now: Array = []
		for piece: MeshInstance3D in warm.get_children():
			if seen.has(piece): continue
			seen[piece] = true
			now.append(str(piece.name))
			var role := str(piece.name)
			if role == "Rod": rod_drawn = piece.material_override
			var want = kit.get("rod") if role == "Rod" else kit.get("line") if role == "FishingLine" \
				else kit.ovals.values()[0] if role == "OvalShadow" else kit.ovals.get(role)
			var shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if role == "OvalShadow" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			right = right and want != null and piece.material_override == _drawn(want) and piece.visible and piece.cast_shadow == shadow \
				and piece.scale.is_equal_approx(Vector3.ONE * load("res://modules/fishing/fishing_presentation.gd").WARM_SCALE) \
				and (role in ["Rod", "FishingLine"] or piece.mesh == kit.sphere)
		if not now.is_empty():
			now.sort()
			steps.append(now)
			at_frame.append(i)
			parts_at.append(kit.keys().filter(func(k: String) -> bool: return k != "sphere"))
	var ovals: Array = kit.ovals.keys()
	ovals.sort()
	var even := at_frame.size() == 4
	for k in range(1, at_frame.size()): even = even and at_frame[k] - at_frame[k - 1] == gap
	_check(steps == [["Rod"], ovals, ["OvalShadow"], ["FishingLine"]] and even,
		"kit: once ready, one shader pass every %d frames: the rod, the ovals, their shadow, the line (%s at %s)" % [gap, steps, at_frame])
	_check(parts_at == [["rod"], ["rod", "ovals"], ["rod", "ovals"], ["rod", "ovals", "line"]],
		"kit: each part's materials made in the frame its step draws them (%s)" % [parts_at])
	_check(right, "kit: the kit's own materials, far under a pixel (the ovals on its sphere, one casting only its shadow)")
	_check(gone.get_ref() == null, "kit: then the drawing goes")
	_check(pier.fishing_kit.rod == kit.rod and is_instance_valid(kit.rod) and kit.ovals.size() == 8 and kit.sphere is SphereMesh,
		"kit: the pier holds the whole kit, with its splash off too")
	_check(built_at >= 0 and warm_done >= 0 and built_at > warm_done and is_instance_valid(pier.next_view) and not pier.next_view.visible
		and pier.next_view._built and _built_from_kit(pier.next_view, kit),
		"kit: the next cast's presentation is built ahead from the kit, hidden, after the drawing (frame %d, drawing gone %d)" % [built_at, warm_done])
	_check(FileAccess.get_file_as_string(mark) == pier.kit_warm_key(), "kit: the finished drawing is marked for this build, renderer and driver")
	# C-842: under GL Compatibility GlesAlbedo swaps the rod's vertex-coloured material for a vcol_matte in the drawing and
	# in every cast alike, so what the drawing builds is what the first cast draws (the RD renderers: the kit's own).
	var cast_rod: Material = pier.next_view.get_node("Rod").material_override if is_instance_valid(pier.next_view) else null
	_check(rod_drawn != null and rod_drawn == cast_rod and (rod_drawn is ShaderMaterial) == GlesAlbedo.on()
		and (rod_drawn == kit.rod) != GlesAlbedo.on(),
		"kit: the drawing's rod and the next cast's are the very material drawn (%s, GLES swap %s)" % [rod_drawn, GlesAlbedo.on()])
	await _until_read(pier)
	_walk_same(pier)
	await _drop(pier)
	DirAccess.remove_absolute(mark)
	await _kit_mark()

## A mark file, none there yet. C-672: in this run's own DIR (one per process; _finish removes it), not loose in the
## user dir every checkout of the project on a machine shares, where another run removed or wrote it mid-check.
func _no_mark(file: String) -> String:
	var mark := ProjectSettings.globalize_path(DIR).path_join(file)
	if FileAccess.file_exists(mark): DirAccess.remove_absolute(mark)
	return mark

## C-368 (Q-619, C-368#72 ①): a cast begun while a cold visit's drawing is still under way waits for it: the steps left are
## drawn one a frame, the cast opens (the kit whole, its presentation the kit's) in the frame after the last, as ever.
func _hurried() -> void:
	var mark := _no_mark("c368_kit_hurry.txt")
	KitWarmup.forget()
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("kit_hurry"), "parcel_id": PARCEL})
	pier.splash_fx = false
	pier.render_method = "mobile"
	pier.kit_mark_path = mark
	pier.read_retry_s = 0.05
	root.add_child(pier)
	pier.panel.auto_play = true
	var warm: Node3D = pier.cam.get_node("FishingKitWarm")
	await _until(func() -> bool: return pier.kit_warm.active and pier.kit_warm.step == 1, 5.0)
	_check(pier.kit_warm.step == 1 and not pier.fishing_kit.has("line"), "hurry: a cast begun with the drawing one step in")
	var plan: Dictionary = pier.cast_plan(Vector3(12.7, pier.water_y, 4.65), Vector3(14.2, 0, 2.8))
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	pier.plan = plan
	pier._begin_fishing()
	var steps: Array = []
	var opened_at := -1
	var whole_before_open := true
	for i in 12:
		await process_frame
		if opened_at < 0 and is_instance_valid(pier.view):
			opened_at = i
			continue
		if opened_at < 0:
			whole_before_open = whole_before_open and pier._opening and not pier.panel.visible
			steps.append(pier.kit_warm.step if is_instance_valid(warm) else -1)
	_check(steps == [1, 2, 3, 4] and opened_at == 4 and whole_before_open,
		"hurry: the cast waits, the steps left drawn one a frame, and opens the frame after (steps %s, open at %d)" % [steps, opened_at])
	_check(is_instance_valid(pier.view) and pier.panel.visible and not pier._opening and _built_from_kit(pier.view, pier.fishing_kit)
		and FileAccess.get_file_as_string(mark) == pier.kit_warm_key(), "hurry: then the cast is the kit's, and the drawing is marked")
	await _until(func() -> bool: return pier.panel.phase == "result", 30.0)
	await _until(func() -> bool: return not pier.panel.visible, REPLY_S)
	await _drop(pier)
	DirAccess.remove_absolute(mark)

## C-368 (Q-619): a visit with no mark for this build, renderer and driver is cold (the stepped drawing after ready, then
## marked); the next (the same key: any renderer) is hot: the whole kit made and all of it drawn in the way in's own frame,
## gone a frame later, nothing of it drawn or made once the pier is ready, the casts built from the very objects drawn. A
## changed key (another build or driver) is cold again; so is another renderer's first visit.
func _kit_mark() -> void:
	var mark := _no_mark("c368_kit_mark.txt")
	var first := await _kit_pier(mark, "gl_compatibility")
	_check(not first.hot and first.stepped and FileAccess.get_file_as_string(mark) == first.key,
		"mark: the first visit is cold, draws the kit step by step once ready and marks it for this build, renderer and driver")
	var again := await _kit_pier(mark, "gl_compatibility")
	_check(again.hot and again.drawn_in == 11 and again.in_whole and again.in_right,
		"mark: the next visit is hot: the whole kit made and drawn in the way in's frame, every step's piece (%d), the kit's own" % again.drawn_in)
	_check(again.gone_at >= 0 and again.gone_at <= 2 and not again.stepped and not again.made_after,
		"mark: its drawing gone %d frame(s) after the way in; nothing of the kit drawn or made after" % again.gone_at)
	_check(again.built_at >= 0 and again.from_kit and again.same_objects,
		"mark: the next cast's presentation built ahead (%d frames after ready) from the very objects drawn" % again.built_at)
	var f := FileAccess.open(mark, FileAccess.WRITE)
	f.store_string("an older build")
	f.close()
	var changed := await _kit_pier(mark, "gl_compatibility")
	_check(not changed.hot and changed.stepped and FileAccess.get_file_as_string(mark) == changed.key,
		"mark: another build or driver is cold again, and marked anew")
	# C-381 (C-368#126): a build whose kit was another (its digest), on the same engine, renderer and driver.
	var Kit: GDScript = load("res://modules/fishing/fishing_presentation.gd")
	var digest: String = Kit.kit_digest(Pier.LINE_INK)
	var looks: Dictionary = Kit.kit_looks(Pier.LINE_INK)
	looks.rod = looks.rod.merged({"roughness": 0.5}, true)
	var then: String = Kit.digest_of(looks)
	_check(changed.key.contains("|kit=%s|" % digest) and then != digest, "mark: the key carries the kit's digest (%s)" % changed.key)
	f = FileAccess.open(mark, FileAccess.WRITE)
	f.store_string(changed.key.replace("|kit=%s|" % digest, "|kit=%s|" % then))
	f.close()
	var kit_changed := await _kit_pier(mark, "gl_compatibility")
	var kit_again := await _kit_pier(mark, "gl_compatibility")
	_check(not kit_changed.hot and kit_changed.stepped and FileAccess.get_file_as_string(mark) == changed.key
		and kit_again.hot and kit_again.drawn_in == 11 and not kit_again.stepped,
		"mark: a build whose kit changed, on the same engine, renderer and driver, is cold once (stepped, marked anew), hot after it")
	var other := await _kit_pier(mark, "mobile")
	var other_again := await _kit_pier(mark, "mobile")
	_check(not other.hot and other.stepped and other_again.hot and other_again.drawn_in == 11 and not other_again.stepped,
		"mark: so is another renderer's first visit (Forward Mobile), hot after it")
	DirAccess.remove_absolute(mark)

## A pier under `method` with its mark at `mark`, until its next cast's presentation is built ahead (or 120 frames).
func _kit_pier(mark: String, method: String) -> Dictionary:
	KitWarmup.forget()   # C-376: each visit a new process's
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": _flaky("kit_mark"), "parcel_id": PARCEL})
	pier.splash_fx = false
	pier.render_method = method
	pier.kit_mark_path = mark
	root.add_child(pier)
	var kit: Dictionary = pier.fishing_kit
	var warm: Node3D = pier.cam.get_node_or_null("FishingKitWarm")
	var out := {"hot": pier.kit_hot, "key": pier.kit_warm_key(), "drawn_in": warm.get_child_count() if warm != null else 0,
		"in_whole": kit.has("rod") and kit.has("line") and kit.get("ovals", {}).size() == 8, "gone_at": -1, "stepped": false}
	var right := warm != null
	if warm != null:
		for piece: MeshInstance3D in warm.get_children():
			var role := str(piece.name)
			var want = kit.get("rod") if role == "Rod" else kit.get("line") if role == "FishingLine" \
				else kit.ovals.values()[0] if role == "OvalShadow" else kit.get("ovals", {}).get(role)
			var shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if role == "OvalShadow" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			right = right and want != null and piece.material_override == _drawn(want) and piece.visible and piece.cast_shadow == shadow
	out["in_right"] = right
	var held := [kit.get("rod"), kit.get("line"), kit.get("sphere")]
	var gone: WeakRef = weakref(warm)
	var frame := 0
	# Stepped: a cold drawing's pieces once ready; for a hot one, any piece beyond those drawn on the way in.
	var watch := func(ready: bool, at: int) -> void:
		var w = gone.get_ref()
		if w == null:
			if out.gone_at < 0: out.gone_at = at
			return
		var n := (w as Node).get_child_count()
		if (out.hot and n != out.drawn_in) or (not out.hot and ready and n > 0): out.stepped = true
	while pier._reading or pier.busy or pier.farm.is_empty():
		await process_frame
		frame += 1
		watch.call(false, frame)
	var built_at := -1
	for i in 120:
		await process_frame
		frame += 1
		watch.call(true, frame)
		if is_instance_valid(pier.next_view):
			built_at = i
			break
	out["built_at"] = built_at
	out["from_kit"] = built_at >= 0 and _built_from_kit(pier.next_view, kit)
	out["same_objects"] = out.in_whole and held == [kit.get("rod"), kit.get("line"), kit.get("sphere")]
	out["made_after"] = out.hot and not out.same_objects
	await _drop(pier)
	return out

## C-368 (V-1347): a cast at the edge point the player stands on, frame by frame: the tap's frame only stills and turns the
## player; the next opens the presentation built ahead (the kit's) and the panel; the cast goes out two frames after that.
func _staged() -> void:
	var pier := _open_pier(_flaky("staged"))
	await _until_read(pier)
	await _until(func() -> bool: return is_instance_valid(pier.next_view), 3.0)
	var ahead: Node3D = pier.next_view
	var start := Vector3(14.2, 0, 2.8)
	var plan: Dictionary = pier.cast_plan(Vector3(12.7, pier.water_y, 4.65), start)
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	await process_frame
	pier.plan = plan
	pier._begin_fishing()
	_check(is_instance_valid(ahead) and not ahead.visible and not is_instance_valid(pier.view) and not pier.panel.visible
		and pier.actor.state == "locked" and pier._opening, "staged: the tap's frame stills and turns the player, nothing opens yet")
	_check(not pier.tap_scene(pier.get_viewport().get_visible_rect().size * Vector2(0.35, 0.9)), "staged: a tap meanwhile does nothing")
	await process_frame
	_check(pier.view == ahead and ahead.visible and pier.panel.visible and pier.panel.phase == "casting" and not pier._opening
		and _built_from_kit(ahead, pier.fishing_kit), "staged: the next frame opens the presentation built ahead (the kit's) and the panel")
	var sent_at := -1
	for i in 4:
		if pier.busy and sent_at < 0: sent_at = i
		await process_frame
	_check(sent_at == pier.panel.SEND_AFTER_FRAMES, "staged: the cast goes out %d frames after the panel opens (at %d)" % [pier.panel.SEND_AFTER_FRAMES, sent_at])
	await _until(func() -> bool: return pier.panel.phase == "result", 30.0)
	_check(pier.panel.phase == "result", "staged: and comes back")
	await _until(func() -> bool: return not pier.panel.visible, REPLY_S)
	# Leaving in the frame between: the cast does not open and the player is let go.
	await _until(func() -> bool: return is_instance_valid(pier.next_view), 3.0)
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	await process_frame
	pier.plan = pier.cast_plan(Vector3(12.7, pier.water_y, 4.65), plan.origin)
	pier._begin_fishing()
	pier._leaving = true
	await process_frame
	_check(not is_instance_valid(pier.view) and not pier.panel.visible and pier.actor.state != "locked" and not pier._opening,
		"staged: leaving in between, the cast does not open and the player is let go")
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
		_check(Sfx.stream(str(pier.SPLASH_SOUNDS[moment])) != null,
			"the %s sound is one of the game's own files (%s, C-692)" % [moment, pier.SPLASH_SOUNDS[moment]])
	# SEN-C-813: the reel is an OGG now (audio/spec §2), imported to loop.
	var reel := Sfx.stream(str(pier.SPLASH_SOUNDS.reel)) as AudioStreamOggVorbis
	_check(pier.SPLASH_SOUNDS.keys() == ["bite", "lift", "breach", "escape", "reel"] and reel != null and reel.loop,
		"C-692: each of the four moments has its own sound, and the reel a loop")
	# A phone's portrait; the tap on the bay below the island, a third of the way across (test_parcel_pier's island front),
	# so the float lands where the gauge has room beside it.
	for i in 2: await physics_frame
	var screen: Vector2 = pier.get_viewport().get_visible_rect().size * Vector2(0.35, 0.9)
	_check(pier.tap_scene(screen), "landed: a tap on the water")
	await _until(func() -> bool: return pier.panel.visible, WALK_S)
	var P = pier.panel
	var seen := {"wait_on_float": 0, "wait_off": 0, "held": 0, "let_go": 0, "power_wrong": 0, "gauge_clear": 0, "gauge_over": 0,
		"lift_toward_rod": false, "avoid": 0, "not_held": 0, "kit_frames": 0, "kit_not_held": 0, "reel_held": 0, "reel_let_go": 0,
		"reel_wrong": 0}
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
			# C-692: the reel's loop follows the splash, 100 % held and 60 % let go.
			if view._reel_sound != null and is_equal_approx(view._reel_sound.level, 1.0 if P.held else view.REEL_LET_GO):
				seen["reel_held" if P.held else "reel_let_go"] += 1
			else: seen.reel_wrong += 1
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
	_check(_in_order(log, ["splash wait", "splash bite", "sound bite", "splash lift", "sound lift", "splash reel", "sound reel",
		"splash breach", "sound breach", "sound reel off"]),
		"landed: wait → bite → lift → reel → breach, each one-off with its sound, the reel's loop from the reel to the breach (%s)" % [log])
	_check(seen.reel_held > 0 and seen.reel_let_go > 0 and seen.reel_wrong == 0,
		"landed: the reel's loop is full held, 60 %% let go (%d held, %d let go, %d wrong)" % [seen.reel_held, seen.reel_let_go, seen.reel_wrong])
	_check(is_instance_valid(pier.view) and pier.view._reel_sound != null and pier.view._reel_sound.level == 0.0,
		"landed: the reel's loop fades out with the result")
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

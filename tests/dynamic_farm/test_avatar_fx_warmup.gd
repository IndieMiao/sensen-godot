extends SceneTree
## SEN-C-856: AvatarFxWarmup builds an outfit's looks ahead. What it builds is exactly what the avatar's parts and the
## outfit packs' emitters have: every part surface in assets/avatar, painted with the matte finish (avatar_finish.FLAT),
## is one of LOOKS (its shader and vertex layout), and every look is one a part has; every pack emitter's
## ParticleProcessMaterial draws with the very shader one of the warm-up's set-ups made (the engine keeps one a set-up
## while a material with it exists), each set-up a shader of its own, none unused; every emitter's draw pass is a
## particles shader on a quad's layout. Under its owner (a stand-in map) it waits for FarmWarmup, then asks for the
## figures' shaders one at a time (the very ones FarmWarmup made), then takes one step at a time, gap_ms apart and only
## while the owner is quiet (its idle callable, IDLE_MS after a touch, no PierKitWarmup under it): each particle set-up's
## material made and kept (no view), then a SubViewport of its own in the dressing room's environment drawn once, then
## each look put in it unseen (a layer its camera does not see) for one drawing and taken out; nothing is ever drawn in
## sight. All taken, it goes with its view; started again, nothing. A room opened first (FarmWarmup not started) asks for
## the figures' shaders itself. Put away mid-way, it goes on later where it stopped.
const AVATAR := "res://assets/avatar"
const WARM := "res://modules/avatar/avatar_fx_warmup.gd"
const FarmWarmup := preload("res://modules/dynamic_farm/farm_warmup.gd")
const Finish := preload("res://modules/avatar/shaders/avatar_finish.gd")
const LAYOUT := Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR \
	| Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2 | Mesh.ARRAY_FORMAT_CUSTOM0 | Mesh.ARRAY_FORMAT_CUSTOM1 \
	| Mesh.ARRAY_FORMAT_CUSTOM2 | Mesh.ARRAY_FORMAT_CUSTOM3 | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
var checks := 0
var failures := 0

## A material's shader, as Material.inspect_native_shader_code() hands it to this group (test_shader_warmup's).
class ShaderInspector extends Node:
	var into: Array
	func _inspect_shader(shader: RID) -> void: into.append(shader)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

## The parts' files below `dir` (not the source art): AvatarPartDef resources and part scenes.
static func _parts(dir: String, into: Array) -> void:
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["res", "tscn"]: into.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if sub != "source": _parts(dir.path_join(sub), into)

## The frames until `until` says so (at most `limit`): warm.drawn after each.
func _frames(warm: GDScript, until: Callable, limit := 600) -> Array:
	var seen := [warm.drawn]
	while not until.call() and seen.size() <= limit:
		await process_frame
		seen.append(warm.drawn)
	return seen

func _run() -> void:
	var warm: GDScript = load(WARM)
	var inspected := []
	var inspector := ShaderInspector.new()
	inspector.into = inspected
	root.add_child(inspector)
	inspector.add_to_group("_native_shader_source_visualizer")

	# The particle set-ups: each a shader of its own.
	var made: Array = range(warm.PARTICLES.size()).map(func(i: int) -> ParticleProcessMaterial: return warm.particles(i))
	for material: Material in made: material.inspect_native_shader_code()
	await process_frame
	var warm_rids: Array = inspected.duplicate()
	var distinct := {}
	for rid in warm_rids: distinct[rid] = true
	_check(warm_rids.size() == warm.PARTICLES.size() and distinct.size() == warm_rids.size()
			and warm_rids.all(func(rid: RID) -> bool: return rid.is_valid()),
		"each particle set-up makes a shader of its own (%d)" % warm_rids.size())
	# The parts' looks and the packs' emitters.
	var files := []
	_parts(AVATAR, files)
	var looks := {}
	var emitters := []
	var where := []
	var passes := []
	for path: String in files:
		var resource: Resource = load(path)
		var meshes := []
		if resource is AvatarPartDef and resource.mesh != null: meshes.append(resource.mesh)
		elif resource is PackedScene:
			var scene: Node = resource.instantiate()
			for found: Node in scene.find_children("*", "", true, false):
				if found is GPUParticles3D:
					var emitter := found as GPUParticles3D
					if emitter.process_material is ParticleProcessMaterial:
						emitters.append(emitter.process_material)
						where.append("%s:%s" % [path.get_file(), found.name])
					passes.append(_draw_pass(path, emitter))
				elif found is MeshInstance3D and found.mesh != null and not found.get_parent() is GPUParticles3D:
					meshes.append(found.mesh)
			scene.free()
		for mesh: Mesh in meshes:
			for surface in mesh.get_surface_count():
				var material := mesh.surface_get_material(surface) as ShaderMaterial
				if material == null or material.shader == null or not Finish.FLAT.has(material.shader.resource_path): continue
				var key := "%s %d" % [(Finish.FLAT[material.shader.resource_path] as Shader).resource_path,
					_format(mesh, surface) & LAYOUT]
				looks[key] = path.get_file()
	var listed := {}
	for look: Array in warm.LOOKS: listed["%s %d" % look] = true
	var unlisted: Array = looks.keys().filter(func(key: String) -> bool: return not listed.has(key))
	_check(files.size() > 500 and looks.size() >= 10 and unlisted.is_empty(),
		"every part's look (matte shader, vertex layout) is warmed (%d looks in %d files; missing %s)" % [looks.size(),
			files.size(), str(unlisted.map(func(key: String) -> String: return "%s (%s)" % [key, looks[key]]))])
	var looks_unused: Array = listed.keys().filter(func(key: String) -> bool: return not looks.has(key))
	_check(listed.size() == warm.LOOKS.size() and looks_unused.is_empty(),
		"and every warmed look is one a part has (unused %s)" % str(looks_unused))
	inspected.clear()
	for material: Material in emitters: material.inspect_native_shader_code()
	await process_frame
	var unmatched: Array = range(emitters.size()).filter(func(i: int) -> bool:
		return i >= inspected.size() or not warm_rids.has(inspected[i])).map(func(i: int) -> String: return where[i])
	_check(emitters.size() >= 49 and unmatched.is_empty(),
		"every pack emitter draws with a warm-up set-up's shader (%d emitters; not %s)" % [emitters.size(), str(unmatched)])
	var unused: Array = range(warm_rids.size()).filter(func(i: int) -> bool: return not inspected.has(warm_rids[i]))
	_check(unused.is_empty(), "and every set-up is one an emitter has (unused %s)" % str(unused.map(func(i: int):
		return warm.PARTICLES[i])))
	var shaders: Array = (load("res://modules/avatar/shaders/material_factory.gd").PARTICLE_SHADERS as Dictionary).values()
	var quad: int = _format(QuadMesh.new(), 0) & LAYOUT
	var odd_passes: Array = passes.filter(func(p: Array) -> bool: return p[1] != quad or not shaders.has(p[2]))
	_check(passes.size() == emitters.size() and quad == warm.PLAIN and odd_passes.is_empty()
			and warm.DRAW_BLENDS.size() == shaders.size(),
		"every emitter's draw pass is a particles shader in a quad's layout, each blend drawn (odd %s)" % str(odd_passes))
	emitters.clear()
	made.clear()
	inspector.free()

	# Under a stand-in map: nothing while FarmWarmup runs.
	warm.forget()
	warm.gap_ms = 0
	FarmWarmup.made_file = "user://test_avatar_fx_warmup_%d.cfg" % Time.get_ticks_usec()
	var map := Node.new()
	map.name = "StandInMap"
	root.add_child(map)
	var quiet := [false]
	var node: Node = warm.start(map, func() -> bool: return quiet[0])
	_check(node != null and node.get_parent() == map, "the warm-up stands under its owner")
	FarmWarmup.start()
	var during_farm := 0
	var frames := 0
	while (FarmWarmup.pending() or FarmWarmup.sealing()) and frames < 3000:
		await process_frame
		frames += 1
		if FarmWarmup.pending() and not warm._shaders.is_empty(): during_farm += 1
	_check(FarmWarmup.done() and during_farm == 0, "nothing asked for while FarmWarmup still runs (%d frames)" % frames)
	# Then the figures' shaders, one at a time: the very ones FarmWarmup made.
	var figures: Array[String] = warm.figure_shaders()
	var asked := [warm._shaders.size()]
	frames = 0
	while warm._shaders.size() < figures.size() and frames < 600:
		await process_frame
		frames += 1
		asked.append(warm._shaders.size())
	var deltas := range(1, asked.size()).map(func(i: int) -> int: return asked[i] - asked[i - 1])
	_check(warm._shaders.size() == figures.size() and deltas.all(func(d: int) -> bool: return d == 0 or d == 1),
		"then the figures' shaders one at a time (%d)" % warm._shaders.size())
	var same := range(figures.size()).all(func(i: int) -> bool:
		return warm._shaders[i].resource_path == figures[i] and FarmWarmup._made.has(warm._shaders[i]))
	_check(same, "the very shaders FarmWarmup made")
	# The steps only while the owner is quiet.
	for i in 20: await process_frame
	_check(warm.drawn == 0 and warm._kept.is_empty(), "nothing built while the owner is not idle")
	quiet[0] = true
	node.touched()
	for i in 20: await process_frame
	_check(warm.drawn == 0 and warm._kept.is_empty(), "nor right after a touch")
	node._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	var pier := Node.new()
	pier.name = "PierKitWarmup"
	map.add_child(pier)
	for i in 20: await process_frame
	_check(warm.drawn == 0 and warm._kept.is_empty(), "nor while the map's fishing kit is still drawn")
	pier.free()
	# The particle set-ups first, one a step, each material made (its shader asked for) and kept, without a view.
	var total: int = warm.steps().size()
	var set_ups: int = warm.PARTICLES.size()
	var seen: Array = await _frames(warm, func() -> bool: return warm.drawn >= set_ups)
	deltas = range(1, seen.size()).map(func(i: int) -> int: return seen[i] - seen[i - 1])
	var processes: Array = warm._kept.filter(func(r: Resource) -> bool: return r is ParticleProcessMaterial)
	_check(warm.drawn == set_ups and deltas.all(func(d: int) -> bool: return d == 0 or d == 1)
			and processes.size() == set_ups and warm._kept.size() == set_ups and node.view == null,
		"each particle set-up's material made and kept, one a step, no view yet (%d)" % processes.size())
	var made_rids := []
	var again := ShaderInspector.new()
	again.into = made_rids
	root.add_child(again)
	again.add_to_group("_native_shader_source_visualizer")
	for material: Material in processes: material.inspect_native_shader_code()
	await process_frame
	again.free()
	var made_distinct := {}
	for rid in made_rids: made_distinct[rid] = true
	_check(made_rids.size() == set_ups and made_distinct.size() == set_ups
			and made_rids.all(func(rid: RID) -> bool: return rid.is_valid()),
		"each with its set-up's shader made (%d)" % made_distinct.size())
	# Then the room's way of drawing: a view of its own in the dressing room's environment, drawn once with nothing in it.
	await _frames(warm, func() -> bool: return warm.drawn > set_ups)
	var view: SubViewport = node.view
	_check(view != null and view.msaa_3d == root.msaa_3d and view.own_world_3d
			and view.render_target_update_mode == SubViewport.UPDATE_ONCE
			and view.find_children("*", "VisualInstance3D", true, false).is_empty(),
		"then a stand-in world of its own, as the root viewport's, drawn once with nothing in it")
	var room_state: SceneState = (load("res://scenes/dressing_room/dressing_room.tscn") as PackedScene).get_state()
	var room_environment: Environment = null
	for i in room_state.get_node_count():
		if str(room_state.get_node_name(i)) != "WorldEnvironment": continue
		for j in room_state.get_node_property_count(i):
			if room_state.get_node_property_name(i, j) == &"environment": room_environment = room_state.get_node_property_value(i, j)
	var stand_in := view.find_children("*", "WorldEnvironment", true, false)
	var differ := []
	if stand_in.size() == 1 and room_environment != null:
		var environment := (stand_in[0] as WorldEnvironment).environment
		for property in room_environment.get_property_list():
			if not property.usage & PROPERTY_USAGE_STORAGE or String(property.name).begins_with("resource_"): continue
			if room_environment.get(property.name) != environment.get(property.name): differ.append(property.name)
	_check(stand_in.size() == 1 and room_environment != null and differ.is_empty()
			and room_environment.background_mode == Environment.BG_CANVAS,
		"in the dressing room's environment, its canvas background (differing %s)" % str(differ))
	var camera: Camera3D = node.camera
	_check(camera != null and camera.current and camera.cull_mask & FarmWarmup.UNSEEN_LAYER == 0,
		"its camera does not see the unseen layer")
	# Then each look put in it, unseen, for one drawing, and taken out the step after: never two at once.
	var looks_seen := []
	var most := 0
	var shown := false
	var taken := []
	frames = 0
	while not warm.done() and frames < 600:
		await process_frame
		frames += 1
		var in_view := view.find_children("*", "VisualInstance3D", true, false) if is_instance_valid(view) else []
		most = maxi(most, in_view.size())
		for shape: VisualInstance3D in in_view:
			if shape.layers != FarmWarmup.UNSEEN_LAYER or camera.cull_mask & shape.layers: shown = true
			if looks_seen.any(func(seen_one: Array) -> bool: return seen_one[0] == shape.get_instance_id()): continue
			var mesh_instance := shape as MeshInstance3D
			looks_seen.append([shape.get_instance_id(), mesh_instance != null and mesh_instance.material_override is ShaderMaterial,
				mesh_instance != null and mesh_instance.mesh is QuadMesh])
		taken.append(warm.drawn)
	deltas = range(1, taken.size()).map(func(i: int) -> int: return taken[i] - taken[i - 1])
	_check(warm.done() and looks_seen.size() == total - set_ups - 1 and most == 1 and not shown
			and deltas.all(func(d: int) -> bool: return d == 0 or d == 1),
		"then each look put in it unseen, one a step, one at a time (%d looks)" % looks_seen.size())
	var meshes: Array = looks_seen.filter(func(seen_one: Array) -> bool: return seen_one[1])
	var draws: Array = meshes.filter(func(seen_one: Array) -> bool: return seen_one[2])
	_check(meshes.size() == looks_seen.size() and draws.size() == warm.DRAW_BLENDS.size(),
		"a figure shader on a triangle each, the draw passes' on a quad (%d)" % draws.size())
	await process_frame
	await process_frame
	await process_frame
	_check(warm.done() and not is_instance_valid(node) and not is_instance_valid(view),
		"then it goes with its view (%d frames)" % frames)
	_check(warm._kept.size() == set_ups + warm.DRAW_BLENDS.size() + warm.LOOKS.size(),
		"every step's materials kept (%d)" % warm._kept.size())
	_check(warm.start(map) == null, "started again, nothing")
	map.free()

	# gap_ms apart.
	warm.forget()
	warm.gap_ms = 150
	var paced := Node.new()
	root.add_child(paced)
	node = warm.start(paced)
	node._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	var at := []
	frames = 0
	var last: int = warm.drawn
	while warm.drawn < 4 and frames < 2000:
		await process_frame
		frames += 1
		if warm.drawn != last:
			at.append(Time.get_ticks_msec())
			last = warm.drawn
	var gaps := range(1, at.size()).map(func(i: int) -> int: return at[i] - at[i - 1])
	_check(at.size() == 4 and gaps.all(func(ms: int) -> bool: return ms >= warm.gap_ms),
		"one step at least gap_ms after the last (%s ms)" % str(gaps))
	# Put away mid-way: it waits.
	var stopped: int = warm.drawn
	paced.process_mode = Node.PROCESS_MODE_DISABLED
	for i in 30: await process_frame
	_check(warm.drawn == stopped, "put away with its owner, it waits (%d)" % stopped)
	paced.free()
	warm.gap_ms = 0

	# A room opened first (FarmWarmup not running): it asks for the figures' shaders itself, then builds once quiet; gone
	# mid-way, the next one goes on from there.
	warm.forget()
	var room := Node.new()
	room.name = "StandInRoom"
	root.add_child(room)
	node = warm.start(room)
	node._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	await _frames(warm, func() -> bool: return warm.drawn >= set_ups + 3)
	stopped = warm.drawn
	room.free()
	room = Node.new()
	root.add_child(room)
	node = warm.start(room)
	node._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	seen = await _frames(warm, func() -> bool: return warm.done(), 900)
	var shaded: bool = warm._shaders.size() == figures.size() \
		and warm._shaders.all(func(shader: Shader) -> bool: return shader.get_rid().is_valid())
	_check(stopped == set_ups + 3 and seen[0] == stopped and warm.done() and shaded,
		"a room opened first builds them all too, the next one from where it stopped (%d frames)" % seen.size())
	await process_frame
	await process_frame
	room.free()

	# Two up at once (the map's and the room's): one takes the steps, the other waits, every step still taken in order.
	warm.forget()
	var owners: Array[Node] = [Node.new(), Node.new()]
	var nodes := []
	for owner in owners:
		root.add_child(owner)
		nodes.append(warm.start(owner))
		nodes.back()._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	seen = await _frames(warm, func() -> bool: return warm.done(), 900)
	for i in 3: await process_frame
	deltas = range(1, seen.size()).map(func(i: int) -> int: return seen[i] - seen[i - 1])
	_check(warm.done() and deltas.all(func(d: int) -> bool: return d == 0 or d == 1)
			and nodes.all(func(n) -> bool: return not is_instance_valid(n)),
		"two up at once: one step a frame, both go once all are taken (%d frames)" % seen.size())
	for owner in owners: owner.free()
	warm.gap_ms = warm.GAP_MS
	DirAccess.remove_absolute(FarmWarmup.made_file)
	print("AVATAR_FX_WARMUP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## An emitter's draw pass: [file, its first surface's vertex layout, its material's shader].
static func _draw_pass(path: String, emitter: GPUParticles3D) -> Array:
	var mesh := emitter.draw_pass_1
	if mesh == null: return [path.get_file(), -1, ""]
	var material := mesh.surface_get_material(0) as ShaderMaterial
	return [path.get_file(), _format(mesh, 0) & LAYOUT,
		material.shader.resource_path if material != null and material.shader != null else ""]

## A surface's format: an ArrayMesh's own, a primitive mesh's as an ArrayMesh of its arrays would have it.
static func _format(mesh: Mesh, surface: int) -> int:
	if mesh is ArrayMesh: return (mesh as ArrayMesh).surface_get_format(surface)
	var arrays := ArrayMesh.new()
	arrays.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(surface))
	return arrays.surface_get_format(0)

extends SceneTree
## SEN-C-856: AvatarFxWarmup builds an outfit's looks ahead. What it builds is exactly what the avatar's parts and the
## outfit packs' emitters have: every part surface in assets/avatar, painted with the matte finish (avatar_finish.FLAT),
## is one of LOOKS (its shader and vertex layout), and every look is one a part has; every pack emitter's
## ParticleProcessMaterial draws with the very shader one of the warm-up's set-ups made (the engine keeps one a set-up
## while a material with it exists), each set-up a shader of its own, none unused; every emitter's draw pass is a
## particles shader on a quad's layout. Under its owner (a stand-in map) it waits for FarmWarmup, then asks for the
## figures' shaders one at a time (the very ones FarmWarmup made), then takes one step at a time, gap_ms apart and only
## while the owner is quiet (its idle callable, IDLE_MS after a touch, no PierKitWarmup under it): each particle set-up's
## material made and kept (no view), then each look put unseen (a layer its camera does not see) in a SubViewport of its
## own without an environment (never the dressing room's way of drawing, V-3115) for one drawing and taken out; nothing is
## ever drawn in sight. The room part (started by the room) puts each look in once more after the room has drawn a few
## frames. Each part taken, its warm-up goes with its view; started again, nothing. A room opened first asks for the
## figures' shaders itself. Put away mid-way, it goes on later where it stopped; a look put in as its owner goes does not
## count (V-3112).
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
	# Each made as make_particles() makes it on the map (its RID asked for).
	for material: Material in made: material.get_rid()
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
	# SEN-C-868: each emitter's shader as it draws, not as its scene's load left it. A material loaded with a scene may
	# finish its set-up only after the load (handed to the main loop); on mac-mini (Godot 4.7.2) the emitters loaded after
	# the first of their scene, inspected straight away, gave a shader no set-up has. So the load's deferred calls run
	# first (a few frames), then each material's RID is asked for (as an emitter in the tree does), then each inspected.
	for i in 3: await process_frame
	for material: Material in emitters: material.get_rid()
	inspected.clear()
	for material: Material in emitters: material.inspect_native_shader_code()
	await process_frame
	var unmatched: Array = range(emitters.size()).filter(func(i: int) -> bool:
		return i >= inspected.size() or not warm_rids.has(inspected[i])).map(func(i: int) -> String: return where[i])
	var emitter_shaders := {}
	for rid in inspected: emitter_shaders[rid] = true
	_check(emitters.size() >= 49 and inspected.size() == emitters.size() and unmatched.is_empty(),
		"every pack emitter draws with a warm-up set-up's shader (%d emitters, %d inspected, %d shaders; not %s)" % [
			emitters.size(), inspected.size(), emitter_shaders.size(), str(unmatched)])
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
	var set_ups: int = warm.PARTICLES.size()
	var look_count: int = warm.looks().size()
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
	# Then each look put unseen in a view of its own for one drawing, taken out the step after; the view never draws the
	# room's way (no environment: V-3115).
	await _frames(warm, func() -> bool: return warm.drawn > set_ups)
	var view: SubViewport = node.view
	var camera: Camera3D = node.camera
	_check(view != null and view.msaa_3d == root.msaa_3d and view.own_world_3d
			and view.render_target_update_mode == SubViewport.UPDATE_ONCE
			and view.find_children("*", "WorldEnvironment", true, false).is_empty() and view.find_world_3d().environment == null,
		"then a stand-in world of its own, as the root viewport's, without an environment")
	_check(camera != null and camera.current and camera.cull_mask & FarmWarmup.UNSEEN_LAYER == 0,
		"its camera does not see the unseen layer")
	var looked: Array = await _looks(view, camera, func() -> bool: return warm.map_done())
	_check(warm.map_done() and looked[0].size() == look_count and looked[1] == 1 and not looked[2] and looked[3],
		"then each look put in it unseen, one a step, one at a time (%d looks)" % looked[0].size())
	var meshes: Array = looked[0].filter(func(one: Array) -> bool: return one[1])
	var draws: Array = meshes.filter(func(one: Array) -> bool: return one[2])
	_check(meshes.size() == look_count and draws.size() == warm.DRAW_BLENDS.size(),
		"a figure shader on a triangle each, the draw passes' on a quad (%d)" % draws.size())
	for i in 3: await process_frame
	_check(warm.map_done() and not warm.done() and warm.room_drawn == 0 and not is_instance_valid(node)
			and not is_instance_valid(view), "the map's part taken, it goes with its view; the room's part is left (%d frames)"
			% frames)
	_check(warm._kept.size() == set_ups + look_count, "every step's materials kept (%d)" % warm._kept.size())
	_check(warm.start(map) == null, "started again on the map, nothing")

	# The room's part: started by the room, each look put in once more after the room has drawn a few frames, room_gap_ms
	# apart, whether or not anything is touched.
	warm.room_gap_ms = 0
	var room := Node.new()
	root.add_child(room)
	node = warm.start(room, Callable(), true)
	_check(node != null and node.in_room, "the room starts its part")
	var waited := 0
	while warm.room_drawn == 0 and waited < 100:
		await process_frame
		waited += 1
	_check(waited > warm.ROOM_AFTER_FRAMES, "after the room has drawn %d frames (%d)" % [warm.ROOM_AFTER_FRAMES, waited])
	view = node.view
	looked = await _looks(view, node.camera, func() -> bool: return warm.done())
	_check(warm.done() and looked[0].size() == look_count and looked[1] == 1 and not looked[2] and looked[3]
			and view.find_children("*", "WorldEnvironment", true, false).is_empty(),
		"each look once more, unseen, one at a time (%d)" % looked[0].size())
	for i in 3: await process_frame
	_check(not is_instance_valid(node) and warm.start(room, Callable(), true) == null and warm.start(map) == null,
		"then it goes; started again, nothing")
	map.free()
	room.free()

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

	# A look put in the frame its owner goes is not counted (it is never drawn; V-3112): its step taken by hand, the owner
	# freed in that frame.
	warm.forget()
	warm.drawn = set_ups
	warm.gap_ms = 1000000
	warm._step_ms = Time.get_ticks_msec()
	var going := Node.new()
	root.add_child(going)
	node = warm.start(going)
	node._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	frames = 0
	while (warm._shaders.size() < figures.size() or warm._gate >= 0) and frames < 600:
		await process_frame
		frames += 1
	warm.gap_ms = 0
	node._process(0.0)
	var counted: int = warm.drawn
	going.free()
	_check(counted == set_ups + 1 and warm.drawn == set_ups, "a look put in as its owner goes is not counted (%d, %d)" % [
		counted, warm.drawn])

	# A room opened first (FarmWarmup not running): it asks for the figures' shaders itself, makes the set-ups, then its
	# part; gone mid-way, the next one goes on from there. The map then skips the looks the room built.
	warm.forget()
	room = Node.new()
	room.name = "StandInRoom"
	root.add_child(room)
	node = warm.start(room, Callable(), true)
	await _frames(warm, func() -> bool: return warm.room_drawn >= 3)
	stopped = warm.room_drawn
	room.free()
	room = Node.new()
	root.add_child(room)
	node = warm.start(room, Callable(), true)
	seen = await _frames(warm, func() -> bool: return warm.room_drawn >= look_count, 900)
	var shaded: bool = warm._shaders.size() == figures.size() \
		and warm._shaders.all(func(shader: Shader) -> bool: return shader.get_rid().is_valid())
	_check(stopped == 3 and warm.drawn == set_ups and warm.room_drawn == look_count and shaded,
		"a room opened first makes the set-ups and its part, the next one from where it stopped")
	for i in 3: await process_frame
	room.free()
	var later_map := Node.new()
	root.add_child(later_map)
	var kept_before: int = warm._kept.size()
	node = warm.start(later_map)
	node._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	for i in 5: await process_frame
	_check(warm.done() and not is_instance_valid(node) and warm._kept.size() == kept_before,
		"the map then skips the looks the room built (%d, %d)" % [warm.drawn, warm.room_drawn])
	later_map.free()

	# Two up at once (the map's and the room's): one takes the steps, the other waits, every step still taken in order.
	warm.forget()
	var owners: Array[Node] = [Node.new(), Node.new()]
	var nodes := []
	for k in owners.size():
		root.add_child(owners[k])
		nodes.append(warm.start(owners[k], Callable(), k == 1))
		nodes.back()._touched_ms = Time.get_ticks_msec() - warm.IDLE_MS
	seen = await _frames(warm, func() -> bool: return warm.done(), 900)
	for i in 3: await process_frame
	deltas = range(1, seen.size()).map(func(i: int) -> int: return seen[i] - seen[i - 1])
	_check(warm.done() and deltas.all(func(d: int) -> bool: return d == 0 or d == 1)
			and nodes.all(func(n) -> bool: return not is_instance_valid(n)),
		"two up at once: one step a frame, both go once all are taken (%d frames)" % seen.size())
	for owner in owners: owner.free()
	warm.gap_ms = warm.GAP_MS
	warm.room_gap_ms = warm.ROOM_GAP_MS
	DirAccess.remove_absolute(FarmWarmup.made_file)
	print("AVATAR_FX_WARMUP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The looks put in `view` until `until` says so: [each look seen ([id, a mesh with a ShaderMaterial, on a quad]), the most
## in it at once, whether one was seen (a layer `camera` sees), whether each step added one at most].
func _looks(view: SubViewport, camera: Camera3D, until: Callable) -> Array:
	var seen_looks := []
	var most := 0
	var shown := false
	var steady := true
	var frames := 0
	var last: int = warm_count()
	while frames < 900:
		if frames > 0:
			if until.call(): break
			await process_frame
		frames += 1
		var in_view := view.find_children("*", "VisualInstance3D", true, false) if is_instance_valid(view) else []
		most = maxi(most, in_view.size())
		for shape: VisualInstance3D in in_view:
			if shape.layers != FarmWarmup.UNSEEN_LAYER or camera.cull_mask & shape.layers: shown = true
			if seen_looks.any(func(one: Array) -> bool: return one[0] == shape.get_instance_id()): continue
			var mesh_instance := shape as MeshInstance3D
			seen_looks.append([shape.get_instance_id(), mesh_instance != null and mesh_instance.material_override is ShaderMaterial,
				mesh_instance != null and mesh_instance.mesh is QuadMesh])
		var now: int = warm_count()
		if now - last > 1: steady = false
		last = now
	return [seen_looks, most, shown, steady]

## The steps taken so far, both parts.
func warm_count() -> int:
	var warm: GDScript = load(WARM)
	return warm.drawn + warm.room_drawn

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

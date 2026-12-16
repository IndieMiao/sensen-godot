extends SceneTree
## C-352: FarmWarmup makes, ahead of the parcel, every .gdshader a built parcel has loaded (previews, and the player's
## own parcel opened through the host: its scripts' preloads and what it loads as it comes up; V-1296: the ground's
## shader, read only when the farm opened) and a material for every StandardMaterial3D set-up a built parcel draws, the
## parcel's scripts load (their preloads, walked through scripts and scenes) or the art folders' models carry (the
## engine's material key: its modes, flags and features), so none of their shaders is first made, or still compiling,
## when the layout's worker thread builds with it (V-1271: the own parcel's garden and buildings). It makes them one at a
## time (C-377: each once the worker pool has taken up the compiles before it; after a start that made them all, one a
## frame) and keeps them; a repeated start does
## nothing; the host opening the parcel starts it and waits for it before building the parcel. C-377: then it reads the
## botanicals' model ahead (dropped), starts the pipelines of the parcel's first looks for the parcel's MSAA, and sets the
## project's MSAA setting back. C-400: a start that made them then seals them (a RenderingServer material each, so the
## engine writes their compiles to its shader cache), one a frame once their compiles are done, and only then says it made
## them all. SEN-C-879: the yards are read one at a time, the next not while the map's profile is open (paused) or the
## profile's script loads (held).
## Loaded at run time: the scene's scripts use autoloads a preload here would compile before.
const HOST := "res://scenes/dynamic_farm/dynamic_farm_host.tscn"
const ART_FOLDERS := ["res://assets/farm/art", "res://assets/dynamic_farm"]
## SEN-C-856: the animal yards' art (SEN-C-839).
const YARDS := ["res://assets/dynamic_farm/chicken_yard", "res://assets/dynamic_farm/cow_barn",
	"res://assets/dynamic_farm/sheep_pen"]
## SEN-C-856: the processing buildings' and the outpost's paint (SEN-C-833), and what the pier's warm-up draws itself.
const POST_PAINT := "res://modules/dynamic_farm/post_paint.gdshader"
const PIER_OWN := ["res://assets/dynamic_farm/fishing_splash/"]
var checks := 0
var failures := 0
## C-389: the first BaseMaterial3D found for each key (_key), to compare its shader with the warm-up's.
static var _materials := {}
## SEN-C-856: the .gdshader files of the ShaderMaterials found by _loaded, {path: where}.
static var _shader_users := {}

## C-389: a material's shader, as Material.inspect_native_shader_code() hands it (deferred, to this group's
## _inspect_shader) when the engine has its editor tools, as this test's Godot does (BaseMaterial3D.get_shader_rid is not
## a script's to call).
class ShaderInspector extends Node:
	var into: Array
	func _inspect_shader(shader: RID) -> void: into.append(shader)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

## What of `material` makes its shader: BaseMaterial3D's key is its modes, flags and features (ints and bools).
static func _key(material: BaseMaterial3D) -> String:
	var parts := [material.get_class()]
	for property in material.get_property_list():
		if not property.usage & PROPERTY_USAGE_STORAGE or property.name in ["render_priority", "resource_local_to_scene"] \
			or property.name.begins_with("metadata/"): continue
		var value = material.get(property.name)
		if value is bool or value is int: parts.append("%s=%s" % [property.name, value])
	return " ".join(parts)

## SEN-C-833: the .gdshader a material draws with ("" for none): the earth edge and the meadow paint with parcel_paint.
static func _shader_path(material: Material) -> String:
	return (material as ShaderMaterial).shader.resource_path \
		if material is ShaderMaterial and (material as ShaderMaterial).shader != null else ""

## Every BaseMaterial3D under `node` (overrides and mesh surfaces, with their next passes; the scripts' preloads too when
## `seen` is given), into {key: where it is used}.
static func _drawn(node: Node, into: Dictionary, where := "", seen = null) -> void:
	for found: Node in [node] + node.find_children("*", "", true, false):
		var at := where if not where.is_empty() else str(found.get_path())
		if seen != null and found.get_script() != null: _loaded(found.get_script(), into, at, seen)
		if not found is GeometryInstance3D: continue
		var geometry := found as GeometryInstance3D
		var materials: Array = [geometry.material_override, geometry.material_overlay]
		var mesh: Mesh = geometry.multimesh.mesh if geometry is MultiMeshInstance3D and geometry.multimesh != null \
			else geometry.mesh if geometry is MeshInstance3D else null
		if mesh != null:
			for i in mesh.get_surface_count(): materials.append(mesh.surface_get_material(i))
		if geometry is MeshInstance3D:
			for i in geometry.get_surface_override_material_count(): materials.append(geometry.get_surface_override_material(i))
		for material in materials: _loaded(material, into, at, {})

## Every BaseMaterial3D in `resource`: a material and its next passes, a mesh's surfaces, a scene's nodes, a script's
## constants (its preloads), each resource once.
static func _loaded(resource: Resource, into: Dictionary, where: String, seen: Dictionary) -> void:
	if resource == null or seen.has(resource): return
	seen[resource] = true
	if resource is Shader:
		if resource.resource_path.get_extension() == "gdshader": _shader_users[resource.resource_path] = where
	elif resource is Material:
		if resource is ShaderMaterial and resource.shader != null: _loaded(resource.shader, into, where, seen)
		if resource is BaseMaterial3D:
			into[_key(resource)] = where
			if not _materials.has(_key(resource)): _materials[_key(resource)] = resource
		_loaded(resource.next_pass, into, where, seen)
	elif resource is Mesh:
		for i in resource.get_surface_count(): _loaded(resource.surface_get_material(i), into, where, seen)
	elif resource is MultiMesh: _loaded(resource.mesh, into, where, seen)
	elif resource is PackedScene:
		var node: Node = resource.instantiate()
		_drawn(node, into, where, seen)
		node.free()
	elif resource is Script:
		var constants: Dictionary = resource.get_script_constant_map()
		for name in constants:
			if constants[name] is Resource: _loaded(constants[name], into, "%s>%s" % [where, name], seen)

## The .gdshader files in `dir` and below (not the editor's add-ons).
static func _shader_files(dir: String, into: Array) -> void:
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == "gdshader": into.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with(".") and sub != "addons": _shader_files(dir.path_join(sub), into)

## The models and materials in `dir` and below (loaded at run time by name: buildings, regrowth, the cottage's kitchen).
static func _files(dir: String, into: Array) -> void:
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["glb", "tscn", "tres", "res"]: into.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir): _files(dir.path_join(sub), into)

func _run() -> void:
	# The .gdshader files loaded before anything of the parcel (the autoloads'): not the parcel's to warm.
	var shader_files := []
	_shader_files("res://", shader_files)
	var cached := func() -> Array:
		return shader_files.filter(func(path: String) -> bool: return ResourceLoader.has_cached(path))
	var before: Array = cached.call()
	var warmup: GDScript = load("res://modules/dynamic_farm/farm_warmup.gd")
	var art: GDScript = load("res://modules/farm/farm_art.gd")
	var packed: PackedScene = load("res://scenes/dynamic_farm/dynamic_farm.tscn")
	var warmed := {}
	for kind in warmup.KINDS: warmed[_key(warmup.material(kind))] = kind
	_check(warmed.size() == warmup.KINDS.size(), "each warm-up material has a set-up of its own")
	# SEN-C-856: the parcel's (SHADERS) and the figures' (FIGURES), made after them.
	var all_shaders: Array = warmup.SHADERS + warmup.FIGURES
	_check(all_shaders.all(func(path: String) -> bool: return shader_files.has(path))
			and warmup.FIGURES.all(func(path: String) -> bool: return not warmup.SHADERS.has(path)),
		"each warm-up shader is a .gdshader file")
	# The parcel's .gdshader files: loaded by its scripts and scenes, or as a parcel comes up.
	var parcel_shaders := {}
	var drawn := {}
	var parcels := OS.get_cmdline_user_args()
	for path in parcels:
		var raw = JSON.parse_string(FileAccess.get_file_as_string(path))
		var scene: Node3D = packed.instantiate()
		scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "preview_only": true})
		root.add_child(scene)
		var frames := 0
		while scene.loading() and frames < 3000:
			await process_frame
			frames += 1
		_check(scene._ready_sent and not scene._failed, "%s comes up" % path.get_file())
		_drawn(scene, drawn)
		for shader in cached.call():
			if not before.has(shader): parcel_shaders[shader] = path.get_file()
		scene.free()
		await process_frame

	# C-377: the next one is made only once the worker pool has taken up every task queued before it (the compiles of
	# those made before): with each of the pool's threads held, the first one made is the only one.
	_check(not warmup.pending() and warmup._made.is_empty(), "nothing made before it is started")
	warmup.made_file = "user://test_shader_warmup_made_%d.cfg" % Time.get_ticks_usec()
	_check(not warmup.made_before(), "no start has made them all yet")
	var unsealed := ConfigFile.new()
	unsealed.set_value("warmup", "made", warmup.made_key().trim_suffix(" " + warmup.MADE_VERSION))
	unsealed.save(warmup.made_file)
	_check(not warmup.made_before(), "nor has one before C-400, which did not seal them")
	var msaa_setting = ProjectSettings.get_setting(warmup.MSAA_SETTING)
	var root_msaa := root.msaa_3d
	var hold := Semaphore.new()
	var busy := []
	for i in OS.get_processor_count(): busy.append(WorkerThreadPool.add_task(hold.wait, true))
	var inspected := []
	var inspector := ShaderInspector.new()
	inspector.into = inspected
	root.add_child(inspector)
	inspector.add_to_group("_native_shader_source_visualizer")
	warmup.start()
	for i in 10: await process_frame
	_check(warmup._made.size() == 1 and warmup.pending(), "the pool busy, only the first is made (%d)" % warmup._made.size())
	for task in busy: hold.post()
	for task in busy: WorkerThreadPool.wait_for_task_completion(task)

	# The player's own parcel (its garden, V-1271), opened through the host as the map opens it: the warm-up goes on, one
	# at a time in its order (the ground's shader, the materials, the other shaders), and the host builds the parcel only
	# once all are made.
	var raw = JSON.parse_string(FileAccess.get_file_as_string(parcels[0]))
	var dir := "user://test_shader_warmup_%d" % Time.get_ticks_usec()
	var host: Node = (load(HOST) as PackedScene).instantiate()
	host.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true,
		"farm_store": load("res://modules/dynamic_farm/parcel_farm_local_store.gd").new(raw.block_id, dir)})
	root.add_child(host)
	var made := [warmup._made.size()]
	var built_early := false
	var aimed := []
	var read_early := false
	var yards_while_opening := false
	# SEN-C-856: the figures' shaders made while the host opens the parcel (Warmup.opening), and whether it was still
	# opening once the parcel's were made and their pipelines started.
	var figures_while_opening := false
	var opened_waiting := false
	while warmup.pending() and made.size() < 3000:
		await process_frame
		made.append(warmup._made.size())
		if warmup.parcel_pending() and is_instance_valid(host._view): built_early = true
		if warmup.opening and made[-1] > made[-2] and made[-1] > warmup.parcel_count(): figures_while_opening = true
		if not warmup.parcel_pending() and warmup.opening: opened_waiting = true
		if warmup._msaa_was != null: aimed.append(ProjectSettings.get_setting(warmup.MSAA_SETTING))
		if warmup._read != 0 and warmup._made.size() < warmup.parcel_count(): read_early = true
		if warmup._yards_read == 1 or is_instance_valid(warmup._yard_view): yards_while_opening = true
	var steps := range(1, made.size()).map(func(i: int) -> int: return made[i] - made[i - 1])
	_check(made.back() == warmup.count() and steps.all(func(step: int) -> bool: return step == 0 or step == 1),
		"made one at a time (%s)" % str(made))
	var order: Array[String] = warmup.order()
	_check(order.size() == warmup.count() and range(order.size()).all(func(i: int) -> bool:
			return warmup._made[i].resource_path == order[i] if order[i].begins_with("res://") \
				else _key(warmup._made[i]) == _key(warmup.material(order[i]))),
		"the ground's shader first, then the materials, then the other shaders (%s)" % str(order))
	_check(order[0] == warmup.SHADERS[0] and range(warmup.KINDS.size()).all(func(i: int) -> bool:
			return order[i + 1] == warmup.KINDS.keys()[i]), "the materials right after the ground's shader")
	_check(warmup.done() and not warmup.pending(), "then done")
	# C-389: each warm-up material made its shader as it was asked for it (inspect_native_shader_code), one each, in order.
	var material_shaders: Array = inspected.duplicate()
	_check(material_shaders.size() == warmup.KINDS.size() and material_shaders.all(func(rid: RID) -> bool: return rid.is_valid()),
		"each warm-up material made its shader (%d of %d)" % [material_shaders.size(), warmup.KINDS.size()])
	_check(aimed.size() == 1 and aimed[0] == mini(root_msaa, warmup.PARCEL_MSAA) and aimed[0] != msaa_setting,
		"the renderer aimed at the parcel's MSAA for a frame (%s)" % str(aimed))
	# SEN-C-856: the host waiting to open the parcel, the yards are not read (the parcel reads its own).
	_check(not yards_while_opening and warmup._yards_read == 2 and not warmup.opening,
		"the yards not read ahead while the host opens the parcel")
	_check(warmup._piped and ProjectSettings.get_setting(warmup.MSAA_SETTING) == msaa_setting,
		"then the first looks' pipelines started, the MSAA setting its own again")
	_check(not read_early and warmup._read == 2, "the botanicals' model read ahead once the parcel's shaders were made, not before")
	_check(not built_early, "the host builds the parcel only once the parcel's are made and their first pipelines started")
	_check(opened_waiting and not figures_while_opening and warmup.parcel_count() + warmup.FIGURES.size() == warmup.count(),
		"not waiting for the figures' (%d), which are made only once the parcel is up" % warmup.FIGURES.size())
	# C-400: then sealed, one a frame, each SEAL_AFTER_MS after its compiles were taken up (the gate after it done); the
	# made file only once all are.
	_check(warmup.sealing() and not warmup.made_before(), "then sealing, not yet said to have made them all")
	_check(warmup._taken.size() == warmup.count(), "each one's compiles taken up once (%d)" % warmup._taken.size())
	var sealed := [warmup._seal]
	var sealed_at := []
	while warmup.sealing() and sealed.size() < 3000:
		await process_frame
		if warmup._seal > sealed.back(): sealed_at.append(Time.get_ticks_msec() - warmup._taken[warmup._seal - 1])
		sealed.append(warmup._seal)
	var seal_steps := range(1, sealed.size()).map(func(i: int) -> int: return sealed[i] - sealed[i - 1])
	_check(warmup._seal == warmup.count() and seal_steps.all(func(step: int) -> bool: return step == 0 or step == 1),
		"sealed one a frame (%d)" % warmup._seal)
	_check(sealed_at.all(func(ms: int) -> bool: return ms >= warmup.seal_after_ms),
		"each %d ms or more after its compiles were taken up (%s)" % [warmup.seal_after_ms, str(sealed_at.slice(0, 5))])
	_check(warmup._sealed.size() == all_shaders.size() and range(warmup._sealed.size()).all(func(i: int) -> bool:
			return (warmup._sealed[i] as ShaderMaterial).shader == warmup._made[warmup.order().find(all_shaders[i])]),
		"each .gdshader file sealed by a material of its own, kept")
	_check(not warmup.sealing() and warmup.made_before(), "then said to have made them all")
	var deadline := Time.get_ticks_msec() + 30000
	while (host._state != "ready" or host._view_loading()) and Time.get_ticks_msec() < deadline: await process_frame
	_check(host._state == "ready" and is_instance_valid(host._view) and host._view.has_node("ParcelFarming"),
		"the own parcel comes up with its farming")
	_drawn(host._view, drawn)
	# C-377: the first looks' pipelines were built for what the parcel draws them with: its MSAA, their materials and
	# vertex layouts (the ground's and the earth edge's farm_mesh's, the meadow's the botanicals' glTF meshes', every one
	# of them in that layout).
	var view: Node3D = host._view
	_check(view.get_viewport().msaa_3d == mini(root_msaa, warmup.PARCEL_MSAA),
		"the parcel draws with the MSAA its pipelines were built for (%d)" % view.get_viewport().msaa_3d)
	var ground_format: int = warmup.layout("ground").surface_get_format(0)
	var model_format: int = warmup.layout("model").surface_get_format(0)
	var ground := view.find_child("Surface_*", true, false) as MeshInstance3D
	var edge := view.find_child("EarthEdge", true, false) as MeshInstance3D
	_check(ground != null and ground.mesh.surface_get_format(0) == ground_format
			and ground.material_override.shader.resource_path == warmup.PIPELINES[0][0] and warmup.PIPELINES[0][1] == "ground",
		"the ground's look is the first one's")
	_check(edge != null and edge.mesh.surface_get_format(0) == ground_format
			and _shader_path(edge.material_override) == warmup.PIPELINES[1][0] and warmup.PIPELINES[1][1] == "ground",
		"the earth edge's look is the second one's")
	var formats := {}
	var botanicals: SceneState = (load("res://assets/dynamic_farm/fieldkit/parcel_botanicals.glb") as PackedScene).get_state()
	for node in botanicals.get_node_count():
		for i in botanicals.get_node_property_count(node):
			var mesh = botanicals.get_node_property_value(node, i)
			if mesh is ArrayMesh:
				for surface in mesh.get_surface_count(): formats[mesh.surface_get_format(surface)] = true
	_check(formats.keys() == [model_format], "the botanicals' meshes are all in the model layout (%s)" % str(formats.keys()))
	var meadow: Array = view.find_child("MeadowDrifts", true, false).find_children("*", "MultiMeshInstance3D", false, false)
	_check(not meadow.is_empty() and warmup.PIPELINES[2][1] == "model" and meadow.all(func(batch: MultiMeshInstance3D) -> bool:
			return batch.multimesh.mesh.surface_get_format(0) == model_format \
				and _shader_path(batch.material_override) == warmup.PIPELINES[2][0]),
		"the meadow's looks are the third one's (%d batches)" % meadow.size())
	# Each .gdshader made its RenderingServer shader as it was made (a Shader read only makes none, V-1318), the very one
	# the parcel's .gdshader materials draw with.
	_check(warmup._rids.size() == all_shaders.size() and warmup._rids.all(func(rid: RID) -> bool: return rid.is_valid()),
		"each warm-up shader made its RenderingServer shader")
	var shader_rids := {}
	for found: Node in host._view.find_children("*", "GeometryInstance3D", true, false):
		var geometry := found as GeometryInstance3D
		for material in [geometry.material_override, geometry.material_overlay]:
			if material is ShaderMaterial and material.shader != null and warmup.SHADERS.has(material.shader.resource_path):
				shader_rids[material.shader.resource_path] = material.shader.get_rid()
	_check(shader_rids.has(warmup.SHADERS[0]) and shader_rids.keys().all(func(path: String) -> bool:
			return shader_rids[path] == warmup._rids[warmup.SHADERS.find(path)]),
		"the parcel draws with the shaders the warm-up made (%s)" % str(shader_rids.keys()))
	# Those its warm-up made are loaded whatever the parcel loads: the ones it did not make must not be loaded now.
	var unwarmed: Array = cached.call().filter(func(shader: String) -> bool: return not before.has(shader) \
		and not all_shaders.has(shader))
	host.free()
	await process_frame
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)

	for asset in art._meshes:
		var mesh: Mesh = art._meshes[asset]
		for i in mesh.get_surface_count():
			if mesh.surface_get_material(i) is BaseMaterial3D: drawn[_key(mesh.surface_get_material(i))] = asset
	# What the parcel's scripts preload, and every model the art folders hold (some loaded by name at run time).
	var seen := {}
	for scene in [packed, load(HOST)]: _loaded(scene, drawn, scene.resource_path, seen)
	var files := []
	for folder in ART_FOLDERS: _files(folder, files)
	for file in files: _loaded(load(file), drawn, file, seen)
	var missing := drawn.keys().filter(func(key: String) -> bool: return not warmed.has(key))
	_check(files.size() > 100 and missing.is_empty(),
		"every StandardMaterial3D set-up the parcel draws or loads is warmed (%d in %d files; missing %s)" % [drawn.size(),
			files.size(), str(missing.map(func(key: String): return drawn[key]))])
	var unused := warmed.keys().filter(func(key: String) -> bool: return not drawn.has(key))
	_check(unused.is_empty(), "and every warm-up material is one of them (unused %s)" % str(unused.map(func(key): return warmed[key])))
	# C-389: the farm's StandardMaterial3D of each set-up draws with the very shader its warm-up material made (the engine
	# keeps one a set-up while a material with it exists), so none is made or compiled anew as the layout builds with it.
	inspected.clear()
	var kinds: Array = warmup.KINDS.keys()
	var farm_materials: Array = kinds.map(func(kind: String): return _materials.get(_key(warmup.material(kind))))
	for material in farm_materials:
		if material != null: material.inspect_native_shader_code()
	await process_frame
	var unshared: Array = range(kinds.size()).filter(func(i: int) -> bool:
		return not (farm_materials[i] is StandardMaterial3D and inspected.size() == kinds.size()
			and material_shaders.size() == kinds.size() and inspected[i].is_valid() and inspected[i] == material_shaders[i])) \
		.map(func(i: int) -> String: return kinds[i])
	_check(unshared.is_empty(), "the farm's StandardMaterial3D of each set-up shares its warm-up material's shader (not %s)"
		% str(unshared))
	inspector.free()
	_check(unwarmed.is_empty(), "every .gdshader the own parcel has loaded once up is warmed (missing %s)" % str(unwarmed))
	# SEN-C-856: and the figures' (the matte finish's and an outfit's particles' draw passes): the parcel and its rooms draw
	# the player and others with them, loaded with the avatar's scripts before the parcel (or with a pack's emitters).
	var figures: Array[String] = load("res://modules/avatar/avatar_fx_warmup.gd").figure_shaders()
	var shaders_unused: Array = all_shaders.filter(func(shader: String) -> bool:
		return not parcel_shaders.has(shader) and not figures.has(shader) and not _shader_users.has(shader))
	_check(not parcel_shaders.is_empty() and shaders_unused.is_empty(),
		"and every warm-up shader is one the parcel loads, its art's materials draw with or a figure's (%d; unused %s)"
			% [parcel_shaders.size(), str(shaders_unused)])
	# SEN-C-856: every .gdshader the parcel's scripts and scenes preload or its art folders' models and materials draw
	# with (loaded by name as a building or yard opens: SEN-C-833's processing buildings and outpost, post_paint; the
	# animal yards', SEN-C-839) is warmed too; the fishing splash's are the pier's own warm-up's (C-376, PIER_OWN).
	var drawn_shaders: Array = _shader_users.keys().filter(func(shader: String) -> bool:
		return not PIER_OWN.any(func(dir: String) -> bool: return shader.begins_with(dir)))
	var drawn_unwarmed: Array = drawn_shaders.filter(func(shader: String) -> bool: return not all_shaders.has(shader))
	var in_yards := drawn_shaders.filter(func(shader: String) -> bool:
		return YARDS.any(func(yard: String) -> bool: return _shader_users[shader].begins_with(yard)))
	_check(in_yards.size() >= 3 and drawn_shaders.has(POST_PAINT) and drawn_unwarmed.is_empty(),
		"every .gdshader the parcel preloads or its art draws with is warmed (%d, %d of the yards; missing %s)"
			% [drawn_shaders.size(), in_yards.size(), str(drawn_unwarmed.map(func(shader: String) -> String:
				return "%s (%s)" % [shader, _shader_users[shader]]))])
	var figures_missing: Array = figures.filter(func(shader: String) -> bool: return not warmup.FIGURES.has(shader))
	_check(figures.size() == 15 and figures_missing.is_empty() and warmup.FIGURES.size() == figures.size(),
		"every figure shader (matte finish, particles' draw passes) is warmed (%d; missing %s)" % [figures.size(),
			str(figures_missing)])

	_check(warmup.made_before(), "the start that made them all says so")
	# C-401: after an update that changed a shader's code, or code it includes, the list the same, the file names what the
	# older build made: the first start after it waits for the pool again (the new code's compiles are not in the shader
	# cache), and once it made them all says so for the new code.
	var code: Dictionary = warmup.shader_code()
	var include := "res://modules/render/gles_colour.gdshaderinc"
	_check(warmup.SHADERS.all(func(path: String) -> bool: return code.has(path)) and code.has(include)
			and code.keys().all(func(path: String) -> bool: return not code[path].is_empty()),
		"the key reads every warm-up shader's code and what it includes (%d files)" % code.size())
	var older := ConfigFile.new()
	for changed in [warmup.SHADERS[3], include]:
		var before_update: Dictionary = code.duplicate()
		before_update[changed] = before_update[changed].replace("\n", "\n\n")
		older.set_value("warmup", "made", warmup.made_key(before_update))
		older.save(warmup.made_file)
		_check(not warmup.made_before(), "a start before an update of %s did not make these" % changed.get_file())
	warmup._made.clear()
	warmup._rids.clear()
	warmup._read = 0
	warmup._yards_read = 0
	warmup._piped = false
	warmup._taken.clear()
	warmup._sealed.clear()
	warmup._seal = 0
	busy.clear()
	for i in OS.get_processor_count(): busy.append(WorkerThreadPool.add_task(hold.wait, true))
	warmup.start()
	for i in 10: await process_frame
	_check(warmup._gated and warmup._made.size() == 1,
		"the first start after the update, the pool busy, makes only the first (%d)" % warmup._made.size())
	for task in busy: hold.post()
	for task in busy: WorkerThreadPool.wait_for_task_completion(task)
	var updated_frames := 0
	# SEN-C-856: no parcel opening this time: the frames the yards' world stood, what was in it, whether it was seen and
	# the MSAA the renderer aimed at meanwhile.
	var yard_frames := 0
	var yard_models := []
	var yard_seen := false
	var yard_aimed := true
	var aimed_again := []
	# SEN-C-879: the most yards asked for in one frame, and in how many frames they were.
	var yards_at_once := 0
	var yard_asks := 0
	# SEN-C-879: frames a figure's shader was compiling (figures_compiling()) before all were made, and after.
	var figures_compiling := 0
	var figures_after := 0
	while (warmup.pending() or warmup.sealing()) and updated_frames < 3000:
		await process_frame
		updated_frames += 1
		if warmup.figures_compiling():
			if warmup._made.size() < warmup.parcel_count() or not warmup._piped: figures_after = -1000
			elif warmup.pending(): figures_compiling += 1
			elif Time.get_ticks_msec() - warmup._taken.back() >= warmup.seal_after_ms: figures_after += 1
		var asked_now: int = warmup._yards.size() - yard_asks
		if warmup._yards_read == 1 and asked_now > 0:
			yards_at_once = maxi(yards_at_once, asked_now)
			yard_asks = warmup._yards.size()
		if warmup._msaa_was != null: aimed_again.append(ProjectSettings.get_setting(warmup.MSAA_SETTING))
		if is_instance_valid(warmup._yard_view):
			yard_frames += 1
			var yard_view: SubViewport = warmup._yard_view
			if warmup._msaa_was == null: yard_aimed = false
			var camera := yard_view.get_camera_3d()
			for model: Node in yard_view.get_children():
				if not model is Camera3D and not yard_models.has(model.scene_file_path): yard_models.append(model.scene_file_path)
			for shape: Node in yard_view.find_children("*", "VisualInstance3D", true, false):
				if camera == null or (shape as VisualInstance3D).layers & camera.cull_mask: yard_seen = true
	_check(warmup.done() and warmup._seal == warmup.count() and warmup.made_before(),
		"and once it made and sealed them all says so for the new code")
	# SEN-C-856: the yards' models (the art's livestock buildings, their animals and drops), read ahead, put in a world of
	# their own for one frame while the renderer aims at the parcel's MSAA, unseen there, then gone.
	var yard_art = JSON.parse_string(FileAccess.get_file_as_string(warmup.YARD_ART))
	var expected := []
	for type: String in yard_art.buildings:
		if yard_art.buildings[type].has("scene"): expected.append(yard_art.buildings[type].scene)
	for kind: String in yard_art.animals: expected.append(yard_art.animals[kind].model)
	for item: String in yard_art.drops: expected.append(yard_art.drops[item].model)
	var yards: Array[String] = warmup.yard_scenes()
	_check(expected.size() == 10 and yards.size() == expected.size() and expected.all(func(path: String) -> bool:
			return yards.has(path)), "the yards' models are every livestock building's, animal's and drop's (%d)" % yards.size())
	_check(aimed_again.size() == 2 and aimed_again.all(func(msaa: int) -> bool: return msaa == mini(root_msaa, warmup.PARCEL_MSAA)),
		"no parcel opening, the renderer aimed at the parcel's MSAA for two frames: the first looks', then the yards' (%s)"
			% str(aimed_again))
	_check(expected.has("res://assets/dynamic_farm/chicken_yard/chicken_yard.tscn") and yard_frames == 1 and yard_aimed
			and yard_models.size() == yards.size() and yards.all(func(path: String) -> bool: return yard_models.has(path)),
		"each yard put in a world of its own for one frame, the renderer aimed at the parcel's MSAA (%d frames, %d models)" % [
			yard_frames, yard_models.size()])
	_check(not yard_seen and not is_instance_valid(warmup._yard_view) and warmup._yards_read == 2,
		"unseen there (a layer its camera does not see), then gone")
	_check(figures_compiling > 0 and figures_after == 0 and not warmup.figures_compiling(),
		"SEN-C-879: a figure's shader compiling while they are made (%d frames), not before nor after" % figures_compiling)
	_check(yards_at_once == 1 and yard_asks == yards.size(),
		"SEN-C-879: the yards asked for one at a time (%d, at most %d in a frame)" % [yard_asks, yards_at_once])
	# A host opening meanwhile: yards being read are dropped, not waited for; let go of once read, before it says so.
	warmup._made.clear()
	warmup._rids.clear()
	warmup._read = 0
	warmup._yards_read = 0
	warmup._piped = false
	warmup._taken.clear()
	warmup._sealed.clear()
	warmup._seal = 0
	DirAccess.remove_absolute(warmup.made_file)
	warmup.start()
	var dropped_frames := 0
	while warmup._yards_read != 1 and warmup.pending() and dropped_frames < 3000:
		await process_frame
		dropped_frames += 1
	var reading: bool = warmup._yards_read == 1
	warmup.opening = true
	dropped_frames = 0
	var placed := false
	while warmup.parcel_pending() and dropped_frames < 600:
		await process_frame
		dropped_frames += 1
		if is_instance_valid(warmup._yard_view): placed = true
	var parcel_made: int = warmup._made.size()
	for i in 20: await process_frame
	var figures_held: bool = warmup._made.size() == parcel_made and warmup.pending()
	warmup.opening = false
	_check(reading and not warmup.parcel_pending() and not placed and warmup._yards.is_empty()
			and parcel_made == warmup.parcel_count() and figures_held,
		"a host opening while the yards are read: not waited for, not put in a world, the figures' held")
	while warmup.pending() and dropped_frames < 3000:
		await process_frame
		dropped_frames += 1
	_check(warmup._made.size() == warmup.count() and not warmup.pending(), "then, the parcel up, the figures' made")
	while warmup.sealing() and dropped_frames < 3000:
		await process_frame
		dropped_frames += 1
	_check(warmup._dropping.is_empty() and warmup.made_before(), "let go of once read, then it says it made them all")

	# SEN-C-856 (V-3123): the dressing room open (Warmup.dressing): the parcel's made, nothing after them (the yards read
	# or put in a world, the renderer aimed at the parcel's MSAA, the first looks' pipelines, the figures') until it closes;
	# opened in the frame the renderer was aimed, aimed back at once. Then it goes on where it stopped.
	warmup._made.clear()
	warmup._rids.clear()
	warmup._read = 0
	warmup._yards_read = 0
	warmup._piped = false
	warmup._taken.clear()
	warmup._sealed.clear()
	warmup._seal = 0
	DirAccess.remove_absolute(warmup.made_file)
	warmup.dressing = true
	warmup.start()
	var room_frames := 0
	var room_built := false
	while warmup._made.size() < warmup.parcel_count() and room_frames < 3000:
		await process_frame
		room_frames += 1
	for i in 60:
		await process_frame
		if warmup._yards_read != 0 or warmup._msaa_was != null or is_instance_valid(warmup._yard_view) or warmup._piped:
			room_built = true
	_check(warmup._made.size() == warmup.parcel_count() and warmup.parcel_pending() and not room_built
			and ProjectSettings.get_setting(warmup.MSAA_SETTING) == msaa_setting,
		"the dressing room open: the parcel's made, then nothing read, aimed or built (%d made)" % warmup._made.size())
	warmup.dressing = false
	room_frames = 0
	while warmup._msaa_was == null and warmup.pending() and room_frames < 3000:
		await process_frame
		room_frames += 1
	var aimed_then: bool = warmup._msaa_was != null and not is_instance_valid(warmup._yard_view)
	warmup.dressing = true
	await process_frame
	var aimed_back: bool = warmup._msaa_was == null and ProjectSettings.get_setting(warmup.MSAA_SETTING) == msaa_setting
	var held_yards := false
	for i in 30:
		await process_frame
		if warmup._msaa_was != null or is_instance_valid(warmup._yard_view) or warmup._piped: held_yards = true
	_check(aimed_then and aimed_back and not held_yards and warmup.pending(),
		"opened as the renderer was aimed at the parcel's MSAA: aimed back the next frame, and held")
	warmup.dressing = false
	room_frames = 0
	var room_yard_frames := 0
	while (warmup.pending() or warmup.sealing()) and room_frames < 3000:
		await process_frame
		room_frames += 1
		if is_instance_valid(warmup._yard_view): room_yard_frames += 1
	_check(warmup.done() and room_yard_frames == 1 and warmup.made_before()
			and ProjectSettings.get_setting(warmup.MSAA_SETTING) == msaa_setting,
		"closed: the yards put in their world, the figures' made, all sealed")

	# SEN-C-879: the map's profile open (Warmup.paused) while a yard is read: that one goes on (reading() while it does),
	# the next is not asked for, nothing aimed, put in a world or made after it; nor while the profile's script loads on a
	# loader thread (Warmup.held). Then it goes on where it stopped.
	warmup._made.clear()
	warmup._rids.clear()
	warmup._read = 0
	warmup._yards_read = 0
	warmup._piped = false
	warmup._taken.clear()
	warmup._sealed.clear()
	warmup._seal = 0
	DirAccess.remove_absolute(warmup.made_file)
	warmup.start()
	var paused_frames := 0
	while warmup._yards.is_empty() and warmup.pending() and paused_frames < 3000:
		await process_frame
		paused_frames += 1
	var asked: int = warmup._yards.size()
	warmup.paused = true
	var paused_built := false
	var paused_since := Time.get_ticks_msec()
	paused_frames = 0
	while (warmup.reading() or paused_frames < 60) and Time.get_ticks_msec() - paused_since < 20000:
		await process_frame
		paused_frames += 1
		if warmup._msaa_was != null or is_instance_valid(warmup._yard_view) or warmup._piped: paused_built = true
	_check(asked == 1 and warmup._yards.size() == asked and not warmup.reading() and not paused_built
			and warmup._yards_read == 1 and warmup.parcel_pending(),
		"the profile open: the yard being read goes on, no next one, nothing aimed or built (%d asked)" % warmup._yards.size())
	warmup.paused = false
	warmup.held = true
	for i in 30: await process_frame
	_check(warmup._yards.size() == asked and not warmup._piped, "nor while the profile's script loads")
	warmup.held = false
	paused_frames = 0
	var paused_yard_frames := 0
	while (warmup.pending() or warmup.sealing()) and paused_frames < 3000:
		await process_frame
		paused_frames += 1
		if is_instance_valid(warmup._yard_view): paused_yard_frames += 1
	_check(warmup.done() and paused_yard_frames == 1 and warmup._yards_read == 2 and warmup.made_before(),
		"then it goes on: the yards read and put in their world, the figures' made, all sealed")

	# C-377: a later start (that one made them all: their compiles come from the shader cache) does not wait for the pool,
	# one a frame with every thread held, nor reads the botanicals' model ahead.
	warmup._made.clear()
	warmup._rids.clear()
	warmup._read = 0
	warmup._yards_read = 0
	warmup._piped = false
	warmup._taken.clear()
	warmup._sealed.clear()
	warmup._seal = 0
	busy.clear()
	for i in OS.get_processor_count(): busy.append(WorkerThreadPool.add_task(hold.wait, true))
	warmup.start()
	for i in 10: await process_frame
	_check(warmup._made.size() >= 9 and warmup._gate < 0, "a later start, the pool busy, makes one a frame (%d)" % warmup._made.size())
	for task in busy: hold.post()
	for task in busy: WorkerThreadPool.wait_for_task_completion(task)
	var frames := 0
	var read_later := false
	while warmup.pending() and frames < 600:
		await process_frame
		frames += 1
		if warmup._read == 1 or warmup._yards_read == 1 or is_instance_valid(warmup._yard_view): read_later = true
	_check(warmup.done() and ProjectSettings.get_setting(warmup.MSAA_SETTING) == msaa_setting, "and is done")
	_check(not read_later and warmup._read == 2 and warmup._yards_read == 2,
		"without reading the botanicals' or the yards' models ahead (the farm's load reads them)")
	_check(not warmup.sealing() and warmup._seal == 0 and warmup._taken.is_empty(),
		"nor seals them (their compiles came from the shader cache)")
	DirAccess.remove_absolute(warmup.made_file)

	# Started again, nothing more.
	warmup.start()
	await process_frame
	_check(warmup._made.size() == warmup.count() and not warmup.pending(), "started again, nothing more is made")
	print("SHADER_WARMUP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

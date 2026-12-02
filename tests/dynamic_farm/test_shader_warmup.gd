extends SceneTree
## C-352: FarmWarmup makes, ahead of the parcel, a material for every StandardMaterial3D set-up a built parcel draws
## (previews, and the player's own parcel opened through the host), the parcel's scripts load (their preloads, walked
## through scripts and scenes) or the art folders' models carry (the engine's material key: its modes, flags and
## features), so none of their shaders is first made by the layout's worker thread (V-1271: the own parcel's garden and
## buildings). It makes them one a frame and keeps them; a repeated start does nothing; the host opening the parcel
## starts it and waits for it before building the parcel.
## Loaded at run time: the scene's scripts use autoloads a preload here would compile before.
const HOST := "res://scenes/dynamic_farm/dynamic_farm_host.tscn"
const ART_FOLDERS := ["res://assets/farm/art", "res://assets/dynamic_farm"]
var checks := 0
var failures := 0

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
	if resource is Material:
		if resource is BaseMaterial3D: into[_key(resource)] = where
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

## The models and materials in `dir` and below (loaded at run time by name: buildings, regrowth, the cottage's kitchen).
static func _files(dir: String, into: Array) -> void:
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["glb", "tscn", "tres", "res"]: into.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir): _files(dir.path_join(sub), into)

func _run() -> void:
	var warmup: GDScript = load("res://modules/dynamic_farm/farm_warmup.gd")
	var art: GDScript = load("res://modules/farm/farm_art.gd")
	var packed: PackedScene = load("res://scenes/dynamic_farm/dynamic_farm.tscn")
	var warmed := {}
	for kind in warmup.KINDS: warmed[_key(warmup.material(kind))] = kind
	_check(warmed.size() == warmup.KINDS.size(), "each warm-up material has a set-up of its own")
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
		scene.free()
		await process_frame

	# The player's own parcel (its garden, V-1271), opened through the host as the map opens it: the host starts the
	# warm-up, makes one a frame from the next frame on and builds the parcel only once all are made.
	_check(not warmup.pending() and warmup._made.is_empty(), "nothing made before it is started")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(parcels[0]))
	var dir := "user://test_shader_warmup_%d" % Time.get_ticks_usec()
	var host: Node = (load(HOST) as PackedScene).instantiate()
	host.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true,
		"farm_store": load("res://modules/dynamic_farm/parcel_farm_local_store.gd").new(raw.block_id, dir)})
	root.add_child(host)
	var made := [warmup._made.size()]
	var built_early := false
	while warmup.pending() and made.size() < 40:
		await process_frame
		made.append(warmup._made.size())
		if warmup.pending() and is_instance_valid(host._view): built_early = true
	_check(made == range(warmup.KINDS.size() + 1), "made one a frame from the next frame on (%s)" % str(made))
	_check(warmup.done() and not warmup.pending(), "then done")
	_check(not built_early, "the host builds the parcel only once all are made")
	var deadline := Time.get_ticks_msec() + 30000
	while (host._state != "ready" or host._view_loading()) and Time.get_ticks_msec() < deadline: await process_frame
	_check(host._state == "ready" and is_instance_valid(host._view) and host._view.has_node("ParcelFarming"),
		"the own parcel comes up with its farming")
	_drawn(host._view, drawn)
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

	# Started again, nothing more.
	warmup.start()
	await process_frame
	_check(warmup._made.size() == warmup.KINDS.size() and not warmup.pending(), "started again, nothing more is made")
	print("SHADER_WARMUP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

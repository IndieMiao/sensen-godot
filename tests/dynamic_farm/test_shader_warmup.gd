extends SceneTree
## C-352: FarmWarmup makes, ahead of the parcel, a material for every StandardMaterial3D set-up a built parcel draws or
## its art's models carry (the engine's material key: its modes, flags and features), so none of their shaders is first
## made by the layout's worker thread. It makes them one a frame and keeps them; a repeated start does nothing; the host
## waits for it before laying the parcel out.
## Loaded at run time: the scene's scripts use autoloads a preload here would compile before.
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
		if not property.usage & PROPERTY_USAGE_STORAGE or property.name in ["render_priority", "resource_local_to_scene"]: continue
		var value = material.get(property.name)
		if value is bool or value is int: parts.append("%s=%s" % [property.name, value])
	return " ".join(parts)

## Every BaseMaterial3D under `node` (overrides and mesh surfaces, with their next passes), as {key: a node using it}.
static func _drawn(node: Node, into: Dictionary) -> void:
	for geometry: GeometryInstance3D in node.find_children("*", "GeometryInstance3D", true, false):
		var materials: Array = [geometry.material_override, geometry.material_overlay]
		var mesh: Mesh = geometry.multimesh.mesh if geometry is MultiMeshInstance3D and geometry.multimesh != null \
			else geometry.mesh if geometry is MeshInstance3D else null
		if mesh != null:
			for i in mesh.get_surface_count(): materials.append(mesh.surface_get_material(i))
		if geometry is MeshInstance3D:
			for i in geometry.get_surface_override_material_count(): materials.append(geometry.get_surface_override_material(i))
		for material in materials:
			while material != null:
				if material is BaseMaterial3D: into[_key(material)] = str(geometry.get_path())
				material = material.next_pass

func _run() -> void:
	var warmup: GDScript = load("res://modules/dynamic_farm/farm_warmup.gd")
	var art: GDScript = load("res://modules/farm/farm_art.gd")
	var packed: PackedScene = load("res://scenes/dynamic_farm/dynamic_farm.tscn")
	var warmed := {}
	for kind in warmup.KINDS: warmed[_key(warmup.material(kind))] = kind
	_check(warmed.size() == warmup.KINDS.size(), "each warm-up material has a set-up of its own")
	var drawn := {}
	for path in OS.get_cmdline_user_args():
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
	for asset in art._meshes:
		var mesh: Mesh = art._meshes[asset]
		for i in mesh.get_surface_count():
			if mesh.surface_get_material(i) is BaseMaterial3D: drawn[_key(mesh.surface_get_material(i))] = asset
	var missing := drawn.keys().filter(func(key: String) -> bool: return not warmed.has(key))
	_check(not drawn.is_empty() and missing.is_empty(),
		"every StandardMaterial3D set-up the parcels draw is warmed (%d; missing %s)" % [drawn.size(),
			str(missing.map(func(key: String): return drawn[key]))])
	var unused := warmed.keys().filter(func(key: String) -> bool: return not drawn.has(key))
	_check(unused.is_empty(), "and every warm-up material is one of them (unused %s)" % str(unused.map(func(key): return warmed[key])))

	# One a frame from the next frame on, kept; started again, nothing more.
	_check(not warmup.pending() and warmup._made.is_empty(), "nothing made before it is started")
	warmup.start()
	warmup.start()
	var made := [warmup._made.size()]
	while warmup.pending() and made.size() < 20:
		await process_frame
		made.append(warmup._made.size())
	_check(made == range(warmup.KINDS.size() + 1), "made one a frame from the next frame on (%s)" % str(made))
	_check(warmup.done() and not warmup.pending(), "then done")
	warmup.start()
	await process_frame
	_check(warmup._made.size() == warmup.KINDS.size() and not warmup.pending(), "started again, nothing more is made")
	print("SHADER_WARMUP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

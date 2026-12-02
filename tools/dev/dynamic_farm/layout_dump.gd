extends SceneTree
## C-300: the parcel the host opens (with the layout started ahead where the build has farm_layout_job.gd, as the map
## does), written as text to compare two builds: its summary, its walk (reserved cells and collision proxies per cell, as
## hashes; the arrival point) and every node under its ground, scenery and core obstacles (path, transform, mesh bounds,
## visibility, multimesh instance count). Auto-generated node names (@Class@N) differ between builds: normalise them
## (sed -E 's/@([A-Za-z0-9]+)@[0-9]+/@\1@N/g') and leave out the summary's ready_ms before diffing.
##   godot --headless --path . --script res://tools/dev/dynamic_farm/layout_dump.gd -- <farm.json> <out.txt>
const LAYOUT_JOB := "res://modules/dynamic_farm/farm_layout_job.gd"
func _initialize() -> void: _run.call_deferred()
func _round(v) -> String: return str(v).replace("-0,", "0,")
func _nodes(node: Node, out: PackedStringArray) -> void:
	for child in node.get_children():
		var line := str(child.get_path()).trim_prefix(str(child.get_tree().root.get_path())) + " " + child.get_class()
		if child is Node3D: line += " " + _round(child.transform) + " v" + str(child.visible)
		if child is MeshInstance3D and child.mesh != null: line += " " + _round(child.mesh.get_aabb()) + " s" + str(child.mesh.get_surface_count())
		if child is MultiMeshInstance3D and child.multimesh != null:
			var mm: MultiMesh = child.multimesh
			line += " n" + str(mm.instance_count)
			for i in mm.instance_count: line += " " + _round(mm.get_instance_transform(i))
		if child is CollisionShape3D and child.shape != null: line += " shape" + str(child.shape.get_class())
		out.append(line)
		_nodes(child, out)
func _run() -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var job: GDScript = load(LAYOUT_JOB) if ResourceLoader.exists(LAYOUT_JOB) else null
	if job != null: job.start(raw)
	var router := root.get_node("AppRouter")
	router.open_instance("res://scenes/dynamic_farm/dynamic_farm_host.tscn", {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "preview_only": true, "english_ui": true, "return_context": {}})
	var host: Node
	while host == null:
		await process_frame
		host = router.top_instance()
	var view: Node
	while true:
		await process_frame
		view = host.get("_view")
		if view != null and view._ready_sent and view._hidden.is_empty(): break
	var out := PackedStringArray()
	out.append("ahead " + str(view.get("ahead")))
	out.append("summary " + JSON.stringify(view._summary, "", true))
	var w = view._walk
	var cells: Array = w.reserved.keys(); cells.sort()
	out.append("reserved " + str(cells.size()) + " " + str(cells).sha256_text())
	var props := []
	for cell in w._proxies_by_cell: props.append([cell, w._proxies_by_cell[cell].size()])
	props.sort()
	out.append("proxies " + str(props.size()) + " " + str(props).sha256_text())
	out.append("position " + _round(w.position))
	var nodes := PackedStringArray()
	for part in [view._ground, view._props, view.get_node_or_null("CoreObstacles")]:
		if part != null: _nodes(part, nodes)
	for child in view.get_children():
		if child.name.begins_with("Meadow") or child.name.contains("Meadow"): _nodes(child, nodes)
	out.append("nodes " + str(nodes.size()) + " " + "\n".join(nodes).sha256_text())
	var f := FileAccess.open(OS.get_cmdline_user_args()[1], FileAccess.WRITE)
	f.store_string("\n".join(out) + "\n" + "\n".join(nodes) + "\n")
	f.close()
	print("SAME_DONE ", out[0], " ", out[out.size()-1])
	quit()

extends SceneTree
## C-498 (SEN-C-485#478): the pizza customer's stage drawn once, unseen, as the shift page opens (pizza_customer.gd
## warm_up, WARM_LOOK), so an install's first customer builds no pipeline as they walk in. Checked:
##   look   WARM_LOOK names parts every one in the customers' pool (released, not NPC-only), and between them they wear
##          every (attachment, shader, surface layout) the pool puts on a figure: a part added with a new one fails here;
##   warm   the stand-in: hidden, its stage drawn by itself (UPDATE_ALWAYS) at the customer's size, MSAA and transparency,
##          dressed in WARM_LOOK and walking in as a customer does; once drawn it goes, the process counts as warmed and
##          keeps the figure's shaders (their pipelines outlive it); asked again, nothing;
##   left   a page gone before the stand-in was drawn: not warmed, the next page draws it;
##   page   the shift page starts it as it opens, and it is gone once drawn;
##   parts  C-500: a customer is dressed part by part (AvatarAssemblerDirect), each part its own mesh, never merged (the
##          merge read every part back from the GPU as the next customer came in); the stand-in the same, so it draws
##          the layouts a customer draws.
##   godot --headless --path . --script res://tests/dynamic_farm/test_pizza_customer_warm.gd
## Loaded once the autoloads are up (its look reads the Avatar service).
var Customer: GDScript
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const DIRECT := "res://modules/avatar/assembly/assembler_direct.gd"
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _frames(n := 3) -> void:
	for i in n: await process_frame

func _run() -> void:
	Customer = load("res://scenes/dynamic_farm/pizza_customer.gd")
	var avatar := root.get_node_or_null("/root/Avatar")
	_check(avatar != null, "the Avatar service is there")
	if avatar != null:
		_look(avatar)
		await _warm(avatar)
		await _left()
		await _page()
		await _parts()
	print("PIZZA_CUSTOMER_WARM checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## What a part puts on a figure: "<mesh|socket> <shader> <layout>" per surface.
func _wears(def) -> Array:
	var out := []
	if def.mesh != null:
		for s in def.mesh.get_surface_count(): out.append(_surface("mesh", def.mesh, s, def.mesh.surface_get_material(s)))
	if def.scene != null:
		var inst: Node = def.scene.instantiate()
		for n in inst.find_children("*", "GeometryInstance3D", true, false):
			if n is MeshInstance3D and n.mesh != null:
				for s in n.mesh.get_surface_count(): out.append(_surface("socket", n.mesh, s, n.get_active_material(s)))
			else: out.append("socket " + n.get_class())
		inst.free()
	return out

func _surface(attach: String, mesh: Mesh, s: int, mat: Material) -> String:
	var shader := (mat as ShaderMaterial).shader.resource_path if mat is ShaderMaterial and mat.shader != null else (mat.get_class() if mat != null else "none")
	# The whole format: its arrays, and the flags (custom formats, compression, version) the vertex layout also follows.
	var layout := (mesh as ArrayMesh).surface_get_format(s) if mesh is ArrayMesh else -1
	return "%s %s %x" % [attach, shader, layout]

func _look(avatar: Node) -> void:
	var pool := {}
	for slot_def in avatar.slot_table.slots:
		for meta in avatar.catalog.parts_for_slot(slot_def.slot_name): pool[meta.id] = meta
	var worn := {}
	var known := true
	for slot in Customer.WARM_LOOK:
		var meta = pool.get(Customer.WARM_LOOK[slot])
		if meta == null or meta.slot != slot:
			known = false
			continue
		for w in _wears(load(meta.res_path)): worn[w] = true
	_check(known, "WARM_LOOK's parts are in the customers' pool, each in its slot")
	var missing := {}
	for id in pool:
		for w in _wears(load(pool[id].res_path)):
			if not worn.has(w): missing[w] = id
	_check(missing.is_empty(), "WARM_LOOK wears every attachment, shader and surface layout of the pool's parts (missing: %s)" % str(missing))
	_check(worn.size() >= 4, "the look wears more than one kind (skinned / bone-held, with and without vertex colours): %s" % str(worn.keys()))

func _warm(avatar: Node) -> void:
	Customer.warmed = false
	Customer._kept.clear()
	var parent := Control.new()
	root.add_child(parent)
	var stand_in: Control = Customer.warm_up(parent)
	_check(stand_in != null and stand_in.get_parent() == parent and stand_in.name == "CustomerWarmUp", "warm_up puts a stand-in under the page")
	_check(stand_in != null and not stand_in.visible and stand_in.viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
		"the stand-in is never shown; its stage draws by itself")
	var shown: Control = Customer.new()
	_check(stand_in != null and stand_in.viewport.size == shown.viewport.size and stand_in.viewport.msaa_3d == shown.viewport.msaa_3d
		and stand_in.viewport.transparent_bg == shown.viewport.transparent_bg and stand_in.viewport.own_world_3d,
		"its stage is a customer's: the same size, MSAA, transparency and a world of its own")
	shown.free()
	var dressed := false
	var posed := false
	var stand_assembler := ""
	var until: int = Time.get_ticks_msec() + Customer.WARM_TIMEOUT_MS + 2000
	while is_instance_valid(stand_in) and Time.get_ticks_msec() < until:
		var rig: Node3D = stand_in.rig
		if rig != null and rig.visible and not rig.is_busy():
			stand_assembler = rig.assembler.get_script().resource_path
			var cfg = rig.current_config()
			dressed = Customer.WARM_LOOK.keys().all(func(s): return str(cfg.slots.get(s, "")) == Customer.WARM_LOOK[s])
			var crossing := stand_in.get_node("Crossing") as AnimationPlayer
			if crossing.current_animation == "enter" and crossing.is_playing(): posed = true
		await process_frame
	_check(dressed, "the stand-in wears WARM_LOOK")
	_check(posed, "it is drawn walking in, as a customer is (the walk-in clip playing)")
	_check(stand_assembler == DIRECT, "the stand-in is dressed part by part, as a customer is (%s)" % stand_assembler)
	_check(not is_instance_valid(stand_in) and Customer.warmed, "once drawn it goes and the process counts as warmed")
	_check(Customer._kept.size() == 1 and Customer._kept[0].resource_path == "res://modules/avatar/shaders/avatar_toon.gdshader",
		"the figure's shader is kept, so its pipelines outlive the stand-in")
	_check(Customer.warm_up(parent) == null and parent.get_child_count() == 0, "asked again in the process: nothing")
	parent.queue_free()
	await _frames(2)

func _left() -> void:
	Customer.warmed = false
	var parent := Control.new()
	root.add_child(parent)
	var stand_in: Control = Customer.warm_up(parent)
	await _frames(1)
	parent.queue_free()
	await _frames(3)
	_check(not is_instance_valid(stand_in) and not Customer.warmed, "a page gone before the stand-in was drawn: not warmed")
	var again := Control.new()
	root.add_child(again)
	_check(Customer.warm_up(again) != null, "the next page draws it")
	while again.get_node_or_null("CustomerWarmUp") != null: await process_frame
	_check(Customer.warmed, "and then it is warmed")
	again.queue_free()
	await _frames(2)

func _page() -> void:
	Customer.warmed = false
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({})
	page.snapshot_dir = "user://test_pizza_customer_warm"
	root.add_child(page)
	_check(page.get_node_or_null("CustomerWarmUp") != null, "the shift page starts the stand-in as it opens")
	var until: int = Time.get_ticks_msec() + Customer.WARM_TIMEOUT_MS + 2000
	while page.get_node_or_null("CustomerWarmUp") != null and Time.get_ticks_msec() < until: await process_frame
	_check(page.get_node_or_null("CustomerWarmUp") == null and Customer.warmed, "it is gone from the page once drawn")
	_check(page.customer.rig == null, "the page's own customer is untouched")
	page.queue_free()
	await _frames(2)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_pizza_customer_warm"))

func _parts() -> void:
	Customer.warmed = true
	var c: Control = Customer.new()
	c.size = Vector2(180, 240)
	root.add_child(c)
	var looks := []
	for look in [2919301147, 77]:
		c.show_look(look)
		var until: int = Time.get_ticks_msec() + Customer.WARM_TIMEOUT_MS
		while (c.rig == null or c.rig.is_busy() or not c.rig.visible) and Time.get_ticks_msec() < until: await process_frame
		await _frames(2)
		var meshes: Array = c.rig.skeleton.get_children().filter(func(n): return n is MeshInstance3D)
		looks.append(c.rig.assembler.get_script().resource_path == DIRECT and meshes.size() >= 3
			and meshes.all(func(n): return String(n.name).begins_with("mesh_") and n.has_meta("part_id"))
			and c.rig.skeleton.get_node_or_null(^"merged_mesh") == null)
	_check(looks == [true, true], "every customer is dressed part by part, each part its own mesh, none merged (%s)" % str(looks))
	c.queue_free()
	await _frames(2)

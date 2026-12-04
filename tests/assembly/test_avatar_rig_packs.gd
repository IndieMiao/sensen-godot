extends GdUnitTestSuite
## SEN-C-427 (Q-686): a part from an on-demand pack that is not mounted yet. The slot wears its default part (an optional
## slot stays empty) and the rig shows at once; once the pack is mounted the part itself goes on, the rig never busy
## (so the room never hides the figure); a failed download keeps the stand-in and says so; asking again fetches again.

## Packs as the rig sees them: mounted or not, and a fetch that waits for answer() with the next result.
class FakeRepo extends ContentRepo:
	signal answered
	var mounted := {}
	## Part ids whose files the mounted pack lacks (the manifest's pack is not the one the index knows).
	var missing := {}
	var asked: Array[String] = []
	var results: Array = []

	func is_available(meta) -> bool:
		return meta.pack == "builtin" or (mounted.has(meta.pack) and not missing.has(meta.id))

	func fetch(pack: String) -> Dictionary:
		asked.append(pack)
		await answered
		var r: Dictionary = results.pop_front() if not results.is_empty() else {"ok": true}
		if r.ok: mounted[pack] = true
		return r

	func answer() -> void:
		answered.emit()

var rig: AvatarRig
var loader: PartLoader
var repo: FakeRepo

func _mini_slot_table() -> AvatarSlotTable:
	var t := AvatarSlotTable.new()
	for def in [[&"cloth", true, "fx_mesh_cloth"], [&"glass", false, ""], [&"mask", false, ""]]:
		var s := AvatarSlotDef.new()
		s.slot_name = def[0]
		s.attach_bone = "Bone_A"
		s.required = def[1]
		s.default_part = def[2]
		t.slots.append(s)
	return t

func before_test() -> void:
	loader = PartLoader.new()
	loader.catalog = PartCatalog.load_from_file("res://tests/fixtures/manifest_rig.json")
	assert_int(loader.catalog.add_pack("res://tests/fixtures/pack_manifest_rig.json")).is_equal(2)
	loader.cache = PartCache.new()
	repo = FakeRepo.new()
	loader.content_repo = repo
	add_child(loader)
	rig = AvatarRig.new()
	rig.slot_table = _mini_slot_table()
	rig.assembler = AvatarAssemblerDirect.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("Bone_A")
	rig.add_child(skel)
	add_child(rig)
	rig.setup(loader)

func after_test() -> void:
	rig.queue_free()
	loader.queue_free()

func _await_signal(sig: Signal, frames := 300) -> Array:
	var hits: Array = []
	var cb := func(a = null, b = null, c = null): hits.append([a, b, c])
	sig.connect(cb)
	for i in frames:
		if hits.size() > 0:
			break
		await get_tree().process_frame
	sig.disconnect(cb)
	return hits

func _until(done: Callable, frames := 300) -> void:
	for i in frames:
		if done.call(): return
		await get_tree().process_frame

func _pack_look() -> AvatarConfig:
	var cfg := AvatarConfig.new()
	cfg.slots[&"cloth"] = "fx_pack_cloth3"
	cfg.slots[&"glass"] = "fx_pack_glass"
	return cfg

func test_the_default_part_stands_in_until_the_pack_is_mounted() -> void:
	var busy: Array[bool] = []
	rig.apply_config(_pack_look())
	await _await_signal(rig.config_applied)
	assert_bool(rig.visible).is_true()
	assert_str(String(rig.current_config().slots[&"cloth"])).is_equal("fx_mesh_cloth")
	assert_str(String(rig.current_config().slots[&"glass"])).is_equal("")
	assert_object(rig.skeleton.get_node_or_null("socket_glass")).is_null()
	assert_str(rig.desired_part(&"cloth")).is_equal("fx_pack_cloth3")
	assert_dict(rig.waiting_parts()).is_equal({&"cloth": "fx_pack_cloth3", &"glass": "fx_pack_glass"})
	assert_array(repo.asked).is_equal(["fx_rig"])   # one pack, asked for once
	assert_bool(rig.is_busy()).is_false()
	rig.busy_changed.connect(func(b: bool): busy.append(b))
	repo.answer()
	assert_bool(rig.is_busy()).is_false()
	await _until(func(): return rig.current_config().slots[&"cloth"] == "fx_pack_cloth3" and rig.current_config().slots[&"glass"] == "fx_pack_glass")
	assert_str(String(rig.current_config().slots[&"cloth"])).is_equal("fx_pack_cloth3")
	assert_object(rig.skeleton.get_node_or_null("socket_glass")).is_not_null()
	assert_dict(rig.waiting_parts()).is_empty()
	assert_array(busy).is_empty()   # the figure stayed on show while the part went on
	assert_bool(rig.visible).is_true()

func test_a_failed_download_keeps_the_stand_in_and_a_retry_fetches_again() -> void:
	var failures: Array = []
	rig.part_download_failed.connect(func(slot, id, code): failures.append([slot, id, code]))
	repo.results = [{"ok": false, "code": "NETWORK", "error": "offline"}]
	rig.apply_config(_pack_look())
	await _await_signal(rig.config_applied)
	repo.answer()
	await _until(func(): return failures.size() == 2)
	assert_array(failures).contains_exactly_in_any_order([[&"cloth", "fx_pack_cloth3", "NETWORK"], [&"glass", "fx_pack_glass", "NETWORK"]])
	for i in 5: await get_tree().process_frame
	assert_str(String(rig.current_config().slots[&"cloth"])).is_equal("fx_mesh_cloth")
	assert_int(rig.waiting_parts().size()).is_equal(2)
	assert_bool(rig.is_busy()).is_false()
	rig.retry_downloads()
	rig.retry_downloads()   # still being fetched: not asked for twice
	assert_array(repo.asked).is_equal(["fx_rig", "fx_rig"])
	repo.answer()
	await _until(func(): return rig.current_config().slots[&"cloth"] == "fx_pack_cloth3")
	assert_str(String(rig.current_config().slots[&"cloth"])).is_equal("fx_pack_cloth3")
	assert_dict(rig.waiting_parts()).is_empty()

func test_a_part_changed_meanwhile_is_not_replaced_when_the_pack_arrives() -> void:
	rig.apply_config(_pack_look())
	await _await_signal(rig.config_applied)
	rig.equip(&"cloth", "fx_mesh_cloth2")
	await _until(func(): return rig.current_config().slots[&"cloth"] == "fx_mesh_cloth2")
	repo.answer()
	await _until(func(): return rig.current_config().slots[&"glass"] == "fx_pack_glass")
	assert_str(String(rig.current_config().slots[&"cloth"])).is_equal("fx_mesh_cloth2")
	assert_str(String(rig.current_config().slots[&"glass"])).is_equal("fx_pack_glass")

func test_the_same_look_again_while_the_part_goes_on_keeps_the_figure_shown() -> void:
	var busy: Array[bool] = []
	rig.apply_config(_pack_look())
	await _await_signal(rig.config_applied)
	rig.busy_changed.connect(func(b: bool): busy.append(b))
	repo.answer()
	rig.apply_config(_pack_look())   # another slot of theirs changed: their look comes again, this one unchanged
	assert_bool(rig.is_busy()).is_false()
	await _until(func(): return rig.current_config().slots[&"cloth"] == "fx_pack_cloth3")
	assert_str(String(rig.current_config().slots[&"glass"])).is_equal("fx_pack_glass")
	assert_array(busy).is_empty()

func test_a_part_the_mounted_pack_lacks_keeps_waiting_while_the_others_go_on() -> void:
	var failures: Array = []
	rig.part_download_failed.connect(func(slot, id, code): failures.append([slot, id, code]))
	repo.missing["fx_pack_glass"] = true
	var look := AvatarConfig.new()
	look.slots[&"cloth"] = "fx_mesh_cloth"
	look.slots[&"glass"] = "fx_pack_glass"   # its fetch is the one in flight
	rig.apply_config(look)
	await _await_signal(rig.config_applied)
	rig.equip(&"cloth", "fx_pack_cloth3")
	assert_array(repo.asked).is_equal(["fx_rig"])
	repo.answer()
	await _until(func(): return rig.current_config().slots[&"cloth"] == "fx_pack_cloth3")
	assert_str(String(rig.current_config().slots[&"cloth"])).is_equal("fx_pack_cloth3")
	assert_array(failures).is_equal([[&"glass", "fx_pack_glass", "MISSING"]])
	assert_dict(rig.waiting_parts()).is_equal({&"glass": "fx_pack_glass"})

func test_a_mounted_pack_part_goes_straight_on() -> void:
	repo.mounted["fx_rig"] = true
	rig.apply_config(_pack_look())
	await _await_signal(rig.config_applied)
	assert_str(String(rig.current_config().slots[&"cloth"])).is_equal("fx_pack_cloth3")
	assert_array(repo.asked).is_empty()
	assert_dict(rig.waiting_parts()).is_empty()

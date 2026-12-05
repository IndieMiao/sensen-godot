extends GdUnitTestSuite
## SEN-C-453: the player's own on-demand part whose pack failed to download is asked for again every retry_s while it
## waits (as OnlineCrowd does for another player's), so it goes on once the network is back without entering the scene
## again; the slot wears its default part meanwhile (Q-686). The QA outfit (SEN-C-430) is never saved.

## Packs as the service sees them: a fetch answers on the next frame, mounted while online, NETWORK while not.
class FakeRepo extends ContentRepo:
	var online := false
	var mounted := {}
	var asked: Array[String] = []

	func is_available(meta) -> bool:
		return meta.pack == "builtin" or mounted.has(meta.pack)

	func fetch(pack: String) -> Dictionary:
		asked.append(pack)
		await (Engine.get_main_loop() as SceneTree).process_frame
		if not online: return {"ok": false, "code": "NETWORK", "error": "offline"}
		mounted[pack] = true
		return {"ok": true}

var svc: Node
var repo: FakeRepo
var rig: AvatarRig
var _dir: String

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
	svc = load("res://modules/avatar/avatar_service.gd").new()
	add_child(svc)
	var catalog := PartCatalog.load_from_file("res://tests/fixtures/manifest_rig.json")
	assert_int(catalog.add_pack("res://tests/fixtures/pack_manifest_rig.json")).is_equal(2)
	svc.catalog = catalog
	svc.slot_table = _mini_slot_table()
	svc.retry_s = 3600.0   # the tests below ask again themselves, but the last one
	_dir = "user://test_own_part_retry_%d" % Time.get_ticks_usec()
	svc.store.base_dir = _dir
	svc.qa_outfit = {&"cloth": "fx_pack_cloth3"}
	repo = FakeRepo.new()
	svc.loader.catalog = catalog
	svc.loader.content_repo = repo
	rig = AvatarRig.new()
	rig.slot_table = svc.slot_table
	rig.assembler = AvatarAssemblerDirect.new()
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("Bone_A")
	rig.add_child(skel)
	add_child(rig)
	rig.setup(svc.loader)

func after_test() -> void:
	rig.queue_free()
	svc.queue_free()
	if not DirAccess.dir_exists_absolute(_dir): return
	for f in DirAccess.get_files_at(_dir): DirAccess.remove_absolute(_dir.path_join(f))
	DirAccess.remove_absolute(_dir)

func _until(done: Callable, frames := 300) -> void:
	for i in frames:
		if done.call(): return
		await get_tree().process_frame

func _cloth() -> String:
	return String(rig.current_config().slots.get(&"cloth", ""))

func _failed_once() -> void:
	svc.follow_saved_outfit(rig)
	await _until(func(): return repo.asked.size() == 1 and svc._retry_armed and _cloth() == "fx_mesh_cloth")

func test_a_failed_own_part_is_asked_for_again_until_it_goes_on() -> void:
	await _failed_once()
	assert_bool(svc._retry_armed).is_true()
	assert_array(svc.own_waiting_parts()).is_equal(["fx_pack_cloth3"])
	assert_str(_cloth()).is_equal("fx_mesh_cloth")   # the slot's default part stands in
	svc._retry_own()   # still offline: asked again, still waiting, the stand-in stays
	await _until(func(): return repo.asked.size() == 2 and not svc.loader.fetching("fx_rig"))
	assert_array(repo.asked).is_equal(["fx_rig", "fx_rig"])
	assert_bool(svc._retry_armed).is_true()
	assert_str(_cloth()).is_equal("fx_mesh_cloth")
	assert_dict(rig.waiting_parts()).is_equal({&"cloth": "fx_pack_cloth3"})
	repo.online = true   # the network is back: the next retry puts the part on, the player still here
	svc._retry_own()
	await _until(func(): return _cloth() == "fx_pack_cloth3")
	assert_str(_cloth()).is_equal("fx_pack_cloth3")
	assert_dict(rig.waiting_parts()).is_empty()
	assert_bool(rig.visible).is_true()
	svc._retry_own()   # nothing waits: no fetch, no more retries
	assert_array(repo.asked).is_equal(["fx_rig", "fx_rig", "fx_rig"])
	assert_bool(svc._retry_armed).is_false()
	assert_array(svc.own_waiting_parts()).is_empty()

func test_no_retry_for_a_pack_the_own_look_does_not_wait_for() -> void:
	await _failed_once()
	for case in [["fx_rig", "NEEDS_CONFIRMATION"], ["fx_rig", "DISABLED"], ["fx_other", "NETWORK"]]:
		svc._retry_armed = false
		svc._on_pack_failed(case[0], case[1])
		assert_bool(svc._retry_armed).override_failure_message(str(case)).is_false()
	svc.qa_outfit = {}   # the own look waits for nothing
	svc._on_pack_failed("fx_rig", "NETWORK")
	assert_bool(svc._retry_armed).is_false()

func test_the_retry_comes_by_itself() -> void:
	svc.retry_s = 0.05
	await _failed_once()
	repo.online = true
	await _until(func(): return _cloth() == "fx_pack_cloth3", 600)
	assert_str(_cloth()).is_equal("fx_pack_cloth3")
	await _until(func(): return not svc._retry_armed, 600)
	assert_bool(svc._retry_armed).is_false()
	assert_array(repo.asked).is_equal(["fx_rig", "fx_rig"])

## Done in the dressing room saves what is worn, but each QA outfit slot keeps what the save had there: the QA part, or
## the stand-in while its pack downloads, is never written (load_outfit wears it again over the save).
func test_the_qa_outfit_is_never_saved() -> void:
	var said: Array = []
	svc.outfit_saved.connect(func(c: AvatarConfig): said.append(c))
	var worn: AvatarConfig = svc.load_outfit()
	assert_str(String(worn.slots[&"cloth"])).is_equal("fx_pack_cloth3")
	worn.slots[&"glass"] = "fx_socket_glass"
	assert_int(svc.save_outfit(worn)).is_equal(OK)
	var saved: AvatarConfig = svc.store.load_outfit(svc.user_id)
	assert_str(String(saved.slots[&"cloth"])).is_equal("fx_mesh_cloth")   # nothing saved before: the default part
	assert_str(String(saved.slots[&"glass"])).is_equal("fx_socket_glass")
	assert_str(String(said[0].slots[&"cloth"])).is_equal("fx_pack_cloth3")   # the rigs following the save wear it
	svc.qa_outfit = {}
	var own: AvatarConfig = svc.load_outfit()
	own.slots[&"cloth"] = "fx_mesh_cloth2"
	assert_int(svc.save_outfit(own)).is_equal(OK)
	svc.qa_outfit = {&"cloth": "fx_pack_cloth3"}
	for cloth in ["fx_pack_cloth3", "fx_mesh_cloth"]:   # the QA part, then its stand-in
		var look: AvatarConfig = svc.load_outfit()
		look.slots[&"cloth"] = cloth
		assert_int(svc.save_outfit(look)).is_equal(OK)
		assert_str(String(svc.store.load_outfit(svc.user_id).slots[&"cloth"])).is_equal("fx_mesh_cloth2")
	assert_str(String(svc.load_outfit().slots[&"cloth"])).is_equal("fx_pack_cloth3")

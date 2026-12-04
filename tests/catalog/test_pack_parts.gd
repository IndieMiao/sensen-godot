extends GdUnitTestSuite
## On-demand pack parts (SEN-C-429): the batch converted from sensen-unity sits in assets/avatar/packs/<pack>/, each
## pack with its own part manifest. They are unreleased: part(id) finds them, no player pool does (outfit list,
## passers-by, a saved outfit, an online appearance) until the owner decides which open (C-417#4).

const MANIFEST := "res://assets/avatar/parts_manifest.json"
const FIXTURE := "res://tests/fixtures/pack_manifest_valid.json"
const TMP := "user://test_pack_parts.json"

func after_test() -> void:
	DirAccess.remove_absolute(TMP)

func _catalog() -> PartCatalog:
	return PartCatalog.load_from_file(MANIFEST)

func _ids(pool: Array) -> Array:
	return pool.map(func(m): return m.id)

func _write(data: Dictionary) -> String:
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	return TMP

func test_pack_parts_are_findable_but_in_no_pool() -> void:
	var cat := _catalog()
	var plain := _catalog()
	assert_int(cat.add_pack(FIXTURE)).is_equal(2)
	for id in ["fx_pack_cloth", "fx_pack_hat"]:
		assert_object(cat.part(id)).is_not_null()
		assert_bool(cat.has_part(id)).is_true()
		assert_bool(cat.is_unreleased(id)).is_true()
		assert_str(cat.part(id).pack).is_equal("fx_pack")
	assert_str(String(cat.part("fx_pack_hat").slot)).is_equal("hairHat")
	assert_vector(cat.part("fx_pack_hat").offset_pos).is_equal(Vector3(0.1, 0.0, 0.0))
	for slot in [&"cloth", &"hairHat"]:
		assert_array(_ids(cat.parts_for_slot(slot))).is_equal(_ids(plain.parts_for_slot(slot)))
		assert_array(_ids(cat.parts_for_slot(slot, true))).is_equal(_ids(plain.parts_for_slot(slot, true)))
	assert_bool(cat.is_unreleased("cloth11")).is_false()
	# Marking one NPC-only and back must not slip it into a pool.
	assert_bool(cat.set_npc_only("fx_pack_cloth", true)).is_false()
	assert_bool(cat.set_npc_only("fx_pack_cloth", false)).is_false()
	assert_array(_ids(cat.parts_for_slot(&"cloth"))).not_contains(["fx_pack_cloth"])

func test_a_bad_pack_adds_nothing() -> void:
	var cat := _catalog()
	var size := cat.size()
	assert_int(cat.add_pack("user://no_such_pack.json")).is_equal(-1)
	var good := {"id": "fx_new", "slot": "cloth", "attach": "mesh", "pack": "fx", "res": "res://x.res"}
	for bad in [
			{"id": "cloth11", "slot": "cloth", "attach": "mesh", "pack": "fx", "res": "res://x.res"},   # a builtin id
			{"id": "fx_other", "slot": "cloth", "attach": "mesh", "pack": "builtin", "res": "res://x.res"},
			{"id": "fx_other", "slot": "cloth", "attach": "mesh", "res": "res://x.res"},   # no pack = builtin
			{"id": "fx_new", "slot": "cloth", "attach": "mesh", "pack": "fx", "res": "res://y.res"},   # twice
			{"id": "fx_other", "slot": "cloth", "attach": "skinned", "pack": "fx", "res": "res://x.res"}]:
		assert_int(cat.add_pack(_write({"version": 1, "pack": "fx", "parts": [good, bad]}))).override_failure_message(str(bad)).is_equal(-1)
		assert_int(cat.size()).is_equal(size)
		assert_bool(cat.has_part("fx_new")).is_false()
	assert_int(cat.add_pack(_write({"version": 2, "pack": "fx", "parts": [good]}))).is_equal(-1)
	assert_int(cat.add_pack(_write({"version": 1, "pack": "fx", "parts": [good]}))).is_equal(1)

func test_a_saved_outfit_drops_pack_parts() -> void:
	var svc: Node = auto_free(load("res://modules/avatar/avatar_service.gd").new())
	svc.catalog = _catalog()
	svc.catalog.add_pack(FIXTURE)
	var cfg: AvatarConfig = svc.slot_table.default_config()
	cfg.slots[&"cloth"] = "fx_pack_cloth"
	cfg.slots[&"hairHat"] = "fx_pack_hat"
	svc._drop_missing_parts(cfg)
	var defaults: AvatarConfig = svc.slot_table.default_config()
	assert_str(String(cfg.slots[&"cloth"])).is_equal(String(defaults.slots[&"cloth"]))
	assert_str(String(cfg.slots[&"hairHat"])).is_equal(String(defaults.slots[&"hairHat"]))

func test_online_appearance_refuses_pack_parts_even_for_an_npc() -> void:
	var id := _first_shipped_pack_part(&"cloth")
	assert_str(id).is_not_empty()
	var raw := {"version": 1, "slots": {"cloth": id, "shoes": "shoes1"}}
	for allow_npc in [false, true]:
		var cfg := OnlineAppearance.config(raw, allow_npc)
		assert_str(String(cfg.slots[&"cloth"])).is_equal(String(Avatar.slot_table.default_config().slots[&"cloth"]))
		assert_str(String(cfg.slots[&"shoes"])).is_equal("shoes1")

## The shipped packs, as the game loads them: every pack manifest adds its parts, none reaches a player pool.
func test_the_shipped_packs_load_and_stay_out_of_every_pool() -> void:
	var paths := PartCatalog.pack_manifests()
	assert_int(paths.size()).is_equal(53)
	var cat := _catalog()
	var plain := _catalog()
	var total := 0
	for path in paths:
		var added := cat.add_pack(path)
		assert_int(added).override_failure_message(path).is_greater(0)
		total += added
	assert_int(total).is_equal(406)
	for slot_def in Avatar.slot_table.slots:
		var slot: StringName = slot_def.slot_name
		assert_array(_ids(cat.parts_for_slot(slot, true))).is_equal(_ids(plain.parts_for_slot(slot, true)))
		for meta in Avatar.catalog.parts_for_slot(slot, true):
			assert_bool(meta.unreleased).override_failure_message(meta.id).is_false()
	for id in cat.all_ids():
		assert_bool(cat.is_unreleased(id)).is_equal(not plain.has_part(id))
	# The running game read the same packs.
	assert_int(Avatar.catalog.size()).is_equal(cat.size() - _denied_count())

func _denied_count() -> int:
	return PartCatalog.load_denylist("res://assets/avatar/demo_denylist.json").size()

func _first_shipped_pack_part(slot: StringName) -> String:
	for id in Avatar.catalog.all_ids():
		var meta: PartCatalog.AvatarPartMeta = Avatar.catalog.part(id)
		if meta.unreleased and meta.slot == slot:
			return meta.id
	return ""

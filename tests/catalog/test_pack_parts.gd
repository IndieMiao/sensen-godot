extends GdUnitTestSuite
## On-demand pack parts (SEN-C-429): the batch converted from sensen-unity sits in assets/avatar/packs/<pack>/, each
## pack with its own part manifest. They are unreleased: part(id) finds them, no player pool does (outfit list,
## passers-by, a saved outfit) until the owner decides which open (C-417#4). Another player's online appearance may
## carry one (SEN-C-427): its pack downloads meanwhile.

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

## SEN-C-430#6: a pack part the demo denylist or the NPC-only list names is not added (no wire look keeps it, as the
## server refuses it).
func test_pack_parts_on_the_lists_are_left_out() -> void:
	var cat := _catalog()
	assert_int(cat.add_pack(FIXTURE, PackedStringArray(["fx_pack_hat", "no_such_part"]))).is_equal(1)
	assert_bool(cat.has_part("fx_pack_cloth")).is_true()
	assert_bool(cat.has_part("fx_pack_hat")).is_false()
	# An id on the list is still taken for the all-or-nothing check: listed twice the pack is refused as before.
	var twice := {"id": "fx_new", "slot": "cloth", "attach": "mesh", "pack": "fx", "res": "res://x.res"}
	assert_int(_catalog().add_pack(_write({"version": 1, "pack": "fx", "parts": [twice, twice]}), PackedStringArray(["fx_new"]))).is_equal(-1)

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

## SEN-C-427: another player's look keeps an on-demand part in its own slot (the rig wears the slot's default part
## until the pack is downloaded); in another slot it is refused as any wrong part is.
func test_online_appearance_keeps_another_players_pack_parts_in_their_slot() -> void:
	var id := _first_shipped_pack_part(&"cloth")
	assert_str(id).is_not_empty()
	var defaults := Avatar.slot_table.default_config()
	for allow_npc in [false, true]:
		var cfg := OnlineAppearance.config({"version": 1, "slots": {"cloth": id, "shoes": "shoes1"}}, allow_npc)
		assert_str(String(cfg.slots[&"cloth"])).is_equal(id)
		assert_str(String(cfg.slots[&"shoes"])).is_equal("shoes1")
		var wrong := OnlineAppearance.config({"version": 1, "slots": {"hairHat": id}}, allow_npc)
		assert_str(String(wrong.slots[&"hairHat"])).is_equal(String(defaults.slots[&"hairHat"]))
	# The player's own look never carries one (load_outfit drops them), so neither does what they send.
	var own: AvatarConfig = defaults.duplicate_config()
	own.slots[&"cloth"] = id
	Avatar._drop_missing_parts(own)
	assert_str(String(OnlineAppearance.payload(own).slots[&"cloth"])).is_equal(String(defaults.slots[&"cloth"]))

## The base game's index (SEN-C-427) is every pack manifest's entries: a package without the packs still knows each
## part's slot and pack. Rewritten by extract_parts.gd; regenerate it if this fails.
func test_the_pack_index_matches_the_pack_manifests() -> void:
	var shipped = JSON.parse_string(FileAccess.get_file_as_string(PartCatalog.PACK_PARTS))
	# Both as the file holds them (keys sorted, numbers read back as floats).
	var built = JSON.parse_string(JSON.stringify(PartCatalog.pack_index()))
	assert_bool(JSON.stringify(shipped) == JSON.stringify(built)).is_true()
	var cat := _catalog()
	assert_int(cat.add_pack(PartCatalog.PACK_PARTS)).is_equal(922)   # batch 1: 406, batch 2 (SEN-C-455): 289, batch 3 (SEN-C-457): 180, batch 4 (SEN-C-461): 47
	for id in cat.all_ids():
		if cat.is_unreleased(id):
			var meta: PartCatalog.AvatarPartMeta = cat.part(id)
			assert_str(meta.res_path).starts_with("%s/%s/" % [PartCatalog.PACKS_DIR, meta.pack])

## The shipped packs, as the game loads them: every pack manifest adds its parts, none reaches a player pool.
func test_the_shipped_packs_load_and_stay_out_of_every_pool() -> void:
	var paths := PartCatalog.pack_manifests()
	assert_int(paths.size()).is_equal(115)   # 53 + 35 packs (SEN-C-455) + 19 (SEN-C-457) + 8 (SEN-C-461)
	var cat := _catalog()
	var plain := _catalog()
	var total := 0
	for path in paths:
		var added := cat.add_pack(path)
		assert_int(added).override_failure_message(path).is_greater(0)
		total += added
	assert_int(total).is_equal(922)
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

## SEN-C-430: the QA outfit, pack parts a tester wears over the saved look (no player can pick them, C-417#4). Off
## unless a preview or internal package was built with it or a debug build was started with it; never in the release
## package. Only pack parts in their own slot; never saved.
func test_the_qa_outfit_is_off_unless_asked_for_and_never_in_release() -> void:
	var arg := PackedStringArray(["--qa-outfit=cloth=x"])
	var none := PackedStringArray()
	const AvatarSvc := preload("res://modules/avatar/avatar_service.gd")
	assert_str(AvatarSvc.qa_outfit_spec("", false, true, none)).is_empty()
	assert_str(AvatarSvc.qa_outfit_spec("", false, false, arg)).is_empty()
	assert_str(AvatarSvc.qa_outfit_spec("", false, true, arg)).is_equal("cloth=x")
	assert_str(AvatarSvc.qa_outfit_spec("hairHat=y", false, false, none)).is_equal("hairHat=y")
	assert_str(AvatarSvc.qa_outfit_spec("hairHat=y", true, true, arg)).is_empty()
	assert_str(str(ProjectSettings.get_setting(AvatarSvc.QA_OUTFIT_SETTING, ""))).is_empty()
	assert_dict(Avatar.qa_outfit).is_empty()

func test_the_qa_outfit_wears_pack_parts_in_their_own_slot_only() -> void:
	var svc: Node = auto_free(load("res://modules/avatar/avatar_service.gd").new())
	svc.catalog = _catalog()
	svc.catalog.add_pack(FIXTURE)
	svc.user_id = "test_qa_outfit_%d" % Time.get_ticks_usec()
	svc.qa_outfit = svc.parse_qa_outfit("cloth=fx_pack_cloth,hairHat=fx_pack_cloth,shoes=shoes1,glass=nope,wings=fx_pack_hat,hairHat=fx_pack_hat,junk")
	assert_dict(svc.qa_outfit).is_equal({&"cloth": "fx_pack_cloth", &"hairHat": "fx_pack_hat"})
	var defaults: AvatarConfig = svc.slot_table.default_config()
	var worn: AvatarConfig = svc.load_outfit()
	assert_str(String(worn.slots[&"cloth"])).is_equal("fx_pack_cloth")
	assert_str(String(worn.slots[&"hairHat"])).is_equal("fx_pack_hat")
	assert_str(String(worn.slots[&"shoes"])).is_equal(String(defaults.slots[&"shoes"]))
	# The wardrobe still lists none of them.
	for slot in [&"cloth", &"hairHat"]:
		assert_array(_ids(svc.catalog.parts_for_slot(slot))).not_contains(["fx_pack_cloth", "fx_pack_hat"])

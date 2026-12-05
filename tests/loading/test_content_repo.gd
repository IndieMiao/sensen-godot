extends GdUnitTestSuite
## SEN-C-427: the distribution seam. Builtin parts are always here; an on-demand pack's part once its file is (its pack
## mounted, or the editor's project). fetch() gets a fresh manifest once per process before the first pack, and again for
## a pack the cached manifest does not list. PartLoader refuses to load a part not here and fetches its pack once.

var calls: Array = []

func _meta(pack: String, res: String) -> PartCatalog.AvatarPartMeta:
	var m := PartCatalog.AvatarPartMeta.new()
	m.id = "x"
	m.pack = pack
	m.res_path = res
	return m

func _repo(ensure_results: Array, refresh_result := {"ok": true}) -> ContentRepo:
	var repo := ContentRepo.new()
	repo.ensure = func(pack: String) -> Dictionary:
		calls.append("ensure " + pack)
		return ensure_results.pop_front()
	repo.refresh = func() -> Dictionary:
		calls.append("refresh")
		return refresh_result
	return repo

func before_test() -> void:
	calls = []

func test_builtin_parts_are_here_and_pack_parts_once_their_file_is() -> void:
	var repo := ContentRepo.new()
	assert_bool(repo.is_available(_meta("builtin", "res://no/such.res"))).is_true()
	assert_bool(repo.is_available(_meta("skin01", "res://tests/fixtures/parts/fx_pack_cloth3.tres"))).is_true()
	assert_bool(repo.is_available(_meta("skin01", "res://assets/avatar/packs/skin01/parts/no_such.res"))).is_false()

func test_the_first_fetch_refreshes_the_manifest_once() -> void:
	var repo := _repo([{"ok": true}, {"ok": true}])
	assert_bool((await repo.fetch("skin01")).ok).is_true()
	assert_bool((await repo.fetch("skin02")).ok).is_true()
	assert_array(calls).is_equal(["refresh", "ensure skin01", "ensure skin02"])

func test_a_failed_refresh_still_tries_the_pack() -> void:
	var repo := _repo([{"ok": true}], {"ok": false, "code": "NETWORK"})
	assert_bool((await repo.fetch("skin01")).ok).is_true()   # on disk already
	assert_array(calls).is_equal(["refresh", "ensure skin01"])

func test_a_pack_the_manifest_does_not_list_refreshes_it_and_tries_again() -> void:
	var repo := _repo([{"ok": true}, {"ok": false, "code": "UNKNOWN_PACK"}, {"ok": true}])
	await repo.fetch("skin01")
	assert_bool((await repo.fetch("skin99")).ok).is_true()
	assert_array(calls).is_equal(["refresh", "ensure skin01", "ensure skin99", "refresh", "ensure skin99"])

func test_without_the_pack_service_set_up_it_is_disabled() -> void:
	# Test processes do not set Packs up (C-425#25): DISABLED, nothing downloaded.
	assert_str(str((await ContentRepo.new().fetch("skin01")).code)).is_equal("DISABLED")

# --- PartLoader -------------------------------------------------------------------------------------------------

func _loader(results: Array) -> PartLoader:
	var loader := PartLoader.new()
	loader.catalog = PartCatalog.load_from_file("res://tests/fixtures/manifest_rig.json")
	loader.catalog.add_pack("res://tests/fixtures/pack_manifest_rig.json")
	loader.cache = PartCache.new()
	loader.content_repo = _repo(results)
	add_child(loader)
	return auto_free(loader)

func test_a_part_whose_pack_is_not_mounted_is_not_loaded() -> void:
	var loader := _loader([])
	loader.catalog.part("fx_pack_cloth3").res_path = "res://assets/avatar/packs/fx_rig/parts/fx_pack_cloth3.res"
	var failed: Array = []
	loader.load_failed.connect(func(_rid, id, err): failed.append([id, err]))
	assert_bool(loader.is_available("fx_pack_cloth3")).is_false()
	assert_bool(loader.is_available("fx_mesh_cloth")).is_true()
	assert_bool(loader.is_available("no_such_part")).is_true()   # its request fails as before
	loader.request_part("fx_pack_cloth3")
	for i in 3: await get_tree().process_frame
	assert_array(failed).is_equal([["fx_pack_cloth3", ERR_UNAVAILABLE]])

func test_fetch_says_when_the_pack_is_mounted_or_not() -> void:
	var loader := _loader([{"ok": false, "code": "NETWORK"}, {"ok": true}])
	var meta: PartCatalog.AvatarPartMeta = loader.catalog.part("fx_pack_cloth3")
	meta.res_path = "res://assets/avatar/packs/fx_rig/parts/fx_pack_cloth3.res"
	var said: Array = []
	loader.pack_ready.connect(func(pack): said.append(["ready", pack]))
	loader.pack_failed.connect(func(pack, code): said.append(["failed", pack, code]))
	await loader.fetch("fx_pack_cloth3")
	# Mounted, yet the part's file is not there: the manifest's pack is not the one the index knows.
	await loader.fetch("fx_pack_cloth3")
	meta.res_path = "res://tests/fixtures/parts/fx_pack_cloth3.tres"
	await loader.fetch("fx_pack_cloth3")   # here now: nothing to fetch, a caller still waiting goes on
	await get_tree().process_frame
	assert_array(said).is_equal([["failed", "fx_rig", "NETWORK"], ["failed", "fx_rig", "MISSING"], ["ready", "fx_rig"]])
	assert_array(calls).is_equal(["refresh", "ensure fx_rig", "ensure fx_rig"])
	assert_bool(loader.fetching("fx_rig")).is_false()

## SEN-C-430#7: a pack mounted without the part's file (MISSING) is not asked for again on every retry; once the
## manifest in use changes, it is.
func test_a_pack_missing_the_part_is_asked_for_again_only_under_a_new_manifest() -> void:
	var loader := _loader([{"ok": true}, {"ok": true}])
	loader.catalog.part("fx_pack_cloth3").res_path = "res://assets/avatar/packs/fx_rig/parts/fx_pack_cloth3.res"
	var manifest := [3]
	loader.content_repo.version = func() -> int: return manifest[0]
	var said: Array = []
	loader.pack_failed.connect(func(pack, code): said.append([pack, code]))
	await loader.fetch("fx_pack_cloth3")
	await loader.fetch("fx_pack_cloth3")   # the 30 s retry: nothing fetched, nothing said
	await loader.fetch("fx_pack_cloth3")
	assert_array(said).is_equal([["fx_rig", "MISSING"]])
	assert_array(calls).is_equal(["refresh", "ensure fx_rig"])
	manifest[0] = 4
	await loader.fetch("fx_pack_cloth3")
	assert_array(calls).is_equal(["refresh", "ensure fx_rig", "ensure fx_rig"])
	assert_array(said).is_equal([["fx_rig", "MISSING"], ["fx_rig", "MISSING"]])

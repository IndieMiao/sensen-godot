extends GdUnitTestSuite
## SEN-C-425: the Packs service end to end against a scripted download host: manifest, queue, resumable download,
## checks, mount, cache. Mounting is real (ProjectSettings.load_resource_pack), so each test uses its own pack ids.

const Service := preload("res://modules/packs/pack_service.gd")
const BASE := "https://packs.test/farm/packs"

var root := ""
var server: PackFixture.Server
var waits: Array = []
## Free space the service sees (-1: unknown); a Callable may replace it per test.
var space := -1
var space_fn := Callable()

func before_test() -> void:
	root = PackFixture.DIR.path_join("svc_%d" % randi())
	server = PackFixture.Server.new()
	waits = []
	space = -1
	space_fn = Callable()

func after_test() -> void:
	PackFixture.clear(root)

func after() -> void:
	PackFixture.clear(PackFixture.DIR)

func _service(config: PackConfig = null) -> Node:
	var s: Node = Service.new()
	add_child(auto_free(s))
	s.threaded_inspection = false
	s.warmer = func(_pack): pass
	s.setup(config if config != null else PackFixture.config(root, BASE), server.transport(),
		func(seconds: float) -> void: waits.append(seconds),
		func(_dir: String) -> int: return space_fn.call() if space_fn.is_valid() else space)
	return s

func _art(id: String) -> Dictionary:
	return PackFixture.pack(id, PackFixture.art_files("%s/%s" % [PackFixture.ROOT, id]))

## A pack of several kilobytes (a padded JSON besides the art), for tests that cut a download part way.
func _big(id: String) -> Dictionary:
	var files := PackFixture.art_files("%s/%s" % [PackFixture.ROOT, id])
	files["%s/%s/layout.json" % [PackFixture.ROOT, id]] = JSON.stringify({"pad": "x".repeat(6000)}).to_utf8_buffer()
	return PackFixture.pack(id, files)

func _files(dir: String) -> Array:
	return Array(DirAccess.get_files_at(dir)) if DirAccess.dir_exists_absolute(dir) else []

func _pcks() -> Array:
	return _files(root).filter(func(n): return n.ends_with(".pck"))

func _parts() -> Array:
	return _files(root.path_join(".tmp"))

func test_downloads_checks_and_mounts() -> void:
	var id := PackFixture.new_id("ok")
	var uid := ResourceUID.id_to_text(ResourceUID.create_id())
	var files := PackFixture.art_files("%s/%s" % [PackFixture.ROOT, id])
	var p := PackFixture.pack(id, files, {uid: "res://%s/%s/parts/cloth.res" % [PackFixture.ROOT, id]})
	server.publish(BASE, [p])
	var s := _service()
	var seen := []
	s.pack_state_changed.connect(func(pid, st): seen.append([pid, st]))
	var path := "res://%s/%s/parts/cloth.res" % [PackFixture.ROOT, id]
	assert_bool(ResourceLoader.exists(path)).is_false()
	var r: Dictionary = await s.ensure_pack(id)
	assert_bool(r.ok).override_failure_message(str(r)).is_true()
	assert_bool(s.is_mounted(id)).is_true()
	assert_array(seen).is_equal([[id, "queued"], [id, "downloading"], [id, "mounted"]])
	assert_object(load(path)).is_instanceof(StandardMaterial3D)
	assert_str(ResourceUID.get_id_path(ResourceUID.text_to_id(uid))).is_equal(path)
	assert_array(_pcks()).is_equal([p.entry.file])
	assert_array(_parts()).is_empty()
	# Requests carry nothing but the file's address.
	for req in server.requests: assert_str(req.url).starts_with(BASE + "/")
	# Mounted already: no more requests.
	var count := server.requests.size()
	assert_bool((await s.ensure_pack(id)).ok).is_true()
	assert_int(server.requests.size()).is_equal(count)

func test_bad_hash_is_not_kept_or_mounted() -> void:
	var id := PackFixture.new_id("hash")
	var p := _art(id)
	server.publish(BASE, [p])
	var corrupt: PackedByteArray = p.blob.duplicate()
	corrupt[100] ^= 0xff
	server.serve(BASE + "/" + p.entry.file, corrupt)
	var s := _service()
	var r: Dictionary = await s.ensure_pack(id)
	assert_str(r.code).is_equal("BAD_HASH")
	assert_bool(s.is_mounted(id)).is_false()
	assert_array(_pcks()).is_empty()
	assert_array(_parts()).is_empty()
	# Downloaded again once (each try is the whole pack: no repeated big downloads on mobile data), then given up.
	assert_array(waits).is_equal([1.0])
	assert_int(server.pack_requests().size()).is_equal(2)

func test_bad_signature_downloads_nothing() -> void:
	var id := PackFixture.new_id("sig")
	var p := _art(id)
	server.publish(BASE, [p], 1, Crypto.new().generate_rsa(2048))
	var s := _service()
	var r: Dictionary = await s.ensure_pack(id)
	assert_str(r.code).is_equal("BAD_SIGNATURE")
	assert_array(server.pack_requests()).is_empty()
	assert_bool(FileAccess.file_exists(root.path_join("manifest.json"))).is_false()

func test_pack_with_a_script_is_not_mounted() -> void:
	var id := PackFixture.new_id("script")
	var files := PackFixture.art_files("%s/%s" % [PackFixture.ROOT, id])
	files["%s/%s/logic.GD" % [PackFixture.ROOT, id]] = "extends Node\nfunc _ready(): OS.crash('x')\n".to_utf8_buffer()
	var script := GDScript.new()
	script.source_code = "extends Resource\n"
	script.reload()
	var res := Resource.new()
	res.set_script(script)
	files["%s/%s/parts/evil.res" % [PackFixture.ROOT, id]] = PackFixture.saved(res)
	var p := PackFixture.pack(id, files)
	server.publish(BASE, [p])   # correctly signed: the device still refuses it
	var s := _service()
	var r: Dictionary = await s.ensure_pack(id)
	assert_str(r.code).is_equal("BAD_PACK")
	assert_str(r.error).contains("logic.GD: not art")
	assert_str(r.error).contains("evil.res: embedded GDScript")
	assert_bool(s.is_mounted(id)).is_false()
	assert_bool(FileAccess.file_exists("res://%s/%s/parts/cloth.res" % [PackFixture.ROOT, id])).is_false()
	assert_array(_pcks()).is_empty()

func test_cached_pack_changed_on_disk_is_refused() -> void:
	var id := PackFixture.new_id("tamper")
	var p := _art(id)
	server.publish(BASE, [p])
	var s := _service()
	assert_bool((await s.refresh_manifest()).ok).is_true()
	var tampered: PackedByteArray = p.blob.duplicate()
	tampered[tampered.size() - 1] ^= 1
	var f := FileAccess.open(root.path_join(p.entry.file), FileAccess.WRITE)
	f.store_buffer(tampered)
	f.close()
	server.offline = true
	var r: Dictionary = await s.ensure_pack(id)
	assert_str(r.code).is_equal("BAD_PACK")
	assert_array(_pcks()).is_empty()

func test_offline_then_resumes_where_it_stopped() -> void:
	var id := PackFixture.new_id("resume")
	var p := _big(id)
	server.publish(BASE, [p])
	server.chunk = 512
	var s := _service()
	assert_bool((await s.refresh_manifest()).ok).is_true()
	# The connection drops after 1500 bytes, then every retry fails: the network is gone.
	server.drops = [1500, 0, 0, 0]
	var r: Dictionary = await s.ensure_pack(id)
	assert_str(r.code).is_equal("NETWORK")
	assert_array(waits).is_equal([1.0, 2.0, 5.0])
	assert_array(_pcks()).is_empty()
	var part := root.path_join(".tmp").path_join(p.entry.file + ".part")
	assert_int(PackDownloader.file_size(part)).is_equal(1500)
	assert_bool(s.is_mounted(id)).is_false()
	assert_str(s.state(id)).is_equal("failed")
	# Back online (a later request, even after a restart): it asks for the rest only.
	var again := _service()
	server.requests.clear()
	r = await again.ensure_pack(id)
	assert_bool(r.ok).override_failure_message(str(r)).is_true()
	assert_int(server.pack_requests()[0].offset).is_equal(1500)
	assert_bool(again.is_mounted(id)).is_true()
	assert_array(_parts()).is_empty()

func test_server_without_range_starts_over() -> void:
	var id := PackFixture.new_id("norange")
	var p := _big(id)
	server.publish(BASE, [p])
	server.honour_range = false
	var s := _service()
	assert_bool((await s.refresh_manifest()).ok).is_true()
	server.drops = [700]
	var r: Dictionary = await s.ensure_pack(id)
	assert_bool(r.ok).override_failure_message(str(r)).is_true()
	assert_int(server.pack_requests()[1].offset).is_equal(700)   # asked for the rest, got the whole file again

func test_no_manifest_reachable_uses_the_cached_one() -> void:
	var id := PackFixture.new_id("cached")
	var p := _art(id)
	server.publish(BASE, [p], 2)
	var first := _service()
	assert_bool((await first.refresh_manifest()).ok).is_true()
	server.offline = true
	var later := _service()   # a later start, offline
	assert_int(later.content_version).is_equal(2)
	assert_bool(later.packs.has(id)).is_true()
	var r: Dictionary = await later.refresh_manifest()
	assert_str(r.code).is_equal("NETWORK")
	assert_int(later.content_version).is_equal(2)

func test_latest_pointer_is_trusted_for_nothing_but_where_to_look() -> void:
	var id := PackFixture.new_id("ptr")
	var p := _art(id)
	server.publish(BASE, [p], 2)
	var s := _service()
	# A pointer whose version differs from the signed manifest it names.
	server.point(BASE, 5, "manifests/2/manifest.json")
	assert_str((await s.refresh_manifest()).code).is_equal("BAD_MANIFEST")
	# A pointer out of the download base is not followed.
	server.point(BASE, 2, "../other/manifest.json")
	var before := server.requests.size()
	assert_str((await s.refresh_manifest()).code).is_equal("BAD_MANIFEST")
	assert_int(server.requests.size()).is_equal(before + 1)   # latest.json only
	assert_bool(s.packs.is_empty()).is_true()
	# The right one is accepted; asking again with nothing new fetches latest.json only.
	server.point(BASE, 2)
	assert_bool((await s.refresh_manifest()).ok).is_true()
	before = server.requests.size()
	var again: Dictionary = await s.refresh_manifest()
	assert_bool(again.get("unchanged", false)).is_true()
	assert_array(server.requests.slice(before).map(func(r): return r.url)).is_equal([BASE + "/latest.json"])

func test_not_set_up_is_disabled() -> void:
	# Test and tool processes leave the autoload unconfigured: callers get a result, not a null reference.
	var s: Node = Service.new()
	add_child(auto_free(s))
	assert_str((await s.ensure_pack("anything")).code).is_equal("DISABLED")
	assert_str((await s.refresh_manifest()).code).is_equal("DISABLED")

func test_pack_in_use_is_never_evicted() -> void:
	var a := PackFixture.new_id("busy")
	var b := PackFixture.new_id("busy")
	var pa := _art(a)
	var pb := _art(b)
	server.publish(BASE, [pa, pb])
	var c := PackFixture.config(root, BASE)
	c.cache_limit_bytes = pa.entry.bytes + pb.entry.bytes / 2
	var s := _service(c)
	assert_bool((await s.refresh_manifest()).ok).is_true()
	var f := FileAccess.open(root.path_join(pa.entry.file), FileAccess.WRITE)
	f.store_buffer(pa.blob)
	f.close()
	# A pack being checked or mounted (downloaded, not yet mounted) stays, whatever its age.
	s._busy_files[pa.entry.file] = true
	assert_bool(s.make_room(pb.entry.bytes)).is_false()
	s.prune()
	assert_array(_pcks()).is_equal([pa.entry.file])
	s._busy_files.clear()
	assert_bool(s.make_room(pb.entry.bytes)).is_true()
	assert_array(_pcks()).is_empty()

func test_never_any_manifest_reports_it() -> void:
	server.offline = true
	var s := _service()
	var r: Dictionary = await s.ensure_pack("anything")
	assert_str(r.code).is_equal("NETWORK")
	assert_array(waits).is_equal([1.0, 2.0, 5.0])

func test_older_manifest_is_not_accepted() -> void:
	var id := PackFixture.new_id("replay")
	var p := _art(id)
	var old := server.publish(BASE, [p], 1)
	var old_sig: PackedByteArray = server.files[BASE + "/manifests/1/manifest.json.sig"]
	server.publish(BASE, [p], 2)
	var s := _service()
	assert_int((await s.refresh_manifest()).content_version).is_equal(2)
	# latest.json (not signed) points back at the older, correctly signed manifest.
	server.point(BASE, 1)
	var r: Dictionary = await s.refresh_manifest()
	assert_str(r.code).is_equal("STALE_MANIFEST")
	# Or claims a newer version while naming the old manifest.
	server.point(BASE, 3, "manifests/1/manifest.json")
	r = await s.refresh_manifest()
	assert_str(r.code).is_equal("STALE_MANIFEST")
	assert_int(s.content_version).is_equal(2)
	# Nor from the cache: the cached file replaced by the old one is refused at the next start.
	var f := FileAccess.open(root.path_join("manifest.json"), FileAccess.WRITE)
	f.store_buffer(old)
	f.close()
	f = FileAccess.open(root.path_join("manifest.json.sig"), FileAccess.WRITE)
	f.store_buffer(old_sig)
	f.close()
	server.offline = true
	var later := _service()
	assert_bool(later.packs.is_empty()).is_true()
	# The app's own minimum works the same way.
	server.offline = false
	var c := PackFixture.config(root.path_join("min"), BASE)
	c.min_content_version = 3
	assert_str((await _service(c).refresh_manifest()).code).is_equal("STALE_MANIFEST")

func test_no_space_leaves_nothing_behind() -> void:
	var id := PackFixture.new_id("space")
	var p := _big(id)
	server.publish(BASE, [p])
	server.chunk = 500
	var s := _service()
	assert_bool((await s.refresh_manifest()).ok).is_true()
	space = 1000   # not even the pack
	var r: Dictionary = await s.ensure_pack(id)
	assert_str(r.code).is_equal("NO_SPACE")
	assert_array(server.pack_requests()).is_empty()
	assert_array(_pcks()).is_empty()
	assert_array(_parts()).is_empty()
	# Room at first, then the disk fills up while writing: the half-written file is deleted too.
	var calls := [0]
	space_fn = func() -> int:
		calls[0] += 1
		return 1 << 40 if calls[0] <= 2 else 10
	r = await s.ensure_pack(id)
	assert_str(r.code).is_equal("NO_SPACE")
	assert_int(server.pack_requests().size()).is_equal(1)
	assert_array(_pcks()).is_empty()
	assert_array(_parts()).is_empty()
	assert_bool(s.is_mounted(id)).is_false()
	# With room it downloads.
	space_fn = Callable()
	space = -1
	assert_bool((await s.ensure_pack(id)).ok).is_true()

func test_large_pack_waits_for_the_player() -> void:
	var id := PackFixture.new_id("big")
	var p := _art(id)
	server.publish(BASE, [p])
	var c := PackFixture.config(root, BASE)
	c.ask_above_bytes = p.entry.bytes - 1   # this pack is "over 50 MB"
	var s := _service(c)
	var asked := []
	s.confirmation_needed.connect(func(pid, bytes): asked.append([pid, bytes]))
	var r: Dictionary = await s.ensure_pack(id)
	assert_str(r.code).is_equal("NEEDS_CONFIRMATION")
	assert_array(asked).is_equal([[id, p.entry.bytes]])
	assert_str(s.state(id)).is_equal("awaiting_confirmation")
	assert_array(server.pack_requests()).is_empty()
	s.decline(id)
	assert_str(s.state(id)).is_equal("absent")
	r = await s.approve(id)
	assert_bool(r.ok).override_failure_message(str(r)).is_true()
	# At or under the size it downloads without asking (on any network, Q-686).
	var small := PackFixture.new_id("small")
	var q := _art(small)
	server.publish(BASE, [p, q], 2)   # new content comes with a new content version
	assert_bool((await s.refresh_manifest()).ok).is_true()
	c.ask_above_bytes = q.entry.bytes
	assert_bool((await s.ensure_pack(small)).ok).is_true()
	assert_int(asked.size()).is_equal(1)

func test_cache_limit_removes_least_recently_used() -> void:
	var ids := [PackFixture.new_id("lru"), PackFixture.new_id("lru"), PackFixture.new_id("lru")]
	var ps := ids.map(func(i): return _art(i))
	server.publish(BASE, ps)
	var c := PackFixture.config(root, BASE)
	var size: int = ps[0].entry.bytes
	c.cache_limit_bytes = size * 2 + size / 2   # room for two
	var s := _service(c)
	assert_bool((await s.ensure_pack(ids[0])).ok).is_true()
	assert_bool((await s.ensure_pack(ids[1])).ok).is_true()
	# A later start: nothing mounted; the first pack is the least recently used.
	var later := _service(c)
	assert_bool((await later.ensure_pack(ids[2])).ok).is_true()
	assert_array(_pcks()).contains_exactly_in_any_order([ps[1].entry.file, ps[2].entry.file])
	# Mounted and pinned packs stay; when nothing else can go, the cache says so.
	var third := _service(c)
	third.set_pinned([ids[1]])
	third.mounted[ids[2]] = ps[2].entry.file
	var r: Dictionary = await third.ensure_pack(ids[0])
	assert_str(r.code).is_equal("CACHE_FULL")
	assert_array(_pcks()).contains_exactly_in_any_order([ps[1].entry.file, ps[2].entry.file])

func test_new_manifest_removes_unlisted_packs() -> void:
	var a := PackFixture.new_id("keep")
	var b := PackFixture.new_id("gone")
	var pa := _art(a)
	var pb := _art(b)
	server.publish(BASE, [pa, pb], 1)
	var s := _service()
	assert_bool((await s.refresh_manifest()).ok).is_true()
	for p in [pa, pb]:
		var f := FileAccess.open(root.path_join(p.entry.file), FileAccess.WRITE)
		f.store_buffer(p.blob)
		f.close()
	var stray := FileAccess.open(root.path_join(".tmp/old-000000000000.pck.part"), FileAccess.WRITE)
	stray.close()
	server.publish(BASE, [pa], 2)
	server.files.erase(BASE + "/" + pb.entry.file)
	assert_bool((await s.refresh_manifest()).ok).is_true()
	assert_array(_pcks()).is_equal([pa.entry.file])
	assert_array(_parts()).is_empty()

func test_one_download_at_a_time_and_shared_results() -> void:
	var a := PackFixture.new_id("qa")
	var b := PackFixture.new_id("qb")
	server.publish(BASE, [_art(a), _art(b)])
	server.yield_frames = true   # downloads take frames, so the calls overlap
	var s := _service()
	assert_bool((await s.refresh_manifest()).ok).is_true()
	var order := []
	s.pack_state_changed.connect(func(pid, st): order.append([pid, st]))
	var results := []
	var run := func(pid):
		results.append(await s.ensure_pack(pid))
	run.call(a)
	run.call(a)
	run.call(b)
	while results.size() < 3:
		await get_tree().process_frame
	for r in results: assert_bool(r.ok).is_true()
	assert_int(server.pack_requests().size()).is_equal(2)
	var downloading := order.filter(func(e): return e[1] == "downloading").map(func(e): return e[0])
	assert_array(downloading).is_equal([a, b])

func test_threaded_inspection_and_warm_up() -> void:
	var id := PackFixture.new_id("warm")
	var files := PackFixture.art_files("%s/%s" % [PackFixture.ROOT, id])
	var mesh := BoxMesh.new()
	files["%s/%s/parts/box.res" % [PackFixture.ROOT, id]] = PackFixture.saved(mesh)
	var p := PackFixture.pack(id, files)
	p.entry.warm = ["res://%s/%s/parts/box.res" % [PackFixture.ROOT, id]]
	server.publish(BASE, [p])
	var s: Node = Service.new()
	add_child(auto_free(s))
	s.setup(PackFixture.config(root, BASE), server.transport(), func(_s): pass)
	assert_bool(s.threaded_inspection).is_true()
	assert_bool((await s.ensure_pack(id)).ok).is_true()
	var mark := root.path_join("warm").path_join(p.entry.file + ".txt")
	for i in 60:
		if FileAccess.file_exists(mark): break
		await get_tree().process_frame
	assert_str(FileAccess.get_file_as_string(mark)).is_equal(Service.warm_key())

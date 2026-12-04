extends GdUnitTestSuite
## SEN-C-425: the signed pack manifest. The built-in public key is the operator's (C-425#7); a manifest only counts
## when its signature verifies and every field the client relies on is as resource_packs.py writes it; an older
## content version than one accepted is refused (replay).

const PackKey := preload("res://modules/packs/pack_key.gd")

func _entry(id := "skin01") -> Dictionary:
	return PackFixture.pack(id, PackFixture.art_files("%s/%s" % [PackFixture.ROOT, id])).entry

func _parse(data: PackedByteArray, floor := 1, sig := PackedByteArray()) -> Dictionary:
	return PackManifest.parse(data, sig if not sig.is_empty() else PackFixture.sign(data), PackFixture.public_pem(),
		"android", floor)

func test_built_in_key_is_the_operators() -> void:
	# The DER SHA-256 the operator posted (C-425#7), computed as resource_packs.fingerprint() does.
	assert_str(PackKey.FINGERPRINT).is_equal("f31976aa90f69439619106f9bd774bf7ec8440aa1acca6b92ed8e6506a59992d")
	assert_str(PackKey.fingerprint(PackKey.PEM)).is_equal(PackKey.FINGERPRINT)
	var k := CryptoKey.new()
	assert_int(k.load_from_string(PackKey.PEM, true)).is_equal(OK)
	assert_str(PackConfig.new().public_key_pem).is_equal(PackKey.PEM)

func test_defaults_follow_the_decisions() -> void:
	var c := PackConfig.new()
	assert_int(c.cache_limit_bytes).is_equal(500 * 1000 * 1000)   # C-416#19
	assert_array(c.retry_delays).is_equal([1.0, 2.0, 5.0])        # C-416#19
	assert_int(c.ask_above_bytes).is_equal(50 * 1000 * 1000)      # Q-686
	assert_str(c.base_url).is_equal("https://download-us.sensenjoy.cn:8443/farm/packs")   # Q-685
	assert_str(c.manifest_url()).is_equal("https://download-us.sensenjoy.cn:8443/farm/packs/manifest.json")
	# The address is a project setting, not only code.
	assert_str(str(ProjectSettings.get_setting("sensen/packs/base_url"))).is_equal(c.base_url)

func test_settings_override_the_defaults() -> void:
	var keys := {"sensen/packs/base_url": "https://example.test/p/", "sensen/packs/cache_limit_mb": 100,
		"sensen/packs/ask_above_mb": 20, "sensen/packs/retry_delays": [0.5, 3]}
	var saved := {}
	for k in keys:
		saved[k] = ProjectSettings.get_setting(k) if ProjectSettings.has_setting(k) else null
		ProjectSettings.set_setting(k, keys[k])
	var c := PackConfig.from_project()
	for k in saved:
		ProjectSettings.set_setting(k, saved[k])
	assert_str(c.base_url).is_equal("https://example.test/p")
	assert_int(c.cache_limit_bytes).is_equal(100 * 1000 * 1000)
	assert_int(c.ask_above_bytes).is_equal(20 * 1000 * 1000)
	assert_array(c.retry_delays).is_equal([0.5, 3.0])

func test_signed_manifest_is_accepted() -> void:
	var r := _parse(PackFixture.manifest_bytes([_entry()], 3))
	assert_bool(r.ok).is_true()
	assert_int(r.content_version).is_equal(3)
	assert_array(r.packs.keys()).is_equal(["skin01"])

func test_bad_signature_is_refused() -> void:
	var data := PackFixture.manifest_bytes([_entry()])
	var sig := PackFixture.sign(data)
	var changed := data.duplicate()
	changed[changed.size() - 2] = 0x20
	assert_str(_parse(changed, 1, sig).code).is_equal("BAD_SIGNATURE")
	var other := Crypto.new().generate_rsa(2048)
	assert_str(_parse(data, 1, PackFixture.sign(data, other)).code).is_equal("BAD_SIGNATURE")
	var bad := sig.duplicate()
	bad[0] ^= 1
	assert_str(_parse(data, 1, bad).code).is_equal("BAD_SIGNATURE")
	# Signed, but not by the built-in key.
	assert_str(PackManifest.parse(data, sig, PackKey.PEM, "android").code).is_equal("BAD_SIGNATURE")

func test_older_content_version_is_refused() -> void:
	var data := PackFixture.manifest_bytes([_entry()], 4)
	assert_bool(_parse(data, 4).ok).is_true()
	assert_str(_parse(data, 5).code).is_equal("STALE_MANIFEST")

func test_malformed_entries_are_refused() -> void:
	var cases := {
		"id differs from the directory": func(e): e.directory = PackFixture.ROOT + "/skin02",
		"directory outside on-demand content": func(e): e.directory = "modules/skin01",
		"nested directory": func(e): e.directory = PackFixture.ROOT + "/x/skin01",
		"file name not id-sha": func(e): e.file = "skin01.pck",
		"uppercase id": func(e): e.id = "Skin01",
		"uid outside the pack": func(e): e.uids = {"uid://abc": "res://modules/x.res"},
		"not a uid": func(e): e.uids = {"res://x": "res://%s/skin01/x.res" % PackFixture.ROOT},
		"no files": func(e): e.files = [],
		"negative size": func(e): e.bytes = -1,
		"warm outside the pack": func(e): e.warm = ["res://scenes/x.tscn"],
	}
	for name in cases:
		var e := _entry()
		cases[name].call(e)
		var r := _parse(PackFixture.manifest_bytes([e]))
		assert_str(r.get("code", "")).override_failure_message(name).is_equal("BAD_MANIFEST")
	var twice := _parse(PackFixture.manifest_bytes([_entry(), _entry()]))
	assert_str(twice.code).is_equal("BAD_MANIFEST")
	for extra in [{"engine": "4.7.1"}, {"platform": "ios"}, {"format": 2}, {"source_commit": "abc"}, {"content_version": 0}]:
		var r := _parse(PackFixture.manifest_bytes([_entry()], 1, extra))
		assert_str(r.get("code", "")).override_failure_message(str(extra)).is_equal("BAD_MANIFEST")

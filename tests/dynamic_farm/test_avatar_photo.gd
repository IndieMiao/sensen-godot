extends SceneTree
## SEN-C-322: the avatar photo taken when an outfit is saved (AvatarPhoto). Headless: the renderer is replaced by a
## synthetic picture per look (capture_override); Net runs on a scripted transport.
## - first start: a photo of the default look; a save: a new photo, shown at once in the HUD avatar;
## - a restart reads the photo from disk before anything draws (no glyph first, no new photo for the same look);
## - upload switch off: nothing is sent or asked, signed in or not;
## - switch on: a saved look's photo is PUT for the signed-in account; a failed upload is sent again on the next
##   sync (start / sign-in); another account gets it too; a device with no saved look takes the account's photo (GET),
##   and drops it again when another account signs in there;
## - the PUT body is exactly the PNG on disk, at most upload_max_bytes;
## - SEN-C-552: a look with an on-demand part whose pack is not here is photographed only once the pack is;
## - SEN-C-562: another account signed in on this phone (Avatar.use_account): its own photo, never the previous
##   account's (a photo being taken for that one is not kept for it); back to the first: its photo from disk.
const USER := "c322_photo_test"
const OTHER_USER := "c322_new_device"
const SWITCH_USER := "c562_other_account"
## C-672 (as C-671's test_cottage): the photos' folder and, under it, the looks' (looks/, Avatar's outfit store for the
## run), one per process. Every checkout of the project on a machine shares one user:// (app_userdata/SensenAvatar), so
## fixed ones (and the shared user://avatar) let another run wipe or overwrite this run's photo and looks mid-run.
## Removed again when the run ends.
var DIR := "user://c322_avatar_photo_%d" % OS.get_process_id()
var checks := 0
var failures := 0
## Loaded at run time: the photo service's dependencies use autoloads, which a --script test's own compile precedes.
var Photo: GDScript

## Packs (SEN-C-552): none mounted until the test says so; a fetch fails (no network) a frame later.
class PackRepo extends ContentRepo:
	var mounted := {}
	var asked: Array[String] = []
	func is_available(meta) -> bool: return not meta.unreleased or mounted.has(meta.pack)
	func fetch(pack: String) -> Dictionary:
		asked.append(pack)
		await (Engine.get_main_loop() as SceneTree).process_frame
		return {"ok": false, "code": "NETWORK"}

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func():
		print("FAIL timed out")
		print("AVATAR_PHOTO checks=%d failures=%d" % [checks + 1, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

## Within 8-bit PNG rounding.
static func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01 and absf(a.a - b.a) < 0.01

func frames(n := 3) -> void:
	for i in n: await process_frame

## A picture that differs per look: its colour comes from the look's key.
func fake_capture(config: AvatarConfig) -> Image:
	var key: String = Photo.outfit_key(config)
	var image := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	image.fill(Color(float(("0x" + key.substr(0, 2)).hex_to_int()) / 255.0, 0.5, 0.3, 1.0))
	return image

func wipe() -> void:
	for user in [USER, OTHER_USER, SWITCH_USER]:
		var outfit := DIR.path_join("looks").path_join("outfit_%s.json" % user)
		if FileAccess.file_exists(outfit): DirAccess.remove_absolute(outfit)
		for ext in ["png", "json"]:
			var path := DIR.path_join("photo_%s.%s" % [user, ext])
			if FileAccess.file_exists(path): DirAccess.remove_absolute(path)

## A folder with what is in it.
func _remove_tree(dir: String) -> void:
	for sub in DirAccess.get_directories_at(dir): _remove_tree(dir.path_join(sub))
	for file in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)

func sign_in(net: Node, user_id: String) -> void:
	net.account.token = "tok-" + user_id
	net.account.user_id = user_id
	net.account.player_id = "p-" + user_id
	net.client.token = net.account.token

func settle(photo: Node) -> void:
	for i in 300:
		if not photo.capturing() and not photo._syncing: return
		await process_frame

func fresh(net: Node) -> Node:
	var photo: Node = Photo.new()
	photo.dir = DIR
	photo.capture_override = fake_capture
	photo.net = net
	photo.load_saved()
	return photo

func _run() -> void:
	var avatar: Node = root.get_node("Avatar")
	Photo = load("res://modules/avatar/avatar_photo.gd")
	var user_was: String = avatar.user_id
	var looks_was: String = avatar.store.base_dir
	avatar.store.base_dir = DIR.path_join("looks")
	avatar.user_id = USER
	wipe()
	var net: Node = root.get_node("Net")
	var t := FakeTransport.new([])
	net.use_transport(t.callable(), "https://example.test/v1", "user://test_c322_account.json")
	var config: Dictionary = Photo.read_config()
	verify(bool(config.get("upload_enabled", false)), "the shipped config turns the upload switch on (SEN-C-404)")
	var probe: Node = Photo.new()
	verify(probe.upload_enabled(), "with no test override a new client uploads by default")
	probe.free()
	Photo.upload_override = false
	verify(int(config.get("size_px", 0)) == 256 and int(config.get("upload_max_bytes", 0)) == 262144,
		"defaults: 256 px, 256 KiB (the server's limit)")

	# —— first start: the service under Avatar, a photo of the default look ——
	var photo: Node = Photo.service()
	verify(photo != null and photo.get_parent() == avatar and Photo.service() == photo, "one service, under Avatar")
	photo.dir = DIR
	photo.capture_override = fake_capture
	photo.load_saved()
	var shown: Array[Texture2D] = []
	photo.changed.connect(func(texture: Texture2D): shown.append(texture))
	await frames()
	await settle(photo)
	verify(photo.texture != null and photo.source() == "default", "first start: a photo of the default look")
	verify(FileAccess.file_exists(DIR.path_join("photo_%s.png" % USER)), "kept as a PNG in user://")
	verify(t.requests.is_empty(), "switch off: nothing sent")

	# —— the HUD avatar shows it at once ——
	var hud = load("res://scenes/ui_kit/ui_hud_avatar.gd").new()
	root.add_child(hud)
	verify(hud.shows_head(), "the HUD avatar shows the photo as it enters, no glyph")

	# —— a save: a new photo, followed by the HUD ——
	var look: AvatarConfig = avatar.load_outfit()
	var hair_slot: StringName = &""
	var other_part := ""
	for slot_def in avatar.slot_table.slots:
		for part in avatar.catalog.parts_for_slot(slot_def.slot_name):
			var id := str(part.id)
			if id != str(look.slots.get(slot_def.slot_name, "")):
				hair_slot = slot_def.slot_name
				other_part = id
				break
		if not other_part.is_empty(): break
	verify(not other_part.is_empty(), "a part to change the look with")
	look.slots[hair_slot] = other_part
	var before: Texture2D = photo.texture
	var hud_before: Texture2D = hud.portrait.texture
	shown.clear()
	avatar.save_outfit(look)
	await frames()
	await settle(photo)
	verify(photo.texture != before and shown.size() == 1, "Done saves the look: a new photo")
	verify(photo.source() == "saved" and str(photo._meta.outfit_key) == Photo.outfit_key(look), "the photo is of the saved look")
	verify(hud.portrait.texture != hud_before and hud.shows_head(), "the HUD avatar follows without a restart")
	verify(t.requests.is_empty(), "switch off: still nothing sent after a save")

	# —— restart: read from disk, no new photo for the same look ——
	var again: Node = fresh(net)
	verify(again.texture != null and again.png == photo.png, "a restart reads the photo from disk before it draws")
	root.add_child(again)
	await frames()
	await settle(again)
	verify(again.captures == 0 and again.png == photo.png, "same look after a restart: no new photo")
	again.queue_free()
	await frames(1)

	# —— switch off, signed in: no request at all ——
	sign_in(net, "acct-1")
	photo.sync()
	await settle(photo)
	verify(t.requests.is_empty() and not photo.upload_due(), "switch off and signed in: nothing sent or asked")

	# —— switch on: the upload fails once, then goes on the next sync ——
	Photo.upload_override = true
	verify(photo.upload_due(), "switch on: the saved look's photo is due for this account")
	t.responses.append({"error": "transport error: 4"})
	photo.sync()
	await settle(photo)
	verify(t.requests.size() == 1 and str(t.requests[0].method) == "PUT" and str(t.requests[0].url).ends_with("/users/me/avatar"),
		"PUT /users/me/avatar")
	var sent := Marshalls.base64_to_raw(str(t.requests[0].body.get("png_base64", "")))
	verify(sent == photo.png and sent.size() <= 262144, "the body is the PNG on disk, within the limit")
	verify(photo.upload_due(), "a failed upload stays due")
	var restarted: Node = fresh(net)
	verify(restarted.upload_due(), "still due after a restart")
	restarted.free()
	t.responses.append({"status": 200, "json": {"sha256": Photo._sha(photo.png), "bytes": photo.png.size()}})
	photo.sync()
	await settle(photo)
	verify(t.requests.size() == 2 and not photo.upload_due(), "the next sync sends it again; the server has it")
	photo.sync()
	await settle(photo)
	verify(t.requests.size() == 2, "nothing more to send")

	# —— another account on this device gets it too ——
	sign_in(net, "acct-2")
	verify(photo.upload_due(), "another account: due again")
	t.responses.append({"status": 200, "json": {"sha256": Photo._sha(photo.png)}})
	net.account_changed.emit(true)
	await frames()
	await settle(photo)
	verify(t.requests.size() == 3 and not photo.upload_due(), "signing in sends it for that account")

	# —— a new device: no saved look, the account's photo comes from the server ——
	avatar.user_id = OTHER_USER
	var device: Node = fresh(net)
	verify(device.texture == null, "the new device has no photo yet")
	var remote := fake_capture(avatar.slot_table.default_config() as AvatarConfig)
	remote.fill(Color(0.1, 0.2, 0.9, 1.0))
	t.responses.append({"status": 200, "json": {"png_base64": Marshalls.raw_to_base64(remote.save_png_to_buffer()), "sha256": "x"}})
	var fetched: Array[Texture2D] = []
	device.changed.connect(func(texture: Texture2D): fetched.append(texture))
	root.add_child(device)
	await frames(4)
	await settle(device)
	verify(t.requests.size() == 4 and str(t.requests[3].method) == "GET" and str(t.requests[3].url).ends_with("/users/me/avatar"),
		"the new device asks for the account's photo")
	verify(device.source() == "remote" and fetched.size() >= 1 and _near(device.texture.get_image().get_pixel(10, 10), Color(0.1, 0.2, 0.9, 1.0)),
		"and shows it")
	verify(not device.upload_due(), "a photo from the server is not sent back")
	device.sync()
	await settle(device)
	verify(t.requests.size() == 4, "asked once per account")
	# —— another account on that device: the previous account's picture is not shown for it ——
	sign_in(net, "acct-3")
	fetched.clear()
	t.responses.append({"status": 404, "json": {"code": "NO_AVATAR"}})
	device.sync()
	await settle(device)
	verify(fetched.size() >= 2 and fetched[0] == null, "another account: the previous account's picture is dropped at once")
	verify(device.source() == "default" and device.texture != null
		and not _near(device.texture.get_image().get_pixel(10, 10), Color(0.1, 0.2, 0.9, 1.0)),
		"the look worn here is photographed instead")
	verify(t.requests.size() == 5 and str(t.requests[4].method) == "GET", "and that account's own picture is asked for")
	device.queue_free()
	await frames(1)

	# —— a new device with the switch off: nothing asked ——
	wipe()
	Photo.upload_override = false
	var quiet: Node = fresh(net)
	root.add_child(quiet)
	await frames(4)
	await settle(quiet)
	verify(t.requests.size() == 5 and quiet.source() == "default", "switch off on a new device: nothing asked, the default look's photo")
	quiet.queue_free()
	await frames(1)

	# —— SEN-C-552: a look whose on-demand pack is not here is photographed only once the pack comes ——
	var repo_was: ContentRepo = avatar.loader.content_repo
	var packs := PackRepo.new()
	avatar.loader.content_repo = packs
	var pack_part := ""
	for id in avatar.catalog.all_ids():
		var meta = avatar.catalog.part(str(id))
		if meta.unreleased and not meta.npc_only and avatar.slot_table.slot(meta.slot) != null:
			pack_part = str(id)
			break
	verify(not pack_part.is_empty(), "an on-demand pack part to wear")
	var pack_meta = avatar.catalog.part(pack_part)
	var pack_look: AvatarConfig = avatar.load_outfit()
	pack_look.slots[pack_meta.slot] = pack_part
	var png_before: PackedByteArray = photo.png
	var key_before := str(photo._meta.get("outfit_key", ""))
	shown.clear()
	photo.take(pack_look)
	await frames(4)
	await settle(photo)
	verify(photo.png == png_before and str(photo._meta.get("outfit_key", "")) == key_before and shown.is_empty(),
		"its pack not here: no photo of the stand-in, the one there is stays")
	verify(photo.held != null and packs.asked.has(pack_meta.pack), "the look waits for its pack, which is asked for")
	packs.mounted[pack_meta.pack] = true
	avatar.loader.pack_ready.emit(pack_meta.pack)
	await frames(4)
	await settle(photo)
	verify(photo.held == null and str(photo._meta.get("outfit_key", "")) == Photo.outfit_key(pack_look) and shown.size() == 1,
		"the pack came: the look is photographed")
	avatar.loader.content_repo = repo_was

	# —— SEN-C-562: another account signed in on this phone: its own photo, never the previous account's ——
	Photo.upload_override = false
	var store_was: String = avatar.store.base_dir
	avatar.store.base_dir = DIR.path_join("outfits")
	var slow := [false]
	var plain_capture: Callable = photo.capture_override
	# A photo still being taken for the first account when the other one signs in.
	photo.capture_override = func(config: AvatarConfig) -> Image:
		if slow[0]: await frames(6)
		return fake_capture(config)
	var other_look: AvatarConfig = avatar.slot_table.default_config()
	other_look.slots[&"cloth"] = ""
	for meta in avatar.catalog.parts_for_slot(&"cloth"):
		if not meta.unreleased and meta.id != str(avatar.slot_table.default_config().slots[&"cloth"]):
			other_look.slots[&"cloth"] = meta.id
			break
	slow[0] = true
	photo.take(other_look)
	await frames(1)
	shown.clear()
	var kept_keys: Array[String] = []
	var keep_key := func(_texture: Texture2D): kept_keys.append(str(photo._meta.get("outfit_key", "")))
	photo.changed.connect(keep_key)
	avatar.use_account(SWITCH_USER)
	await frames(10)
	await settle(photo)
	slow[0] = false
	photo.changed.disconnect(keep_key)
	var switched_key: String = Photo.outfit_key(avatar.load_outfit())
	verify(photo._user == SWITCH_USER and str(photo._meta.get("outfit_key", "")) == switched_key and photo.source() == "default",
		"another account: a photo of its own look (the default one here)")
	verify(shown.size() >= 2 and shown[0] == null, "the previous account's photo goes at once")
	verify(not kept_keys.has(Photo.outfit_key(other_look)) and kept_keys.has(switched_key),
		"the first account's photo being taken is not kept for the other")
	avatar.use_account(USER)
	await frames(4)
	await settle(photo)
	verify(photo._user == USER and str(photo._meta.get("outfit_key", "")) == Photo.outfit_key(avatar.load_outfit()),
		"back to the first account: a photo of its look again")
	photo.capture_override = plain_capture
	avatar.store.base_dir = store_was
	avatar.user_id = USER

	# —— a round copy for the round frame keeps the photo square ——
	var round: Texture2D = Photo.round_texture(photo.texture)
	verify(round.get_image().get_pixel(0, 0).a < 0.01 and photo.texture.get_image().get_pixel(0, 0).a > 0.99,
		"the HUD's copy is cut round; the photo stays square")

	hud.queue_free()
	Photo.upload_override = null
	avatar.user_id = USER
	wipe()
	avatar.user_id = user_was
	avatar.store.base_dir = looks_was
	_remove_tree(DIR)
	await frames()
	print("AVATAR_PHOTO checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

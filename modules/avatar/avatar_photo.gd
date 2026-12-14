class_name AvatarPhoto
extends Node
## SEN-C-322: the player's avatar picture. When the dressing room saves an outfit (Avatar.outfit_saved) the saved look is
## posed in an offscreen SubViewport and photographed head-and-shoulders from the front — the same stage, light and
## framing as the HUD avatar's live portrait (AvatarFocusButton) — and kept as a PNG in user://avatar. The dynamic farm's
## HUD avatar, the map's account chip and the avatar standing on the home on the map show it; at the next start it is
## read straight from disk, so no generic glyph shows first.
##
## Only the dynamic farm creates this (AvatarPhoto.service(), a child of the Avatar autoload): the P0 package never does,
## so its saves take no photo.
##
## Server copy (accounts only): with `upload_enabled` (assets/avatar/portrait_photo.json, on since SEN-C-404 once the
## privacy text of SEN-C-323 was out) a photo of a saved look is sent after the save (PUT /users/me/avatar) and, if that fails, again at
## the next start or sign-in, until the server has this exact picture for the signed-in account. A device with no saved
## look of its own (a new phone) takes the account's picture from the server instead (GET /users/me/avatar). While the
## switch is off this sends and asks nothing.
##
## Files, per Avatar.user_id: photo_<id>.png and photo_<id>.json ({outfit_key, source: saved | default | remote,
## uploaded: {account user_id: sha256 of the PNG}, account: whose server picture a `remote` one is}). Signing in to
## another account drops a `remote` picture of the previous one before anything else.

signal changed(texture: Texture2D)
## A sync with the server finished: what it did ("uploaded", "fetched", "none", or an error code).
signal synced(result: String)

const CONFIG := "res://assets/avatar/portrait_photo.json"
const NODE_NAME := "Photo"

## Tests: overrides the config's upload switch when not null.
static var upload_override: Variant = null

var cfg := {}
var dir := "user://avatar"
## The current photo, or null before the first one.
var texture: Texture2D
## The photo's PNG bytes (what is uploaded).
var png := PackedByteArray()
## Tests: `func(config: AvatarConfig) -> Image` taken instead of rendering (headless has no renderer).
var capture_override := Callable()
## Tests: the Net autoload (or a stand-in with `account` and `client`).
var net: Node
var captures := 0
## SEN-C-552: the look waiting for its packs before it is photographed (take), or null.
var held: AvatarConfig

var _meta := {}
var _user := ""
var _capturing := false
var _wanted: AvatarConfig
var _syncing := false
var _sync_again := false
var _fetched_for := {}

## The one photo service, created under the Avatar autoload on first use (null without Avatar).
static func service() -> AvatarPhoto:
	var tree := Engine.get_main_loop() as SceneTree
	var avatar := tree.root.get_node_or_null("Avatar") if tree != null else null
	if avatar == null: return null
	var existing := avatar.get_node_or_null(NODE_NAME) as AvatarPhoto
	if existing != null: return existing
	var photo := AvatarPhoto.new()
	photo.name = NODE_NAME
	photo.load_saved()
	avatar.add_child(photo)
	return photo

## The Avatar autoload, looked up at run time (this script may compile before autoloads exist, as in --script tests).
static func _avatar() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Avatar") if tree != null else null

static func read_config() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG)) if FileAccess.file_exists(CONFIG) else null
	return parsed if parsed is Dictionary else {}

func _init() -> void:
	cfg = read_config()

func _ready() -> void:
	if net == null: net = get_node_or_null("/root/Net")
	_avatar().outfit_saved.connect(_on_outfit_saved)
	if net != null and net.has_signal("account_changed"): net.account_changed.connect(_on_account_changed)
	_refresh.call_deferred()

func upload_enabled() -> bool:
	return bool(upload_override) if upload_override != null else bool(cfg.get("upload_enabled", false))

## Reads this user's photo from disk (no rendering): the texture is there before anything draws.
func load_saved() -> void:
	_user = str(_avatar().user_id)
	_meta = {}
	texture = null
	png = PackedByteArray()
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(_meta_path())) if FileAccess.file_exists(_meta_path()) else null
	if meta is Dictionary: _meta = meta
	if not FileAccess.file_exists(_png_path()): return
	var bytes := FileAccess.get_file_as_bytes(_png_path())
	var image := Image.new()
	if bytes.is_empty() or image.load_png_from_buffer(bytes) != OK or image.is_empty(): return
	png = bytes
	texture = ImageTexture.create_from_image(image)

## The look a photo shows: the slots, sorted, hashed.
static func outfit_key(config: AvatarConfig) -> String:
	var keys: Array = config.slots.keys().map(func(k): return String(k))
	keys.sort()
	var parts := PackedStringArray()
	for k in keys: parts.append("%s=%s" % [k, String(config.slots.get(StringName(k), config.slots.get(k, "")))])
	return "|".join(parts).sha256_text()

func source() -> String: return str(_meta.get("source", ""))

## Start: a photo missing or of another look than the saved one is taken again; then the server copy is synced.
func _refresh() -> void:
	if _user != str(_avatar().user_id): follow_user()
	var config: AvatarConfig = _avatar().load_outfit()
	if texture == null or str(_meta.get("outfit_key", "")) != outfit_key(config): await take(config)
	sync()

func _on_outfit_saved(config: AvatarConfig) -> void:
	# SEN-C-562: another account signed in (Avatar.use_account): its own photo, not the previous account's.
	if _user != str(_avatar().user_id): follow_user()
	# A look taken from the server or another account's that this photo already shows is not taken again.
	if not (_avatar().restoring and texture != null and str(_meta.get("outfit_key", "")) == outfit_key(config)
			and source() == _source_for_saved()):
		await take(config)
	sync()

## SEN-C-562: Avatar.user_id changed: that user's photo from disk (or none: the places show their stand-in until it is
## taken); a look of the previous user waiting for its packs is dropped.
func follow_user() -> void:
	held = null
	load_saved()
	changed.emit(texture)

## A photo of the saved look: "saved" for the account's own look, "default" for the default or an unconfirmed one
## (Avatar.has_own_outfit), which is not sent (upload_due) and gives way to the account's server picture (sync).
func _source_for_saved() -> String:
	return "saved" if _avatar().has_own_outfit() else "default"

func _on_account_changed(signed_in: bool) -> void:
	if signed_in: sync()

## Photographs `config` and keeps it. A save while a photo is being taken is photographed right after.
## SEN-C-552: a look with an on-demand part whose pack is not here yet is not photographed (its slot would show the
## stand-in, and the server's picture would be replaced by it): the photo waits for the pack (held), the one there is
## stays meanwhile, and the look is taken once its packs are all here.
func take(config: AvatarConfig) -> void:
	_wanted = config.duplicate_config()
	if _capturing: return
	_capturing = true
	while _wanted != null:
		var wanted := _wanted
		_wanted = null
		held = null
		var missing := missing_parts(wanted)
		if not missing.is_empty():
			_hold(wanted, missing)
			continue
		var user := _user
		var image: Image = await _capture(wanted)
		# SEN-C-562: taken for the previous user while another signed in: not this one's photo.
		if image == null or image.is_empty() or user != _user: continue
		image.convert(Image.FORMAT_RGBA8)
		_store(image, outfit_key(wanted), _source_for_saved())
	_capturing = false

func capturing() -> bool: return _capturing

## The look's on-demand parts whose packs are not mounted (PartLoader.is_available), by id.
func missing_parts(config: AvatarConfig) -> Array[String]:
	var missing: Array[String] = []
	var loader = _avatar().loader
	if loader == null: return missing
	for slot in config.slots:
		var id := String(config.slots[slot])
		if id != "" and not missing.has(id) and not loader.is_available(id): missing.append(id)
	return missing

## Waits for the packs of `config`'s missing parts (asked for here too; the loader asks once however many ask).
func _hold(config: AvatarConfig, missing: Array[String]) -> void:
	held = config
	var loader = _avatar().loader
	if not loader.pack_ready.is_connected(_on_pack_ready): loader.pack_ready.connect(_on_pack_ready)
	for id in missing: loader.fetch(id)

## A pack came: the held look is photographed once all its parts are here (then the server copy is synced).
func _on_pack_ready(_pack: String) -> void:
	if held == null or not missing_parts(held).is_empty(): return
	var config := held
	held = null
	await take(config)
	sync()

func _capture(config: AvatarConfig) -> Image:
	if capture_override.is_valid(): return await capture_override.call(config)
	if DisplayServer.get_name() == "headless": return null
	return await _render(config)

## The HUD avatar's stage (AvatarFocusButton._create_stage / _render_portrait), its own and freed after the photo.
func _render(config: AvatarConfig) -> Image:
	var side := int(cfg.get("size_px", 256))
	var cam: Dictionary = cfg.get("camera", {})
	var light: Dictionary = cfg.get("light", {})
	var viewport := SubViewport.new()
	viewport.size = Vector2i(side, side)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.handle_input_locally = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_2X if int(cfg.get("msaa", 2)) >= 2 else Viewport.MSAA_DISABLED
	add_child(viewport)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(str(light.get("ambient", "edf0ff")))
	environment.environment.ambient_light_energy = float(light.get("ambient_energy", 0.72))
	viewport.add_child(environment)
	var sun := DirectionalLight3D.new()
	var rot: Array = light.get("sun_rotation_deg", [-32, -28, 0])
	sun.rotation_degrees = Vector3(float(rot[0]), float(rot[1]), float(rot[2]))
	sun.light_energy = float(light.get("sun_energy", 0.95))
	viewport.add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.near = 0.02
	camera.far = 6
	viewport.add_child(camera)
	camera.make_current()
	# Untyped: AvatarRig's loader names the AppRouter autoload, which a --script test's own compile precedes.
	var rig = _avatar().create_rig()
	rig.set_meta(&"avatar_finish", &"room")
	for child in rig.get_children():
		if child is RigActivity:
			rig.remove_child(child)
			child.free()
	viewport.add_child(rig)
	rig.apply_config(config)
	while rig.is_busy(): await get_tree().process_frame
	rig.play_motion("idle")
	var animation: AnimationPlayer = rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if animation: animation.pause()
	await get_tree().process_frame
	var head := Vector3(0, 1.15, 0)
	if rig.skeleton:
		var bone: int = rig.skeleton.find_bone("Head_M")
		if bone >= 0: head = rig.skeleton.get_bone_global_pose(bone).origin
	var bounds := DressingCamera.merged_aabb(rig)
	camera.size = clampf(bounds.end.y - head.y + float(cam.get("head_margin_m", 0.55)),
		float(cam.get("size_min_m", 0.88)), float(cam.get("size_max_m", 1.35)))
	var focus := head + Vector3.UP * (camera.size * 0.5 - float(cam.get("focus_drop_m", 0.40)))
	camera.position = focus + Vector3(0, float(cam.get("lift_m", 0.02)), float(cam.get("distance_m", 2.4)))
	camera.look_at(focus, Vector3.UP)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	remove_child(viewport)
	viewport.free()
	captures += 1
	return image

func _store(image: Image, key: String, from: String, uploaded := {}, account := "") -> void:
	var bytes := image.save_png_to_buffer()
	if bytes.is_empty(): return
	if DirAccess.make_dir_recursive_absolute(dir) not in [OK, ERR_ALREADY_EXISTS]: return
	if not _write(_png_path(), bytes): return
	png = bytes
	_meta = {"outfit_key": key, "source": from, "uploaded": uploaded}
	if not account.is_empty(): _meta["account"] = account
	_write(_meta_path(), JSON.stringify(_meta, "\t").to_utf8_buffer())
	texture = ImageTexture.create_from_image(image)
	changed.emit(texture)

## Written beside and renamed over, so a crash never leaves half a PNG.
func _write(path: String, bytes: PackedByteArray) -> bool:
	var temp := path + ".tmp"
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null: return false
	var ok := f.store_buffer(bytes)
	f.flush()
	ok = ok and f.get_error() == OK
	f.close()
	return ok and AccountSession.commit_temp(temp, path)

func _png_path() -> String: return dir.path_join("photo_%s.png" % _safe(_user))
func _meta_path() -> String: return dir.path_join("photo_%s.json" % _safe(_user))
static func _safe(id: String) -> String: return id.replace("/", "_").replace("\\", "_").replace(":", "_")

## Whether the server still needs this photo for the signed-in account.
func upload_due() -> bool:
	var account_id := _account_id()
	if not upload_enabled() or account_id.is_empty() or png.is_empty() or source() != "saved": return false
	if png.size() > int(cfg.get("upload_max_bytes", 262144)): return false
	var uploaded: Dictionary = _meta.get("uploaded", {})
	return str(uploaded.get(account_id, "")) != _png_sha()

## Brings the server copy in line, when the switch is on and an account is signed in: uploads a saved look's photo the
## server does not have yet; on a device with no saved look, takes the account's photo from the server once.
## Does nothing at all with the switch off.
func sync() -> void:
	if not upload_enabled() or net == null: return
	if _syncing:
		_sync_again = true
		return
	_syncing = true
	var result := "none"
	while true:
		_sync_again = false
		while _capturing: await get_tree().process_frame
		var account_id := _account_id()
		if account_id.is_empty(): break
		# Another account's picture from the server is not this one's: back to the look worn here first.
		if source() == "remote" and str(_meta.get("account", "")) != account_id: await _drop_remote()
		if upload_due(): result = await _upload(account_id)
		elif source() != "saved" and not _fetched_for.has(account_id): result = await _fetch(account_id)
		if not _sync_again: break
	_syncing = false
	synced.emit(result)

func _upload(account_id: String) -> String:
	var sent := png
	var r: ApiClient.Response = await net.client.request("PUT", "/users/me/avatar", {"png_base64": Marshalls.raw_to_base64(sent)})
	if not r.is_success(): return r.error if not r.ok else str(r.json.get("code", r.status))
	var sha := _sha(sent)
	if str(r.json.get("sha256", "")) != sha or _account_id() != account_id: return "MISMATCH"
	# A newer photo taken meanwhile stays due.
	if _sha(png) == sha:
		var uploaded: Dictionary = _meta.get("uploaded", {})
		uploaded[account_id] = sha
		_meta["uploaded"] = uploaded
		_write(_meta_path(), JSON.stringify(_meta, "\t").to_utf8_buffer())
	return "uploaded"

func _fetch(account_id: String) -> String:
	var r: ApiClient.Response = await net.client.request("GET", "/users/me/avatar")
	if r.ok and (r.is_success() or r.status == 404): _fetched_for[account_id] = true
	if not r.is_success(): return r.error if not r.ok else str(r.json.get("code", r.status))
	# A look saved here meanwhile wins over the server's older picture.
	if source() == "saved" or _account_id() != account_id: return "none"
	var bytes := Marshalls.base64_to_raw(str(r.json.get("png_base64", "")))
	var image := Image.new()
	if bytes.is_empty() or image.load_png_from_buffer(bytes) != OK or image.is_empty(): return "INVALID_IMAGE"
	image.convert(Image.FORMAT_RGBA8)
	_store(image, outfit_key(_avatar().load_outfit()), "remote", {account_id: _sha(image.save_png_to_buffer())}, account_id)
	return "fetched"

## Forgets a picture taken from the server for another account and photographs the look worn on this device.
## Until that photo exists (or where nothing renders) the places show their stand-in (`changed` with null).
func _drop_remote() -> void:
	for path in [_png_path(), _meta_path()]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_meta = {}
	texture = null
	png = PackedByteArray()
	changed.emit(null)
	await take(_avatar().load_outfit())

func _account_id() -> String:
	if net == null or net.account == null or not net.account.signed_in(): return ""
	return str(net.account.user_id)

func _png_sha() -> String: return _sha(png)

static func _sha(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()

## A round copy for a round frame (the HUD avatar's look until now): the photo itself stays square.
static func round_texture(source_texture: Texture2D) -> Texture2D:
	if source_texture == null: return null
	var image := source_texture.get_image()
	if image == null or image.is_empty(): return source_texture
	image = image.duplicate()
	_round(image)
	return ImageTexture.create_from_image(image)

## AvatarFocusButton._round_portrait's cut (a 1.5 px soft edge), here so this script names no class that needs an
## autoload to compile.
static func _round(picture: Image) -> void:
	picture.convert(Image.FORMAT_RGBA8)
	var bytes := picture.get_data()
	var middle := Vector2(picture.get_size()) * 0.5
	var radius := minf(middle.x, middle.y)
	for y in picture.get_height():
		for x in picture.get_width():
			var opacity := clampf((radius - Vector2(x + 0.5, y + 0.5).distance_to(middle)) / 1.5, 0.0, 1.0)
			var index := (y * picture.get_width() + x) * 4 + 3
			bytes[index] = roundi(float(bytes[index]) * opacity)
	picture.set_data(picture.get_width(), picture.get_height(), false, Image.FORMAT_RGBA8, bytes)

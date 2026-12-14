extends SceneTree
## SEN-C-824 desktop pictures (script render under xvfb, not device evidence): the voice team's faces with each player's
## own avatar picture. Three looks are photographed by the real AvatarPhoto renderer (as tools/dev/dynamic_farm/
## avatar_photo_shots.gd); the first two are Leo's and Mia's pictures, served by a scripted server (test_voice_team.gd's
## stand-ins: GET /parcels/voice/team/avatar/<handle> answers their PNGs), the third stays this phone's own photo. Tom has
## none. The product's FriendsPage (team zone) and VoiceTeamUi.InviteCard draw them.
##   xvfb-run -a -s "-screen 0 1080x2400x24" godot --path <project> --resolution 1080x2400 \
##     --script res://tools/dev/dynamic_farm/c824_voice_faces_shots.gd -- <empty out dir>
## Writes c824_before_team_zone.png (the pictures off: every face the stand-in, as before this card),
## c824_after_team_zone.png, c824_after_invite_card.png, c824_look<N>.png (the photos) and prints C824_SHOTS lines.
const T := "res://tests/dynamic_farm/test_voice_team.gd"
const ME := "player-me"
const LEO := "aaaa1111aaaa1111"
const MIA := "bbbb2222bbbb2222"
const TOM := "cccc3333cccc3333"

var out := ""
var status := {}
var pngs := {}

func _initialize() -> void:
	_run.call_deferred()

func _frames(n := 3) -> void:
	for i in n: await process_frame

func _until(done: Callable) -> void:
	while not done.call(): await process_frame

func _me() -> String: return ("p0-online/" + ME).sha256_text().substr(0, 16)

func _shot(file: String) -> void:
	await _frames(8)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := out.path_join(file)
	img.save_png(path)
	print("C824_SHOTS %s %dx%d" % [path, img.get_width(), img.get_height()])

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ProjectSettings.globalize_path("user://c824_voice_faces_shots")
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(240).timeout.connect(func():
		push_error("c824 shots timed out")
		quit(1))
	TranslationServer.set_locale("en")
	# ---- three looks photographed by the real renderer
	var avatar: Node = root.get_node("Avatar")
	avatar.user_id = "c824_shots"
	var Photo: GDScript = load("res://modules/avatar/avatar_photo.gd")
	var photo: Node = Photo.service()
	photo.dir = out.path_join("user_avatar")
	photo.load_saved()
	await _until(func(): return not photo.capturing() and photo.texture != null)
	var looks: Array = [{"hairHat": 3, "cloth": 5}, {"hairHat": 1, "cloth": 2, "shoes": 4}, {}]
	var owners := [LEO, MIA, _me()]
	for i in looks.size():
		var config: AvatarConfig = avatar.slot_table.default_config()
		for slot in looks[i]:
			var parts: Array = avatar.catalog.parts_for_slot(StringName(slot))
			if parts.size() > int(looks[i][slot]): config.slots[StringName(slot)] = str(parts[int(looks[i][slot])].id)
		var before: int = photo.captures
		avatar.save_outfit(config)
		await _until(func(): return photo.captures > before and not photo.capturing())
		pngs[owners[i]] = photo.png.duplicate()
		var f := FileAccess.open(out.path_join("c824_look%d.png" % (i + 1)), FileAccess.WRITE)
		f.store_buffer(photo.png)
		f.close()
		print("C824_SHOTS look%d for %s: %d bytes sha256 %s" % [i + 1, owners[i], photo.png.size(), Photo._sha(photo.png)])

	# ---- the voice team on a scripted server
	var tests: GDScript = load(T)
	var consts := tests.get_script_constant_map()
	var Api: GDScript = load("res://modules/dynamic_farm/parcel_voice_team_api.gd")
	var Team: GDScript = load("res://modules/dynamic_farm/parcel_voice_team.gd")
	var Ui: GDScript = load("res://scenes/dynamic_farm/voice_team_ui.gd")
	var FriendsPage: GDScript = load("res://scenes/dynamic_farm/friends_page.gd")
	var age: GDScript = load("res://modules/dynamic_farm/age_gate.gd")
	age.record_path = "user://c824_voice_faces_shots_age.json"
	age.keep(true)
	status = {"ok": true, "available": true, "max": 8, "team": null, "invites": [], "age_ok": true, "age_gate": true, "voice_banned_until": null}
	var fr: Node = consts.FakeFriends.new()
	fr.friends = [{"handle": LEO, "name": "Leo"}, {"handle": MIA, "name": "Mia"}, {"handle": TOM, "name": "Tom"}]
	fr.online = {LEO: true, MIA: true, TOM: true}
	root.add_child(fr)
	var v: Node = consts.FakeVoice.new()
	root.add_child(v)
	var t: Node = Team.new()
	t.net = consts.FakeNet.new()
	t.friends = fr
	t.voice = v
	var asked: Array = []
	var a: RefCounted = Api.new()
	a.request = func(_m: String, path: String, _b) -> Dictionary:
		if path == "/parcels/voice/team": return {"ok": true, "status": 200, "json": status}
		var prefix := "/parcels/voice/team/avatar/"
		if path.begins_with(prefix):
			var h := path.substr(prefix.length())
			asked.append(h)
			if pngs.has(h) and h != _me():
				return {"ok": true, "status": 200, "json": {"ok": true, "handle": h, "png_base64": Marshalls.raw_to_base64(pngs[h]),
					"sha256": Photo._sha(pngs[h])}}
			return {"ok": false, "status": 404, "json": {"ok": false, "code": "NO_AVATAR"}}
		return {"ok": true, "status": 200, "json": {"ok": true}}
	t.api = a
	t.mutes_path = "user://c824_voice_faces_shots_mutes_%s.json"
	root.add_child(t)
	await _frames()
	var members := []
	for h in [_me(), LEO, MIA, TOM]:
		members.append({"handle": h, "name": {LEO: "Leo", MIA: "Mia", TOM: "Tom"}.get(h, "Me"),
			"avatar": Photo._sha(pngs[h]) if pngs.has(h) else null})
	var tm := {"id": "0123456789abcdef", "leader": _me(), "max": 8, "members": members}
	status.team = tm

	# before: the pictures off (as before this card: no picture reached the faces)
	var keep_fetch: Callable = t.pictures.fetch
	var keep_own: Callable = t.pictures.own
	t.pictures.fetch = Callable()
	t.pictures.own = Callable()
	fr.social.message.emit({"t": "team", "id": tm.id, "leader": tm.leader, "members": tm.members, "max": 8})
	await _frames()
	var page: Control = FriendsPage.new(fr, 24.0, 0.0, 0, t)
	page.theme = UiKit.theme()
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _shot("c824_before_team_zone.png")
	page.queue_free()
	await _frames()

	# after: the product's pictures
	t.pictures.fetch = keep_fetch
	t.pictures.own = keep_own
	t.pictures.clear()
	page = FriendsPage.new(fr, 24.0, 0.0, 0, t)
	page.theme = UiKit.theme()
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(6)
	var zone: Control = page.get("zone")
	for h in [_me(), LEO, MIA, TOM]:
		var face: Control = zone.call("face", h)
		print("C824_SHOTS team zone %s picture=%s" % [h, face != null and face.get("face").picture != null])
	await _shot("c824_after_team_zone.png")

	# the invite card over the page (Leo invites; the team's faces: Leo, Mia, Tom)
	t.push_host(page, func() -> float: return 88.0)
	var exp := int(Time.get_unix_time_from_system() * 1000.0) + 60000
	fr.social.message.emit({"t": "team_invite", "team": "fedcba9876543210", "from": LEO, "name": "Leo", "expires": exp,
		"members": [{"handle": LEO, "name": "Leo", "avatar": Photo._sha(pngs[LEO])}, {"handle": MIA, "name": "Mia", "avatar": Photo._sha(pngs[MIA])},
			{"handle": TOM, "name": "Tom", "avatar": null}]})
	await _frames(6)
	var card: Control = t.invite_card()
	if card != null:
		for face in card.get("_faces"): print("C824_SHOTS invite card %s picture=%s" % [face.handle, face.picture != null])
	await _shot("c824_after_invite_card.png")
	print("C824_SHOTS asked=%s renderer=%s adapter=%s" % [asked, RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()])
	quit(0)

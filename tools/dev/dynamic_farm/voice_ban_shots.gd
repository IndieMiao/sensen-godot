extends SceneTree
## SEN-C-706 desktop pictures of the voice ban (design SEN-C-540 v2 figure 5A, 5B): the Friends page's team zone with
## `Mic off` and its lock, and a scene's team pill and mic key with the lock badge, drawn by the product's FriendsPage
## and VoiceTeamUi.SceneRow on test_voice_team.gd's stand-ins (a scripted server, friends service and voice session; no
## socket, no real server). The scene behind the row is a flat ground colour, not a farm. Not device evidence.
##   xvfb-run -s "-screen 0 1080x2400x24" godot --path <project> --resolution 1080x2400 --rendering-driver opengl3 \
##     --script res://tools/dev/dynamic_farm/voice_ban_shots.gd -- <empty out dir>
## Writes c706_5a_team_zone_banned.png and c706_5b_scene_key_banned.png (the window's pixels) and prints VOICE_BAN_SHOTS lines.
const T := "res://tests/dynamic_farm/test_voice_team.gd"
const ME := "player-me"
const LEO := "aaaa1111aaaa1111"

var out := ""
var status := {}

func _initialize() -> void:
	_run.call_deferred()

func _frames(n := 3) -> void:
	for i in n: await process_frame

func _me() -> String: return ("p0-online/" + ME).sha256_text().substr(0, 16)

func _shot(file: String) -> void:
	await _frames(6)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := out.path_join(file)
	img.save_png(path)
	print("VOICE_BAN_SHOTS %s %dx%d" % [path, img.get_width(), img.get_height()])

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ProjectSettings.globalize_path("user://c706_voice_ban_shots")
	DirAccess.make_dir_recursive_absolute(out)
	TranslationServer.set_locale("en")
	var tests: GDScript = load(T)
	var consts := tests.get_script_constant_map()
	var Api: GDScript = load("res://modules/dynamic_farm/parcel_voice_team_api.gd")
	var Team: GDScript = load("res://modules/dynamic_farm/parcel_voice_team.gd")
	var Ui: GDScript = load("res://scenes/dynamic_farm/voice_team_ui.gd")
	var FriendsPage: GDScript = load("res://scenes/dynamic_farm/friends_page.gd")
	var age: GDScript = load("res://modules/dynamic_farm/age_gate.gd")
	age.record_path = "user://c706_voice_ban_shots_age.json"
	age.keep(true)
	status = {"ok": true, "available": true, "max": 8, "team": null, "invites": [], "age_ok": true, "age_gate": true,
		"voice_banned_until": int(Time.get_unix_time_from_system() * 1000.0) + 3600000}
	var f: Node = consts.FakeFriends.new()
	f.friends = [{"handle": LEO, "name": "Leo"}, {"handle": "bbbb2222bbbb2222", "name": "Mia"}]
	f.online = {LEO: true, "bbbb2222bbbb2222": true}
	root.add_child(f)
	var v: Node = consts.FakeVoice.new()
	root.add_child(v)
	var t: Node = Team.new()
	t.net = consts.FakeNet.new()
	t.friends = f
	t.voice = v
	var a: RefCounted = Api.new()
	a.request = func(_m: String, path: String, _b) -> Dictionary:
		return {"ok": true, "status": 200, "json": status if path == "/parcels/voice/team" else {"ok": true}}
	t.api = a
	t.mutes_path = "user://c706_voice_ban_shots_mutes_%s.json"
	root.add_child(t)
	await _frames()
	var tm := {"id": "0123456789abcdef", "leader": _me(), "max": 8,
		"members": [{"handle": _me(), "name": "Me"}, {"handle": LEO, "name": "Leo"}]}
	status.team = tm
	f.social.message.emit({"t": "team", "id": tm.id, "leader": tm.leader, "members": tm.members, "max": 8})
	await _frames()
	f.social.message.emit({"t": "voice_changed"})
	await _frames()
	v.can_speak = false   # the listen-only grant of a ban (SEN-C-638)
	t.changed.emit()
	await _frames()
	print("VOICE_BAN_SHOTS banned=%s can_speak=%s" % [t.banned(), t.can_speak()])
	var logical := root.get_visible_rect().size

	# 5A: the Friends page's team zone
	var page: Control = FriendsPage.new(f, 24.0, 0.0, 0, t)
	page.theme = UiKit.theme()
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames()
	var mic: Control = page.get("zone").get("mic")
	print("VOICE_BAN_SHOTS 5A look=%s icon=%s" % [mic.get("look"), (mic.get("icon_tex") as Resource).resource_path])
	await _shot("c706_5a_team_zone_banned.png")
	page.queue_free()

	# 5B: the scene row under a place chip, on a flat ground colour
	var canvas := ColorRect.new()
	canvas.color = Color("E9B877")
	canvas.size = logical
	canvas.theme = UiKit.theme()
	root.add_child(canvas)
	var chip := Panel.new()
	chip.position = Vector2(logical.x - 12.0 - 148.0, 60)
	chip.size = Vector2(148, 30)
	canvas.add_child(chip)
	var row: Control = Ui.SceneRow.new(t, chip)
	canvas.add_child(row)
	await _frames()
	var key: Control = row.get("key")
	print("VOICE_BAN_SHOTS 5B look=%s key=%s size=%s" % [key.get("look"), key.get_global_rect(), key.size])
	await _shot("c706_5b_scene_key_banned.png")
	quit(0)

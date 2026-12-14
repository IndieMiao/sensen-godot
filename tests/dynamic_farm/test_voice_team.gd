extends SceneTree
## SEN-C-542: the dynamic farm's voice team on the client (design SEN-C-540 D-1453 figures 1, 2, 3 and 5; the owner's
## SEN-Q-871 approve_all), headless on a scripted server (ParcelVoiceTeamApi.request), a stand-in friends service and a
## stand-in voice session:
## - ParcelVoiceTeamApi: the paths and bodies, the status read and checked, 503 as off, refusals' codes, `Offensive chat`
##   sent as `other`;
## - ParcelVoiceTeam: nothing shows with the server's voice off, the plugin missing or the age page failed; the age answer
##   sent once when the server has none; a team of two joins the voice room listening (mutes set again), leaving drops
##   it; invite icons (leader / not in a team only, waiting, full), refusals' lines; pushes (`team`, `team_invite`,
##   `voice_changed`); background → `Voice paused` and Reconnect; the ban's line;
## - the invite card (2B): Join, Not now, `Switch teams?` (2C);
## - the Friends page (1A–1G, 5E–5G): the team zone and the list moved 158 down, the invite icon, the member menu, the
##   report drawer's voice reasons none chosen, the Block card's team line, the microphone's explanation (5D);
## - the scene row (3A–3C, 5B): only in a team, its count, the key's looks, the pill's tap, the toast under it.
## SEN-C-642 (the server's SEN-C-638 and C-542's review suggestions V-2215, V-2217, V-2225):
## - banned: the room stays, listening (a listen-only grant), the key's lock; the ban over, a fresh grant, Mic on works;
## - `Offensive chat` goes as offensive_message;
## - Mutes per account (another account starts with none; deleting the account here removes its file), and set on the
##   room however it was joined (the mic key too);
## - Home over the microphone question: `Voice paused`, not back by itself;
## - the chat terms: TERMS_REQUIRED at Join or an invitation asks first, then once more; the room refused for the terms
##   is joined again once they are agreed to (anywhere), and the mic key asks them.
## SEN-C-763: banned and not in a team, the ban lifted early: the server's voice_changed reads the status again, the
## Friends page's invite icons come back without leaving it.
## SEN-C-824: the faces show each player's own avatar picture: the members' sha256 read, the picture asked for by handle
## once per sha256 (a newer one asks again, a refusal waits before asking again), this player's own from this phone's
## photo; the team zone and the invite card draw them, a player without one keeps the stand-in head.
var Api: GDScript
var Team: GDScript
var Ui: GDScript
var FriendsPage: GDScript
var AgeGate: GDScript

var checks := 0
var failures := 0
# C-672: the mutes' and the age answer's files, one per process (the project's checkouts on a machine share user://);
# removed when the run ends. SEN-C-642: the mutes' one per account (%s: the account's key).
var MUTES := "user://test_voice_mutes_%d_%%s.json" % OS.get_process_id()
var AGE := "user://test_voice_team_age_%d.json" % OS.get_process_id()

class FakeAccount extends RefCounted:
	var on := true
	var user_id := "u1"
	var token := "t1"
	var player_id := "player-me"
	func signed_in() -> bool: return on
class FakeNet extends Node:
	signal account_changed(signed_in: bool)
	var account := FakeAccount.new()
	var client = null
	var deleted_here := false

## ParcelChatTerms as far as the voice team uses it (agreed_version, refused).
class FakeTerms extends RefCounted:
	var agreed_version := 1
	var refusals := 0
	func refused() -> void:
		agreed_version = 0
		refusals += 1

class FakeSocial extends Node:
	signal message(m: Dictionary)
	signal connection_changed(connected: bool)
	var connected := true

## ParcelFriends as far as the voice team uses it.
class FakeFriends extends Node:
	signal changed
	var social := FakeSocial.new()
	var friends: Array = []
	var online := {}
	var said: Array = []
	var dropped: Array = []
	var on := true
	var friends_reads := 0
	var incoming: Array = []
	var read := true
	func _ready() -> void: add_child(social)
	func shows() -> bool: return on
	func social_connected() -> bool: return social.connected
	func relation(h: String) -> String: return "friend" if friends.any(func(r): return r.handle == h) else "none"
	func online_of(h: String) -> Variant: return online.get(h)
	func row(h: String) -> Dictionary:
		for r in friends: if r.handle == h: return r
		return {}
	func shown_name(r: Dictionary) -> String:
		var n := str(r.get("name", ""))
		return n if n != "" else "Traveller " + str(r.get("handle", "")).substr(0, 4)
	func say(text: String, _severity := 0) -> void: said.append(text)
	func drop(h: String) -> void: dropped.append(h)
	func refresh() -> void: friends_reads += 1
	func push_sink(_t) -> void: pass
	func pop_sink(_t) -> void: pass
	func messages_unread() -> int: return 0
	func unread_of(_h: String) -> int: return 0
	func last_of(_h: String) -> Dictionary: return {}
	func pending(_h: String) -> bool: return false
	var terms := FakeTerms.new()
	var agree := true
	var asked_terms: Array = []   # the layers the terms card was asked over
	func chat_terms() -> RefCounted: return terms
	func agree_to_chat(layer, _toast = null) -> bool:
		asked_terms.append(layer)
		await get_tree().process_frame
		if agree: terms.agreed_version = 2
		return agree

## PartyVoiceSession as far as the voice team uses it.
class FakeVoice extends Node:
	signal changed
	signal microphone_refused
	signal microphone_failed(code: String)
	var participants: Array = []
	var microphone := false
	var listening := true
	var error := ""
	var listen_first := false
	var microphone_denied := false
	var asking := false
	var calls: Array = []
	var supports := true
	var can_speak := true
	var left_in_background := false
	var _active := false
	var request := Callable()
	func supported() -> bool: return supports
	func active() -> bool: return _active
	func join_team(r: Callable) -> void:
		calls.append(["join_team"])
		request = r
		_active = true
		listen_first = true
		left_in_background = false
		error = ""
		changed.emit()
	func leave() -> void:
		calls.append(["leave"])
		_active = false
		microphone = false
		listening = true
		changed.emit()
	func set_microphone(on: bool) -> void:
		calls.append(["microphone", on])
		if on and microphone_denied:
			microphone_refused.emit()
			return
		microphone = on
		changed.emit()
	func set_listening(on: bool) -> void:
		calls.append(["listening", on])
		listening = on
		changed.emit()
	func set_muted(h: String, on: bool) -> void: calls.append(["muted", h, on])
	func invalidate_membership() -> void: calls.append(["invalidate"])
	func asking_microphone() -> bool: return asking
	func open_app_settings() -> void: calls.append(["settings"])
	func named(kind: String) -> Array: return calls.filter(func(c): return c[0] == kind)

func _initialize() -> void:
	# C-742: English whatever this machine's user:// language.cfg / p0_language.cfg say (no file: the game's default 中文,
	# `旅人 ffff`). As SENSEN_LANGUAGE=en, which tools/ci/dynamic_farm_tests.sh exports and Localization / use_p0 honour.
	OS.set_environment("SENSEN_LANGUAGE", "en")
	TranslationServer.set_locale("en")
	create_timer(120.0).timeout.connect(func():
		print("FAIL timed out")
		print("VOICE_TEAM checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

# ---------------------------------------------------------------- the scripted server
const ME := "player-me"
var sent: Array = []
var answers := {}
var status := {}
func me() -> String: return ("p0-online/" + ME).sha256_text().substr(0, 16)
const LEO := "aaaa1111aaaa1111"
const MIA := "bbbb2222bbbb2222"
const TOM := "cccc3333cccc3333"
func team_of(members: Array, leader := "") -> Dictionary:
	return {"id": "0123456789abcdef", "leader": leader if leader != "" else members[0],
		"members": members.map(func(h): return {"handle": h, "name": {LEO: "Leo", MIA: "Mia", TOM: "Tom"}.get(h, "Me")}), "max": 8}
func api() -> RefCounted:
	var a: RefCounted = Api.new()
	a.request = func(method: String, path: String, body) -> Dictionary:
		sent.append([method, path, body])
		if answers.has(path):
			var x = answers[path]
			return x.call(body) if x is Callable else x
		if path == "/parcels/voice/team": return {"ok": true, "status": 200, "json": status}
		return {"ok": true, "status": 200, "json": {"ok": true}}
	return a
func posts(path: String) -> Array: return sent.filter(func(x): return x[0] == "POST" and x[1] == path)
func base_status() -> Dictionary:
	return {"ok": true, "available": true, "max": 8, "team": null, "invites": [], "age_ok": true, "age_gate": true, "voice_banned_until": null}

var clock_ms := 1000
func service(friends: Node, voice: Node) -> Node:
	var t: Node = Team.new()
	t.net = FakeNet.new()
	t.friends = friends
	t.voice = voice
	t.api = api()
	t.mutes_path = MUTES
	t.clock = func() -> int: return clock_ms
	root.add_child(t)
	return t

func setup() -> Array:
	sent.clear()
	answers.clear()
	status = base_status()
	var f := FakeFriends.new()
	f.friends = [{"handle": LEO, "name": "Leo"}, {"handle": MIA, "name": "Mia"}, {"handle": TOM, "name": "Tom"}]
	f.online = {LEO: true, MIA: true, TOM: false}
	root.add_child(f)
	var v := FakeVoice.new()
	root.add_child(v)
	remove_mutes()
	var t := service(f, v)
	await frames(3)
	return [t, f, v]

func mutes_file(user: String) -> String: return MUTES % user.sha256_text().substr(0, 16)
func remove_mutes() -> void:
	for u in ["u1", "u2"]:
		if FileAccess.file_exists(mutes_file(u)): DirAccess.remove_absolute(ProjectSettings.globalize_path(mutes_file(u)))

func push_team(f: Node, members: Array, leader := "") -> void:
	var tm := team_of(members, leader)
	status.team = tm
	f.social.message.emit({"t": "team", "id": tm.id, "leader": tm.leader, "members": tm.members, "max": 8})
	await frames()

func teardown(parts: Array) -> void:
	for n in parts: if is_instance_valid(n): n.queue_free()
	await frames(2)

func _run() -> void:
	Api = load("res://modules/dynamic_farm/parcel_voice_team_api.gd")
	Team = load("res://modules/dynamic_farm/parcel_voice_team.gd")
	Ui = load("res://scenes/dynamic_farm/voice_team_ui.gd")
	FriendsPage = load("res://scenes/dynamic_farm/friends_page.gd")
	AgeGate = load("res://modules/dynamic_farm/age_gate.gd")
	AgeGate.record_path = AGE
	AgeGate.keep(true)
	remove_mutes()

	# ---- ParcelVoiceTeamApi
	var a: RefCounted = api()
	status = base_status()
	status.team = team_of([LEO, me()])
	status.invites = [{"team": "fedcba9876543210", "from": MIA, "name": "Mia", "members": [{"handle": MIA, "name": "Mia"}], "expires": 99}, "junk"]
	status.voice_banned_until = 1234
	var got = await a.status()
	verify(got.team.id == "0123456789abcdef" and got.team.members.size() == 2 and got.team.leader == LEO, "status: the team read")
	verify(got.invites.size() == 1 and got.invites[0].from == MIA and got.voice_banned_until == 1234 and got.age_ok == true, "status: invites, ban, age")
	answers["/parcels/voice/team"] = {"ok": false, "status": 503, "json": {"ok": false, "code": "VOICE_UNAVAILABLE"}}
	verify(str(await a.status()) == Api.OFF, "503 VOICE_UNAVAILABLE: off")
	answers.clear()
	await a.invite(LEO)
	await a.accept("fedcba9876543210", true)
	await a.accept("fedcba9876543210")
	await a.report(LEO, "offensive_message")
	await a.report(LEO, "offensive_voice")
	verify(sent[-5] == ["POST", "/parcels/voice/team/invite", {"handle": LEO}], "invite: path and body")
	verify(sent[-4][2] == {"team": "fedcba9876543210", "switch": true} and sent[-3][2] == {"team": "fedcba9876543210"}, "accept: switch only when asked")
	verify(sent[-2][2].reason == "offensive_message" and sent[-1][2].reason == "offensive_voice",
		"report: Offensive chat goes as offensive_message (SEN-C-642; counted for the chat mute, not the voice ban)")
	await a.report(LEO, "nonsense")
	verify(sent[-1][2].reason == "other", "report: a reason the team does not take goes as other")
	answers["/parcels/voice/team/invite"] = {"ok": false, "status": 403, "json": {"ok": false, "code": "VOICE_BANNED", "until": 5000}}
	var r: Dictionary = await a.invite(LEO)
	verify(not r.ok and r.code == "VOICE_BANNED" and r.until == 5000, "a refusal: its code and until")
	answers.clear()
	r = await a.voice("join", {"request_id": "abcdefgh12"})
	verify(sent[-1] == ["POST", "/parcels/voice/join", {"request_id": "abcdefgh12"}] and r.ok, "voice grant: /v1/parcels/voice/join")

	# ---- the service: what shows
	var p := await setup()
	var t: Node = p[0]
	var f: Node = p[1]
	var v: Node = p[2]
	verify(t.available == true and t.shows(), "status read: the team's entries show")
	verify(t.self_handle() == me(), "this player's handle is the server's publicPlayer")
	verify(t.invite_state(LEO) == "invite" and t.invite_state(TOM) == "" , "an online friend has the invite icon, an offline one none (1A)")
	v.supports = false
	verify(not t.shows() and t.invite_state(LEO) == "", "no voice plugin on this phone (iOS): nothing shows")
	v.supports = true
	AgeGate.keep(false)
	verify(not t.shows(), "the age page failed on this phone: nothing shows")
	AgeGate.keep(true)
	await teardown(p)

	# server off
	sent.clear()
	answers["/parcels/voice/team"] = {"ok": false, "status": 503, "json": {"ok": false, "code": "VOICE_UNAVAILABLE"}}
	var f2 := FakeFriends.new()
	root.add_child(f2)
	var v2 := FakeVoice.new()
	root.add_child(v2)
	var t2 := service(f2, v2)
	await frames(3)
	verify(t2.available == false and not t2.shows(), "the server's voice off (503): nothing shows")
	await teardown([t2, f2, v2])
	answers.clear()

	# the age answer goes to the server once, when it has none
	sent.clear()
	status = base_status()
	status.age_ok = null
	var f3 := FakeFriends.new()
	root.add_child(f3)
	var v3 := FakeVoice.new()
	root.add_child(v3)
	answers["/parcels/voice/age"] = func(b): return {"ok": true, "status": 200, "json": {"ok": true, "age_ok": b.ok}}
	var t3 := service(f3, v3)
	await frames(3)
	verify(posts("/parcels/voice/age").size() == 1 and posts("/parcels/voice/age")[0][2] == {"ok": true}, "the age page's answer sent to the server once")
	verify(t3.server_age == true, "the server's age answer kept")
	t3.refresh()
	await frames(3)
	verify(posts("/parcels/voice/age").size() == 1, "not sent again this launch")
	await teardown([t3, f3, v3])
	answers.clear()

	# C-718: the account's answer on the server holds on this phone too: a no closes chat as well as voice
	sent.clear()
	status = base_status()
	status.age_ok = false
	var f4 := FakeFriends.new()
	root.add_child(f4)
	var v4 := FakeVoice.new()
	root.add_child(v4)
	var t4 := service(f4, v4)
	await frames(3)
	verify(t4.server_age == false and not t4.shows() and not AgeGate.passed() and not AgeGate.chat_allowed(),
		"the server's no: kept on this phone (no voice, no chat)")
	verify(posts("/parcels/voice/age").is_empty(), "the server has one: nothing sent")
	await teardown([t4, f4, v4])
	AgeGate.keep(true)

	# ---- invite (2A, 2D, 2E)
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	answers["/parcels/voice/team/invite"] = {"ok": true, "status": 200, "json": {"ok": true, "team": team_of([me()]), "expires": 1}}
	await t.invite(LEO)
	verify(posts("/parcels/voice/team/invite").size() == 1 and f.said.back() == Team.INVITE_SENT, "invite: sent, `Invite sent`")
	verify(t.invite_state(LEO) == "waiting" and t.invite_state(MIA) == "invite", "the invited friend's icon waits (2A)")
	verify(not t.in_team() and v.named("join_team").is_empty(), "a team of one shows nothing yet and joins no voice")
	clock_ms += Team.INVITE_MS + 10
	await frames(2)
	verify(t.invite_state(LEO) == "invite", "60 s later the icon comes back")
	answers["/parcels/voice/team/invite"] = {"ok": false, "status": 409, "json": {"ok": false, "code": "NOT_AVAILABLE"}}
	await t.invite(MIA)
	verify(f.said.back() == Team.CANT_INVITE % "Mia", "refused: `Can't invite Mia right now`, no reason (2E)")
	answers["/parcels/voice/team/invite"] = {"ok": false, "status": 409, "json": {"ok": false, "code": "TEAM_FULL"}}
	await t.invite(MIA)
	verify(f.said.back() == Team.FULL, "team full: `Team is full` (2D)")

	# ---- a team of two: the voice room (1B)
	status.team = team_of([me(), LEO], me())
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": me(), "members": [{"handle": me(), "name": "Me"}, {"handle": LEO, "name": "Leo"}], "max": 8})
	await frames()
	verify(t.in_team() and t.is_leader(), "pushed: in a team, the leader")
	verify(v.named("join_team").size() == 1 and v.listen_first, "the voice room joined at once, listening (team mode)")
	verify(not v.microphone, "joined with the microphone off (LOCK-30)")
	verify(t.invite_state(LEO) == "" and t.invite_state(MIA) == "invite", "a teammate has no invite icon; the leader still invites")
	var grant: Dictionary = await v.request.call("join", {"request_id": "abcdefgh12"})
	verify(sent.back()[1] == "/parcels/voice/join" and grant.ok, "the voice session asks the team's grant")
	t.set_muted(LEO, true)
	verify(t.is_muted(LEO) and v.named("muted").back() == ["muted", LEO, true], "Mute: this phone only (1E)")
	t.set_listening(false)
	verify(v.named("listening").back() == ["listening", false] and not t.listening(), "Sound off")
	t.set_listening(true)
	t.toggle_microphone()
	verify(v.microphone and t.microphone_on(), "Mic on")
	t.toggle_microphone()
	f.social.message.emit({"t": "voice_changed"})
	await frames()
	verify(v.named("invalidate").size() == 1, "voice_changed: a fresh grant")

	# V-2217: someone muted before who joins while the room is already up is muted on it too
	t.set_muted(MIA, true)
	var mia_mutes: int = v.named("muted").filter(func(c): return c[1] == MIA).size()
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": me(), "members": [{"handle": me(), "name": "Me"}, {"handle": LEO, "name": "Leo"}, {"handle": MIA, "name": "Mia"}], "max": 8})
	await frames()
	verify(v.active() and v.named("muted").filter(func(c): return c[1] == MIA).size() > mia_mutes and v.named("muted").back() in [["muted", MIA, true], ["muted", LEO, true]],
		"a muted friend joining a team whose room is up: muted on the room at once")
	t.set_muted(MIA, false)
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": me(), "members": [{"handle": me(), "name": "Me"}, {"handle": LEO, "name": "Leo"}], "max": 8})
	await frames()

	# ---- background (1F)
	t._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	v.leave()   # the session leaves itself in the background
	await frames()
	verify(t.paused and not v.active(), "background: the voice drops, `Voice paused`")
	t._follow_voice()
	verify(not v.active(), "back in front: not joined again by itself")
	t.reconnect()
	verify(v.active() and not t.paused, "Reconnect joins again")
	verify(v.named("muted").back() == ["muted", LEO, true], "the kept Mute set again on the new join")

	# ---- a non-leader sees no invite icons; leave (1G)
	status.team = team_of([LEO, me()], LEO)
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": LEO, "members": [{"handle": LEO, "name": "Leo"}, {"handle": me(), "name": "Me"}], "max": 8})
	await frames()
	verify(not t.is_leader() and t.invite_state(MIA) == "", "not the leader: no invite icons (SEN-Q-871 point 4)")
	status.team = null
	await t.leave()
	verify(posts("/parcels/voice/team/leave").size() == 1 and f.said.back() == Team.LEFT and not t.in_team(), "Leave: at once, `Left voice team`")
	verify(not v.active(), "left: the voice room too")

	# ---- removed / ended pushes
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": LEO, "members": [{"handle": LEO, "name": "Leo"}, {"handle": me(), "name": "Me"}], "max": 8})
	await frames()
	f.social.message.emit({"t": "team", "id": null, "reason": "removed"})
	await frames()
	verify(f.said.back() == Team.REMOVED_ME and not t.in_team() and not v.active(), "removed by the leader: `Removed from voice team`")
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": LEO, "members": [{"handle": LEO, "name": "Leo"}, {"handle": me(), "name": "Me"}], "max": 8})
	await frames()
	f.social.message.emit({"t": "team", "id": null, "reason": "ended"})
	await frames()
	verify(f.said.back() == Team.ENDED, "the team ended: `Voice team ended`")

	# ---- the invite card (2B, 2C)
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	t.push_host(host, func() -> float: return 140.0)
	var exp := int(Time.get_unix_time_from_system() * 1000.0) + 60000
	f.social.message.emit({"t": "team_invite", "team": "fedcba9876543210", "from": MIA, "name": "Mia", "members": [{"handle": MIA, "name": "Mia"}, {"handle": TOM, "name": "Tom"}], "expires": exp})
	await frames()
	var card: Control = t.invite_card()
	verify(card != null and card.get_parent() == host and is_equal_approx(card.offset_top, 140.0)
		and is_equal_approx(card.offset_left, 12.0) and is_equal_approx(card.offset_right, -12.0), "an invitation: the card at the host's place (y 140), 12 in at each side")
	var title := card.find_child("Title", true, false) as Label
	verify(title != null and title.text == "Mia invited you to voice chat", "the card's title")
	verify((card.find_child("Count", true, false) as Label).text == "2/8", "the team's count on the card")
	(card.get("not_now") as UiCommandButton).activated.emit()
	await frames()
	verify(posts("/parcels/voice/team/decline").size() == 1 and t.invite_card() == null, "Not now: declined, the card goes")
	# Join while in another team: Switch teams? first
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": LEO, "members": [{"handle": LEO, "name": "Leo"}, {"handle": me(), "name": "Me"}], "max": 8})
	f.social.message.emit({"t": "team_invite", "team": "fedcba9876543210", "from": MIA, "name": "Mia", "members": [{"handle": MIA, "name": "Mia"}], "expires": exp})
	await frames()
	card = t.invite_card()
	answers["/parcels/voice/team/accept"] = func(b):
		if b.get("switch") != true: return {"ok": false, "status": 409, "json": {"ok": false, "code": "IN_TEAM"}}
		return {"ok": true, "status": 200, "json": {"ok": true, "team": team_of([MIA, me()])}}
	(card.get("join_key") as UiCommandButton).activated.emit()
	await frames(3)
	var confirm: Control = card.call("confirm") if is_instance_valid(card) else null
	verify(confirm != null and confirm.call("texts").has("Switch teams?") and confirm.call("texts").has("You'll leave your current voice team."), "in another team: `Switch teams?` (2C)")
	(confirm.get("key") as UiCommandButton).activated.emit()
	await frames(3)
	verify(posts("/parcels/voice/team/accept").back()[2] == {"team": "fedcba9876543210", "switch": true}, "Join there: accepted with switch")
	verify(t.in_team() and str(t.team.leader) == MIA and f.said.back() == Team.JOINED, "joined Mia's team: `Joined voice team`")
	host.queue_free()

	# ---- the ban (5A, 5B)
	t.banned_until = int(Time.get_unix_time_from_system() * 1000.0) + 3600000
	var mic_before: int = v.named("microphone").size()
	t.set_microphone(true)
	verify(v.named("microphone").size() == mic_before and f.said.back().begins_with("Voice chat is off for you until "), "banned: Mic on says until when (5A / 5B)")
	verify(t.invite_state(LEO) == "", "banned: no invite icons")
	t.banned_until = 0
	await teardown(p)

	# ---- the Friends page (1A–1E, 5D–5G)
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	status.team = team_of([me(), LEO], me())
	t.refresh()
	await frames(3)
	var page: Control = FriendsPage.new(f, 0.0, 0.0, 0, t)
	page.size = Vector2(360, 780)
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await frames(3)
	var zone: Control = page.get("zone")
	verify(zone != null and zone.visible and is_equal_approx(zone.offset_bottom - zone.offset_top, 148.0), "in a team: the team zone, 148 high (1B)")
	var tabs: Control = page.get("tabs")
	verify(is_equal_approx(tabs.offset_top - zone.offset_top, 158.0), "the tabs and the list moved 158 down")
	verify((zone.get("count") as Label).text == "2/8" and (zone.get("mic") as Control).call("text_shown") == "Mic off", "`2/8`, `Mic off` at first")
	verify((zone.get("sound") as Control).call("text_shown") == "Sound on", "`Sound on`")
	var faces: Control = zone.get("faces")
	verify(faces.get_child_count() == 2 and (faces.get_child(0) as Control).get("handle") == me(), "the faces: this player first")
	var row_mia := page.find_child("f_" + MIA, true, false)
	verify(row_mia != null and row_mia.find_child("InviteIcon", true, false) != null, "the leader: an online friend's row ends with the invite icon")
	verify(page.find_child("f_" + LEO, true, false).find_child("InviteIcon", true, false) == null, "a teammate's row: none")
	# the member menu (1D)
	page.call("open_member_menu", LEO, zone.call("face", LEO))
	await frames()
	var menu: Control = page.call("member_menu")
	verify(menu != null and menu.call("texts") == ["Mute", "Remove from team", "Block", "Report"], "the leader's member menu (1D)")
	menu.call("press", "mute")
	await frames()
	verify(t.is_muted(LEO) and (zone.call("face", LEO) as Control).get("muted"), "Mute: the face's badge (1E)")
	# report (5E / 5F)
	page.call("start_report", LEO)
	await frames(2)
	var d: Control = page.call("report_drawer")
	var reasons: Array = d.get("rows").keys()
	verify(reasons == ["harassment", "offensive_voice", "offensive_message", "cheating", "offensive_name", "other"], "the report drawer: the voice reasons (5E)")
	verify(str(d.get("reason")) == "" and (d.get("submit") as UiCommandButton).reason == "Choose a reason", "nothing chosen: `Choose a reason`, not tappable (5E)")
	d.call("choose", "offensive_voice")
	verify((d.get("submit") as UiCommandButton).reason == "" and (d.get("submit") as UiCommandButton).label == "Submit report", "chosen: `Submit report` (5F)")
	answers["/parcels/voice/team/report"] = {"ok": true, "status": 200, "json": {"ok": true}}
	d.emit_signal("submitted", "offensive_voice")
	await frames(3)
	verify(posts("/parcels/voice/team/report").back()[2] == {"handle": LEO, "reason": "offensive_voice"}, "Submit: the teammate reported")
	verify(page.call("report_drawer") == null and (page.get("toast") as ToastLayer).current_text() == "Report sent", "sent: the drawer goes, `Report sent`")
	# block (5G)
	page.call("confirm_block", LEO)
	await frames()
	var bc: Control = page.call("block_card")
	var texts: Array = bc.call("texts") if bc != null else []
	verify(texts.has("Block Leo?") and texts.any(func(x): return str(x).ends_with(Ui.BLOCK_REMOVES)), "Block in one team, the leader: `They'll be removed from your team.` (5G)")
	answers["/parcels/voice/team/block"] = {"ok": true, "status": 200, "json": {"ok": true}}
	(bc.get("key") as UiCommandButton).activated.emit()
	await frames(3)
	verify(posts("/parcels/voice/team/block").back()[2] == {"handle": LEO} and f.dropped.has(LEO), "Block: sent, the friend dropped")
	# not the leader's menu
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": MIA, "members": [{"handle": MIA, "name": "Mia"}, {"handle": me(), "name": "Me"}], "max": 8})
	await frames()
	page.call("open_member_menu", MIA, zone.call("face", MIA))
	await frames()
	verify(page.call("member_menu").call("texts") == ["Mute", "Block", "Report"], "not the leader: no `Remove from team`")
	page.call("close_menu")
	page.call("confirm_block", MIA)
	await frames()
	texts = page.call("block_card").call("texts")
	verify(texts.any(func(x): return str(x).ends_with(Ui.BLOCK_LEAVES)), "Block, not the leader: `You'll leave this voice team.` (5G)")
	page.get("stack").close_card()
	# paused (1F)
	t.paused = true
	t.changed.emit()
	await frames()
	verify((zone.get("count") as Label).text == "Voice paused" and (zone.get("reconnect") as Control).visible and not (zone.get("toggles") as Control).visible, "back from the background: `Voice paused` and Reconnect (1F)")
	t.paused = false
	t.changed.emit()
	# the microphone refused (5D)
	v.microphone_denied = true
	t.changed.emit()
	await frames()
	verify((zone.get("mic") as Control).get("look") == "refused", "refused: Mic off with the red `!` (5D)")
	t.set_microphone(true)
	await frames()
	var mc: Control = page.call("mic_card")
	verify(mc != null and mc.call("texts").has("Microphone is off") and mc.call("texts").has(Ui.MIC_BODY)
		and (mc.get("key") as UiCommandButton).label == "Open Settings" and (mc.get("cancel") as UiCommandButton).label == "Not now", "pressed again: the explanation card (5D)")
	(mc.get("key") as UiCommandButton).activated.emit()
	verify(v.named("settings").size() == 1, "Open Settings: this app's settings page")
	v.microphone_denied = false
	# leaving: the zone goes
	await t.leave()
	await frames()
	verify(not zone.visible and is_equal_approx(tabs.offset_top, zone.offset_top), "out of the team: the zone goes, the tabs back up")
	page.queue_free()
	await teardown(p)

	# ---- the scene row (3A–3C, 5B)
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	var canvas := Control.new()
	canvas.size = Vector2(360, 780)
	root.add_child(canvas)
	var chip := Control.new()
	chip.position = Vector2(200, 100)
	chip.size = Vector2(148, 30)
	canvas.add_child(chip)
	var row: Control = Ui.SceneRow.new(t, chip)
	canvas.add_child(row)
	row.size = Vector2(360, 780)
	await frames(2)
	verify(not (row.get("box") as Control).visible, "not in a team: no pill, no key on the scene")
	verify(row.call("card_top_under") < 0.0 and not row.call("holds_card"), "not in a team: nothing for the guide to go under")
	var shown := [0]
	row.connect(&"shown_changed", func(): shown[0] += 1)
	f.social.message.emit({"t": "team", "id": "0123456789abcdef", "leader": me(), "members": [{"handle": me(), "name": "Me"}, {"handle": LEO, "name": "Leo"}, {"handle": MIA, "name": "Mia"}], "max": 8})
	await frames(2)
	var box: Control = row.get("box")
	verify(box.visible and (row.get("pill") as Control).get("count_label").text == "3", "in a team: the pill with the team's count, the key (3A)")
	verify(box.position.y >= 130.0 - 2.0 and is_equal_approx(box.position.x + box.size.x, 360.0 - 12.0 + 2.0), "under the place chip, 12 in from the right")
	# SEN-C-623's coins capsule hung under the top bar at the right (the pier, the Travel Post, the cottage): the row
	# under it while it shows, back under the bar while it is hidden (no number known yet).
	var row_y := box.position.y
	var coins := Control.new()
	coins.position = Vector2(292, 134)
	coins.size = Vector2(56, 32)
	coins.visible = false
	canvas.add_child(coins)
	row.set("also_below", [coins])
	await frames()
	verify(is_equal_approx(box.position.y, row_y), "the coins capsule hidden: the row stays where it was")
	coins.visible = true
	await frames()
	verify(box.position.y >= 166.0 - 2.0 and is_equal_approx(box.position.x + box.size.x, 360.0 - 12.0 + 2.0),
		"the coins capsule showing: the row under it, not over it (SEN-C-623)")
	coins.visible = false
	await frames()
	verify(is_equal_approx(box.position.y, row_y), "the coins capsule hidden again: the row back up")
	coins.queue_free()
	row.set("also_below", [])
	verify((row.get("key") as Control).get("look") == "off", "the key: off at first")
	(row.get("key") as Button).pressed.emit()
	await frames()
	verify(v.microphone and (row.get("key") as Control).get("look") in ["on", "speaking"], "the key: Mic on (3B)")
	v.participants = [{"id": LEO, "speaking": true}]
	await frames()
	verify((row.get("pill") as Control).get("speaking"), "a teammate speaking: the pill's dot (3B)")
	var tapped := [false]
	row.connect(&"team_pressed", func(): tapped[0] = true)
	(row.get("pill") as Control).emit_signal("pressed")
	verify(tapped[0], "the pill opens the team zone")
	verify(row.call("toast_below") == box and row.call("card_top") > box.position.y + box.size.y, "the toast and the invite card go under the row (3C, y 188)")
	verify(shown[0] == 1 and is_equal_approx(row.call("card_top_under"), row.call("card_top")),
		"joining: the row says it came up once; the farm's guide bar goes where the invite card would (V-2255)")
	f.social.message.emit({"t": "team_invite", "team": "fedcba9876543210", "from": MIA, "name": "Mia", "members": [{"handle": MIA, "name": "Mia"}],
		"expires": int(Time.get_unix_time_from_system() * 1000.0) + 60000})
	await frames()
	verify(t.invite_card() != null and row.call("holds_card"), "the invite card up in this scene: the row holds it (the guide steps aside)")
	t.close_card()
	await frames()
	verify(not row.call("holds_card"), "the card gone: the row holds none")
	t.banned_until = int(Time.get_unix_time_from_system() * 1000.0) + 3600000
	await frames()
	verify((row.get("key") as Control).get("look") == "banned", "banned: the key's lock (5B)")
	t.banned_until = 0
	await t.leave()
	await frames()
	verify(not box.visible and shown[0] == 2, "out of the team: the row goes and says so")
	canvas.queue_free()
	await teardown(p)

	# ---- the primary (SEN-C-687, the owner's SEN-Q-1076 scheme C): the dynamic farm's #6E9A2A, read as drawn
	var was_df := UiPalette.dynamic_farm
	UiPalette.use_dynamic_farm(true)
	var pill: Button = Ui.Pill.new("PrimaryProbe")
	root.add_child(pill)
	pill.set("look", "on")
	var sb := pill.get_theme_stylebox(&"normal") as UiStyleBox
	verify(sb != null and sb.bg_color.to_html(false) == "6e9a2a" and sb.border_color.to_html(false) == "6e9a2a",
		"Mic on / Sound on: the dynamic farm's primary #6E9A2A (C-687)")
	UiPalette.use_dynamic_farm(false)
	pill.set("look", "on")
	sb = pill.get_theme_stylebox(&"normal") as UiStyleBox
	verify(sb != null and sb.bg_color.to_html(false) == "94c242", "P0's palette: the pill back on #94C242")
	UiPalette.use_dynamic_farm(was_df)
	pill.queue_free()
	# the drawn parts (invite disc and badge, speaking ring, pill arc, mic key and glow, invite bar) read primary() too
	var src := FileAccess.get_file_as_string("res://scenes/dynamic_farm/voice_team_ui.gd")
	verify(not src.contains("UiTokens.COLOR_PRIMARY") and not src.contains("UiTokens.COLOR_ACTION_PRIMARY"),
		"voice_team_ui: no part fixed to P0's primary; all read UiPalette.primary() (C-687)")

	await _c642()
	await _c740()
	await _c763()
	await _c824()
	remove_mutes()
	if FileAccess.file_exists(AGE): DirAccess.remove_absolute(ProjectSettings.globalize_path(AGE))
	print("VOICE_TEAM checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

# ---------------------------------------------------------------- SEN-C-642
func _c642() -> void:
	var future := int(Time.get_unix_time_from_system() * 1000.0) + 3600000

	# ---- banned: listening on, the lock; the ban over, a fresh grant (AC1)
	var p := await setup()
	var t: Node = p[0]
	var f: Node = p[1]
	var v: Node = p[2]
	await push_team(f, [me(), LEO], me())
	verify(v.active(), "C-642 ban: in a team, the room joined")
	status.voice_banned_until = future
	f.social.message.emit({"t": "voice_changed"})   # the server's banned(): the grant retired, voice_changed
	await frames(3)
	v.can_speak = false   # the fresh grant is listen-only (SEN-C-638)
	t.changed.emit()
	verify(t.banned() and v.active() and v.named("leave").is_empty(), "C-642 ban: still in the voice room, listening (not left)")
	verify(not t.can_speak(), "C-642 ban: can't speak")
	t._follow_voice()
	verify(v.active() and v.named("leave").is_empty(), "C-642 ban: following the team keeps the room")
	var mics: int = v.named("microphone").size()
	t.set_microphone(true)
	verify(v.named("microphone").size() == mics and str(f.said.back()).begins_with("Voice chat is off for you until "), "C-642 ban: Mic on says the ban's line, the mic stays off")
	var canvas := Control.new()
	canvas.size = Vector2(360, 780)
	root.add_child(canvas)
	var chip := Control.new()
	chip.position = Vector2(200, 100)
	chip.size = Vector2(148, 30)
	canvas.add_child(chip)
	var row: Control = Ui.SceneRow.new(t, chip)
	canvas.add_child(row)
	await frames(2)
	verify((row.get("key") as Control).get("look") == "banned", "C-642 ban: the scene key's lock (5B)")
	var page: Control = FriendsPage.new(f, 0.0, 0.0, 0, t)
	page.size = Vector2(360, 780)
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await frames(3)
	var zone: Control = page.get("zone")
	verify((zone.get("mic") as Control).get("look") == "banned", "C-642 ban: the team zone's Mic pill with the lock (5A)")
	verify(Ui.LOCK.resource_path == "res://assets/ui/kit_icons/lock.svg" and (zone.get("mic") as Control).get("icon_tex") == Ui.LOCK,
		"C-706: the banned Mic pill and the key's badge draw the solid lock (5A / 5B), not the outline one")
	# the ban ends on this phone's clock: a fresh grant asked at once
	var inv: int = v.named("invalidate").size()
	t.banned_until = int(Time.get_unix_time_from_system() * 1000.0) - 1
	status.voice_banned_until = null
	await frames(2)
	verify(v.named("invalidate").size() == inv + 1 and v.active(), "C-642 ban over: a fresh grant, still in the team and the room")
	v.can_speak = true   # the fresh grant lets the player talk
	t.changed.emit()
	await frames(2)
	verify(t.can_speak() and (row.get("key") as Control).get("look") == "off" and (zone.get("mic") as Control).get("look") == "off", "C-642 ban over: the lock gone")
	t.set_microphone(true)
	verify(v.microphone and v.named("microphone").back() == ["microphone", true], "C-642 ban over: Mic on works without leaving the team")
	t.set_microphone(false)
	# a listen-only grant while this phone sees no ban (lifted early, the status not read yet): Mic on asks a fresh grant
	v.can_speak = false
	t.changed.emit()
	await frames()
	verify((row.get("key") as Control).get("look") == "banned", "C-642: a listen-only grant shows the lock too")
	inv = v.named("invalidate").size()
	var reads: int = sent.filter(func(x): return x[1] == "/parcels/voice/team").size()
	mics = v.named("microphone").size()
	t.set_microphone(true)
	await frames(2)
	verify(v.named("invalidate").size() == inv + 1 and v.named("microphone").size() == mics
		and sent.filter(func(x): return x[1] == "/parcels/voice/team").size() > reads, "C-642: Mic on over a listen-only grant without a ban: a fresh grant and the status read")
	v.can_speak = true
	page.queue_free()
	canvas.queue_free()
	await teardown(p)

	# ---- Mutes per account; deleting the account here removes its file (AC3)
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	t.set_muted(LEO, true)
	verify(FileAccess.file_exists(mutes_file("u1")) and not FileAccess.file_exists(mutes_file("u2")), "C-642 mutes: kept in this account's own file")
	t.net.account.user_id = "u2"
	t.net.account.token = "t2"
	await frames(3)
	verify(not t.is_muted(LEO) and t.mutes.is_empty(), "C-642 mutes: another account on this phone starts with none")
	v.calls.clear()
	await push_team(f, [me(), LEO], me())
	verify(v.named("muted").filter(func(c): return c[1] == LEO and c[2]).is_empty(), "C-642 mutes: the other account's Mute not set on its room")
	t.net.account.user_id = "u1"
	t.net.account.token = "t1"
	await frames(3)
	verify(t.is_muted(LEO), "C-642 mutes: back on the first account, its Mute again")
	t.net.deleted_here = true
	t.net.account.on = false   # deleted here: signed out (Net.delete_account)
	await frames(3)
	verify(not FileAccess.file_exists(mutes_file("u1")) and t.mutes.is_empty(), "C-642 mutes: the account deleted here, its file gone")
	t.net.deleted_here = false
	t.net.account.on = true
	await frames(3)
	verify(not t.is_muted(LEO), "C-642 mutes: signed in again after the deletion, none kept")
	await teardown(p)

	# ---- the mic key's way into the room sets the Mutes too (V-2225 suggestion 1)
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	await push_team(f, [me(), LEO, MIA], me())
	t.set_muted(MIA, true)
	v.leave()
	t.paused = false
	v.calls.clear()
	t.set_microphone(true)
	await frames()
	var order: Array = v.calls.map(func(c): return c[0])
	verify(order.has("join_team") and v.calls.has(["muted", MIA, true]) and order.find("muted") > order.find("join_team"),
		"C-642: joined by the mic key, the kept Mute set on the room")
	await teardown(p)

	# ---- Home over the microphone question (V-2215): `Voice paused`, not back by itself
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	await push_team(f, [me(), LEO], me())
	v.asking = true
	t._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	verify(not t.paused and v.active(), "C-642: the system's question pauses the app, the room stays")
	v.asking = false
	v.leave()   # Home: the plugin's onMainStop ends the room as BACKGROUND
	v.left_in_background = true
	v.changed.emit()
	await frames()
	verify(t.paused, "C-642: the room ended in the background with the question up: `Voice paused`")
	var joins: int = v.named("join_team").size()
	t.refresh()   # back in front: the status read
	await frames(3)
	verify(not v.active() and v.named("join_team").size() == joins, "C-642: back in front, not joined again by itself (1F)")
	t.reconnect()
	verify(v.active() and not t.paused, "C-642: Reconnect joins again")
	await teardown(p)

	# ---- the chat terms at Join and at an invitation (AC4)
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	t.push_host(host, func() -> float: return 140.0)
	var accepts := [0]
	answers["/parcels/voice/team/accept"] = func(_b):
		accepts[0] += 1
		if f.terms.agreed_version < 2: return {"ok": false, "status": 403, "json": {"ok": false, "code": "TERMS_REQUIRED"}}
		return {"ok": true, "status": 200, "json": {"ok": true, "team": team_of([MIA, me()])}}
	f.agree = false
	var code: String = await t.accept({"team": "fedcba9876543210"})
	verify(code == "TERMS" and accepts[0] == 1 and f.asked_terms.size() == 1 and f.asked_terms[0] == host and f.terms.refusals >= 1,
		"C-642 terms: Join refused for the terms: the terms card over the scene first; Not now, nothing more")
	verify(not t.in_team() and not t.pending("team"), "C-642 terms: Not now leaves the player out of the team, the key free")
	f.agree = true
	code = await t.accept({"team": "fedcba9876543210"})
	verify(code == "" and accepts[0] == 3 and f.asked_terms.size() == 2 and t.in_team() and f.said.back() == Team.JOINED,
		"C-642 terms: agreed on the card: Join goes again and joins")
	# an invitation
	await t.leave()
	f.terms.agreed_version = 1
	var invites := [0]
	answers["/parcels/voice/team/invite"] = func(_b):
		invites[0] += 1
		if f.terms.agreed_version < 2: return {"ok": false, "status": 403, "json": {"ok": false, "code": "TERMS_REQUIRED"}}
		return {"ok": true, "status": 200, "json": {"ok": true, "team": team_of([me()]), "expires": 1}}
	f.said.clear()
	await t.invite(LEO)
	verify(invites[0] == 2 and f.asked_terms.size() == 3 and f.said.back() == Team.INVITE_SENT, "C-642 terms: an invitation refused for the terms: the card, then sent")
	f.terms.agreed_version = 1
	f.agree = false
	f.said.clear()
	await t.invite(MIA)
	verify(invites[0] == 3 and f.said.is_empty() and not t.pending(MIA), "C-642 terms: Not now on the card: no invitation, no failure line")
	f.agree = true
	answers.clear()
	# the invite card's Join: Not now on the terms keeps the card for another Join
	var exp := int(Time.get_unix_time_from_system() * 1000.0) + 60000
	f.terms.agreed_version = 1
	answers["/parcels/voice/team/accept"] = func(_b):
		if f.terms.agreed_version < 2: return {"ok": false, "status": 403, "json": {"ok": false, "code": "TERMS_REQUIRED"}}
		return {"ok": true, "status": 200, "json": {"ok": true, "team": team_of([MIA, me()])}}
	f.social.message.emit({"t": "team_invite", "team": "fedcba9876543210", "from": MIA, "name": "Mia", "members": [{"handle": MIA, "name": "Mia"}], "expires": exp})
	await frames()
	var card: Control = t.invite_card()
	f.agree = false
	(card.get("join_key") as UiCommandButton).activated.emit()
	await frames(4)
	verify(is_instance_valid(card) and t.invite_card() == card, "C-642 terms: the invite card's Join, Not now on the terms: the card stays")
	f.agree = true
	(card.get("join_key") as UiCommandButton).activated.emit()
	await frames(4)
	verify(t.in_team() and t.invite_card() == null, "C-642 terms: Join again, agreed: joined")
	answers.clear()
	host.queue_free()
	await teardown(p)

	# ---- the room refused for the terms: joined again once agreed, the mic key asks them (V-2217 suggestion 2)
	p = await setup()
	t = p[0]; f = p[1]; v = p[2]
	var host2 := Control.new()
	host2.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host2)
	t.push_host(host2, func() -> float: return 140.0)
	await push_team(f, [me(), LEO], me())
	v.error = "TERMS_REQUIRED"   # the grant refused for the terms (the version moved on): the session ends
	v.leave()
	await frames(3)
	verify(not v.active() and f.terms.agreed_version == 0 and f.terms.refusals == 1, "C-642 terms: the room refused for the terms: given up, the terms asked again")
	joins = v.named("join_team").size()
	t._follow_voice()
	verify(v.named("join_team").size() == joins, "C-642 terms: not joined again by itself")
	f.terms.agreed_version = 2   # agreed in another chat place
	await frames(2)
	verify(v.active() and v.named("join_team").size() == joins + 1, "C-642 terms: agreed (anywhere): the room joined again")
	v.error = "TERMS_REQUIRED"
	v.leave()
	await frames(3)
	f.agree = true
	f.asked_terms.clear()
	t.set_microphone(true)
	await frames(4)
	verify(f.asked_terms.size() == 1 and f.asked_terms[0] == host2 and v.active() and v.named("microphone").back() == ["microphone", true],
		"C-642 terms: the mic key while refused for the terms: the card, then the room and the mic")
	# the ban's end clears an older server's VOICE_BANNED refusal
	v.error = "VOICE_BANNED"
	v.leave()
	await frames(3)
	t.banned_until = int(Time.get_unix_time_from_system() * 1000.0) + 50
	joins = v.named("join_team").size()
	for i in 30:
		await frames()
		if v.active(): break
	verify(v.active() and v.named("join_team").size() == joins + 1, "C-642: an older server's VOICE_BANNED: joined again when the ban ends")
	host2.queue_free()
	await teardown(p)

# ---------------------------------------------------------------- SEN-C-740
func _c740() -> void:
	# ---- Mic on on a device without a microphone: its line, still in the room listening, the key Mic off
	var p := await setup()
	var t: Node = p[0]
	var f: Node = p[1]
	var v: Node = p[2]
	v.microphone_failed.emit("MICROPHONE_UNAVAILABLE")
	verify(f.said.is_empty(), "C-740: not in a team: nothing said")
	await push_team(f, [me(), LEO], me())
	verify(v.active(), "C-740: in a team, the room joined")
	v.microphone_failed.emit("MICROPHONE_UNAVAILABLE")
	verify(f.said.back() == t.NO_MICROPHONE and t.NO_MICROPHONE == "No microphone found", "C-740: no microphone: `No microphone found`")
	verify(v.active() and v.named("leave").is_empty() and not t.microphone_on(), "C-740: no microphone: still in the room, Mic off")
	v.microphone_failed.emit("MICROPHONE_FAILED")
	verify(f.said.back() == t.FAILED and v.active(), "C-740: the plugin failed: `Didn't go through · try again`, still in the room")
	await teardown(p)

# ---------------------------------------------------------------- SEN-C-763
func _c763() -> void:
	var p := await setup()
	var t: Node = p[0]
	var f: Node = p[1]
	var v: Node = p[2]
	status.voice_banned_until = int(Time.get_unix_time_from_system() * 1000.0) + 3600000
	t.refresh()
	await frames(3)
	var page: Control = FriendsPage.new(f, 0.0, 0.0, 0, t)
	page.size = Vector2(360, 780)
	root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await frames(3)
	var icons := func() -> int:
		return page.find_children("*", "", true, false).filter(func(n): return n.get_script() == Ui.InviteIcon).size()
	verify(t.banned() and not t.in_team() and page.invite_state(LEO) == "" and icons.call() == 0, "C-763: banned, not in a team: no invite icon")
	# lifted early (ops unban): the server tells this player, not holding a voice grant, voice_changed
	status.voice_banned_until = null
	var reads: int = sent.filter(func(x): return x[1] == "/parcels/voice/team").size()
	f.social.message.emit({"t": "voice_changed"})
	await frames(3)
	verify(sent.filter(func(x): return x[1] == "/parcels/voice/team").size() == reads + 1, "C-763: voice_changed reads the status again")
	verify(not t.banned() and page.invite_state(LEO) == "invite" and page.invite_state(MIA) == "invite" and icons.call() == 2,
		"C-763: the ban lifted: the online friends' invite icons back on the Friends page, without leaving it")
	verify(v.named("invalidate").is_empty() and not v.active(), "C-763: not in a team: no voice room asked")
	page.queue_free()
	await teardown(p)

# ---------------------------------------------------------------- SEN-C-824
func png_of(color: Color) -> PackedByteArray:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img.save_png_to_buffer()

func picture_answer(handle: String, color: Color, sha: String) -> Dictionary:
	return {"ok": true, "status": 200, "json": {"ok": true, "handle": handle, "png_base64": Marshalls.raw_to_base64(png_of(color)), "sha256": sha}}

## The colour in the middle of a face's picture (null: the stand-in head).
func middle(tex: Texture2D) -> Variant:
	if tex == null: return null
	var img := tex.get_image()
	return img.get_pixel(img.get_width() / 2, img.get_height() / 2)

func same(c: Variant, want: Color) -> bool:
	return c is Color and absf(c.r - want.r) < 0.02 and absf(c.g - want.g) < 0.02 and absf(c.b - want.b) < 0.02

func team_with(avatars: Dictionary) -> Dictionary:
	var members: Array = []
	for h in avatars: members.append({"handle": h, "name": {LEO: "Leo", MIA: "Mia", TOM: "Tom"}.get(h, "Me"), "avatar": avatars[h]})
	return {"t": "team", "id": "0123456789abcdef", "leader": members[0].handle, "members": members, "max": 8}

func _c824() -> void:
	# ---- the API: the members' sha256, the picture by handle
	var a: RefCounted = api()
	status = base_status()
	status.team = {"id": "0123456789abcdef", "leader": LEO, "members": [{"handle": LEO, "name": "Leo", "avatar": "a1"}, {"handle": me(), "name": "Me", "avatar": null}], "max": 8}
	status.invites = [{"team": "fedcba9876543210", "from": MIA, "name": "Mia", "members": [{"handle": MIA, "name": "Mia", "avatar": "m1"}], "expires": 99}]
	var got = await a.status()
	verify(got.team.members[0].avatar == "a1" and got.team.members[1].avatar == "" and got.invites[0].members[0].avatar == "m1",
		"C-824: the members' avatar sha256 read (\"\" for none)")
	var older: Variant = Api.read_team({"id": "0123456789abcdef", "leader": LEO, "members": [{"handle": LEO, "name": "Leo"}]})
	verify(older.members[0].avatar == "", "C-824: an older server (no avatar): none")
	answers["/parcels/voice/team/avatar/" + LEO] = picture_answer(LEO, Color.RED, "a1")
	var r: Dictionary = await a.picture(LEO)
	verify(sent[-1] == ["GET", "/parcels/voice/team/avatar/" + LEO, null] and r.ok and r.png == png_of(Color.RED) and r.sha256 == "a1",
		"C-824: picture: GET /v1/parcels/voice/team/avatar/<handle>, the PNG's bytes")
	answers["/parcels/voice/team/avatar/" + MIA] = {"ok": false, "status": 404, "json": {"ok": false, "code": "NO_AVATAR"}}
	r = await a.picture(MIA)
	verify(not r.ok and r.code == "NO_AVATAR", "C-824: picture: a refusal's code")
	answers.clear()

	# ---- the team zone: each face its own picture
	var p := await setup()
	var t: Node = p[0]
	var f: Node = p[1]
	var mine := ImageTexture.create_from_image(Image.create_empty(64, 64, false, Image.FORMAT_RGBA8))
	var green := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	green.fill(Color.GREEN)
	mine = ImageTexture.create_from_image(green)
	t.own_picture = func() -> Texture2D: return mine
	answers["/parcels/voice/team/avatar/" + LEO] = picture_answer(LEO, Color.RED, "a1")
	answers["/parcels/voice/team/avatar/" + MIA] = picture_answer(MIA, Color.BLUE, "m1")
	var asks := func(h: String) -> int: return sent.filter(func(x): return x[1] == "/parcels/voice/team/avatar/" + h).size()
	f.social.message.emit(team_with({LEO: "a1", me(): null, MIA: "m1", TOM: null}))
	await frames()
	var zone: Control = Ui.TeamZone.new(t)
	zone.size = Vector2(336, 148)
	root.add_child(zone)
	await frames(3)
	var pic := func(h: String) -> Texture2D: return zone.face(h).face.picture if zone.face(h) != null else null
	verify(same(middle(pic.call(LEO)), Color.RED) and same(middle(pic.call(MIA)), Color.BLUE),
		"C-824: the team zone: each teammate's face shows their own picture (not the stand-in)")
	verify(same(middle(pic.call(me())), Color.GREEN), "C-824: this player's own face: this phone's photo")
	verify(pic.call(TOM) == null, "C-824: a teammate without a picture: the stand-in head")
	verify(asks.call(LEO) == 1 and asks.call(MIA) == 1 and asks.call(TOM) == 0 and asks.call(me()) == 0,
		"C-824: asked once each; none for a player without one, none for this player")
	f.social.message.emit(team_with({LEO: "a1", me(): null, MIA: "m1", TOM: null}))
	await frames(3)
	verify(asks.call(LEO) == 1 and asks.call(MIA) == 1, "C-824: the same team again: not asked again")
	# Leo saves a new look: a new sha256, asked again, the face follows
	answers["/parcels/voice/team/avatar/" + LEO] = picture_answer(LEO, Color.YELLOW, "a2")
	f.social.message.emit(team_with({LEO: "a2", me(): null, MIA: "m1", TOM: null}))
	await frames(3)
	verify(asks.call(LEO) == 2 and same(middle(pic.call(LEO)), Color.YELLOW), "C-824: a new picture (new sha256): asked again, the face shows it")
	# Tom's server copy is not there (yet): the stand-in; not asked again until RETRY_MS
	answers["/parcels/voice/team/avatar/" + TOM] = {"ok": false, "status": 404, "json": {"ok": false, "code": "NO_AVATAR"}}
	f.social.message.emit(team_with({LEO: "a2", me(): null, MIA: "m1", TOM: "t1"}))
	await frames(3)
	verify(asks.call(TOM) == 1 and pic.call(TOM) == null, "C-824: refused: the stand-in")
	t.pictures.texture(TOM, "t1")
	verify(asks.call(TOM) == 1, "C-824: refused: not asked again at once")
	answers["/parcels/voice/team/avatar/" + TOM] = picture_answer(TOM, Color.MAGENTA, "t1")
	clock_ms += t.pictures.RETRY_MS + 1
	t.pictures.texture(TOM, "t1")
	await frames(3)
	verify(asks.call(TOM) == 2 and same(middle(pic.call(TOM)), Color.MAGENTA), "C-824: after RETRY_MS asked again; it came: the face shows it")

	# ---- the invite card: the inviter's face and the team's
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	t.push_host(host, func() -> float: return 140.0)
	var exp := int(Time.get_unix_time_from_system() * 1000.0) + 60000
	f.social.message.emit({"t": "team_invite", "team": "fedcba9876543210", "from": MIA, "name": "Mia",
		"members": [{"handle": MIA, "name": "Mia", "avatar": "m1"}, {"handle": TOM, "name": "Tom", "avatar": null}], "expires": exp})
	await frames(3)
	var card: Control = t.invite_card()
	var faces: Array = card.get("_faces") if card != null else []
	verify(faces.size() == 3 and same(middle(faces[0].picture), Color.BLUE) and same(middle(faces[1].picture), Color.BLUE) and faces[2].picture == null,
		"C-824: the invite card: the inviter's 40 face and the team's 20 faces show their own pictures; one without, the stand-in")

	# ---- another account: the pictures go
	t.pictures.clear()
	answers["/parcels/voice/team/avatar/" + LEO] = {"ok": false, "status": 404, "json": {"ok": false, "code": "NOT_FOUND"}}
	verify(t.pictures.texture(LEO, "a2") == null, "C-824: cleared (another account): none kept")
	zone.queue_free()
	host.queue_free()
	await teardown(p)

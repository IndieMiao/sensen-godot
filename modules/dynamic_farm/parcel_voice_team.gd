extends Node
## SEN-C-542: the signed-in player's voice team in the dynamic farm (owner's SEN-C-520; plan docs/plans/C-534.md §2;
## design SEN-C-540 D-1453 figures 1, 2, 3 and 5; the owner's SEN-Q-871 approve_all: the team zone in Friends, the scene's
## mic key and team pill, invite only the leader's own friends, the automatic voice ban, the server keeping the age).
## One service for the whole package (service(): a child of the Net autoload, beside ParcelFriends), shared by the
## Friends page's team zone and invite icons, the scenes' team pill and mic key, and the invite card.
## - The server decides everything (ParcelVoiceTeamApi, SEN-C-541): the team, the invitations, the voice ban, the age it
##   keeps. What shows is the server's last word: read when the account changes, when the social connection (SEN-C-523)
##   opens, when the app comes back to the front and after a refusal; pushed over the social connection meanwhile
##   (`team`, `team_invite`, `voice_changed`). Nothing of the team is kept on the device.
## - Only with the server's voice on (status not 503), the friends shown (ParcelFriends.shows(): signed in, the friends
##   switch on), the voice plugin on this phone (Voice.supported(): Android) and the age page passed (AgeGate, and the
##   server's age answer not a no). Otherwise nothing of the team shows anywhere (shows()). C-718: the server's answer,
##   read, is kept on this phone when it has none or it is a no (AgeGate.adopt), so chat follows it too.
## - In a team of two or more (in_team()): the voice room is joined at once (PartyVoiceSession.join_team), listening, the
##   microphone off (LOCK-30); across scenes it stays (Voice is an autoload). In the background the voice drops (as
##   Journey's); back in front the team zone says `Voice paused` and `Reconnect` joins again (1F) — never by itself.
## - Every action sends at once (no Save): its key waits (pending()), the team changes with the server's answer. Lines go
##   to ParcelFriends' toast (the page or scene on top): `Invite sent`, `Joined voice team`, `Left voice team`, …
## - Mute is this phone's alone: a teammate's handle kept in MUTES and set on every join (1E); Mic and Sound are not kept.
##   SEN-C-642 (V-2215): one file per account (another account on this phone starts with none), removed when the account
##   is deleted here; the former one-file-for-the-phone list is dropped (no account to give it to).
## - Banned from voice (SEN-C-638; design SEN-C-540 v2 figure 5 "can listen, can't talk"): the player stays in the voice
##   room listening on a listen-only grant (PartyVoiceSession.can_speak false); the mic key shows the lock and Mic on says
##   the ban's line. When it ends (or is lifted) a fresh grant lets them talk, without leaving the team (SEN-C-642).
## - The chat terms (C-526) not agreed to (TERMS_REQUIRED) at Join, an invitation or the voice room: the terms card first
##   (ParcelFriends.agree_to_chat), then once more; agreed later anywhere, the voice room is joined again (SEN-C-642).
## - An invitation shows as the invite card over the newest host still visible (push_host: the scenes at y 140, or 188
##   while in a team; the full-screen pages at 88), one at a time, gone at its end (2B, 2F).
## - The faces show each player's own avatar picture (pictures, ParcelTeamPictures, SEN-C-824): the team's and an
##   invitation's members carry its sha256; this player's own is this phone's photo (AvatarPhoto).
## Every text is a proposal for PM's final copy (SEN-C-45).

signal changed
## The microphone was refused before and Mic on was pressed again: the host explains (5D).
signal explain_microphone
## The invite card came up or went away (its host's scene keeps its own top cards clear of it).
signal card_changed

const NODE_NAME := "VoiceTeam"
const Api := preload("res://modules/dynamic_farm/parcel_voice_team_api.gd")
const Pictures := preload("res://modules/dynamic_farm/parcel_team_pictures.gd")
const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
## One account's Mutes (SEN-C-642): %s is the account's own key (sha256 of its user id, 16 hex).
const MUTES := "user://dynamic_farm_voice_mutes_%s.json"
## SEN-C-542's list, one for the whole phone: removed, it cannot be told whose it was (V-2215).
const MUTES_SHARED := "user://dynamic_farm_voice_mutes.json"
## How long an invitation's icon waits after it went (the server's invite_ttl_ms, C-534 §5 defaults).
const INVITE_MS := 60000

const INVITE_SENT := "Invite sent"
const JOINED := "Joined voice team"
const LEFT := "Left voice team"
const REMOVED_ME := "Removed from voice team"
const REMOVED := "Removed %s from team"
const ENDED := "Voice team ended"
const FULL := "Team is full"
const CANT_INVITE := "Can't invite %s right now"
const BANNED_UNTIL := "Voice chat is off for you until %s."
const BANNED := "Voice chat is off for you."
const FAILED := "Didn't go through · try again"
## SEN-C-740: Mic on on a device without a microphone (listening goes on).
const NO_MICROPHONE := "No microphone found"
const BLOCKED := "Blocked %s"
const REPORT_SENT := "Report sent"
const REPORT_ALREADY := "You already reported this"
const REPORT_LIMIT := "Report limit reached · try tomorrow"

## Tests: a scripted server (ParcelVoiceTeamApi with `request` set); null builds one on Net's client.
var api: RefCounted
var _net_api: RefCounted
## Tests: stand-ins for the Net autoload, ParcelFriends and the Voice autoload; found at run time otherwise.
var net: Node
var friends: Node
var voice: Node
## Tests: the clock (ms) and the device's unix ms.
var clock := Callable(Time, &"get_ticks_msec")
## Tests: their own files (a pattern with one %s, as MUTES).
var mutes_path := MUTES

## The server has the voice team (its DF_VOICE): null until a read came back, then true / false.
var available: Variant = null
## The team as last told ({} none): {id, leader, members: [{handle, name, avatar}], max} (avatar: the picture's sha256).
var team := {}
## Invitations to this player still open: [{team, from, name, members, expires}] (expires: the server's unix ms).
var invites: Array = []
## The voice ban's end (the server's unix ms), 0 none.
var banned_until := 0
## The age answer the server keeps (true / false), null none yet.
var server_age: Variant = null
## The voice dropped in the background while in a team: Reconnect (1F).
var paused := false
## This phone's own Mute: handle → true.
var mutes := {}
## SEN-C-824: the members' avatar pictures (texture(handle, sha), of(member); `arrived` when one comes).
var pictures: RefCounted = _make_pictures()
## Tests: this phone's own photo (func() -> Texture2D); AvatarPhoto's otherwise.
var own_picture := Callable()

var _pending := {}          # handle (or "" for the team's own keys) → the action on its way
var _invited := {}          # handle → clock ms the invitation's icon waits till
var _hosts: Array = []      # [{node, top: Callable}], the newest last
var _card: Control          # the invite card showing
var _card_invite := {}
var _seen := ""             # the account the team belongs to
var _seen_user := ""        # its user id (the Mutes' file)
var _reading := false
var _read_again := false
var _actions := 0
var _was_connected := false
var _age_sent := ""         # the account whose age answer went to the server this launch
var _gave_up := ""          # the team whose voice room refused for good (banned, age, terms): not joined again by itself
var _gave_up_code := ""     # why (the session's final code)

## The one service, created under the Net autoload on first use (null without Net).
static func service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	var host := tree.root.get_node_or_null("Net") if tree != null else null
	if host == null: return null
	var existing := host.get_node_or_null(NODE_NAME)
	if existing != null: return existing
	var s: Node = load("res://modules/dynamic_farm/parcel_voice_team.gd").new()
	s.name = NODE_NAME
	host.add_child(s)
	return s

func _make_pictures() -> RefCounted:
	var p: RefCounted = Pictures.new()
	p.fetch = func(handle: String) -> Dictionary:
		var a := _api()
		return await a.picture(handle) if a != null else {"ok": false, "code": "NETWORK"}
	p.self_handle = self_handle
	p.clock = func() -> int: return int(clock.call())
	p.own = func() -> Texture2D:
		if own_picture.is_valid(): return own_picture.call()
		var photo := AvatarPhoto.service()
		return photo.texture if photo != null else null
	return p

func _ready() -> void:
	if net == null: net = get_node_or_null("/root/Net")
	var photo := AvatarPhoto.service() if not own_picture.is_valid() else null
	if photo != null: photo.changed.connect(func(_t): pictures.arrived.emit(self_handle()))
	if friends == null: friends = load("res://modules/dynamic_farm/parcel_friends.gd").service()
	if voice == null: voice = get_node_or_null("/root/Voice")
	if friends != null:
		friends.changed.connect(_friends_changed)
		var social: Node = friends.get("social")
		if social != null: social.message.connect(_on_social)
	if voice != null:
		voice.changed.connect(_voice_changed)
		if voice.has_signal("microphone_refused"): voice.microphone_refused.connect(func(): explain_microphone.emit())
		if voice.has_signal("microphone_failed"): voice.microphone_failed.connect(_microphone_failed)
	if mutes_path == MUTES and FileAccess.file_exists(MUTES_SHARED): DirAccess.remove_absolute(ProjectSettings.globalize_path(MUTES_SHARED))
	_seen = _identity()
	_seen_user = _user()
	_load_mutes()
	if _seen != "": refresh.call_deferred()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			# the system's microphone question pauses the app too: the room stays (PartyVoiceSession keeps it)
			if in_team() and not (voice != null and voice.has_method("asking_microphone") and voice.asking_microphone()):
				paused = true
				changed.emit()
		NOTIFICATION_APPLICATION_RESUMED:
			if _seen != "": refresh.call_deferred()

func _process(_dt: float) -> void:
	if _identity() != _seen:
		_reset()
		return
	var now := int(clock.call())
	var gone := false
	for h in _invited.keys():
		if now >= int(_invited[h]):
			_invited.erase(h)
			gone = true
	var unix := _unix_ms()
	var before := invites.size()
	invites = invites.filter(func(i): return int(i.expires) <= 0 or int(i.expires) > unix)
	if invites.size() != before: gone = true
	if banned_until > 0 and unix >= banned_until:
		banned_until = 0
		if _gave_up_code == "VOICE_BANNED": _give_up_cleared()   # an older server's refusal (V-2217 suggestion 2)
		_follow_voice()
		# a listen-only grant from the ban: a fresh one now, which lets the player talk (SEN-C-642; the server also retires
		# it at its next heartbeat and says voice_changed)
		if _in_room() and voice.get("can_speak") == false: voice.invalidate_membership()
		gone = true
	if _gave_up != "" and _gave_up_code == "TERMS_REQUIRED" and _terms_agreed():   # agreed meanwhile (any chat place)
		_give_up_cleared()
		_follow_voice()
		gone = true
	if is_instance_valid(_card) and not _card_invite.is_empty() and not invites.any(func(i): return i.team == _card_invite.team):
		close_card()
	if gone: changed.emit()

## Who is signed in ("" nobody): the team belongs to that account.
func _identity() -> String:
	if net == null or net.get("account") == null or not net.account.signed_in(): return ""
	return "%s|%s" % [net.account.get("user_id"), net.account.get("token")]

func _user() -> String:
	if net == null or net.get("account") == null or not net.account.signed_in(): return ""
	return str(net.account.get("user_id"))

func _reset() -> void:
	# the account deleted here (Net.deleted_here, C-243): its Mutes go with it (V-2215)
	if _seen_user != "" and net != null and net.get("deleted_here") == true:
		var gone := _mutes_file(_seen_user)
		if FileAccess.file_exists(gone): DirAccess.remove_absolute(ProjectSettings.globalize_path(gone))
	_seen = _identity()
	_seen_user = _user()
	_load_mutes()
	_leave_voice()
	team = {}
	invites = []
	banned_until = 0
	server_age = null
	paused = false
	_give_up_cleared()
	_pending.clear()
	_invited.clear()
	_actions += 1
	_net_api = null
	pictures.clear()
	close_card()
	changed.emit()
	if _seen != "": refresh()

func _api() -> RefCounted:
	if _seen == "": return null
	if api != null: return api
	if _net_api == null and net != null and net.get("client") is ApiClient: _net_api = Api.new(net.client)
	return _net_api

## This player's one-way handle (the server's publicPlayer: sha256 of `p0-online/` + the player id, 16 hex); "" unknown.
func self_handle() -> String:
	if net == null or net.get("account") == null: return ""
	var pid := str(net.account.get("player_id"))
	return ("p0-online/" + pid).sha256_text().substr(0, 16) if pid != "" and pid != "<null>" else ""

# ---------------------------------------------------------------- what shows
## The voice team's entries show (Friends' invite icons, the team zone, the scene's pill and mic key).
func shows() -> bool:
	if available != true or friends == null or not friends.shows(): return false
	if voice == null or not voice.supported(): return false
	if not AgeGate.voice_allowed() or server_age == false: return false
	return true

## In a team with someone else (a team of one, an invitation out, shows nothing yet: 1A).
func in_team() -> bool: return team.get("members", []).size() >= 2

func is_leader() -> bool: return not team.is_empty() and str(team.get("leader", "")) == self_handle()

func members() -> Array: return team.get("members", [])

func team_max() -> int: return int(team.get("max", 8))

func is_member(handle: String) -> bool: return members().any(func(m): return m.handle == handle)

## This player, first; then the others in the order they joined (1B).
func members_shown() -> Array:
	var me := self_handle()
	var mine: Array = members().filter(func(m): return m.handle == me)
	return mine + members().filter(func(m): return m.handle != me)

func pending(key: String) -> bool: return _pending.has(key)

func banned() -> bool: return banned_until > 0 and _unix_ms() < banned_until

func banned_text() -> String:
	return BANNED_UNTIL % date_text(banned_until) if banned_until > 0 else BANNED

## A date in the phone's local time, `Dec 12` (README §5).
static func date_text(unix_ms: int) -> String:
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var t := Time.get_datetime_dict_from_unix_time(floori(unix_ms / 1000.0) + bias)
	return "%s %d" % [MONTHS[int(t.month) - 1], int(t.day)]

## A friend row's invite icon: "" none, "invite", "waiting" (invited, not answered: 2A), "full" (2D).
## Only the leader invites, or anyone not in a team (SEN-Q-871 point 4); only online friends, not already teammates.
func invite_state(handle: String) -> String:
	if not shows() or banned() or friends.relation(handle) != "friend" or friends.online_of(handle) != true: return ""
	if not team.is_empty() and not is_leader(): return ""
	if is_member(handle): return ""
	if _invited.has(handle) or pending(handle): return "waiting"
	if not team.is_empty() and members().size() >= team_max(): return "full"
	return "invite"

## Someone in the team is speaking now (the voice room's word; only those this phone hears).
func speaking(handle: String) -> bool:
	if voice == null: return false
	for p in voice.participants:
		if p is Dictionary and str(p.get("id", "")) == handle: return bool(p.get("speaking", false))
	return false

func anyone_speaking() -> bool:
	return members().any(func(m): return m.handle != self_handle() and speaking(m.handle))

func microphone_on() -> bool: return voice != null and voice.active() and voice.microphone

## This player may talk: not banned (the server's status) and the voice room's grant not listen-only (SEN-C-638). False
## shows the mic key's lock (5A / 5B).
func can_speak() -> bool:
	if banned(): return false
	return not (_in_room() and voice.get("can_speak") == false)

func listening() -> bool: return voice == null or not voice.active() or voice.listening

## The system refused the microphone (Mic off and the scene key carry the red `!`, 5D).
func microphone_refused() -> bool: return voice != null and bool(voice.get("microphone_denied"))

func is_muted(handle: String) -> bool: return mutes.has(handle)

# ---------------------------------------------------------------- reading
func refresh() -> void:
	if _reading:
		_read_again = true
		return
	var a := _api()
	if a == null: return
	_reading = true
	var actions := _actions
	var seen := _seen
	var got = await a.status()
	_reading = false
	if not is_inside_tree() or seen != _seen: return
	if got is String and got == Api.OFF:
		available = false
		_adopt_team({})
		invites = []
	elif got is Dictionary and actions == _actions:
		available = true
		server_age = got.age_ok
		AgeGate.adopt(server_age)   # C-718: the account's answer holds on this phone too (chat as well as voice)
		banned_until = int(got.voice_banned_until)
		invites = got.invites
		_adopt_team(got.team)
		_offer_card()
		if server_age == null and AgeGate.enabled() and AgeGate.answered() and _age_sent != _seen:
			_age_sent = _seen
			var r: Dictionary = await a.age(AgeGate.passed())
			if r.ok and r.get("age_ok") is bool and seen == _seen: server_age = r.age_ok
	changed.emit()
	if _read_again:
		_read_again = false
		refresh()

## The team as the server said ({} none): the voice room follows it.
func _adopt_team(t: Dictionary) -> void:
	var had := in_team()
	team = t
	if team.is_empty():
		paused = false
		_give_up_cleared()
		_invited.clear()
	for h in _invited.keys(): if is_member(h): _invited.erase(h)
	if in_team() and not had: paused = false
	_follow_voice()
	_apply_mutes()
	changed.emit()

## This phone's Mutes onto the voice room for everyone in the team now (V-2217: one muted before who joins while the room
## is already up is muted too, not only those there at the join).
func _apply_mutes() -> void:
	if voice == null or not voice.active() or voice.get("listen_first") != true: return
	for m in members(): if mutes.has(m.handle): voice.set_muted(m.handle, true)

## Joined while in a team (not paused, the app in front); left otherwise. Banned, the room stays: listening only
## (SEN-C-642, the server's listen-only grant).
func _follow_voice() -> void:
	if voice == null: return
	var want := in_team() and shows() and not paused and str(team.get("id", "")) != _gave_up
	if want and not voice.active():
		var a := _api()
		if a == null: return
		voice.join_team(func(action: String, body: Dictionary) -> Dictionary: return await a.voice(action, body))
		_apply_mutes()   # whichever way the room was joined (V-2225 suggestion 1: the mic key's too)
	elif not want and voice.active() and voice.get("listen_first") == true:
		voice.leave()

func _leave_voice() -> void:
	if _in_room(): voice.leave()

## The team's voice room is joined on this phone (not Journey's or P0's session).
func _in_room() -> bool: return voice != null and voice.active() and voice.get("listen_first") == true

func _give_up_cleared() -> void:
	_gave_up = ""
	_gave_up_code = ""

func _friends_changed() -> void:
	var connected: bool = friends != null and friends.social_connected()
	if connected and not _was_connected: refresh()   # the server's pushes resume: read what was missed
	_was_connected = connected
	_follow_voice()
	changed.emit()

func _voice_changed() -> void:
	if voice == null: return
	if not voice.active() and str(voice.error) in PartyVoiceSession.FINAL_CODES and voice.get("listen_first") == true and in_team() \
			and _gave_up != str(team.id):
		_gave_up = str(team.id)   # a refusal for good: the server's status says why (the ban's end)
		_gave_up_code = str(voice.error)
		if _gave_up_code == "TERMS_REQUIRED": _terms_refused()   # the version moved on: asked again, then joined again
		refresh()
	# the room dropped in the background, also with the system's microphone question up (Home stops the app and the
	# plugin ends the room, V-2215): `Voice paused` and Reconnect, never back by itself (1F)
	if not voice.active() and voice.get("left_in_background") == true and voice.get("listen_first") == true and in_team() and not paused:
		paused = true
	changed.emit()

func _on_social(m: Dictionary) -> void:
	if _seen == "": return
	match str(m.get("t", "")):
		"team":
			if m.get("id") == null:
				var why := str(m.get("reason", ""))
				var was := in_team()
				_actions += 1
				_adopt_team({})
				if was and why == "removed": friends.say(REMOVED_ME)
				elif was and why == "ended": friends.say(ENDED)
			else:
				_actions += 1
				_adopt_team(Api.read_team(m))
		"team_invite":
			var i := Api.read_invite(m)
			if i.is_empty(): return
			invites = invites.filter(func(x): return x.team != i.team) + [i]
			changed.emit()
			_offer_card(i)
		"voice_changed":
			if voice != null and voice.active() and voice.get("listen_first") == true: voice.invalidate_membership()
			refresh()

# ---------------------------------------------------------------- actions
## Invite a friend (2A): a team is made with the first one (the server's). The chat terms not agreed to: their card over
## `layer` (the newest host by default) first, then once more (SEN-C-642).
func invite(handle: String, layer: Control = null) -> void:
	var a := _api()
	if a == null or pending(handle): return
	var who: Dictionary = friends.row(handle)
	if not team.is_empty() and members().size() >= team_max():
		friends.say(FULL, ToastLayer.Severity.INFO)
		return
	_pending[handle] = "invite"
	changed.emit()
	var seen := _seen
	var r: Dictionary = await a.invite(handle)
	if seen == _seen and str(r.get("code", "")) == "TERMS_REQUIRED":
		if not await _agree_terms(layer) or seen != _seen:
			_pending.erase(handle)
			changed.emit()
			return
		r = await a.invite(handle)
	_pending.erase(handle)
	if seen != _seen: return
	if r.ok:
		_invited[handle] = int(clock.call()) + INVITE_MS
		if r.get("team") is Dictionary and not r.team.is_empty():
			_actions += 1
			_adopt_team(r.team)
		friends.say(INVITE_SENT, ToastLayer.Severity.SUCCESS)
	else:
		match str(r.code):
			"TEAM_FULL": friends.say(FULL, ToastLayer.Severity.INFO)
			"VOICE_BANNED": _banned(r)
			"OFF": _off()
			_: friends.say(CANT_INVITE % friends.shown_name(who if not who.is_empty() else {"handle": handle}), ToastLayer.Severity.INFO)
		if str(r.code) in ["NOT_LEADER", "ALREADY_IN_TEAM"]: refresh()
	changed.emit()

## Join (2B): `switch_` once the player said yes to leaving their team (2C). Returns the server's code ("" joined;
## "IN_TEAM": in another team, ask first; "TERMS": the chat terms' card answered Not now). The chat terms not agreed to:
## their card over `layer` (the newest host by default) first, then once more (SEN-C-642).
func accept(invite_: Dictionary, switch_ := false, layer: Control = null) -> String:
	var a := _api()
	if a == null or pending("team"): return "BUSY"
	_pending["team"] = "accept"
	changed.emit()
	var seen := _seen
	var r: Dictionary = await a.accept(str(invite_.team), switch_)
	if seen == _seen and not r.ok and str(r.code) == "TERMS_REQUIRED":
		if not await _agree_terms(layer) or seen != _seen:
			_pending.erase("team")
			changed.emit()
			return "TERMS" if seen == _seen else "GONE"
		r = await a.accept(str(invite_.team), switch_)
	_pending.erase("team")
	if seen != _seen: return "GONE"
	if r.ok:
		invites = invites.filter(func(x): return x.team != invite_.team)
		paused = false
		_actions += 1
		_adopt_team(r.get("team", {}))
		friends.say(JOINED, ToastLayer.Severity.SUCCESS)
		changed.emit()
		return ""
	match str(r.code):
		"IN_TEAM":
			changed.emit()
			return "IN_TEAM"
		"TEAM_FULL": friends.say(FULL, ToastLayer.Severity.INFO)
		"VOICE_BANNED": _banned(r)
		"OFF": _off()
		_: friends.say(FAILED, ToastLayer.Severity.ERROR)
	invites = invites.filter(func(x): return x.team != invite_.team)
	changed.emit()
	refresh()
	return str(r.code)

## Not now (2B): the inviter is not told; the card goes either way.
func decline(invite_: Dictionary) -> void:
	invites = invites.filter(func(x): return x.team != invite_.team)
	changed.emit()
	var a := _api()
	if a != null: await a.decline(str(invite_.team))

## Leave (1G): at once, no confirmation.
func leave() -> void:
	var a := _api()
	if a == null or pending("team") or team.is_empty(): return
	_pending["team"] = "leave"
	changed.emit()
	var seen := _seen
	var r: Dictionary = await a.leave()
	_pending.erase("team")
	if seen != _seen: return
	if r.ok or str(r.code) == "NOT_IN_TEAM":
		_actions += 1
		_adopt_team({})
		friends.say(LEFT, ToastLayer.Severity.SUCCESS)
	else: friends.say(FAILED, ToastLayer.Severity.ERROR)
	changed.emit()

## Remove from team (1D, the leader only).
func kick(handle: String) -> void:
	var a := _api()
	if a == null or pending(handle) or not is_leader(): return
	var who := member_row(handle)
	_pending[handle] = "kick"
	changed.emit()
	var seen := _seen
	var r: Dictionary = await a.kick(handle)
	_pending.erase(handle)
	if seen != _seen: return
	if r.ok:
		_actions += 1
		_adopt_team(r.get("team", {}) if r.get("team") is Dictionary else {})
		friends.say(REMOVED % friends.shown_name(who), ToastLayer.Severity.SUCCESS)
	else:
		friends.say(FAILED, ToastLayer.Severity.ERROR)
		refresh()
	changed.emit()

## Block a teammate (5G): the server blocks, ends the friendship and splits the team (§12.1.6). True when done.
func block(handle: String) -> bool:
	var a := _api()
	if a == null or pending(handle): return false
	var who := member_row(handle)
	_pending[handle] = "block"
	changed.emit()
	var seen := _seen
	var r: Dictionary = await a.block(handle)
	_pending.erase(handle)
	if seen != _seen: return false
	changed.emit()
	if not r.ok:
		friends.say(FAILED, ToastLayer.Severity.ERROR)
		refresh()
		return false
	mutes.erase(handle)
	_save_mutes()
	if friends.relation(handle) == "friend": friends.drop(handle)
	else: friends.refresh()
	friends.say(BLOCKED % friends.shown_name(who), ToastLayer.Severity.SUCCESS)
	refresh()
	return true

## Report a teammate (5E / 5F): "sent", "already", "limit" or "failed". `Offensive chat` goes as offensive_message
## (SEN-C-642): the server keeps it, not counted for the automatic voice ban (C-638#33).
func report(handle: String, reason: String) -> String:
	var a := _api()
	if a == null: return "failed"
	var r: Dictionary = await a.report(handle, reason)
	if r.ok: return "already" if r.get("already") == true else "sent"
	return "limit" if str(r.code) == "REPORT_LIMIT" else "failed"

## Mic on / off (1B, 1C, 3A, 3B): banned, the ban's line (5A / 5B); refused before, the explanation (5D); the room
## refused for the chat terms, their card first (SEN-C-642).
func set_microphone(on: bool) -> void:
	if voice == null or not in_team(): return
	if on and banned():
		friends.say(banned_text(), ToastLayer.Severity.INFO)
		return
	if on and _in_room() and voice.get("can_speak") == false:
		# the ban over here, the grant still listen-only: a fresh one (the key works once it comes)
		voice.invalidate_membership()
		refresh()
		return
	if not voice.active():
		if paused:   # the key while `Voice paused` (1F): back into the room, the microphone still off
			reconnect()
			return
		if on and _gave_up == str(team.get("id", "")) and _gave_up_code == "TERMS_REQUIRED":
			var seen := _seen
			if not await _agree_terms() or seen != _seen or not in_team(): return
			_give_up_cleared()
		_follow_voice()
		if not voice.active(): return
	voice.set_microphone(on)
	changed.emit()

func toggle_microphone() -> void: set_microphone(not microphone_on())

## SEN-C-740: the microphone could not come on — none on this device, or the plugin failed; the key stays Mic off.
func _microphone_failed(code: String) -> void:
	if friends == null or not in_team(): return
	if code == "MICROPHONE_UNAVAILABLE": friends.say(NO_MICROPHONE, ToastLayer.Severity.INFO)
	else: friends.say(FAILED, ToastLayer.Severity.ERROR)
	changed.emit()

## Sound on / off (1E): off, nobody is heard and nothing is downloaded.
func set_listening(on: bool) -> void:
	if voice == null or not in_team(): return
	voice.set_listening(on)
	changed.emit()

## Mute / Unmute one teammate on this phone (1E), kept for the next time in a team together.
func set_muted(handle: String, on: bool) -> void:
	if on: mutes[handle] = true
	else: mutes.erase(handle)
	_save_mutes()
	if voice != null: voice.set_muted(handle, on)
	changed.emit()

## Reconnect (1F): back from the background, the voice room again (the microphone off).
func reconnect() -> void:
	if not in_team(): return
	paused = false
	_give_up_cleared()
	_follow_voice()
	_apply_mutes()
	changed.emit()

func open_app_settings() -> void:
	if voice != null and voice.has_method("open_app_settings"): voice.open_app_settings()

func member_row(handle: String) -> Dictionary:
	for m in members(): if m.handle == handle: return m
	var r: Dictionary = friends.row(handle) if friends != null else {}
	return r if not r.is_empty() else {"handle": handle, "name": ""}

func _banned(r: Dictionary) -> void:
	if r.get("until") is int: banned_until = int(r.until)
	friends.say(banned_text(), ToastLayer.Severity.INFO)
	_follow_voice()

# ---------------------------------------------------------------- the chat terms (C-526, SEN-C-642)
## The chat terms' card over `layer` (the newest host showing when null) — ParcelFriends.agree_to_chat; true once agreed.
func _agree_terms(layer: Control = null) -> bool:
	if friends == null or not friends.has_method("agree_to_chat"): return false
	_terms_refused()   # the server said TERMS_REQUIRED: the version this session knew is not enough
	var l: Control = layer if is_instance_valid(layer) else (_host().get("node") as Control if not _host().is_empty() else null)
	if l == null or not l.is_inside_tree(): return false
	var ok: bool = await friends.agree_to_chat(l, null)
	if ok and _gave_up_code == "TERMS_REQUIRED": _give_up_cleared()
	return ok

func _terms_gate() -> RefCounted:
	return friends.chat_terms() if friends != null and friends.has_method("chat_terms") else null

func _terms_refused() -> void:
	var gate := _terms_gate()
	if gate != null: gate.refused()

func _terms_agreed() -> bool:
	var gate := _terms_gate()
	return gate != null and int(gate.get("agreed_version")) > 0

func _off() -> void:
	available = false
	_adopt_team({})
	invites = []
	close_card()

# ---------------------------------------------------------------- the invite card (2B, 2F)
## `host` shows the invite card while it is the newest still visible; `top` (a Callable → float) its top edge there.
func push_host(host: Control, top: Callable) -> void:
	pop_host(host)
	_hosts.append({"node": host, "top": top})
	if not invites.is_empty() and not is_instance_valid(_card): _offer_card()

func pop_host(host: Control) -> void:
	_hosts = _hosts.filter(func(h): return is_instance_valid(h.node) and h.node != host)

func _host() -> Dictionary:
	for i in range(_hosts.size() - 1, -1, -1):
		var h: Dictionary = _hosts[i]
		if is_instance_valid(h.node) and (h.node as CanvasItem).is_visible_in_tree(): return h
	return {}

## The newest invitation (or `i`) as the card, replacing one showing (one at a time, 2B).
func _offer_card(i: Dictionary = {}) -> void:
	if not shows(): return
	var showing: Dictionary = i if not i.is_empty() else (invites.back() if not invites.is_empty() else {})
	if showing.is_empty(): return
	if is_instance_valid(_card) and _card_invite.get("team") == showing.team: return
	var h := _host()
	if h.is_empty(): return
	close_card()
	var Card: GDScript = load("res://scenes/dynamic_farm/voice_team_ui.gd").InviteCard
	var card: Control = Card.new(self, showing, int(showing.expires) - _unix_ms())
	(h.node as Control).add_child(card)
	card.offset_top = float(h.top.call())   # its offsets: a position set before it is laid out would push its right edge out
	card.offset_bottom = card.offset_top
	_card = card
	_card_invite = showing
	card.tree_exited.connect(func(): card_changed.emit())
	card_changed.emit()

func close_card() -> void:
	if is_instance_valid(_card): _card.queue_free()
	_card = null
	_card_invite = {}

func invite_card() -> Control: return _card if is_instance_valid(_card) else null

# ---------------------------------------------------------------- kept on the phone
## One account's Mutes file ("" when nobody is signed in).
func _mutes_file(user: String) -> String:
	return mutes_path % user.sha256_text().substr(0, 16) if user != "" else ""

func _load_mutes() -> void:
	mutes = {}
	var path := _mutes_file(_seen_user)
	if path == "" or not FileAccess.file_exists(path): return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary and data.get("muted") is Array:
		for h in data.muted: if h is String and h.length() == 16: mutes[h] = true

func _save_mutes() -> void:
	var path := _mutes_file(_seen_user)
	if path == "": return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify({"muted": mutes.keys()}))

func _unix_ms() -> int: return int(Time.get_unix_time_from_system() * 1000.0)

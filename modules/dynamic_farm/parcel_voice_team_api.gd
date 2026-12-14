extends RefCounted
## SEN-C-542: the dynamic farm's voice team on the server (SEN-C-541, server/src/parcels/voice_team.ts; plan
## docs/plans/C-534.md §2). Accounts only; people are named by the one-way handle, a team by its id (16 hex). Over the
## signed-in ApiClient whose base ends in /v1.
##   status()                 → {team, invites, max, age_ok, age_gate, voice_banned_until} as read; OFF when the server
##                              has no voice (503 VOICE_UNAVAILABLE, DF_VOICE unset; or 404 on an older server);
##                              UNAUTHENTICATED (401); null when nothing came back
##   invite(handle)           → {ok: true, team, expires} or {ok: false, code}
##   accept(team, switch_)    → {ok: true, team} or {ok: false, code}
##   decline / leave / kick / block / report / age → {ok: true, …} or {ok: false, code}
##   voice(action, body)      → {ok, json}: PartyVoiceSession.join_team's grant requests (join / heartbeat / leave)
##   picture(handle)          → {ok: true, png: PackedByteArray, sha256} or {ok: false, code}: a teammate's (or an inviting
##                              team member's) avatar picture (SEN-C-824; NO_AVATAR, NOT_FOUND, NETWORK)
## A member ({handle, name, avatar}) carries its avatar picture's sha256 as `avatar` ("" for none, or from an older server).
## A refusal's code is the server's (NOT_FOUND, NOT_LEADER, TEAM_FULL, IN_TEAM, NOT_ONLINE, NOT_AVAILABLE, TOO_FAST,
## VOICE_BANNED with `until`, AGE_GATE, TERMS_REQUIRED, …) or "NETWORK" when nothing came back.

const BASE := "/parcels/voice"
const OFF := "off"
const UNAUTHENTICATED := "unauthenticated"
## The reasons a teammate may be reported for (the server's TEAM_REPORT_REASONS, SEN-C-638).
const REASONS := ["offensive_voice", "offensive_message", "harassment", "offensive_name", "cheating", "other"]

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary, status?: int}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func status() -> Variant:
	var r := await _call("GET", BASE + "/team", null)
	var status_ := int(r.get("status", 0))
	if status_ == 503 or status_ == 404: return OFF
	if status_ == 401: return UNAUTHENTICATED
	return read_status(r.json) if r.ok else null

func invite(handle: String) -> Dictionary: return await _post("/team/invite", {"handle": handle})
func accept(team: String, switch_ := false) -> Dictionary:
	return await _post("/team/accept", {"team": team, "switch": switch_} if switch_ else {"team": team})
func decline(team: String) -> Dictionary: return await _post("/team/decline", {"team": team})
func leave() -> Dictionary: return await _post("/team/leave", {})
func kick(handle: String) -> Dictionary: return await _post("/team/kick", {"handle": handle})
func block(handle: String) -> Dictionary: return await _post("/team/block", {"handle": handle})
## The age page's answer (C-531): the server keeps it too (SEN-Q-871 point 6). {ok: true, age_ok} or a refusal.
func age(ok: bool) -> Dictionary: return await _post("/age", {"ok": ok})

## A report of a teammate. The drawer's `Offensive chat` (D-1453 5E) goes as itself, offensive_message (SEN-C-642): the
## server takes it from a teammate since SEN-C-638 and counts it for the text chat's automatic mute, not the voice ban
## (C-638#33). A reason the team's report does not take goes as `other`.
func report(handle: String, reason: String) -> Dictionary:
	var sent := reason if REASONS.has(reason) else "other"
	return await _post("/team/report", {"handle": handle, "reason": sent})

## PartyVoiceSession.join_team's request: POST /v1/parcels/voice/{join,heartbeat,leave}.
func voice(action: String, body: Dictionary) -> Dictionary:
	var path: String = {"join": "/join", "heartbeat": "/heartbeat", "leave": "/leave"}.get(action, "")
	if path == "": return {"ok": false, "json": {"code": "SCHEMA"}}
	var r := await _call("POST", BASE + path, body)
	return {"ok": r.ok, "json": r.json}

## SEN-C-824: GET /v1/parcels/voice/team/avatar/<handle>.
func picture(handle: String) -> Dictionary:
	var r := await _call("GET", BASE + "/team/avatar/" + handle.uri_encode(), null)
	var json: Dictionary = r.json if r.json is Dictionary else {}
	if r.ok and json.get("png_base64") is String:
		var png := Marshalls.base64_to_raw(str(json.png_base64))
		if not png.is_empty(): return {"ok": true, "png": png, "sha256": str(json.get("sha256", ""))}
	var code = json.get("code")
	return {"ok": false, "code": str(code) if code is String and code != "" else "NETWORK"}

## A member's avatar picture's sha256 from the server ({handle, name, avatar}), "" for none.
static func _avatar(m: Dictionary) -> String:
	var a = m.get("avatar")
	return str(a) if a is String else ""

func _post(path: String, body: Dictionary) -> Dictionary:
	var r := await _call("POST", BASE + path, body)
	if r.ok:
		var out: Dictionary = (r.json as Dictionary).duplicate(true)
		out["ok"] = true
		if out.has("team"): out["team"] = read_team(out.team)
		return out
	var code = r.json.get("code") if r.json is Dictionary else null
	var refused := {"ok": false, "code": str(code) if code is String and code != "" else ("OFF" if int(r.get("status", 0)) in [404, 503] else "NETWORK")}
	for k in ["until", "retry_after", "version"]:
		if r.json is Dictionary and (r.json.get(k) is float or r.json.get(k) is int): refused[k] = int(r.json[k])
	return refused

## The server's team ({id, leader, members: [{handle, name, avatar}], max}), checked; {} for none (null, or not a team).
static func read_team(json: Variant) -> Dictionary:
	if not (json is Dictionary) or not (json.get("id") is String) or str(json.id) == "" or not (json.get("members") is Array):
		return {}
	var members: Array = []
	for m in json.members:
		if not (m is Dictionary) or not (m.get("handle") is String) or str(m.handle) == "": continue
		members.append({"handle": str(m.handle), "name": str(m.name) if m.get("name") is String else "", "avatar": _avatar(m)})
	if members.is_empty(): return {}
	return {"id": str(json.id), "leader": str(json.get("leader", "")), "members": members,
		"max": int(json.get("max", 8)) if (json.get("max") is float or json.get("max") is int) else 8}

## An invitation ({team, from, name, members, expires}), checked; {} when not one.
static func read_invite(json: Variant) -> Dictionary:
	if not (json is Dictionary) or not (json.get("team") is String) or not (json.get("from") is String): return {}
	var members: Array = []
	if json.get("members") is Array:
		for m in json.members:
			if m is Dictionary and m.get("handle") is String:
				members.append({"handle": str(m.handle), "name": str(m.name) if m.get("name") is String else "", "avatar": _avatar(m)})
	var expires = json.get("expires")
	return {"team": str(json.team), "from": str(json.from), "name": str(json.name) if json.get("name") is String else "",
		"members": members, "expires": int(expires) if (expires is float or expires is int) else 0}

static func read_status(json: Variant) -> Variant:
	if not (json is Dictionary): return null
	var invites: Array = []
	if json.get("invites") is Array:
		for i in json.invites:
			var got := read_invite(i)
			if not got.is_empty(): invites.append(got)
	var until = json.get("voice_banned_until")
	var age_ok = json.get("age_ok")
	return {"team": read_team(json.get("team")), "invites": invites,
		"max": int(json.get("max", 8)) if (json.get("max") is float or json.get("max") is int) else 8,
		"age_ok": age_ok if age_ok is bool else null, "age_gate": json.get("age_gate") != false,
		"voice_banned_until": int(until) if (until is float or until is int) else 0}

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}, "status": 0}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json if r.json is Dictionary else {}, "status": r.status if r.ok else 0}

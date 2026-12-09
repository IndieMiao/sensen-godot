extends RefCounted
## C-524: the dynamic farm's friends on the server (C-522, server/src/parcels/friends.ts; docs/plans/C-522.md). Accounts
## only; a person is named by the room's peer id (a request, from a room) or by the one-way handle (the roster's
## `player`, the same as the Blocked list's), never by an account id. Over the signed-in ApiClient whose base ends in /v1.
##   list()            → {friends: [{handle, name, at, online?, place?, last_seen?, unread?, last?}], incoming: [{handle, name, at}],
##                        outgoing: [{handle, name, at}], max_friends} in the server's order, null when unread
##   send_request(peer) → {ok: true, state: "requested" | "friends"} or {ok: false, code}
##   accept / decline / cancel / remove(handle) → {ok: true, list: (as list())} or {ok: false, code}
## A failure's code is the server's (NOT_IN_ROOM, NOT_FOUND, FRIEND_LIMIT, PEER_FRIEND_LIMIT, PENDING_LIMIT,
## REQUEST_LIMIT, …) or "NETWORK" when nothing came back. `name` is "" for someone with no nickname. A friend's `online`,
## `place`, `last_seen` and `unread` (their messages not read yet) are passed on only when the server gives them
## (SEN-C-523's social connection; not in C-522's list). SEN-C-582: `last`, the latest message between the two
## ({id, mine, text, at}, either way), only when they have chatted.
## C-561: with the server's friends switch off (SEN-C-551, PARCEL_FRIENDS unset) none of these routes exist and every
## call comes back 404 without the friends' `code`: list() then returns OFF and an action fails with the code "OFF".
## (The list itself never answers 404; an action's own 404s carry NOT_FOUND / NOT_IN_ROOM.)
## SEN-C-581: list() returns UNAUTHENTICATED when the server answers 401 (the sign-in token is no longer good).

const BASE := "/parcels/friends"
## list()'s answer when the server has no friends (its switch is off).
const OFF := "off"
## list()'s answer when the token is no longer good (401).
const UNAUTHENTICATED := "unauthenticated"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), json: Dictionary, status?: int}; set, it replaces the client.
var request := Callable()

func _init(p_client: ApiClient = null) -> void:
	client = p_client

func list() -> Variant:
	var r := await _call("GET", BASE, null)
	if int(r.get("status", 0)) == 404: return OFF
	if int(r.get("status", 0)) == 401: return UNAUTHENTICATED
	return read_list(r.json) if r.ok else null

func send_request(peer: int) -> Dictionary:
	var r := await _call("POST", BASE + "/request", {"peer": peer})
	if not r.ok: return _refused(r)
	var state := str(r.json.get("state", ""))
	if state != "requested" and state != "friends": return {"ok": false, "code": "NETWORK"}
	return {"ok": true, "state": state}

func accept(handle: String) -> Dictionary: return await _act("accept", handle)
func decline(handle: String) -> Dictionary: return await _act("decline", handle)
func cancel(handle: String) -> Dictionary: return await _act("cancel", handle)
func remove(handle: String) -> Dictionary: return await _act("remove", handle)

func _act(action: String, handle: String) -> Dictionary:
	var r := await _call("POST", BASE + "/" + action, {"handle": handle})
	if not r.ok: return _refused(r)
	var got = read_list(r.json)
	return {"ok": true, "list": got} if got != null else {"ok": true}

static func _refused(r: Dictionary) -> Dictionary:
	var code = r.json.get("code") if r.json is Dictionary else null
	if code is String and code != "": return {"ok": false, "code": str(code)}
	return {"ok": false, "code": "OFF" if int(r.get("status", 0)) == 404 else "NETWORK"}

## The server's list, each row checked: a row without a handle is dropped. null when it is not a list.
static func read_list(json: Variant) -> Variant:
	if not (json is Dictionary) or not (json.get("friends") is Array) or not (json.get("incoming") is Array) \
			or not (json.get("outgoing") is Array):
		return null
	var out := {"friends": [], "incoming": [], "outgoing": [], "max_friends": int(json.get("max_friends", 0))}
	for key in ["friends", "incoming", "outgoing"]:
		for row in json[key]:
			if not (row is Dictionary) or not (row.get("handle") is String) or str(row.handle) == "": continue
			var r := {"handle": str(row.handle), "name": str(row.name) if row.get("name") is String else ""}
			var at = row.get("since" if key == "friends" else "at")
			r["at"] = int(at) if at is float or at is int else 0
			if row.get("online") is bool: r["online"] = bool(row.online)
			if row.get("place") is String: r["place"] = str(row.place)
			if row.get("last_seen") is float or row.get("last_seen") is int: r["last_seen"] = int(row.last_seen)
			if row.get("unread") is float or row.get("unread") is int: r["unread"] = maxi(0, int(row.unread))
			var last = row.get("last")
			if last is Dictionary and last.get("text") is String and (last.get("id") is float or last.get("id") is int) \
					and (last.get("at") is float or last.get("at") is int):
				r["last"] = {"id": int(last.id), "mine": last.get("mine") == true, "text": str(last.text), "at": int(last.at)}
			out[key].append(r)
	return out

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid(): return await request.call(method, path, body)
	if client == null: return {"ok": false, "json": {}, "status": 0}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "json": r.json if r.json is Dictionary else {}, "status": r.status if r.ok else 0}

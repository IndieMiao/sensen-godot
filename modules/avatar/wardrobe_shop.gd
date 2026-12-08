extends RefCounted
## SEN-C-508: the dressing room's shop (SEN-C-502 scheme A, the owner's Q-816) over the server's wardrobe (SEN-C-507,
## docs/plans/C-507.md). The server is the authority for the coins and what the player owns: read once when the room
## opens (fetch) and taken again from every command's answer; nothing is counted down here.
##   fetch()                     GET /parcels/mine/wardrobe: owned, on sale (price), coins, the farm's version, and the
##                               outfit kept there (Avatar.take_server_outfit: for a phone with no look saved, SEN-C-552)
##   buy(part)                   one `buy` command: the coins go and the part is the player's, or nothing changes
##   save(config, buys)          `buy`s (Buy & save) then `save_outfit` in one batch: all or nothing
## A command answers {ok, code, detail}: code "" when it went through; the server's code when refused (NOT_ENOUGH_COINS
## with detail {coins, need}, PART_NOT_OWNED with detail {parts}, NOT_FOR_SALE, PART_OWNED …), "NETWORK" when no
## answer came. A refusal brings the farm as it is now, so coins and owned are fresh after one too. A stale base version
## (VERSION_CONFLICT: the farm changed elsewhere) is sent again once at the version the server gave. An answer that came
## after another account signed in is not taken (SEN-C-574): a read fails, a command answers ACCOUNT_CHANGED.
## Only with a parcel: without one (farm_version null) the server keeps no coins nor outfit, and nothing is on sale here.

signal changed

enum State { NONE, LOADING, READY, FAILED }

const WARDROBE := "/parcels/mine/wardrobe"
const COMMANDS := "/parcels/mine/commands"
## SEN-C-574: a command's answer came after another account signed in (_send).
const ACCOUNT_CHANGED := "ACCOUNT_CHANGED"

var client: ApiClient
## Tests: (method, path, body) -> {ok: bool (a 2xx), status: int, transport: bool, json: Dictionary}; set, it replaces
## the client.
var request := Callable()
var state := State.NONE
## The farm's coins; -1 without a parcel or before the first answer.
var coins := -1
## The farm's version for the next command's base_version; -1 without a parcel.
var farm_version := -1
## Pack parts on sale here: id -> price.
var prices: Dictionary = {}
## Parts the player bought (pack parts): id -> true. The builtin parts are everyone's (Avatar.owns_part).
var bought: Dictionary = {}
## A command is on its way: one at a time.
var busy := false

func _init(p_client: ApiClient = null) -> void:
	client = p_client

## Whether the server can be asked at all (an account's token, or a test's request).
func can_reach() -> bool:
	return request.is_valid() or (client != null and not str(client.token).is_empty())

## With a parcel, read: the shop can sell and the outfit is saved on the server too.
func has_parcel() -> bool:
	return state == State.READY and farm_version >= 0

## Whether the player owns `part`: the builtin parts and those bought (here, or as this phone last heard).
func owns(part: String) -> bool:
	return bought.has(part) or Avatar.owns_part(part)

func on_sale(part: String) -> bool:
	return has_parcel() and prices.has(part) and not owns(part)

func price(part: String) -> int:
	return int(prices.get(part, 0))

## An effect part (the pack's tier 1, SEN-C-502 c: the gold ✦).
static func is_effect(part: String) -> bool:
	var meta: PartCatalog.AvatarPartMeta = Avatar.catalog.part(part) if Avatar.catalog != null else null
	return meta != null and meta.tier >= 1

func fetch() -> bool:
	if not can_reach():
		state = State.NONE
		changed.emit()
		return false
	state = State.LOADING
	changed.emit()
	var user := str(Avatar.user_id)
	var r := await _call("GET", WARDROBE, null)
	# SEN-C-574: another account signed in while this was read: the answer is the previous account's, not taken (its
	# outfit and parts would go into the new account's saves); read again as when it failed.
	if not r.ok or not Avatar.is_current_user(user):
		state = State.FAILED
		changed.emit()
		return false
	var j: Dictionary = r.json
	prices.clear()
	if j.get("shop") is Array:
		for row in j.shop:
			if row is Dictionary and row.get("part") is String and (row.get("price") is float or row.get("price") is int):
				prices[row.part] = int(row.price)
	_take_bought(j.get("bought"), user)
	coins = int(j.coins) if j.get("coins") is float or j.get("coins") is int else -1
	farm_version = int(j.farm_version) if j.get("farm_version") is float or j.get("farm_version") is int else -1
	# SEN-C-552: the outfit the server keeps, worn from now on by a phone with none of its own saved.
	Avatar.take_server_outfit(j.get("outfit"), user)
	state = State.READY
	changed.emit()
	return true

func buy(part: String) -> Dictionary:
	return await _send([{"type": "buy", "item": part, "count": 1}])

## Buy `buys` (Buy & save) and save `config` in one batch.
func save(config: AvatarConfig, buys: Array = []) -> Dictionary:
	var commands: Array = []
	for part in buys: commands.append({"type": "buy", "item": str(part), "count": 1})
	commands.append({"type": "save_outfit", "appearance": appearance(config)})
	return await _send(commands)

## The outfit as the server takes it ({version: 1, slots}, every slot of the table).
static func appearance(config: AvatarConfig) -> Dictionary:
	var slots := {}
	for slot in Avatar.slot_table.slot_names():
		slots[String(slot)] = String(config.slots.get(slot, ""))
	return {"version": 1, "slots": slots}

func _send(commands: Array) -> Dictionary:
	if busy: return {"ok": false, "code": "BUSY", "detail": {}}
	if not has_parcel(): return {"ok": false, "code": "NO_PARCEL", "detail": {}}
	busy = true
	var out := {}
	var user := str(Avatar.user_id)
	for attempt in 2:
		var r := await _call("POST", COMMANDS, {"base_version": farm_version, "commands": commands})
		if not r.transport:
			out = {"ok": false, "code": "NETWORK", "detail": {}}
			break
		# SEN-C-574: another account signed in meanwhile: the answer is the previous account's farm, not taken (nor sent
		# again with the new account's token); the caller saves nothing here for the new account.
		if not Avatar.is_current_user(user):
			out = {"ok": false, "code": ACCOUNT_CHANGED, "detail": {}}
			break
		_take_parcel(r.json.get("parcel"), user)
		if r.ok:
			out = {"ok": true, "code": "", "detail": {}}
			break
		var code := str(r.json.get("code", ""))
		out = {"ok": false, "code": code if not code.is_empty() else "NETWORK",
			"detail": r.json.detail if r.json.get("detail") is Dictionary else {}}
		if code != "VERSION_CONFLICT": break
	busy = false
	changed.emit()
	return out

## A command's answer brings the farm (applied or refused): its coins, version and bought parts.
func _take_parcel(parcel: Variant, user: String) -> void:
	if not parcel is Dictionary: return
	if parcel.get("farm_version") is float or parcel.get("farm_version") is int: farm_version = int(parcel.farm_version)
	var farm = parcel.get("farm")
	if not farm is Dictionary: return
	if farm.get("coins") is float or farm.get("coins") is int: coins = int(farm.coins)
	_take_bought(farm.get("parts_bought", {}), user)

## `user`: whose answer it is (Avatar.user_id when it was asked for, SEN-C-574).
func _take_bought(raw: Variant, user: String) -> void:
	if not raw is Dictionary: return
	bought.clear()
	for id in raw: bought[str(id)] = true
	Avatar.set_owned_parts(bought.keys(), user)

func _call(method: String, path: String, body: Variant) -> Dictionary:
	if request.is_valid():
		var t: Dictionary = await request.call(method, path, body)
		return {"ok": bool(t.get("ok", false)), "transport": bool(t.get("transport", true)),
			"json": t.get("json", {}) if t.get("json") is Dictionary else {}}
	if client == null: return {"ok": false, "transport": false, "json": {}}
	var r: ApiClient.Response = await client.request(method, path, body)
	return {"ok": r.ok and r.is_success(), "transport": r.ok, "json": r.json}

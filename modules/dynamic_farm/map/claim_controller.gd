extends Node
## C-32 first-home claim on the dynamic farm map. Ownership is the server's answer (C-31); this node only
## mirrors it into the native own/claimed state channel and claimer-name layer, and never decides a claim.
## Colours (q(342); since C-112 on the parcel's buildings only, C-103#18): own green, someone else's red with their
## name, a claimable selection keeps C-28's yellow building fill. Selection itself stays with selection_controller.gd.
## C-130: while the server has a starter zone on, a player without a home can only claim inside it. The zone (from the
## server) is drawn by its own native layer and only hides the claim button outside it; the server still decides.
## C-311: while the player has no home, the still-free offered houses (C-286 `examples`) go to the native layer as
## `candidate`, which only the tilted 3D buildings colour (docs/plans/C-311.md); the flat map and the claim are unchanged.
## SEN-C-779: the player's second and third parcel (`plots`, bought outside the starter zone from farm Lv6 / Lv14): the server's
## offer for a free parcel (`offers`), buying it with a line, giving a bought one up. `mine` stays the first parcel (home).
## SEN-C-805 (owner SEN-Q-1233 ①, A): after the farm wipe an old player may move their first parcel once, for free, to a
## free parcel in the starter zone (`repick`, from the server); first come, first served as a new claim. `repicking` is the
## map's pick of the new home under way; the server decides the move and records it used, or declined.
signal changed
## C-286 (playtest G04): a claim the server accepted; the map celebrates it.
signal claimed
const Contract := preload("res://modules/dynamic_farm/map/geo_contract.gd")
const Geo := preload("res://modules/dynamic_farm/map/geo_math.gd")
## SEN-C-779: item names for the buy refusal; loaded when used (it reaches the P0 item tables, which need the autoloads).
const ITEMS_PATH := "res://modules/dynamic_farm/parcel_items.gd"
const NO_NAME := "Claimed"
## SEN-C-779: the toast while a parcel is being bought.
const BUYING := "Buying…"
## SEN-C-779: an offer the network lost is asked again after this long (the card redraws far more often).
const OFFER_RETRY_MS := 10000
const OUTSIDE_ZONE := "Not in the starter area."
## SEN-C-805: the toast while the home moves, and its refusals (finalised by PM per SEN-C-45 in SEN-C-805#6).
const MOVING := "Moving…"
const REPICK_GONE := "You can't move again."
const MOVE_FAILED := "Couldn't move. Try again."
const KEEP_FAILED := "Couldn't save. Try again."
## The zone marker (its own native layer): UI v3 primary green dashed edge, the cream panel tone washing the map
## outside it.
const ZONE_STYLE := {"line_color": "#3E7D43", "line_width": 3.0, "mask_color": "#FBF8F1", "mask_opacity": 0.55}
const SIGNED_OUT := ["LOGIN_REQUIRED", "UNAUTHENTICATED", "OFFLINE"]
## SEN-C-721: a home read that failed (lost network, a server error) is asked again by itself, after these seconds in
## turn, the last one repeating, until it is answered; while the map shows, with no limit by default. Both can be set in
## the project settings below (home_retry_seconds: an array of seconds, [] turns it off; home_retry_limit: 0 = none).
const RETRY_SECONDS := [2.0, 4.0, 8.0, 15.0, 30.0]
const RETRY_SETTING := "sensen/dynamic_farm/home_retry_seconds"
const RETRY_LIMIT_SETTING := "sensen/dynamic_farm/home_retry_limit"
## After this many failed reads in a row the map says the home could not be read and offers Retry (home_failed()).
const NOTICE_AFTER := 2
## Area reads only add rows. Keep the map well under the native 3000-row state/name limits.
const MAX_OWNERS := 1000
var api # claim_api.gd
var bridge: MapBridge
## Internal test packages set `sensen/dynamic_farm/reselect`; release has no reselect entry (and the server refuses).
var reselect := false
## Playing as this installation's guest (install-and-play, no account). The server refuses a guest's give-up, so
## there is no give-up entry for a guest (Q-156); it appears once the player signs in.
var guest := false
var owners := {} # parcel_id -> {owner, nickname[, mini]} (mini: C-312, from area reads only)
## C-314: bumped whenever `owners` or `mine` change, so the map miniatures rebuild only then.
var revision := 0
var mine := {} # Parcel from the server, or empty.
## SEN-C-779: the player's parcels as the server lists them, the first one first: [{parcel_id, center, nth, cells?, line?}].
var plots: Array = []
## SEN-C-779: offers read for free parcels: parcel_id -> {offer: {nth, min_level, cells, coins, items, lines}, level} or {code}.
var offers := {}
var _reading_offer := ""
## SEN-C-779: what the last give-up paid back ({coins, items}); the map reports it.
var refunded := {}
var mine_known := false
## SEN-C-805: the server still offers the one free re-pick of the first parcel; the player is choosing the new home.
var repick := false
var repicking := false
var signed_out := false
var busy := false
var message := ""
var _generation := -1
var _selected := ""
var _pushed := {} # parcel_id -> [selected, claimed, own] last sent for _generation
var _epoch := 0
var _reading_mine := false
## SEN-C-721: failed home reads in a row (0 once one is answered) and the timer asking again.
var mine_failures := 0
var retry_seconds: Array = RETRY_SECONDS
var retry_limit := 0
var _retry_timer: Timer
## C-130 starter zone: {} when off or not (yet) known; see claim_api.gd parse_zone().
var zone := {}
var zone_known := false
var _reading_zone := false
var _zone_pushed := -1 # Generation the native zone layer was last sent for.
## C-286 (playtest G01): the house the map lights up for a player without a home, {parcel_id, center: [lng, lat]} or {}:
## the first of `examples` (config.json first_home.examples, [[id, lng, lat], ...]) in the server's zone that nobody owns.
var example := {}
var examples: Array = []
var _reading_example := false
var _example_read := false # An example was picked (or none was free) for this account; picked again once it is taken.

func status(id: String) -> String:
	if id.is_empty() or not owners.has(id): return "unknown"
	return owners[id].owner

## The claimer's display name as the server gave it; "" when the account has none.
func owner_name(id: String) -> String:
	return owners.get(id, {}).get("nickname", "")

## Map label for a claimed parcel.
func nickname(id: String) -> String:
	var name := owner_name(id)
	return name if not name.is_empty() else NO_NAME

func has_home() -> bool:
	return not mine.is_empty()

## Whether a player without a home may claim this parcel. Unknown zone (still reading, or unreachable): the server
## decides, so the button stays.
func in_zone(id: String) -> bool:
	return zone.is_empty() or zone.parcel_ids.has(id)

## Reads the starter zone once per map visit (again after a failed read).
func read_zone() -> void:
	if _reading_zone or zone_known: return
	var epoch := _epoch
	_reading_zone = true
	var r: Dictionary = await api.starter_zone()
	if epoch != _epoch: return
	_reading_zone = false
	if r.ok: zone = r.zone; zone_known = true; _zone_pushed = -1
	_sync(); changed.emit()

func _ready() -> void:
	var seconds: Variant = ProjectSettings.get_setting(RETRY_SETTING, null)
	if seconds is Array or seconds is PackedFloat32Array or seconds is PackedFloat64Array or seconds is PackedInt32Array:
		retry_seconds = Array(seconds).filter(func(v): return (v is float or v is int) and float(v) > 0.0)
	retry_limit = maxi(0, int(ProjectSettings.get_setting(RETRY_LIMIT_SETTING, 0)))
	_retry_timer = Timer.new(); _retry_timer.name = "HomeRetry"; _retry_timer.one_shot = true
	_retry_timer.timeout.connect(_retry_mine); add_child(_retry_timer)

## Reads the player's own parcel; call on map entry and again after returning from a preview.
## SEN-C-730: one read at a time; a call while one is on its way waits for that one's answer (after a sign-in the map
## asked twice, and two failures in one go counted as two in a row).
func start() -> void:
	if _reading_mine: return
	var epoch := _epoch
	_stop_retry()
	_reading_mine = true
	read_zone() # After _reading_mine: a zone answered at once must not let the map frame before the home is known.
	var user := _user()
	var started := Time.get_ticks_msec()
	_log_home("request", started)
	var r: Dictionary = await api.mine()
	if epoch != _epoch:
		_log_home("superseded", started); return
	_reading_mine = false
	signed_out = r.code in SIGNED_OUT
	if r.ok:
		mine = r.parcel; mine_known = true; mine_failures = 0
		_take_plots(r.get("plots", []))
		repick = r.get("repick", false) == true and has_home()
		repicking = repicking and repick
		if has_home():
			_set_owner(str(mine.parcel_id), "mine", "")
			_take_outfit(mine.get("farm"), user)
		revision += 1
	elif not mine_known:
		mine_failures += 1
		if not signed_out: _schedule_retry()
	_log_home(("home" if has_home() else "no_home") if r.ok else ("signed_out" if signed_out else "failed"), started, r)
	_sync(); changed.emit()

## SEN-C-730: every home read in the log (logcat on Android), one DYNAMIC_HOME line when it is asked and one when it is
## answered (a home or none), failed (its code, failures in a row and the wait before the next read by itself; 0: none
## waiting) or was cut off (left the map, another account). The SEN-C-532 phones showed no home with nothing in logcat to
## tell a read never sent from one that failed. No parcel, account, token or place.
func _log_home(stage: String, started: int, r := {}) -> void:
	var row := {"stage": stage, "epoch": _epoch, "elapsed_ms": Time.get_ticks_msec() - started}
	if stage == "request": row["failures"] = mine_failures
	elif not r.is_empty():
		row["status"] = int(r.get("status", 0)); row["code"] = str(r.get("code", ""))
		row["failures"] = mine_failures; row["retry_in_s"] = snappedf(retry_in(), 0.1)
	print("DYNAMIC_HOME ", JSON.stringify(row))

## SEN-C-721: the home could not be read NOTICE_AFTER times in a row (not signed out): the map says so, with Retry, while
## the reads go on by themselves.
func home_failed() -> bool:
	return not mine_known and not signed_out and mine_failures >= NOTICE_AFTER

## Seconds until the home is asked again by itself; 0 when no retry is waiting.
func retry_in() -> float:
	return _retry_timer.time_left if _retry_timer != null and not _retry_timer.is_stopped() else 0.0

func _schedule_retry() -> void:
	if _retry_timer == null or retry_seconds.is_empty() or (retry_limit > 0 and mine_failures > retry_limit): return
	_retry_timer.start(float(retry_seconds[mini(mine_failures, retry_seconds.size()) - 1]))

func _retry_mine() -> void:
	if not mine_known and not _reading_mine and not signed_out: start()

func _stop_retry() -> void:
	if _retry_timer != null: _retry_timer.stop()

## SEN-C-552: the home's farm keeps the account's look; a phone with none of its own saved wears it from here on.
## `user`: the account the home was read for (SEN-C-574: another signed in since, its look is not taken for it).
func _take_outfit(farm: Variant, user: String) -> void:
	var avatar := get_node_or_null("/root/Avatar") if is_inside_tree() else null
	if avatar != null: avatar.take_server_farm(farm, user)

## SEN-C-574: whose saves are used as the home is asked for (Avatar.user_id).
func _user() -> String:
	var avatar := get_node_or_null("/root/Avatar") if is_inside_tree() else null
	return str(avatar.user_id) if avatar != null else ""

## Selection or source generation changed. A new generation has no native state, so everything is resent.
func attach(generation: int, selected_id: String) -> void:
	if generation != _generation:
		_generation = generation; _pushed = {}
	var reselected := selected_id != _selected
	if reselected and not busy: message = ""
	_selected = selected_id
	_sync()
	if not reselected or selected_id.is_empty(): return
	# A failed first read (network/5xx) is retried when the player picks a parcel.
	if not mine_known and not _reading_mine: start()
	refresh([selected_id])

func refresh(ids: Array) -> void:
	var epoch := _epoch
	var r: Dictionary = await api.owners(ids)
	if epoch != _epoch: return
	signed_out = signed_out or r.code in SIGNED_OUT
	if not r.ok: changed.emit(); return
	_merge(r.owners)
	_sync(); changed.emit()

func refresh_area(bbox: Array) -> void:
	var epoch := _epoch
	var r: Dictionary = await api.owners_in(bbox)
	if epoch != _epoch or not r.ok: return
	# Area answers list claimed parcels only and carry no geometry, so absent rows are not cleared here;
	# claims are permanent, and a selected parcel is always re-read by id.
	_merge(r.owners)
	_sync(); changed.emit()

## Sets a parcel's owner as the map learns it locally (a claim, the home read); a mini it had stays while the owner is
## the same (C-314).
func _set_owner(id: String, owner: String, nickname: String) -> void:
	var row := {"owner": owner, "nickname": nickname}
	var was: Dictionary = owners.get(id, {})
	if was.has("mini") and was.get("owner") == owner: row["mini"] = was.mini
	owners[id] = row
	revision += 1

## Picks `example` once the home and the zone are known and the player has none: their owners are read in one request.
## A read that fails lights the first candidate anyway (the server still decides the claim); a candidate claimed later
## (refresh, area reads) makes the map pick again among the rest.
func pick_example() -> void:
	if _reading_example or not mine_known or has_home() or not zone_known or busy: return
	if _example_read and (example.is_empty() or not taken(str(example.parcel_id))): return
	var rows: Array = []
	for row in examples:
		if valid_example(row) and in_zone(str(row[0])) and not taken(str(row[0])): rows.append(row)
	if rows.is_empty():
		example = {}; _example_read = true; changed.emit(); return
	_reading_example = true
	var epoch := _epoch
	var r: Dictionary = await api.owners(rows.map(func(row): return str(row[0])))
	if epoch != _epoch: return
	_reading_example = false; _example_read = true
	if r.ok: _merge(r.owners)
	example = {}
	for row in rows:
		if not taken(str(row[0])):
			example = {"parcel_id": str(row[0]), "center": [float(row[1]), float(row[2])]}; break
	_sync(); changed.emit()

func reading_example() -> bool: return _reading_example

## C-311: the offered houses (config.json first_home) the 3D buildings colour apart while the player has no home: those
## in the zone nobody owns, as far as the map knows. The lit one (`example`) is among them; a claim clears them all.
func candidates() -> Array:
	if not mine_known or has_home(): return []
	var ids: Array = []
	for row in examples:
		if valid_example(row) and in_zone(str(row[0])) and not taken(str(row[0])) and not ids.has(str(row[0])): ids.append(str(row[0]))
	return ids

## Someone (the player or another) owns it, as far as the map knows.
func taken(id: String) -> bool: return status(id) in ["mine", "other"]

## [parcel_id, lng, lat] with a parcel id of the contract and a point on the map.
static func valid_example(row: Variant) -> bool:
	return row is Array and row.size() == 3 and Contract.valid_id(row[0]) and Geo.valid_point([row[1], row[2]])

func claim(selection: Dictionary) -> void:
	if busy or selection.is_empty(): return
	var id := str(selection.block_id)
	busy = true; message = "Claiming…"; changed.emit()
	var epoch := _epoch
	var r: Dictionary = await api.claim(id, selection.center)
	if epoch != _epoch: return
	busy = false; message = ""
	if r.ok:
		mine = r.parcel; mine_known = true
		_set_owner(id, "mine", "")
		example = {}
	else:
		match r.code:
			"ALREADY_CLAIMED":
				mine = r.parcel; mine_known = true
				if has_home(): _set_owner(str(mine.parcel_id), "mine", "")
				message = "You already have a home."
			"PARCEL_TAKEN":
				_set_owner(id, "other", "")
				message = "Someone just claimed this parcel."
				refresh([id])
			"OUTSIDE_STARTER_ZONE":
				message = OUTSIDE_ZONE
				zone_known = false; read_zone() # The server's zone changed under the map: read it again.
			"LOGIN_REQUIRED", "UNAUTHENTICATED", "OFFLINE": signed_out = true
			_: message = "Could not claim. Try again."
	revision += 1
	_sync(); changed.emit()
	if r.ok: claimed.emit()

## SEN-C-805: a free parcel the player may move their home to with the re-pick under way (the server decides).
func movable(id: String) -> bool:
	return repicking and repick and has_home() and status(id) == "none" and in_zone(id)

## SEN-C-805: the player chose to pick a new home (the map then offers free starter-zone parcels).
func start_repick() -> void:
	if not repick or busy: return
	repicking = true; message = ""
	_sync(); changed.emit()

## SEN-C-805: moves the home to the selected parcel; the old one is free again. Celebrated as a claim.
func repick_to(selection: Dictionary) -> void:
	if busy or selection.is_empty() or not repicking: return
	var id := str(selection.block_id)
	var old := str(mine.get("parcel_id", ""))
	busy = true; message = MOVING; changed.emit()
	var epoch := _epoch
	var r: Dictionary = await api.repick(id, selection.center)
	if epoch != _epoch: return
	busy = false; message = ""
	if r.ok:
		if old != id: owners[old] = {"owner": "none", "nickname": ""}
		mine = r.parcel; mine_known = true
		_set_owner(id, "mine", "")
		_take_plots(r.json.get("plots", []) if r.json.get("plots") is Array else [])
		repick = false; repicking = false; offers = {}
	else:
		match r.code:
			"PARCEL_TAKEN":
				_set_owner(id, "other", "")
				message = "Someone just claimed this parcel."
				refresh([id])
			"OUTSIDE_STARTER_ZONE":
				message = OUTSIDE_ZONE
				zone_known = false; read_zone()
			"REPICK_UNAVAILABLE":
				repick = false; repicking = false; message = REPICK_GONE
			"LOGIN_REQUIRED", "UNAUTHENTICATED", "OFFLINE": signed_out = true
			_: message = MOVE_FAILED
	revision += 1
	_sync(); changed.emit()
	if r.ok: claimed.emit()

## SEN-C-805: keeps the current home; the re-pick is gone once the server has it. True when it is gone.
func decline_repick() -> bool:
	if busy or not repick: return not repick
	busy = true; message = ""; changed.emit()
	var epoch := _epoch
	var r: Dictionary = await api.decline_repick()
	if epoch != _epoch: return false
	busy = false
	if r.ok: repick = false; repicking = false
	else: message = KEEP_FAILED
	_sync(); changed.emit()
	return not repick

## SEN-C-779: the server's list of the player's parcels; each is the player's on the map.
func _take_plots(rows: Array) -> void:
	plots = rows.filter(func(row): return row is Dictionary and Contract.valid_id(row.get("parcel_id")))
	for row: Dictionary in plots:
		if status(str(row.parcel_id)) != "mine": _set_owner(str(row.parcel_id), "mine", "")

## SEN-C-779: the player's parcel `id` as listed ({} when it is not one): nth 0 is the first parcel, 1 the second, 2 the third.
func plot_row(id: String) -> Dictionary:
	for row: Dictionary in plots:
		if str(row.parcel_id) == id: return row
	return {}

## SEN-C-779: a bought (second or third) parcel of the player.
func bought(id: String) -> bool:
	return int(plot_row(id).get("nth", 0)) >= 1

## SEN-C-779: a free parcel the player might buy as the next one: a home, the parcel outside the starter zone (as far as the map
## knows; the server decides).
func buyable(id: String) -> bool:
	return mine_known and has_home() and not repicking and status(id) == "none" and (zone.is_empty() or not zone.parcel_ids.has(id))

## SEN-C-779: reads the server's offer for `id` once (again after a buy or give-up), while it is buyable. A read the network
## lost is asked again after OFFER_RETRY_MS, not on every redraw.
func read_offer(id: String) -> void:
	if busy or not buyable(id) or _reading_offer == id: return
	if offers.has(id) and not (offers[id].has("retry_at") and Time.get_ticks_msec() >= int(offers[id].retry_at)): return
	_reading_offer = id
	var epoch := _epoch
	var r: Dictionary = await api.plot_offer(id)
	if epoch != _epoch: return
	_reading_offer = ""
	if r.ok: offers[id] = {"offer": r.json.offer, "level": int(r.json.get("level", 1))}
	elif r.code == "NETWORK" or r.code == "OFFLINE": offers[id] = {"code": r.code, "retry_at": Time.get_ticks_msec() + OFFER_RETRY_MS}
	else: offers[id] = {"code": r.code}
	if r.code == "PARCEL_TAKEN": refresh([id])
	changed.emit()

## SEN-C-779: buys the selected parcel as the next one with `line`; the server checks the level, coins, Timber and Stone.
## Whether the buy went through (SEN-C-873: the map then reads the home's save again for its coins).
func buy_plot(selection: Dictionary, line: String) -> bool:
	if busy or selection.is_empty(): return false
	var id := str(selection.block_id)
	busy = true; message = BUYING; changed.emit()
	var epoch := _epoch
	var r: Dictionary = await api.buy_plot(id, selection.center, line)
	if epoch != _epoch: return false
	busy = false; message = ""
	offers = {}
	if r.ok:
		_set_owner(id, "mine", "")
		_take_plots(r.json.get("plots", []) if r.json.get("plots") is Array else [])
		start() # The coins went from the home's save: read it again.
	else:
		match r.code:
			"PARCEL_TAKEN": _set_owner(id, "other", ""); message = "Someone just took this parcel."; refresh([id])
			"NOT_ENOUGH_COINS": message = "Not enough Coins."
			"NOT_ENOUGH": message = "Not enough %s." % load(ITEMS_PATH).name_of(str(r.json.get("detail", {}).get("item", "")))
			"CONDITION_NOT_MET": message = "Farm Lv%d needed." % int(r.json.get("detail", {}).get("min_level", 0))
			"LOGIN_REQUIRED", "UNAUTHENTICATED", "OFFLINE": signed_out = true
			_: message = "Couldn't buy. Try again."
	revision += 1
	_sync(); changed.emit()
	return bool(r.ok)

## SEN-C-779: gives up a bought parcel; the server pays back a fifth (the land and its buildings) into the home's save and
## says what came back (`refunded`: {coins, items}, {} until a give-up went through). Whether the give-up went through
## (SEN-C-873: the map then reads the home's save again for its coins).
func abandon_plot(id: String) -> bool:
	if busy or not bought(id): return false
	busy = true; message = ""; changed.emit()
	var epoch := _epoch
	var r: Dictionary = await api.abandon_plot(id)
	if epoch != _epoch: return false
	busy = false
	if r.ok or r.code == "NO_PARCEL":
		owners[id] = {"owner": "none", "nickname": ""}
		offers = {}
		plots = plots.filter(func(row): return str(row.parcel_id) != id)
		if r.ok and r.json.get("plots") is Array: _take_plots(r.json.plots)
		refunded = r.json.get("refund", {}) if r.ok and r.json.get("refund") is Dictionary else {}
		revision += 1
	else: message = "Couldn't give up this farm. Try again."
	_sync(); changed.emit()
	return bool(r.ok)

## Whether the give-up entry is offered: an internal package, an account, a home.
func can_give_up() -> bool:
	return reselect and not guest and has_home()

func abandon() -> void:
	if busy or not can_give_up(): return
	busy = true; message = ""; changed.emit()
	var epoch := _epoch
	var r: Dictionary = await api.abandon()
	if epoch != _epoch: return
	busy = false
	if r.ok or r.code == "NO_PARCEL":
		owners[str(mine.parcel_id)] = {"owner": "none", "nickname": ""}
		for row: Dictionary in plots: owners[str(row.parcel_id)] = {"owner": "none", "nickname": ""}
		mine = {}; plots = []; offers = {}; revision += 1
		_example_read = false # Choosing again lights a house again.
	else: message = "Could not give up this home. Try again."
	_sync(); changed.emit()

## The player signed in (or switched account): "mine"/"other" were relative to the old identity.
func forget() -> void:
	_epoch += 1; busy = false; _reading_mine = false; mine_failures = 0; _stop_retry()
	owners = {}; mine = {}; mine_known = false; signed_out = false; message = ""; revision += 1
	repick = false; repicking = false
	plots = []; offers = {}; _reading_offer = ""
	example = {}; _reading_example = false; _example_read = false
	_reading_zone = false # The zone is the same for every account; a read cut off here starts again below.
	_sync(); changed.emit()
	start()
	if not _selected.is_empty(): refresh([_selected])

## Leaving the map retires in-flight answers; native layers are cleared with the selector's generation.
func pause() -> void:
	_epoch += 1; busy = false; _reading_mine = false; _generation = -1; _pushed = {}; _selected = ""; _stop_retry()
	_reading_zone = false; _zone_pushed = -1; _reading_example = false; _reading_offer = ""

func _merge(rows: Dictionary) -> void:
	for id in rows:
		var row: Dictionary = rows[id]
		var was: Dictionary = owners.get(id, {})
		# C-314: a read by id carries no mini; the parcel keeps the last area read's while its owner stays the same.
		if not row.has("mini") and was.has("mini") and was.get("owner") == row.get("owner"):
			row = row.duplicate(); row["mini"] = was.mini
		owners.erase(id) # Re-insert so the newest answers sit last.
		owners[id] = row
	revision += 1
	var keep := [str(mine.get("parcel_id", "")), _selected]
	for id in owners.keys():
		if owners.size() <= MAX_OWNERS: break
		if not id in keep: owners.erase(id)

func _sync() -> void:
	if bridge == null or _generation <= 0: return
	var batch: Array = []
	var next := {}
	for id in owners:
		var owner: String = owners[id].owner
		if owner == "none" and id != _selected: continue
		next[id] = [id == _selected and owner != "none", owner == "other", owner == "mine", false]
	for id in candidates():
		next[id] = next.get(id, [false, false, false, false]); next[id][3] = true
	for id in _pushed:
		if not next.has(id): next[id] = [false, false, false, false]
	for id in next:
		if _pushed.get(id) != next[id]:
			var row := {"block_id": id, "selected": next[id][0], "claimed": next[id][1], "own": next[id][2]}
			if next[id][3]: row["candidate"] = true # Optional on the native side: absent means false.
			batch.append(row)
	_pushed = {}
	for id in next:
		if next[id] != [false, false, false, false]: _pushed[id] = next[id]
	if not batch.is_empty(): bridge.set_parcel_states(_generation, JSON.stringify(batch))
	var names: Array = []
	for id in owners:
		if owners[id].owner == "other": names.append({"block_id": id, "nickname": nickname(id).left(80)})
	bridge.set_parcel_claims(_generation, JSON.stringify(names))
	# Yellow means claimable: a selected parcel that is already owned shows its own colour instead.
	if status(_selected) in ["mine", "other"]: bridge.set_parcel_building_highlight(_generation, "")
	show_zone(_generation)

## The starter zone marker for this map generation, once. It does not wait for the parcel layers (attach), which load
## only from the selectable zoom: the map is entered below it at the starter zone's landing view (C-130 V-362).
func show_zone(generation: int) -> void:
	if bridge == null or generation <= 0 or _zone_pushed == generation: return
	_zone_pushed = generation
	bridge.set_starter_zone(generation, zone_payload(zone))

## Native starter zone layer: the boundary ring and its style; "" clears it.
static func zone_payload(z: Dictionary) -> String:
	if z.is_empty(): return ""
	var payload := ZONE_STYLE.duplicate()
	payload["boundary"] = z.boundary
	return JSON.stringify(payload)

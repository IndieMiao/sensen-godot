extends UiDrawer
## The Request Board at the Washington Square Travel Post (C-191): P0's system board (the Home Stall's Stall Board page,
## FARM-6 / BOARD-READY / SHORT / DONE, E-11; the request sheets BOARD-1 / BOARD-3 / BOARD-DROPPED of p0_board_request.gd)
## rebuilt from the same kit pieces for the parcel's own save; the P0 board is not touched. Pages, one at a time:
##   list     `Request Board` + Close · the page facts (`Requests today 2/6`, `Next request 7h 59m` while a slot refills,
##            `Bonus today 20/100` once any was paid) · one UiBoardCard per request: Track (accept) while open and
##            short, Deliver once the bag holds enough (tracked or not, as P0's q(48)), a grey Deliver otherwise (C-696:
##            tracked and short, or at the day's cap). The title › opens its sheet.
##   request  BOARD-1: the request's title, state and what to bring where · its NEED-TILE · Delivery · the other slot's
##            wait · `Drop request ›` (tracked only: an open one swaps itself after 72 h) · Back to the list.
##   drop     BOARD-3: what dropping does, `Next request after drop 8h`, the items stay in the bag; Drop request
##            (destructive) / Keep tracking.
##   dropped  BOARD-DROPPED once the server took it: Dropped, `Next request 8h`, Close back to the list.
## A delivery's slot shows its new request at once (refilled on delivery); the coins float up from where its key was.
## Numbers are the rules' (`requests`, assets/farm/data/dynamic_farm.json) and the save's board (ParcelFarm); keys only
## report (`command_requested`), the town sends them. The clock is the server's (`now_ms`, from the town).
## C-186 (C-185 §3.6 / MS-16): a Coins row under the title (what the parcel has; the delivery's coins land there); each
## request sits on a raised white row (radius 16, no edge) with its status as a tag, Deliver the primary key and Track the
## secondary one. A delivery: its needs shrink away (160, 40 apart), the row stamps `Done` (1.3 → 1), `+N` rises from the
## key and coins fly to the Coins row (bump + roll); the Done row holds 600, folds (200) and the list comes back with the
## new request fading in from y+16 (260); `Requests today` rolls. A tap on a grey key shakes it and flashes its first
## short need.
## C-211 (C-185 §3.6 补位, C-186#82): when the list is drawn again (a delivery, a drop, a refill) the rows that stay slide
## from where they were to their new places (`motion/duration/rowShift`, 260, standard) instead of jumping, a new fact
## line fades in; a dropped request's row, back on the list, folds away (200) before the others close up. Reduced
## (C-678, C-84 §5): nothing slides, folds or pops — the dropped row fades out (120) where it stands, rows and fact lines
## new to the list fade in (120) in their places, a delivered row gives way at once to its new request fading in.
## C-237: a fish request takes any common fish and a dish request any tier-1 dish (`@common_fish`, `@dish_tier_1`): its
## need tile counts every match in the bag, its pay is what delivering now would hand in, each at its own price (short of
## the count, the cheapest for the rest).
## C-696 (owner SEN-Q-1096 / Q-1104 / Q-1107 / Q-1108 / Q-1115 / Q-1117, design C-695 v7): a combo order (`Combo Order`)
## asks for 2–8 kinds at once (its `parts`, in the rules' order): one tile each, ready only when every kind is, paid at
## their prices plus its bonus, its sheet says `Bring the required items to the Request Board.`. Every row (plain or
## combo) is UiBoardCard's compact layout: title › and status tag, Reward, the key top right, the tiles in four equal
## columns, no count line. A key that cannot go now — tracked and short, or ready at the day's cap — is a grey `Deliver`
## with no gap written on it (SEN-Q-1108 replaces LOCK-10's gap-on-the-key here; P0 keeps it): the amber tiles show what
## is short and the page's `Requests today 6/6` the cap; a tap shakes it and flashes the first short tile. The sheet's
## tiles use the same four columns (the page's 336: 84 each).
## C-704 (SEN-C-701 design v2, owner SEN-Q-1125): the row is the kit's HAND-IN row (UiHandInRow), drawn as before; a tile's
## `Name have/need` folds when it leaves less than 4 of its column (UiNeedTile.FIT_ROOM), on the sheet's 84 as on the
## list's 78 (V-2538); a grey key's tap flashes the short tile amber, as Scott's sheets do.
## SEN-C-844 (final plan R18, owner SEN-Q-1363: one a player day, +200; LOCK-10 scope reused, SEN-C-844#8): the day's daily order (`Daily
## Order`, the board's `daily_order`) is one more row of the same kind under the slots' rows: its Reward is its kinds' prices plus its bonus,
## whatever the day's bonus left, then `· Ends in 5h` (to the day's rollover); its key is never greyed by the day's cap; its sheet has no
## `Drop request ›` (it cannot be dropped) and no other slot's wait. Delivered, it folds away as a Done row and nothing refills it.

signal command_requested(command: Dictionary)
## A slot's refill time came while the drawer is open: the town reads the save again (the server draws the request).
signal refill_due

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const HEIGHT := 560.0
const _GAP := 8.0
## Player-visible copy after P0's board (appendix B.9; BOARD-1 / 3 / DROPPED) for PM to finalise (C-45). Titles by
## template: P0's Fresh Greens and Timber Run (req_sys_crop_basic, req_sys_material_wood); the stone and egg requests
## are new.
## C-264: `loading` stands in the page (and the Coins row waits) until the save is read; it was a bare `…` for the 4–9 s a
## phone's first read took (V-861). PM finalises it per C-45.
const COPY := {"title": "Request Board", "loading": "Loading requests…", "unreachable": "Could not reach your farm.", "retry": "Retry",
	"open": "Open", "tracked": "Tracked", "ready": "Ready to deliver", "track": "Track", "deliver": "Deliver",
	"coins": "%d coins", "coins_later": "%d coins · Bonus resets in %s",
	"today": "Requests today", "next": "Next request", "bonus": "Bonus today", "empty": "No requests",
	"effect": "Bring the required %s to the Request Board.", "delivery": "Delivery", "slot": "%s board slot",
	"available": "Available in", "drop": "Drop request", "back": "Back", "drop_effect": "Dropping removes tracking and delays the next request.",
	"after_drop": "Next request after drop", "stay": "Your %s stay in your bag.", "keep": "Keep tracking", "dropped": "Dropped",
	"remain": "Your %s remain in your bag.", "close": "Close", "float": "+%d coins", "done": "Done",
	"coins_ends": "%d coins · Ends in %s"}   # SEN-C-844: the daily order's Reward (PM per C-45, SEN-C-844#6)
const TITLES := {"fresh_greens": "Fresh Greens", "timber_run": "Timber Run", "stone_order": "Stone Order", "egg_basket": "Egg Basket", "fresh_milk": "Fresh Milk",
	"wool_bundle": "Wool Bundle", "fresh_catch": "Fresh Catch", "home_cooking": "Home Cooking", "combo_order": "Combo Order",
	"daily_order": "Daily Order"}   # SEN-C-844 (owner SEN-Q-1363: was Weekly Order); PM finalises per C-45
## C-237: what a fish or dish request asks for (any of its group), named on its row, tile and sheet; PM finalises per C-45.
const GROUP_NAMES := {"@common_fish": "Common Fish", "@dish_tier_1": "Simple Dish"}
const GROUP_PLURALS := {"Common Fish": "Common Fish"}
const SLOT_NAMES := ["First", "Second", "Third", "Fourth"]

var farm := {}
## Server time now, in ms (the town keeps the offset from the last answer).
var now_ms: Callable = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
## "list", "request", "drop", "dropped".
var page := "list"
## The request the request / drop / dropped pages are about: its card data and, once dropped, what it was.
var focus := {}
var title: Label
var page_box: VBoxContainer
## Request id → its UiBoardCard on the list (tests and the coins float read them).
var cards := {}
var _fact_values: Array[Label] = []
var coins: UiFactRow
## A delivery is being shown (C-186 MS-16): refresh() keeps the farm and leaves the page as drawn until it ends.
var hold := false
var _celebration := 0   # the delivery whose motion owns `hold` (a newer one, or a turned page, ends an older one)
var _coins_rolling := false
var _today_held := -1   # `Requests today` as drawn when the delivery went out (it rolls on from there)
## Request id → the card data last drawn (the Done row redraws from it).
var _shown := {}
var _key := 0
var _due := -1
var _tick := 0.0
## The page box holds the list as last drawn (its rows' places are where a redraw slides them from).
var _list_drawn := false

func _init(farm_: Dictionary = {}) -> void:
	super(HEIGHT)
	var head := HBoxContainer.new()
	title = UiKit.label(COPY.title, UiTokens.STYLE_C14_XB)
	title.name = "Title"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	var close := UiCloseButton.new()
	close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	head.add_child(close)
	body.add_child(head)
	coins = UiFactRow.new("Coins", "0")
	coins.name = "Coins"
	coins.icon = UiArt.COIN
	body.add_child(coins)
	var gap := Control.new()
	gap.custom_minimum_size.y = _GAP
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(gap)
	var scroll := TouchScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	page_box = VBoxContainer.new()
	page_box.name = "Page"
	page_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_box.add_theme_constant_override(&"separation", int(_GAP))
	scroll.add_child(page_box)
	refresh(farm_)

# ---------------------------------------------------------------- what the board shows (pure; tests read it)

## The list page for a farm at `now`: {facts: [[label, value]], cards: [UiBoardCard data + cmd], due: the soonest refill
## time of an empty slot still ahead (-1 for none)}.
static func model(rules: Dictionary, farm_: Dictionary, now: int) -> Dictionary:
	var q: Dictionary = rules.get("requests", {})
	if q.is_empty(): return {"facts": [], "cards": [], "due": -1}
	var board: Dictionary = farm_.get("board", ParcelFarm.empty_board())
	var today := ParcelFarm.board_today(rules, farm_, now)
	var facts: Array = [[COPY.today, "%d/%d" % [int(today.done), int(q.daily_max)]]]
	var due := -1
	for sl: Dictionary in board.get("slots", []):
		if sl.req == null and int(sl.refill_at) > now: due = int(sl.refill_at) if due < 0 else mini(due, int(sl.refill_at))
	if due > 0: facts.append([COPY.next, P0Logic.span(float(due - now))])
	if int(today.bonus) > 0: facts.append([COPY.bonus, "%d/%d" % [int(today.bonus), int(q.daily_bonus_max)]])
	var out: Array = []
	for sl: Dictionary in board.get("slots", []):
		if sl.req != null: out.append(card(rules, farm_, sl.req, now))
	# SEN-C-844: the day's daily order, under the slots' rows.
	var w = board.get("daily_order")
	if w is Dictionary and w.get("req") != null: out.append(card(rules, farm_, w.req, now))
	return {"facts": facts, "cards": out, "due": due}

## One request as UiBoardCard data, plus `cmd` (the command its key sends, {} when it cannot go now) and `slot`-free
## fields the sheets read (`noun`, `item`). `needs` has one tile per kind (a combo order's, in its order); `facts` is empty
## (C-696: the counts are on the tiles). A key that cannot go now has `reason` set to its own verb: grey `Deliver`, no gap.
static func card(rules: Dictionary, farm_: Dictionary, r: Dictionary, now: int) -> Dictionary:
	var q: Dictionary = rules.requests
	var item := str(r.item)
	var bag: Dictionary = farm_.get("bag", {})
	var needs: Array = []
	var ready := true
	for p: Dictionary in ParcelFarm.parts_of(r):
		var have := ParcelFarm.have_for(rules, bag, str(p.item))
		ready = ready and have >= int(p.qty)
		needs.append({"id": str(p.item), "name": name_of(str(p.item)), "have": have, "need": int(p.qty), "icon": icon_of(rules, farm_, str(p.item))})
	var tracked := str(r.status) == "accepted"
	var d := {"id": int(r.id), "title": title_of(r), "info": true, "item": item, "noun": noun_of(item),
		"status": COPY.ready if ready else (COPY.tracked if tracked else COPY.open),
		"facts": [], "reward": reward_line(rules, farm_, r, now), "needs": needs,
		"command": COPY.deliver if ready or tracked else COPY.track, "reason": "", "cmd": {}, "done": false}
	var today := ParcelFarm.board_today(rules, farm_, now)
	# SEN-C-844: the daily order is outside the day's cap.
	var capped := int(today.done) >= int(q.daily_max) and not ParcelFarm.is_daily_order(farm_, int(r.id))
	if ready and capped: d.reason = COPY.deliver
	elif ready: d.cmd = {"type": "deliver_request", "request": int(r.id)}
	elif tracked: d.reason = COPY.deliver
	else: d.cmd = {"type": "accept_request", "request": int(r.id)}
	return d

## `46 coins`: the floor price (since C-197 Jasmine's price) × count and the bonus; once today's bonus left is short of it, what delivering pays now
## and when the bonus is back (P0Board.reward_line).
static func reward_line(rules: Dictionary, farm_: Dictionary, r: Dictionary, now: int) -> String:
	var q: Dictionary = rules.requests
	var base := base_pay(rules, farm_, r)
	var bonus := int(r.bonus)
	# SEN-C-844: the daily order pays its whole bonus (outside the day's cap) and ends at the day's rollover.
	if ParcelFarm.is_daily_order(farm_, int(r.id)):
		var ends := ParcelFarm.next_rollover(rules, now)
		return COPY.coins_ends % [base + bonus, ends_span(ends - now)]
	var left := maxi(0, int(q.daily_bonus_max) - int(ParcelFarm.board_today(rules, farm_, now).bonus))
	if left >= bonus: return COPY.coins % (base + bonus)
	return COPY.coins_later % [base + left, P0Logic.span(float(ParcelFarm.next_rollover(rules, now) - now))]

## SEN-C-844 (copy finalised by PM per C-45, SEN-C-844#6): how long the daily order has left, one unit — whole days from a day
## (`3d`), else hours rounded up (`5h`, `1h` in its last hour). A daily order always has less than a day: hours.
static func ends_span(ms: int) -> String:
	if ms >= 24 * 3600000: return "%dd" % (ms / (24 * 3600000))
	return "%dh" % maxi(1, ceili(float(ms) / 3600000.0))

## What delivering pays before the bonus: the floor price × count; for a fish or dish request (C-237) what the bag would
## hand in now, each at its own price, and the cheapest match for any it is short of; a combo order (C-696) its kinds'.
static func base_pay(rules: Dictionary, farm_: Dictionary, r: Dictionary) -> int:
	if r.has("parts"):
		var sum := 0
		for p: Dictionary in r.parts: sum += base_pay(rules, farm_, p)
		return sum
	var item := str(r.item)
	var qty := int(r.qty)
	if not item.begins_with("@"): return ParcelFarm.floor_price(rules, item) * qty
	var bag: Dictionary = farm_.get("bag", {})
	var have := mini(qty, ParcelFarm.have_for(rules, bag, item))
	var pay := 0
	for pair: Array in ParcelFarm.pick_for(rules, bag, item, have): pay += ParcelFarm.floor_price(rules, pair[0]) * int(pair[1])
	var cheapest := -1
	for x: String in ParcelFarm.members_of(rules, item):
		var p := ParcelFarm.floor_price(rules, x)
		cheapest = p if cheapest < 0 else mini(cheapest, p)
	return pay + maxi(0, cheapest) * (qty - have)

static func title_of(r: Dictionary) -> String:
	return str(TITLES.get(str(r.template), name_of(str(r.item))))

## A request item's name: an item's own, a fish or dish request's group name (C-237).
static func name_of(item: String) -> String:
	if item.begins_with("@"): return str(GROUP_NAMES.get(item, item.substr(1).capitalize()))
	return ParcelItems.name_of(item)

static func plural(name: String) -> String:
	return str(GROUP_PLURALS.get(name, P0Logic.plural(name)))

## A request item's icon: an item's own; a fish or dish request's the first match in the bag, else its group's first.
static func icon_of(rules: Dictionary, farm_: Dictionary, item: String) -> Texture2D:
	if not item.begins_with("@"): return ParcelItems.icon_of(item)
	var members := ParcelFarm.members_of(rules, item)
	var shown := ""
	for x: String in members:
		if int(farm_.get("bag", {}).get(x, 0)) > 0:
			shown = x
			break
	if shown == "" and not members.is_empty(): shown = str(members[0])
	return KitchenCopy.item_icon(shown) if shown != "" else null

## What the sheets call the items (P0Board._noun): crops; a material or the eggs by their own name; C-237's fish and
## dishes as their group, plural.
static func noun_of(item: String) -> String:
	if item == ParcelFarm.COMBO_ITEM: return "items"   # C-696: `Bring the required items to the Request Board.` (C-695#120)
	if item.begins_with("crop_"): return "crops"
	if item.begins_with("@"): return plural(name_of(item)).to_lower()
	var name := ParcelItems.name_of(item)
	return (P0Logic.plural(name) if item == "egg" else name).to_lower()

# ---------------------------------------------------------------- drawing

## New farm from the store: the open page follows it (a request gone from the board leaves its sheet for the list;
## the dropped page stays until Close).
func refresh(farm_: Dictionary) -> void:
	farm = farm_
	coins.visible = not farm.is_empty()
	var drawn := coins._value.text
	coins.value = str(int(farm.get("coins", 0)))
	if _coins_rolling or UiMotion.rolling(coins._value): coins._value.text = drawn
	if hold: return
	if page in ["request", "drop"] and ParcelFarm.find_request(farm, int(focus.get("id", 0))).is_empty(): page = "list"
	_draw_page(true)

## The page's line while the farm is being read or could not be (`COPY.loading`, or the failure with Retry). Before any
## save the Coins row is hidden rather than showing 0.
func show_status(line: String, retry := Callable()) -> void:
	_clear()
	coins.visible = not farm.is_empty()
	page_box.add_child(UiKit.label(line, UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY))
	if retry.is_valid():
		var again := UiCommandButton.new(COPY.retry, UiCommandButton.Kind.SECONDARY)
		again.name = "Retry"
		again.activated.connect(retry)
		page_box.add_child(again)

func open_request(id: int) -> void:
	page = "request"
	focus = {"id": id}
	_draw_page(true)

func confirm_drop() -> void:
	page = "drop"
	_draw_page(true)

## BOARD-DROPPED for the request just dropped (the town calls it on the server's answer).
func dropped() -> void:
	page = "dropped"
	_draw_page(true)

func back_to_list() -> void:
	var gone: Dictionary = focus if page == "dropped" else {}
	page = "list"
	focus = {}
	_draw_page(true)
	if not gone.is_empty(): fold_dropped(gone)

## C-185 §3.6 (C-211): back on the list after a drop, the dropped request's row stands where it was, folds away (200,
## exit, as the Done row) and the list closes up (the rows under it slide up). `d` is its card data with its `slot`.
## Async (it waits for the fold); nothing else waits on it. Reduced: it fades out (120) and the list closes up at once.
func fold_dropped(d: Dictionary) -> void:
	if not is_inside_tree() or page != "list" or int(d.get("slot", -1)) < 0: return
	var slots: Array = farm.get("board", {}).get("slots", [])
	var before := 0
	for j in mini(int(d.slot), slots.size()):
		if slots[j].req != null: before += 1
	var shown := d.duplicate()
	shown["status_tone"] = "ready" if d.status == COPY.ready else ("tracked" if d.status == COPY.tracked else "open")
	var row := _row_for(shown)
	row.name = "Gone_%d" % int(d.get("id", 0))
	row.mouse_filter = Control.MOUSE_FILTER_STOP   # nothing on it takes a tap while it goes
	var at := _fact_values.size() + before
	page_box.add_child(row)
	page_box.move_child(row, mini(at, page_box.get_child_count() - 1))
	var ms := UiTokens.MOTION_DURATION_FAST_MS if UiMotion.reduced else UiTokens.MOTION_DURATION_BASE_MS
	var fold := UiMotion.tween(row, UiTokens.MOTION_EASING_EXIT)
	if not UiMotion.reduced:
		fold.tween_callback(func(): row.pivot_offset = Vector2(row.size.x * 0.5, 0.0))
		fold.tween_property(row, ^"scale:y", 0.0, UiKit.secs(ms))
	fold.parallel().tween_property(row, ^"modulate:a", 0.0, UiKit.secs(ms))
	# Nothing is held: a redraw meanwhile (a read, a turned page) simply takes the row away with the rest.
	await _wait(ms)
	if not is_instance_valid(row) or row.is_queued_for_deletion() or row.get_parent() != page_box: return
	var places := _row_places()
	page_box.remove_child(row)
	row.queue_free()
	_shift_from(places)

## The coins of a delivery float up from where its key was (BOARD-DONE: no result card): the v3 float (C-185 R-02).
func float_coins(coins_: int, at: Vector2) -> void:
	if coins_ <= 0 or not is_inside_tree(): return
	var host := get_parent() as Control
	if host == null: return
	var f := UiGainFloat.new(COPY.float % coins_, UiGainFloat.Tone.COINS, UiArt.COIN)
	f.name = "DeliveryFloat"
	f.theme = UiKit.theme()
	host.add_child(f)
	f.play(at - host.global_position - Vector2(0, UiTokens.SPACE_S5))

## A delivery is going out: the list stays as drawn (and its `Requests today` count is kept) until it is shown.
func hold_for_delivery() -> void:
	_today_held = _today_done()
	hold = true

## MS-16: request `id` was delivered for `after - before` coins from its key at `at`. The float and the coins flight
## start at once; the row's needs shrink away, it stamps Done, holds, folds, and the list comes back with the new request.
## Reduced: the coins count up (at once) and the list is redrawn straight away.
func celebrate_delivery(id: int, before: int, after: int, at: Vector2) -> void:
	_celebration += 1
	var serial := _celebration
	var today_before := _today_held if _today_held >= 0 else _today_done()
	_today_held = -1
	if at != Vector2.INF: float_coins(after - before, at)
	_coins_rolling = true
	coins.value = str(after)
	coins._value.text = str(before)   # the row's value is the new sum; its number counts up to it as the coins land
	fly_coins(after - before, at if at != Vector2.INF else coins.get_global_rect().get_center(), coins._icon, func():
		_coins_rolling = false
		UiMotion.roll(coins._value, float(before), float(int(farm.get("coins", after))), "%d", coins._icon))
	var c: UiBoardCard = cards.get(id)
	if UiMotion.reduced or c == null or not is_instance_valid(c) or not c.is_visible_in_tree() or not _shown.has(id):
		release(today_before)
		return
	var tiles := c.need_tiles()
	for i in tiles.size():
		var tile := tiles[i] as Control
		tile.pivot_offset = tile.size * 0.5
		var tw := UiMotion.tween(tile, UiTokens.MOTION_EASING_EXIT)
		tw.tween_interval(UiKit.secs(UiTokens.MOTION_STAGGER_MS_LIST * i))
		tw.tween_property(tile, ^"scale", Vector2.ZERO, UiKit.secs(UiTokens.MOTION_DURATION_QUICK_MS))
		tw.parallel().tween_property(tile, ^"modulate:a", 0.0, UiKit.secs(UiTokens.MOTION_DURATION_QUICK_MS))
	await _wait(UiTokens.MOTION_DURATION_QUICK_MS + UiTokens.MOTION_STAGGER_MS_LIST * maxi(0, tiles.size() - 1))
	if not _still(c, serial, today_before): return
	var done: Dictionary = (_shown[id] as Dictionary).duplicate()
	done.done = true
	done.status = COPY.done
	done["status_tone"] = "done"
	# The Done row keeps its height until it folds (C-211): its card drops the needs, and the rows under it must not jump.
	var held_row := c.get_parent() as Control
	if held_row != null: held_row.custom_minimum_size.y = held_row.size.y
	c.show_request(done)
	var stamp := c.status_label()
	stamp.pivot_offset = stamp.size * 0.5
	stamp.scale = Vector2.ONE * UiTokens.MOTION_SCALE_DONE_STAMP
	UiMotion.tween(stamp, UiTokens.MOTION_EASING_POP).tween_property(stamp, ^"scale", Vector2.ONE, UiKit.secs(UiTokens.MOTION_DURATION_BASE_MS))
	await _wait(UiTokens.MOTION_DURATION_DONE_HOLD_MS)
	if not _still(c, serial, today_before): return
	var row := c.get_parent() as Control
	if row != null:
		row.pivot_offset = Vector2(row.size.x * 0.5, 0.0)
		var fold := UiMotion.tween(row, UiTokens.MOTION_EASING_EXIT)
		fold.tween_property(row, ^"scale:y", 0.0, UiKit.secs(UiTokens.MOTION_DURATION_BASE_MS))
		fold.parallel().tween_property(row, ^"modulate:a", 0.0, UiKit.secs(UiTokens.MOTION_DURATION_BASE_MS))
		await fold.finished
	if not _still(c, serial, today_before): return
	release(today_before)

## The delivery shown (or refused): the page follows the farm again; new rows fade in from y+16 (260) and `Requests
## today` rolls from `today_before`.
func release(today_before := -1) -> void:
	hold = false
	_today_held = -1
	_draw_page(true)
	if page != "list": return
	if today_before >= 0 and not _fact_values.is_empty():
		var q: Dictionary = ParcelFarm.rules().get("requests", {})
		UiMotion.roll(_fact_values[0], float(today_before), float(_today_done()), "%d/" + str(int(q.get("daily_max", 0))))

## A row of a list drawn again moves into its place: a new request's row rises from y+16 and fades in (260); one that
## was on the list before (`from_y`, its place then) slides from there (`motion/duration/rowShift`, standard). The list
## was just rebuilt, so its first layout is not final (the cards size over the next frames): the move rides on whatever
## place the list gives the row at each sort, not on the first one.
func _move_row(row: Control, from_y := NAN) -> void:
	if not is_instance_valid(row) or not row.is_inside_tree(): return
	var rise := is_nan(from_y)
	var at := {"home": row.position.y, "k": 1.0}
	var place := func():
		if not is_instance_valid(row): return
		var off: float = float(UiTokens.MOTION_OFFSET_BOARD_ENTER) if rise else from_y - float(at.home)
		row.position.y = float(at.home) + off * float(at.k)
	var resorted := func():
		if not is_instance_valid(row): return
		at.home = row.position.y
		place.call()
	page_box.sort_children.connect(resorted)
	var done := func():
		if page_box.sort_children.is_connected(resorted): page_box.sort_children.disconnect(resorted)
	row.tree_exiting.connect(done, CONNECT_ONE_SHOT)
	place.call()
	var tw := UiMotion.tween(row, UiTokens.MOTION_EASING_STANDARD)
	var ms := UiTokens.MOTION_DURATION_MODERATE_MS if rise else UiTokens.MOTION_DURATION_ROW_SHIFT_MS
	tw.tween_method(func(k: float):
		at.k = k
		place.call(), 1.0, 0.0, UiKit.secs(ms))
	if rise: tw.parallel().tween_property(row, ^"modulate:a", 1.0, UiKit.secs(ms))
	tw.finished.connect(done)

## Where the list's rows are now (name → y in the page box), for a redraw to slide them from.
func _row_places() -> Dictionary:
	var out := {}
	for c in page_box.get_children():
		if c is Control and (c as Control).visible and not c.is_queued_for_deletion(): out[c.name] = (c as Control).position.y
	return out

## After a redraw of the list: the rows it had before slide from their old places, a new fact line fades in.
## Reduced: the rows it had stay put; a new row or fact line fades in (120).
func _shift_from(places: Dictionary) -> void:
	for c in page_box.get_children():
		var row := c as Control
		if row == null: continue
		if UiMotion.reduced:
			if not places.has(row.name) and (str(row.name).begins_with("Row_") or str(row.name).begins_with("Fact_")): UiMotion.fade(row)
			continue
		if places.has(row.name): _move_row.call_deferred(row, float(places[row.name]))
		elif str(row.name).begins_with("Row_"):
			row.modulate.a = 0.0
			_move_row.call_deferred(row)
		elif str(row.name).begins_with("Fact_"):
			row.modulate.a = 0.0
			UiMotion.tween(row, UiTokens.MOTION_EASING_STANDARD).tween_property(row, ^"modulate:a", 1.0,
				UiKit.secs(UiTokens.MOTION_DURATION_ROW_SHIFT_MS))

func _today_done() -> int:
	if farm.is_empty(): return 0
	return int(ParcelFarm.board_today(ParcelFarm.rules(), farm, int(now_ms.call())).done)

## Whether delivery `serial`'s motion goes on with its card `c`. When the page was turned under it (its card freed) the
## board is let go at once, so it follows the farm again; a later delivery owns the hold and its own release.
func _still(c, serial: int, today_before: int) -> bool:
	if serial != _celebration or not hold: return false
	if is_inside_tree() and is_instance_valid(c) and c.is_inside_tree(): return true
	if is_inside_tree(): release(today_before)
	return false

func _wait(ms: float) -> void:
	await get_tree().create_timer(UiKit.secs(ms), true).timeout

## MS-02: a grey key shakes and the row's first short need flashes amber (120); no gap is written (C-696). C-704 (SEN-C-701
## design v2 §2): amber as every HAND-IN row's (UiHandInRow.refuse), no longer `action/danger`.
func refuse(c: UiBoardCard) -> void:
	UiHandInRow.refuse(c.command_button(), c.need_tiles())

## Where request `id`'s key is on screen (Vector2.INF when it is not on the list).
func key_point(id: int) -> Vector2:
	var c: UiBoardCard = cards.get(id)
	return c.command_button().get_global_rect().get_center() if c != null and is_instance_valid(c) and c.is_visible_in_tree() else Vector2.INF

func _process(dt: float) -> void:
	_tick += dt
	if _tick < 1.0: return
	_tick = 0.0
	if page == "list" and not farm.is_empty() and not hold: _draw_page(false)
	if _due > 0 and int(now_ms.call()) >= _due:
		_due = -1
		refill_due.emit()

## The open page from the farm. The list is rebuilt only when its rows change (a pressed key keeps its node); the
## countdown updates in place.
func _draw_page(force: bool) -> void:
	if farm.is_empty(): return
	var rules := ParcelFarm.rules()
	var now: int = now_ms.call()
	match page:
		"list":
			var m := model(rules, farm, now)
			_due = int(m.due)
			var key := [m.cards, m.facts.map(func(f): return f[0])].hash()
			if not force and key == _key and _fact_values.size() == m.facts.size():
				for i in m.facts.size(): _fact_values[i].text = str(m.facts[i][1])
				return
			# Only a list that changed moves (a redraw of the same rows, a read that changed nothing, stays still).
			var places := _row_places() if _list_drawn and key != _key and is_inside_tree() else {}
			_clear()
			_key = key   # after _clear (which forgets it): the next tick's same list only updates its numbers
			_list(m)
			if not places.is_empty(): _shift_from(places)
		"request": _request_page(rules, now)
		"drop": _drop_page(rules)
		"dropped": _dropped_page(rules)

func _clear() -> void:
	_key = 0
	_list_drawn = false
	cards = {}
	_shown = {}
	_fact_values = []
	for c in page_box.get_children():
		page_box.remove_child(c)
		c.queue_free()

func _list(m: Dictionary) -> void:
	for f in m.facts:
		var row := UiBoardCard.fact_row(str(f[0]), str(f[1]))
		row.name = "Fact_%s" % str(f[0])
		page_box.add_child(row)
		_fact_values.append(row.get_child(1) as Label)
	if m.cards.is_empty():
		var empty := UiKit.label(COPY.empty, UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
		empty.name = "Empty"
		page_box.add_child(empty)
	for d: Dictionary in m.cards:
		var shown := d.duplicate()
		shown["status_tone"] = "ready" if d.status == COPY.ready else ("tracked" if d.status == COPY.tracked else "open")
		var row := _row_for(shown)
		var c := row.get_child(0) as UiBoardCard
		var cmd: Dictionary = d.cmd
		var id := int(d.id)
		c.command_pressed.connect(func(): if not cmd.is_empty(): command_requested.emit(cmd))
		c.unavailable_pressed.connect(func(_r: String): refuse(c))
		c.info_pressed.connect(func(): open_request(id))
		page_box.add_child(row)
		cards[id] = c
		_shown[id] = shown
	_list_drawn = true

## One request's row on the list: its card (`shown`: card data with its `status_tone`) on a raised white row.
func _row_for(shown: Dictionary) -> PanelContainer:
	var c := UiBoardCard.new(true)   # C-696: the compact row (key top right, tiles in four columns)
	c.name = "Request_%d" % int(shown.id)
	c.show_request(shown)
	# C-185 §3.6: Deliver is the v3 primary key, Track the secondary one; one that cannot go now is a grey Deliver (C-696).
	c.command_button().kind = UiCommandButton.Kind.SECONDARY if shown.command == COPY.track else UiCommandButton.Kind.PRIMARY
	var row := PanelContainer.new()
	row.name = "Row_%d" % int(shown.id)
	row.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, UiTokens.RADIUS_LG).with_margins(12, 10, 12, 10))   # C-695 v7: 12 / 10
	row.add_child(c)
	return row

func _request_page(rules: Dictionary, now: int) -> void:
	var id := int(focus.get("id", 0))
	var r := ParcelFarm.find_request(farm, id)
	if r.is_empty():
		back_to_list()
		return
	var sl := ParcelFarm.request_slot(farm, id)
	var is_order := sl.is_empty()   # SEN-C-844: the daily order is in no slot
	var d := card(rules, farm, r, now)
	# Which board slot it sits in: back on the list after a drop, its row folds away from there (C-211).
	d["slot"] = (farm.board.slots as Array).find(sl) if not is_order else -1
	focus = d
	_clear()
	page_box.add_child(UiObjectHeader.new({title = d.title, state = d.status, effect = COPY.effect % str(d.noun)}))
	var tiles: Array = []
	for n: Dictionary in d.needs: tiles.append(UiNeedTile.new(str(n.name), int(n.have), int(n.need), UiNeedTile.Size.S, n.icon))
	var grid := UiNeedTile.grid(tiles)   # C-696 (SEN-Q-1117): the list's four equal columns, the page's 336 wide
	grid.name = "Needs"
	page_box.add_child(grid)
	page_box.add_child(UiFactRow.new(COPY.delivery, str(d.reward)))
	var slots: Array = [] if is_order else farm.board.slots
	for j in slots.size():
		var other: Dictionary = slots[j]
		if other.req == null and int(other.refill_at) > now:
			page_box.add_child(UiItemRow.new({icon = P0Logic.icon("clock"), title = COPY.next,
				effect = COPY.slot % SLOT_NAMES[mini(j, SLOT_NAMES.size() - 1)]}))
			page_box.add_child(UiFactRow.new(COPY.available, P0Logic.span(float(int(other.refill_at) - now))))
			break
	if not is_order and str(r.status) == "accepted":
		var drop := UiNavButton.new(COPY.drop)
		drop.name = "DropRequest"
		drop.pressed.connect(confirm_drop)
		page_box.add_child(drop)
	_dismiss(COPY.back, back_to_list)

func _drop_page(rules: Dictionary) -> void:
	_clear()
	page_box.add_child(UiObjectHeader.new({title = focus.get("title", ""), state = COPY.drop, effect = COPY.drop_effect}))
	page_box.add_child(UiFactRow.new(COPY.after_drop, _drop_wait(rules)))
	var stay := UiKit.label(COPY.stay % str(focus.get("noun", "items")), UiTokens.STYLE_BODY_XB14)
	stay.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_box.add_child(stay)
	var drop := UiCommandButton.new(COPY.drop, UiCommandButton.Kind.DESTRUCTIVE)
	drop.name = "Drop"
	drop.sends = true
	var id := int(focus.get("id", 0))
	drop.activated.connect(func(): command_requested.emit({"type": "drop_request", "request": id}))
	page_box.add_child(drop)
	_dismiss(COPY.keep, func(): open_request(id))

func _dropped_page(rules: Dictionary) -> void:
	_clear()
	page_box.add_child(UiObjectHeader.new({title = focus.get("title", ""), state = COPY.dropped,
		effect = COPY.remain % str(focus.get("noun", "items"))}))
	page_box.add_child(UiFactRow.new(COPY.next, _drop_wait(rules)))
	_dismiss(COPY.close, back_to_list)

## The wait after dropping (`requests.drop_refill_seconds`, BOARD-3 `8h`).
static func _drop_wait(rules: Dictionary) -> String:
	return P0Logic.span(float(int(rules.get("requests", {}).get("drop_refill_seconds", 0)) * 1000))

func _dismiss(label: String, on_press: Callable) -> void:
	var b := UiDismissButton.new(label)
	b.name = "Dismiss"
	b.pressed.connect(on_press)
	page_box.add_child(b)

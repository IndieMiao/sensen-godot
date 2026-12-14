extends Control
## The market (Jasmine) and the carpenter (Scott) of the dynamic farm (C-59, the C-30 0.4.3 plan). Since C-115 they
## stand in the Washington Square room (parcel_outpost.gd), which opens this greeting over itself when one is tapped.
## Each keeper greets first in the UI v3 NPC card (UiNpcCard, C-105; the main farm's KeeperGreeting before); their looks are built from the
## existing avatar parts and their portraits drawn from them (P0KeeperPortraits), with no painted art or new model
## (C-30#29 question 6).
## - Jasmine introduces coins in a line the first time she is met (kept on this device per parcel), then says hello;
##   Trade opens her counter (parcel_counter.gd), which sells through the parcel save's `sell` command (C-58) and,
##   since C-149, sells carrot seeds through `buy` (the P0 keeper greeting's Trade, LOCK-16).
## - Scott gives one Coop Blueprint once the parcel has sold something (`claim_blueprint`, C-58 rules: C-30#29
##   question 5); it only goes into the bag, building comes later (0.4.4).
## - Since C-152 Scott also upgrades the farm: his greeting's `Upgrade Farm` opens the upgrade sheet (parcel_upgrade.gd,
##   P0's HOME-1 in the kit), whose Upgrade sends `upgrade_farm` (coins, Timber and Stone; more Max Energy and wells).
## - Since C-181 Scott sells the blueprints the rules price in coins (`economy.blueprints.<id>.coins`, the barn's 600):
##   one key each, `Buy Barn Blueprint · 600 coins`, until it is bought; below the blueprint's farm level (`min_level`,
##   the barn's 2, C-192) it reads `Farm Lv2 needed`, short of coins P0's `Need N more coins` (LOCK-10), and a tap says
##   so. It sends `claim_blueprint`, which takes the coins on the server. C-182: the sheep pen's (1,200) also waits for 15
##   delivered requests (`min_requests`), read `Need N more requests` before the level (C-264: with the level it still
##   needs after them, `Need 14 more requests · Farm Lv3`).
## - SEN-C-225 (0.4.7): Scott sells the three kitchen upgrades (`kitchen.upgrades`: the spice rack, warming cabinet and
##   kitchen wing; owner's table §4.3, SEN-Q-342). One more secondary key on his greeting, `Kitchen`, last, opens the
##   kitchen upgrades sheet (kitchen_upgrades.gd), whose Buy sends `buy_kitchen_upgrade`; the main/secondary rules for his
##   other keys stay (LOCK-16 scope, SEN-C-225#9; the owner's word on the key is SEN-Q-419). A bought one says
##   `Spice Rack added`.
## - SEN-C-601 (design SEN-C-599 D-1624, owner SEN-Q-959; LOCK-16 reconsidered there): one more secondary key, `Animals`,
##   last (after Kitchen, also when the rules have no kitchen upgrades), opens the Animals sheet (animals_sheet.gd): the
##   chicken, cow and sheep rows, each Buy sending `buy_animal` for its house (the server's SEN-C-600, at the rules'
##   price, SEN-Q-957). While it is out no Buy can be pressed; the answer redraws the sheet. Bought: `Chicken added to Bag`
##   with the animal's picture, and the farm shows it in its house when next drawn. Refused because the save changed
##   (no house, full, short of feed or coins): no toast, the row's grey key says it (SEN-C-599#45). Any other failure:
##   `Couldn't buy. Try again.`, nothing taken.
## - Since C-191 the room's Request Board opens here too (who = BOARD): no keeper and no greeting, the board drawer
##   (parcel_board.gd) straight away; its keys send `accept_request` / `deliver_request` / `drop_request`, and closing
##   it leaves.
## - C-197 seed aid (owner SEN-Q-281): when her greeting opens and the read save has no coins for a seed, no seeds and no
##   crops, the town sends `claim_seed_aid` once (ParcelFarm.seed_aid_refusal decides whether to ask; the server decides);
##   given, her greeting line says so and the existing `Received … ×N` toast names the seeds. Nothing else on the card
##   changes (LOCK-16: Trade stays the one key). A refusal is silent: the greeting stays as it was.
## - SEN-C-629 (LOCK-16 复议, the owner's SEN-Q-976 on the SEN-C-627 design): Jasmine gives a free Coffee. Under Trade, still
##   her one primary key, one secondary key (ParcelCoffee.greet_state): `Take Coffee` sends `claim_coffee`; the cooldown not
##   over greys it `Next Coffee in 3h 12m` (counted down while the card is open), a cup already in the bag `Coffee in bag`.
##   Given: the existing `Received Coffee ×1` toast and the key greys with the new cooldown. A refusal for a save moved on
##   redraws the key from the save answered, without a toast; anything else says `Couldn't take it. Try again.`.
## C-186 (C-185 §3.3–3.4, MS-13–17): a read done within `motion/delay/loadingGrace` (300) opens the greeting with its
## line; a slower one opens it at 300 with the portrait and name and three dots looping, then the line fades in and the
## keys follow. Greeting → counter / sheet hands over (the card leaves by M-05, the drawer rises 80 later); drawers leave
## sinking. Toasts sit 8 over the greeting card (its portrait and name tag included), over a drawer's fixed decision area,
## or at the foot of a drawer without one (q(16)). A grey key's tap shakes it; its toast only when the reason differs from
## the key's text (MS-02). A sale or a delivery flies its coins; an upgrade hands its needs in and shows the level-up card
## (M-12) instead of a toast, the sheet moving on to the next level when the card closes.
## SEN-C-684 (design SEN-C-682 D-1848, owner SEN-Q-1079; LOCK-15 / LOCK-16 reconsidered, dynamic farm only): Jasmine's
## counter and Scott's Animals and Kitchen Upgrades are 336-wide modal panels (shop_panel.gd) instead of drawers, in the
## stack's drawer layer under a clear scrim (the panel's own shows): the greeting leaves by M-05 and the panel comes in 80
## later by M-04, its hero, tag and cells or cards by M-06; ✕, Back and a scrim tap go back to the greeting (M-05). A
## toast sits over the counter's picked card, else 8 under the panel's foot, off its keys and cells. Commands, words and
## the save unchanged; Upgrade Farm and the Request Board stay drawers.
## SEN-C-776 (final plan §9–10, R23–R31; LOCK-16 reconsidered, owner SEN-Q-1231): no first-sale coop blueprint and no
## priced blueprints any more. Scott gives each blueprint the farm does not keep yet free from its level (`claim_blueprint`;
## the cottage, well and coop come from the start): one key each, `Take Barn Blueprint`, the first one that can be taken
## primary, one below its level grey `Barn Blueprint · Farm Lv3`. After Upgrade Farm a secondary `Expand Land` key opens the land
## sheet (land_sheet.gd), whose Expand sends `expand_land`; a step bought says `Land +30`. Copy for PM to finalise (C-45).
## SEN-C-778 (final plan §14 R47 / R48; LOCK-17 / LOCK-19 reconsidered on SEN-Q-1231, LOCK-15 / LOCK-16 unchanged):
## Jasmine's shelf is what no stall sells (the seeds from planting level 2 on), her buys name her shelf (`shop: market`).
## Two unmanned stalls open here as the board does (who = HOME_STALL / TACKLE_STALL): no keeper and no greeting, their
## panel (parcel_counter.gd stall(): name tag, Coins, the shelf; no Bag half) straight away, over the save the host
## already holds (`farm_`), then the save read again; closing it leaves. The home stall stands by the cottage on the farm
## (dynamic_farm.gd), the tackle stall on the Aquatic Park pier (parcel_pier.gd); their buys name the stall. A stall's used
## up day (DAILY_LIMIT, which the grey key already says) is silent, as a refused grey key's.
## The parcel save (store: read / send, parcel_farm_remote_store.gd or the local stand-in) is authoritative; this
## node draws what it answers. Coins are the parcel's own, separate from the main farm's.
signal closed

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Counter = preload("res://scenes/dynamic_farm/parcel_counter.gd")
const Upgrade = preload("res://scenes/dynamic_farm/parcel_upgrade.gd")
const Board = preload("res://scenes/dynamic_farm/parcel_board.gd")
const KitchenUpgrades = preload("res://scenes/dynamic_farm/kitchen_upgrades.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const Coffee = preload("res://modules/dynamic_farm/parcel_coffee.gd")
const AnimalsSheet = preload("res://scenes/dynamic_farm/animals_sheet.gd")
const Thumbs = preload("res://scenes/dynamic_farm/blueprint_thumbs.gd")
const Portraits = preload("res://modules/p0/p0_keeper_portraits.gd")
const ShopPanel = preload("res://scenes/dynamic_farm/shop_panel.gd")
const LandSheet = preload("res://scenes/dynamic_farm/land_sheet.gd")
const ProcessingCopy = preload("res://modules/dynamic_farm/processing_copy.gd")
const LockCard = preload("res://scenes/dynamic_farm/lock_card.gd")
const MARKET := "market"
## SEN-C-777: the most blueprint keys Scott's greeting shows at once (offered_blueprints).
const TAKE_KEYS := 2
const CARPENTER := "carpenter"
## C-191: the Request Board, a facility rather than a keeper.
const BOARD := "board"
## SEN-C-778: the unmanned stalls, by their rules id (`economy.shops`), and their name tags (LOCK-17's `Home Stall`;
## `Tackle Stall` as PM finalised it on SEN-C-778#6, C-45).
const HOME_STALL := "home_stall"
const TACKLE_STALL := "tackle_stall"
const STALLS := {HOME_STALL: "Home Stall", TACKLE_STALL: "Tackle Stall"}
const BLUEPRINT := "coop"
## Looks from catalogue parts (no NPC-only part of another keeper, no hairHat + cloth pair another NPC wears).
const NPCS := {
	MARKET: {"name": "Jasmine", "role": "Market", "title": "Jasmine's Market", "look": "parcel:jasmine",
		"slots": {"hairHat": "hairhat41", "cloth": "cloth11", "shoes": "shoes2"}},
	CARPENTER: {"name": "Scott", "role": "Carpenter", "title": "Scott's Workshop", "look": "parcel:scott",
		"slots": {"hairHat": "hairhat51", "cloth": "cloth42", "shoes": "shoes3"}},
}
## Player-visible lines, as finalised by PM in C-59#31 (C-45 / Q-61).
const LINES := {
	"intro": "Hi, I'm Jasmine! Bring me crops and wild finds, and I'll pay you in coins.",
	"hello": "Got something to sell?",
	"thanks": "Thanks! +%d coins",
	# SEN-C-776: Scott's lines now that blueprints come with farm levels (drafts for PM, C-45).
	"scott_give": "Your farm has grown. New blueprints are ready.",
	"scott_done": "What are we building today?",
	"scott_none": "Come back later.",
	"take_key": "Take %s",
	"take_level": "%s · Farm Lv%d",
	"land_added": "Land +%d",
	"unreachable": "Could not reach your farm.",
	# C-152, as PM finalised them on SEN-C-152#29 (C-45): the greeting's key and the toast after an upgrade.
	"upgrade_key": "Upgrade Farm",
	"upgraded": "Farm Lv%d",
	"upgraded_gift": "Farm Lv%d · +%d %s",
	# C-197 seed aid: Jasmine's line when she gives the seeds (count, seed name), awaiting PM's C-45 final on SEN-C-197.
	"seed_aid": "Out of coins and seeds? Here are %d %s, on me.",
	# C-186 level-up card (C-185 §3.4): its one button, the copy PM settled on SEN-C-186#44 (C-45).
	"level_ok": "OK",
}
const MET_PATH := "user://dynamic_farm_local/town.json"

var who := MARKET
var store: RefCounted
var parcel_id := ""
var farm := {}
var farm_version := -1
var busy := false
var stack: ModalStack
var card: UiNpcCard
var counter: Counter
## SEN-C-818: the lock card over the counter (lock_card.gd), else null.
var lock_card: Control
var upgrade_sheet: Upgrade
var kitchen_sheet: KitchenUpgrades
var animals_sheet: AnimalsSheet
## SEN-C-776: Scott's land sheet while it is open.
var land_sheet: LandSheet
## SEN-C-601: the animals' pictures, drawn once each while the town is up.
var _thumbs: Node
var board: Board
## Server time minus this device's clock at the last answer (the board's countdowns and day run on the server's clock).
var server_offset := 0
var toast: ToastLayer
## A greeting's keys, by name (tests and the map read them).
var keys := {}
var _switching := false   # the card closes because the counter opens over it
## C-197: what the seed aid gave this visit ({item, amount}); her greeting line says so while it is set.
var aid_given := {}
var _met_path := MET_PATH
## C-186: the greeting opened before the read came back (MS-13): the line and keys reveal when it lands.
var _waited := false
var _dots: Tween
## C-186 M-12: the level-up card over everything while it shows (tests read it), and its layer.
var level_card: UiRewardMoment
var _level_layer: Control
var _handing_in := false   # MS-17: the needs are going in; a second tap does nothing
## SEN-C-816: what to do once the level-up card has gone (the gift animal's toast), empty when nothing.
var _after_level := Callable()
## SEN-C-629: redraws the Coffee key's countdown each second while Jasmine's greeting is open (its text turns by the minute).
var _coffee_clock: Timer

## who: MARKET, CARPENTER, BOARD or a stall (STALLS); store answers read() and send(); parcel_id names the player's parcel
## (the met record). SEN-C-778: `farm_` / `farm_version_`, the save the host already holds, drawn until the read answers.
static func open(parent: Node, who_: String, store_: RefCounted, parcel_id_: String, met_path := MET_PATH, farm_ := {},
		farm_version_ := -1) -> Control:
	var town: Control = load("res://scenes/dynamic_farm/parcel_town.gd").new()
	town.who = who_
	town.store = store_
	town.parcel_id = parcel_id_
	town._met_path = met_path
	town.farm = ParcelFarm.normalize(farm_) if not farm_.is_empty() else {}
	town.farm_version = farm_version_
	parent.add_child(town)
	return town

static func npc(role: String) -> Dictionary:
	var data: Dictionary = NPCS[role]
	Portraits.register_look(data.look, data.slots)
	return data

static func portrait(role: String, card_ := true) -> Texture2D:
	return Portraits.texture(npc(role).look, card_)

func _ready() -> void:
	name = "ParcelTown"
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	stack = ModalStack.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.closed.connect(_on_layer_closed)
	add_child(stack)
	toast = ToastLayer.new()
	add_child(toast)
	toast.shown.connect(func(_t: String, _s: int): _place_toast())
	stack.opened.connect(func(_l: int, c: Control): _follow(c))
	if who == MARKET:
		_coffee_clock = Timer.new()
		_coffee_clock.name = "CoffeeClock"
		_coffee_clock.wait_time = 1.0
		_coffee_clock.timeout.connect(refresh_coffee)
		add_child(_coffee_clock)
		_coffee_clock.start()
	await reload()

## Reads the parcel save and greets again; a failed read says so and offers Retry.
func reload() -> void:
	if who == BOARD:
		await _reload_board()
		return
	if is_stall():
		await _reload_stall()
		return
	busy = true
	# MS-13: the greeting waits up to `motion/delay/loadingGrace` for the read; past it, it opens with the dots.
	if card != null and is_instance_valid(card): _greet()
	else: _open_late.call_deferred()
	var result: Dictionary = await store.read()
	busy = false
	if not is_inside_tree(): return
	if card == null or not is_instance_valid(card): _greet()
	if not _adopt(result) and farm.is_empty():
		_stop_dots()
		card.line = LINES.unreachable
		var retry := UiCommandButton.new("Retry", UiCommandButton.Kind.SECONDARY)
		retry.name = "Retry"
		retry.activated.connect(reload)
		card.content.add_child(retry)
		keys.retry = retry
		return
	_greet()
	if who == MARKET and aid_given.is_empty() and ParcelFarm.seed_aid_refusal(ParcelFarm.rules(), farm, server_now()).code == "":
		await claim_seed_aid()

func _adopt(result: Dictionary) -> bool:
	var next := ParcelFarm.normalize(result.get("farm"))
	if next.is_empty(): return false
	farm = next
	farm_version = int(result.get("farm_version", farm_version))
	if result.has("server_time"): server_offset = int(result.server_time) - _device_ms()
	if counter != null and is_instance_valid(counter): counter.refresh(farm)
	if upgrade_sheet != null and is_instance_valid(upgrade_sheet): upgrade_sheet.refresh(farm)
	if kitchen_sheet != null and is_instance_valid(kitchen_sheet): kitchen_sheet.refresh(farm)
	if animals_sheet != null and is_instance_valid(animals_sheet): animals_sheet.refresh(farm)
	if land_sheet != null and is_instance_valid(land_sheet): land_sheet.refresh(farm)
	if board != null and is_instance_valid(board): board.refresh(farm)
	return true

func _device_ms() -> int: return int(Time.get_unix_time_from_system() * 1000.0)

## The server's clock now (the last answer's server_time carried forward on this device's clock).
func server_now() -> int: return _device_ms() + server_offset

# ---------------------------------------------------------------- the Request Board (C-191)
## The board drawer at once (`Loading requests…` until the save is read, C-264), then the save; a failed read says so and offers Retry.
func _reload_board() -> void:
	if board == null or not is_instance_valid(board): _open_board()
	busy = true
	if farm.is_empty(): board.show_status(Board.COPY.loading)
	var result: Dictionary = await store.read()
	busy = false
	if not is_inside_tree() or board == null or not is_instance_valid(board): return
	if not _adopt(result) and farm.is_empty(): board.show_status(Board.COPY.unreachable, reload)

func _open_board() -> void:
	board = Board.new(farm)
	board.now_ms = server_now
	board.close_requested.connect(func(): stack.close_drawer())
	board.command_requested.connect(board_command)
	board.refill_due.connect(func(): if not busy: _reload_board())
	board.rise = true
	stack.open_drawer(board, {"animate_out": true})
	_place_toast()

## A board key's command. A delivery floats its coins up from its key; a drop shows BOARD-DROPPED. A refusal toasts
## what the server said (the keys already carry the gaps it checks).
func board_command(command: Dictionary) -> Dictionary:
	if busy or board == null or not is_instance_valid(board): return {}
	var at := board.key_point(int(command.get("request", 0)))
	var coins := int(farm.get("coins", 0))
	var delivering := str(command.type) == "deliver_request"
	# MS-16: the list stays as drawn while the delivery plays (the answer's refilled slot comes in after it).
	if delivering: board.hold_for_delivery()
	var result := await _send(command)
	if board == null or not is_instance_valid(board): return result
	if not result.get("ok", false):
		if delivering: board.release()
		return result
	match str(command.type):
		"deliver_request": board.celebrate_delivery(int(command.get("request", 0)), coins, int(farm.coins), at)
		"drop_request": board.dropped()
	return result

# ---------------------------------------------------------------- the unmanned stalls (SEN-C-778)
## Whether this is a stall (no keeper, no greeting).
func is_stall() -> bool: return STALLS.has(who)

## The stall's panel at once (over the save the host holds), then the save read again; a failed read with no save to
## draw says so and leaves.
func _reload_stall() -> void:
	if counter == null or not is_instance_valid(counter): _open_stall()
	busy = true
	var result: Dictionary = await store.read()
	busy = false
	if not is_inside_tree(): return
	if not _adopt(result) and farm.is_empty():
		toast.show_toast(LINES.unreachable, ToastLayer.Severity.REFUSED)
		if counter != null and is_instance_valid(counter): stack.close_drawer()

func _open_stall() -> void:
	counter = Counter.stall(farm, STALLS[who], who)
	counter.now_ms = server_now   # the day's limits run on the server's day
	counter.close_requested.connect(func(): stack.close_drawer())
	counter.buy_requested.connect(buy)
	_open_panel(counter)

## MS-13: still reading after the grace: open the greeting now, the dots looping in its line.
func _open_late() -> void:
	if not is_inside_tree() or not busy or (card != null and is_instance_valid(card)): return
	await get_tree().create_timer(UiKit.secs(UiTokens.MOTION_DELAY_LOADING_GRACE), true).timeout
	if not is_inside_tree() or not busy or (card != null and is_instance_valid(card)) or who == BOARD or is_stall(): return
	_waited = true
	_greet()

## The keeper's greeting card: a fresh one each time it is shown (the read, a sale, the blueprint).
func _greet() -> void:
	var data := npc(who)
	keys = {}
	if card == null or not is_instance_valid(card):
		card = UiNpcCard.new(portrait(who), "%s · %s" % [data.role, data.name])
		card.place_centred()
		card.close_requested.connect(close)
		stack.open_card(card, {"animate_out": true})
		card.play_in(stack.get_node_or_null(^"ScrimCard"))
		card.resized.connect(_place_toast)
		_place_toast()
	for c in card.content.get_children():
		c.hide()
		c.queue_free()
	if farm.is_empty():
		card.line = "…" if busy else card.line
		if busy: _start_dots()
		return
	var reveal := _waited
	_waited = false
	_stop_dots()
	if who == MARKET: _greet_market()
	else: _greet_carpenter()
	if reveal: _reveal()

## MS-13: three dots loop in the line slot (one cycle per `motion/duration/dotsLoop`, 1600); reduced: still dots.
func _start_dots() -> void:
	if card == null or (_dots != null and _dots.is_valid()): return
	var l := card.line_label()
	l.text = "···"
	if UiMotion.reduced: return
	_dots = UiMotion.tween(l, UiTokens.MOTION_EASING_LINEAR)
	_dots.set_loops()
	_dots.tween_method(func(v: float): l.text = "·".repeat(1 + int(v) % 3), 0.0, 2.999,
		UiKit.secs(UiTokens.MOTION_DURATION_DOTS_LOOP_MS))

func _stop_dots() -> void:
	if _dots != null and _dots.is_valid(): _dots.kill()
	_dots = null

## MS-13: the line fades in (120) and the keys follow (160), once the read lands on a card opened early. Reduced
## (C-678): both fade in together over 120.
func _reveal() -> void:
	if card == null: return
	if UiMotion.reduced:
		for part: CanvasItem in [card.line_label(), card.content]: UiMotion.fade(part)
		return
	for part: CanvasItem in [card.line_label(), card.content]:
		part.modulate.a = 0.0
	UiMotion.tween(card.line_label(), UiTokens.MOTION_EASING_STANDARD) \
		.tween_property(card.line_label(), ^"modulate:a", 1.0, UiKit.secs(UiTokens.MOTION_DURATION_FAST_MS))
	var keys_in := UiMotion.tween(card.content, UiTokens.MOTION_EASING_STANDARD)
	keys_in.tween_interval(UiKit.secs(UiTokens.MOTION_DURATION_FAST_MS))
	keys_in.tween_property(card.content, ^"modulate:a", 1.0, UiKit.secs(UiTokens.MOTION_DURATION_QUICK_MS))

## q(16) / C-185 §3.5 (C-186#9): where the toast sits. Over an open drawer's fixed decision area, or at its foot (232 wide)
## without one; over the centred greeting, 8 above its top edge (`size/toast/aboveCard`) — the portrait and name tag that
## stand over the card included — so it never covers her line, head or name; else the default. SEN-C-684: over a panel's
## fixed decision area (the counter's picked card), else 8 under its foot (SEN-C-682 §1), 232 wide; SEN-C-688: with no room
## there, 8 above its header band, else over the band (ToastLayer.anchor_below).
func _place_toast() -> void:
	if toast == null or not toast.is_inside_tree(): return
	var d: Control = stack.drawer() if stack != null else null
	if d is ShopPanel and is_instance_valid(d):
		var on := (d as ShopPanel).action_area()
		if on != null: toast.anchor_above(on)
		else:
			var p := d as ShopPanel
			var inv := toast.get_global_transform().affine_inverse()
			toast.anchor_below(_toast_y(p.foot() + ShopPanel.TOAST_GAP), ToastLayer.NARROW_WIDTH, inv * p.band(),
				inv * p.close_rect(), _toast_y(p.safe_top()))
		return
	if d is UiDrawer and is_instance_valid(d):
		var area := (d as UiDrawer).action_area()
		if area != null: toast.anchor_above(area)
		else:
			var foot := d.get_global_rect().end.y - (d as UiDrawer).pad - (d as UiDrawer).safe_bottom
			toast.anchor_bottom(_toast_y(foot), ToastLayer.NARROW_WIDTH)
		return
	if card != null and is_instance_valid(card) and card.is_inside_tree():
		toast.anchor_bottom(_toast_y(card_top()) - UiTokens.SIZE_TOAST_ABOVE_CARD)
		return
	toast.anchor_above(null)

## The greeting's top edge on screen: the card's, or its portrait's or name tag's where they stand over it.
func card_top() -> float:
	var top := card.get_global_rect().position.y
	for part: Control in [card.find_child("Portrait", false, false) as Control, card.name_tag()]:
		if part != null and part.visible: top = minf(top, part.get_global_rect().position.y)
	return top

func _toast_y(global_y: float) -> float:
	return (toast.get_global_transform().affine_inverse() * Vector2(0.0, global_y)).y

## A layer opened: the toast follows it, as it moves (a drawer rising, a panel's foot) and changes (its decision area
## appearing).
func _follow(c: Control) -> void:
	if c == null: return
	if not c.item_rect_changed.is_connected(_place_toast): c.item_rect_changed.connect(_place_toast)
	if c is ShopPanel: (c as ShopPanel).frame.item_rect_changed.connect(_place_toast)
	_place_toast()

## MS-02: a grey key was tapped. It shakes; the toast only when `reason` is not already the key's text.
func refused(key: Control, reason: String) -> void:
	UiMotion.shake(key)
	var shown := (key as Button).text if key is Button else ""
	if reason != shown: toast.show_toast(reason, ToastLayer.Severity.INFO)

func _greet_market() -> void:
	if not aid_given.is_empty():
		var seed := ParcelItems.name_of(str(aid_given.item))
		var amount := int(aid_given.amount)
		card.line = LINES.seed_aid % [amount, P0Logic.plural(seed) if amount > 1 else seed]
	elif not met(MARKET):
		card.line = LINES.intro
		mark_met(MARKET)
	elif card.line == "" or card.line == "…" or card.line == LINES.intro: card.line = LINES.hello
	var trade := UiCommandButton.new("Trade")
	trade.name = "Trade"
	trade.activated.connect(open_counter)
	card.content.add_child(trade)
	keys.trade = trade
	# SEN-C-629: the Coffee, one secondary key under Trade (none in rules without Coffee).
	var coffee := Coffee.greet_state(ParcelFarm.rules(), farm, server_now())
	if coffee.is_empty(): return
	var coffee_key := UiCommandButton.new(str(coffee.text), UiCommandButton.Kind.SECONDARY)
	coffee_key.name = "Coffee"
	coffee_key.sends = true
	coffee_key.reason = str(coffee.reason)
	coffee_key.activated.connect(claim_coffee)
	coffee_key.unavailable_pressed.connect(func(reason: String): refused(coffee_key, reason))
	card.content.add_child(coffee_key)
	keys.coffee = coffee_key

## SEN-C-629: the Coffee key's grey line follows the server's clock while the greeting is open; when the cooldown ends it
## reads what comes next (`Coffee in bag` or `Take Coffee`). Nothing is sent.
func refresh_coffee() -> void:
	if busy or farm.is_empty() or not keys.has("coffee") or not is_instance_valid(keys.coffee): return
	var coffee := Coffee.greet_state(ParcelFarm.rules(), farm, server_now())
	var key: UiCommandButton = keys.coffee
	var reason := str(coffee.get("reason", ""))
	if key.reason != reason: key.reason = reason

## SEN-C-629: takes Jasmine's free Coffee (`claim_coffee`). Given: `Received Coffee ×1` with its icon, and the greeting
## redraws (the key greys with the cooldown). Refused because the save moved on (the cooldown, a cup held): the key redraws
## from the save the server answered, no toast. Anything else (no reply, a conflict): `Couldn't take it. Try again.`
func claim_coffee() -> Dictionary:
	if busy or farm.is_empty(): return {}
	var rules := ParcelFarm.rules()
	var id := Coffee.item(rules)
	if id.is_empty(): return {}
	busy = true
	var result: Dictionary = await store.send(farm_version, [{"type": "claim_coffee"}])
	busy = false
	if not is_inside_tree(): return result
	_adopt(result)
	if result.get("ok", false):
		toast.show_toast(Coffee.RECEIVED % [ParcelItems.name_of(id), 1], ToastLayer.Severity.SUCCESS, "", 0.0, ParcelItems.icon_of(id))
	elif not str(result.get("code", "")) in Coffee.CLAIM_REFUSALS:
		toast.show_toast(Coffee.TAKE_FAILED, ToastLayer.Severity.REFUSED)
	if card != null and is_instance_valid(card) and not _switching: _greet()
	return result

func _greet_carpenter() -> void:
	# SEN-C-776 (R23, R24): a key per blueprint not kept yet, free from its level; the first that can be taken leads.
	# SEN-C-777: with the processing buildings' eight more, at most TAKE_KEYS of them (offered_blueprints).
	var offers := offered_blueprints()
	if ParcelFarm.rules().get("economy", {}).get("blueprints", {}).is_empty(): card.line = LINES.scott_none
	else: card.line = LINES.scott_give if offers.any(func(id: String): return claim_gap(id).is_empty()) else LINES.scott_done
	for id: String in offers:
		var gap := claim_gap(id)
		var lead := keys.is_empty() and gap.is_empty()
		var take := UiCommandButton.new(claim_label(id), UiCommandButton.Kind.PRIMARY if lead else UiCommandButton.Kind.SECONDARY)
		take.name = "Take_" + id
		take.sends = true
		take.reason = gap
		take.activated.connect(claim_blueprint.bind(id))
		take.unavailable_pressed.connect(func(reason: String): refused(take, reason))
		card.content.add_child(take)
		keys["take_" + id] = take
	# C-152: the farm's upgrade, at Scott's whatever his blueprint line says (none in rules without farm levels).
	if not ParcelFarm.rules().get("farm_levels", []).is_empty():
		var primary := keys.values().any(func(k: UiCommandButton): return k.kind == UiCommandButton.Kind.PRIMARY)
		var up := UiCommandButton.new(LINES.upgrade_key, UiCommandButton.Kind.SECONDARY if primary else UiCommandButton.Kind.PRIMARY)
		up.name = "UpgradeFarm"
		up.activated.connect(open_upgrade)
		card.content.add_child(up)
		keys.upgrade = up
	# SEN-C-776 (R29, LOCK-16 reconsidered): the land, one secondary key after the upgrade (none in rules without land).
	if not ParcelFarm.rules().get("land", {}).is_empty():
		var land_key := UiCommandButton.new(LandSheet.COPY.key, UiCommandButton.Kind.SECONDARY)
		land_key.name = "ExpandLand"
		land_key.activated.connect(open_land)
		card.content.add_child(land_key)
		keys.land = land_key
	# SEN-C-225: the kitchen upgrades, one secondary key (none in rules without them).
	if not ParcelFarm.rules().get("kitchen", {}).get("upgrades", {}).is_empty():
		var kitchen_key := UiCommandButton.new(KitchenCopy.KITCHEN_KEY, UiCommandButton.Kind.SECONDARY)
		kitchen_key.name = "Kitchen"
		kitchen_key.activated.connect(open_kitchen)
		card.content.add_child(kitchen_key)
		keys.kitchen = kitchen_key
	# SEN-C-601: the animals, one secondary key last, always there (houses not built show as grey rows in the sheet).
	if AnimalsSheet.model(ParcelFarm.rules(), farm).is_empty(): return
	var animals_key := UiCommandButton.new(AnimalsSheet.say(AnimalsSheet.COPY.key, can_auto_translate()), UiCommandButton.Kind.SECONDARY)
	animals_key.name = "Animals"
	animals_key.activated.connect(open_animals)
	card.content.add_child(animals_key)
	keys.animals = animals_key

func open_counter() -> void:
	if farm.is_empty(): return
	var data := npc(MARKET)
	var economy: Dictionary = ParcelFarm.rules().get("economy", {})
	# SEN-C-778 (R48): her shelf is what no stall sells (the seeds from planting level 2 on); the starter seeds are the home
	# stall's, the tackle the pier's.
	counter = Counter.new(farm, economy.get("sell_prices", {}), data, portrait(MARKET, false),
		ParcelFarm.shop_prices(ParcelFarm.rules(), ParcelFarm.MARKET_SHOP))
	counter.now_ms = server_now   # C-232: the day's bait limit runs on the server's day
	counter.refresh(farm)
	counter.keeper_bar.line = LINES.hello
	counter.close_requested.connect(func(): stack.close_drawer())
	counter.sell_requested.connect(sell)
	counter.buy_requested.connect(buy)
	counter.lock_requested.connect(open_lock)   # SEN-C-818
	counter.unlock_requested.connect(unlock)
	_open_panel(counter)

## SEN-C-684: a buy / sell panel over the greeting, in the stack's drawer layer (Back, close and the toast as for a
## drawer) under a clear scrim — the panel's own shows. M-04 starts `motion/delay/handoff` (80) after the card's M-05;
## its cells or cards fade in by M-06.
func _open_panel(panel: ShopPanel) -> void:
	panel.enter_delay = UiTokens.MOTION_DELAY_HANDOFF if stack.has_card() else 0.0
	_switching = true
	stack.open_drawer(panel, {"scrim": 0.0, "animate_out": true})
	_switching = false
	panel.present()
	_place_toast()

## C-152: Scott's upgrade sheet over the greeting, as Jasmine's counter opens over hers.
func open_upgrade() -> void:
	if farm.is_empty(): return
	upgrade_sheet = Upgrade.new(farm)
	upgrade_sheet.close_requested.connect(func(): stack.close_drawer())
	upgrade_sheet.upgrade_requested.connect(upgrade)
	# MS-02: the sheet shakes its key and flashes the short need itself; the toast only when it says something else.
	var sheet := upgrade_sheet
	sheet.button.unavailable_pressed.connect(func(reason: String):
		if reason != sheet.button.text: toast.show_toast(reason, ToastLayer.Severity.INFO))
	_hand_over(upgrade_sheet)
	_switching = true
	stack.open_drawer(upgrade_sheet, {"animate_out": true})
	_switching = false
	_place_toast()

## SEN-C-225: Scott's kitchen upgrades sheet over the greeting (SEN-C-684: a modal panel).
func open_kitchen() -> void:
	if farm.is_empty(): return
	kitchen_sheet = KitchenUpgrades.new(farm)
	kitchen_sheet.close_requested.connect(func(): stack.close_drawer())
	kitchen_sheet.buy_requested.connect(buy_upgrade)
	kitchen_sheet.upgrade_requested.connect(buy_farm_upgrade)
	_open_panel(kitchen_sheet)

## SEN-C-225: `buy_kitchen_upgrade` at the rules' price (the server's own; none is sent). The sheet follows the answer
## (the card reads `Built`); a toast says it was added. A refusal: the town's toast, the sheet as the save is.
func buy_upgrade(upgrade: String) -> Dictionary:
	if busy: return {}
	var result := await _send({"type": "buy_kitchen_upgrade", "upgrade": upgrade})
	if result.get("ok", false):
		toast.show_toast(KitchenCopy.ADDED % str(KitchenCopy.UPGRADES.get(upgrade, upgrade)), ToastLayer.Severity.SUCCESS, "", 0.0,
			load(str(KitchenUpgrades.ICONS.get(upgrade, KitchenUpgrades.ICONS.extension))))
	return result

## SEN-C-777 (R22, R37): `buy_farm_upgrade` at the rules' price, from the Kitchen Upgrades (the processing queue) or Animals (the
## auto feeder) panel; the panel follows the answer (`Built`), a toast says it was added.
func buy_farm_upgrade(upgrade: String) -> Dictionary:
	if busy: return {}
	var result := await _send({"type": "buy_farm_upgrade", "upgrade": upgrade})
	if result.get("ok", false):
		toast.show_toast(ProcessingCopy.ADDED % str(ProcessingCopy.UPGRADES.get(upgrade, upgrade)), ToastLayer.Severity.SUCCESS, "", 0.0,
			load(str(ProcessingCopy.UPGRADE_ICONS.get(upgrade, ProcessingCopy.UPGRADE_ICONS.queue))))
	return result

## SEN-C-655: the Animals key follows the town's auto-translation, as Scott's other keys do (English under the dynamic
## farm's root, C-144): a changed locale or auto_translate_mode re-reads it.
func _notification(what: int) -> void:
	if what != NOTIFICATION_TRANSLATION_CHANGED or not is_instance_valid(keys.get("animals")): return
	(keys.animals as UiCommandButton).label = AnimalsSheet.say(AnimalsSheet.COPY.key, can_auto_translate())

## SEN-C-601: Scott's Animals sheet over the greeting, as his kitchen upgrades sheet opens (SEN-C-684: a modal panel).
func open_animals() -> void:
	if farm.is_empty(): return
	animals_sheet = AnimalsSheet.new(farm, animal_picture)
	animals_sheet.close_requested.connect(func(): stack.close_drawer())
	animals_sheet.buy_requested.connect(buy_animal)
	animals_sheet.upgrade_requested.connect(buy_farm_upgrade)
	_open_panel(animals_sheet)

## SEN-C-601: an animal's picture (its model drawn once, BlueprintThumbs).
func animal_picture(kind: String) -> Texture2D:
	if _thumbs == null:
		_thumbs = Thumbs.new()
		_thumbs.name = "AnimalThumbs"
		add_child(_thumbs)
	return _thumbs.animal(kind, 1.0)   # framed to its bounds: the scale does not show

## SEN-C-601: `buy_animal` for house `building` at the rules' price (the server's own; none is sent). Every Buy is still
## until the answer (SEN-C-599#45 ①), which redraws the sheet. Bought: `Chicken added to Bag` (SEN-C-825: a batch of two
## `2 Chickens added to Bag`) with its picture. Refused because
## the save changed (the server's refusal, or a version conflict whose save now refuses the row): no toast, the save read
## back so the row's grey key says why (②). Else `Couldn't buy. Try again.`.
func buy_animal(building: int) -> Dictionary:
	if busy: return {}
	var entry := {}
	for e: Dictionary in AnimalsSheet.model(ParcelFarm.rules(), farm):
		if int(e.building) == building and building > 0: entry = e
	var sheet := animals_sheet if animals_sheet != null and is_instance_valid(animals_sheet) else null
	if sheet != null: sheet.hold(building)
	busy = true
	var result: Dictionary = await store.send(farm_version, [{"type": "buy_animal", "building": building}])
	busy = false
	if not is_inside_tree(): return result
	var adopted := _adopt(result)
	var ok: bool = result.get("ok", false)
	if not ok and str(result.get("code", "")) in AnimalsSheet.CONDITION_CODES and not adopted:
		busy = true
		adopted = _adopt(await store.read())
		busy = false
		if not is_inside_tree(): return result
	if not adopted and sheet != null and is_instance_valid(sheet): sheet.refresh(farm)
	if ok:
		# SEN-C-816: the bought one is the kind's last in the bag.
		var kind := ""
		for b: Dictionary in ParcelFarm.buildings_of(farm):
			if int(b.id) == building:
				var waiting: Array = farm.get("bag_animals", {}).get(str(b.type), [])
				if not waiting.is_empty(): kind = str(waiting[-1])
		# SEN-C-825: the whole batch went in (`2 Chickens added to Bag`), as many as the model's next Buy had.
		toast.show_toast(AnimalsSheet.added(str(entry.get("en", "")), can_auto_translate(), int(entry.get("batch", 1))),
			ToastLayer.Severity.SUCCESS, "", 0.0, animal_picture(kind) if kind != "" else null)
	elif not str(result.get("code", "")) in AnimalsSheet.CONDITION_CODES and _animal_refusal(building) == "":
		# Only when the row could still be bought (a lost connection, a server error, or a save that moved on with
		# nothing this row needs changed). A save read back that now refuses it (409 VERSION_CONFLICT carries the
		# current save: coins spent elsewhere) only shows its grey key (SEN-C-599#45 ②; V-2274).
		toast.show_toast(AnimalsSheet.say(AnimalsSheet.COPY.failed, can_auto_translate()), ToastLayer.Severity.REFUSED)
	return result

## SEN-C-601: why house `building` cannot be bought on the farm as now held (its refusal code, "" when it can be).
func _animal_refusal(building: int) -> String:
	var b := {}
	for x: Dictionary in ParcelFarm.buildings_of(farm):
		if int(x.id) == building: b = x
	return str(ParcelFarm.buy_animal_refusal(ParcelFarm.rules(), farm, b, building).code)

## MS-14: a drawer replacing the greeting rises in `motion/delay/handoff` (80) after the card starts leaving (M-05).
func _hand_over(drawer: UiDrawer) -> void:
	drawer.rise = true
	drawer.enter_delay = UiTokens.MOTION_DELAY_HANDOFF if stack.has_card() else 0.0

## C-152: `upgrade_farm` at the rules' price (the server's own; none is sent). The sheet follows the answer, now the
## next level's (or the top's); a toast names the new level and any blueprint it gave.
## C-186 (MS-17): the sheet holds its level while the command is out; on success its needs go in and the level-up card
## shows what changed (M-12); the sheet moves on when the card closes. A refusal: the sheet as it is, the reason toast.
## SEN-C-816 (design SEN-C-784 §3, frame G1): an animal the level gave went into the bag; when the card has gone a toast says
## `Gift: Chicken added to Bag` with its picture (the Bag key's dot follows the bag's seen record).
func upgrade() -> Dictionary:
	if busy or level_card != null or _handing_in: return {}
	var rules := ParcelFarm.rules()
	var before := ParcelFarm.farm_level(farm)
	var gift: Dictionary = ParcelFarm.next_level(rules, before).get("gift", {})
	var rows := Upgrade.level_rows(rules, farm)
	var waiting: Dictionary = (farm.get("bag_animals", {}) as Dictionary).duplicate(true)
	var sheet: Upgrade = null
	if upgrade_sheet != null and is_instance_valid(upgrade_sheet): sheet = upgrade_sheet
	if sheet != null: sheet.hold = true
	var result := await _send({"type": "upgrade_farm"})
	if not result.get("ok", false):
		if sheet != null and is_instance_valid(sheet): sheet.release()
		return result
	var level := ParcelFarm.farm_level(farm)
	if not gift.is_empty():
		var item: String = gift.keys()[0]
		rows.append({"icon": ParcelItems.icon_of(item), "label": Upgrade.COPY.gift % [int(gift[item]), ParcelItems.name_of(item)],
			"value": "", "gift": true})
	_handing_in = true
	var ms := sheet.hand_in() if sheet != null and is_instance_valid(sheet) else 0.0
	if ms > 0.0 and is_inside_tree(): await get_tree().create_timer(UiKit.secs(ms), true).timeout
	_handing_in = false
	var gifted := gifted_animal(waiting, farm.get("bag_animals", {}))
	if is_inside_tree(): show_level_card(level, rows, sheet)
	if not gifted.is_empty():
		var gift_toast := func() -> void:
			if is_inside_tree(): toast.show_toast(AnimalsSheet.gifted(str(gifted.name), can_auto_translate()), ToastLayer.Severity.SUCCESS,
				"", 0.0, animal_picture(str(gifted.look)))
		if level_card != null: _after_level = gift_toast
		else: gift_toast.call()
	return result

## SEN-C-816: the animal a level-up put into the bag, from the bag's animals `before` and `after` it: {name, look} (the
## sheet's row name, e.g. `Chicken`, and the last one's look), {} when none.
static func gifted_animal(before: Dictionary, after: Dictionary) -> Dictionary:
	for row: Dictionary in AnimalsSheet.ROWS:
		var now: Array = after.get(row.type, [])
		if now.size() > (before.get(row.type, []) as Array).size(): return {"name": row.name, "look": now[-1]}
	return {}

## M-12: the level-up card over the scene — scrim, the light turning behind, `hero_home` over the card, `Farm LvN`, what
## changes, the gift as the strip, the one button. The button or the scrim closes it (M-05); then `sheet` (if still open)
## fades its next level in.
func show_level_card(level: int, rows: Array, sheet = null) -> void:
	close_level_card()
	_level_layer = Control.new()
	_level_layer.name = "LevelUp"
	_level_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_level_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_level_layer)
	move_child(toast, -1)
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = UiTokens.COLOR_SCRIM_MODAL
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	# Nothing shows until the card is measured and centred next frame (C-186#82: it flashed at (0,0) over a full scrim).
	scrim.modulate.a = 0.0
	_level_layer.add_child(scrim)
	var glow: Control = null
	if not UiMotion.reduced:
		glow = UiRewardMoment.Glow.new()
		glow.name = "Glow"
		glow.modulate.a = 0.0
		_level_layer.add_child(glow)
	var m := UiRewardMoment.new()
	m.name = "LevelCard"
	m.modulate.a = 0.0
	m.tone = UiRewardMoment.Tone.MILESTONE
	m.event = LINES.upgraded % level
	m.hero = UiArt.hero("home")
	var plain: Array = rows.filter(func(r: Dictionary): return not r.get("gift", false))
	var gifts: Array = rows.filter(func(r: Dictionary): return r.get("gift", false))
	m.rows = plain
	if not gifts.is_empty():
		m.strip = str(gifts[0].label)
		m.strip_icon = gifts[0].icon
	m.primary = LINES.level_ok
	_level_layer.add_child(m)
	level_card = m
	var done := func() -> void: close_level_card(sheet)
	m.primary_pressed.connect(done)
	scrim.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and not e.pressed) or (e is InputEventScreenTouch and not e.pressed): done.call())
	await get_tree().process_frame
	if not is_instance_valid(m) or not m.is_inside_tree() or level_card != m or _level_layer == null: return
	m.reset_size()
	m.position = level_card_place(_level_layer.size, m.size)
	if glow != null:
		var side := maxf(m.size.x, m.size.y) * 2.2
		glow.size = Vector2(side, side)
		glow.position = m.position + Vector2(m.size.x * 0.5, 0) - glow.size * 0.5
		UiMotion.tween(glow, UiTokens.MOTION_EASING_LINEAR).tween_property(glow, ^"modulate:a", 1.0, UiKit.secs(UiTokens.MOTION_DURATION_FAST_MS))
	Sfx.play(Sfx.LEVEL_UP)   # C-691 (SEN-C-690 R3): with the card's 0.6 → 1, the farm's only level-up sound
	m.play_level_in(scrim)

## Where the level-up card stands on a `screen`-sized layer: centred across, its middle at `size/levelCard/centreY` of
## the height (C-211, C-186#82: figure 6 has it at about 27–58 %, higher than the middle, leaving room for its hero and
## light above), kept clear of the top for the hero (HERO_OVER over its edge).
static func level_card_place(screen: Vector2, card_size: Vector2) -> Vector2:
	var y := screen.y * UiTokens.SIZE_LEVEL_CARD_CENTRE_Y - card_size.y * 0.5
	y = clampf(y, UiRewardMoment.HERO_OVER + UiTokens.SPACE_PAGE, maxf(0.0, screen.y - card_size.y))
	return Vector2((screen.x - card_size.x) * 0.5, y)

## The level-up card leaves (M-05, its scrim fading); `sheet` then shows the next level.
func close_level_card(sheet = null) -> void:
	if _level_layer == null or not is_instance_valid(_level_layer):
		_level_layer = null
		level_card = null
		return
	var layer := _level_layer
	var m := level_card
	_level_layer = null
	level_card = null
	layer.propagate_call(&"set_mouse_filter", [Control.MOUSE_FILTER_IGNORE])
	if is_instance_valid(sheet) and sheet.has_method(&"release"): sheet.call(&"release")
	if _after_level.is_valid():
		var after := _after_level
		_after_level = Callable()
		after.call()
	if m != null and is_instance_valid(m): UiMotion.panel_out(m, layer.get_node_or_null(^"Scrim") as CanvasItem, layer.queue_free)
	else: layer.queue_free()

## SEN-C-818 (design SEN-C-799 v4 §2.1 S4): a long press on a counter cell opens the bag's lock card over the panel; it saves at
## once (send_quiet), the answer redraws the cell's pill and the card, a toast says what was saved.
func open_lock(id: String) -> void:
	if counter == null or not is_instance_valid(counter) or lock_card != null or busy: return
	lock_card = LockCard.new(id, ParcelItems.name_of(id), ParcelItems.icon_of(id), int(farm.get("bag", {}).get(id, 0)), ParcelFarm.locked(farm, id),
		ParcelFarm.lock_max(ParcelFarm.rules()), send_quiet)
	lock_card.saved.connect(_lock_saved)
	var card := lock_card
	lock_card.closed.connect(func(): if lock_card == card: lock_card = null)
	counter.add_child(lock_card)   # over the panel (the panel is the screen's size)
	_place_toast()

## SEN-C-818 (V-2829 ①): the counter card's Unlock unlocks at once (0 saved); the keys go back to Sell · Sell All.
func unlock(id: String) -> Dictionary:
	if busy: return {}
	var result := await send_quiet({"type": "set_lock", "item": id, "count": 0})
	if result.get("ok", false): _lock_saved(id, 0)
	elif is_inside_tree(): toast.show_toast(LockCard.COPY.failed, ToastLayer.Severity.REFUSED)
	return result

func _lock_saved(id: String, count: int) -> void:
	var text: String = LockCard.COPY.locked_toast % [ParcelItems.name_of(id), count] if count > 0 else LockCard.COPY.unlocked_toast % ParcelItems.name_of(id)
	toast.show_toast(text, ToastLayer.Severity.SUCCESS, "", 0.0, ParcelItems.icon_of(id))

## One command whose caller says how it went (the lock card's `Couldn't save`): the reply's farm adopted either way, no toast.
func send_quiet(command: Dictionary) -> Dictionary:
	busy = true
	var result: Dictionary = await store.send(farm_version, [command])
	busy = false
	if is_inside_tree(): _adopt(result)
	return result

func sell(item: String, count: int) -> Dictionary:
	if busy or count <= 0: return {}
	var before := int(farm.get("coins", 0))
	var result := await _send({"type": "sell", "item": item, "count": count})
	if result.get("ok", false) and counter != null and is_instance_valid(counter):
		# MS-15: the clerk's line cross-fades; `+N` and the coins fly from the key, the Coins row bumps and rolls.
		_swap_line(counter.keeper_bar, LINES.thanks % (int(farm.coins) - before))
		counter.celebrate_sale(before, int(farm.coins))
	return result

## The keeper bar's line, cross-faded (120) as MS-15 asks; at once when reduced.
func _swap_line(bar: UiKeeperBar, text: String) -> void:
	var l: Label = bar._line
	if UiMotion.reduced or l == null or not l.is_inside_tree():
		bar.line = text
		return
	var old := l.text
	bar.line = text   # the bar's state is the new line at once; its label shows the old one until it has faded
	l.text = old
	var half := UiKit.secs(UiTokens.MOTION_DURATION_FAST_MS * 0.5)
	var tw := UiMotion.tween(l, UiTokens.MOTION_EASING_STANDARD)
	tw.tween_property(l, ^"modulate:a", 0.0, half)
	tw.tween_callback(func(): l.text = text)
	tw.tween_property(l, ^"modulate:a", 1.0, half)

## C-149: buys `count` of `item` at the rules' price (the server's own; none is sent). The row's `Bag ×N` and the
## coins follow the answer; a toast says what came in.
func buy(item: String, count: int) -> Dictionary:
	if busy or count <= 0: return {}
	var before := int(farm.get("coins", 0))
	var had := int(farm.get("bag", {}).get(item, 0))
	# SEN-C-778: the buy names its shelf, Jasmine's or the stall's (the server checks it is sold there).
	var result := await _send({"type": "buy", "item": item, "count": count, "shop": who if is_stall() else ParcelFarm.MARKET_SHOP})
	if result.get("ok", false):
		if counter != null and is_instance_valid(counter):
			counter.roll_coins(before)
			counter.roll_bag(item, had)   # C-211 MS-15: the row's `Bag ×N` rolls up
		toast.show_toast("Received %s ×%d" % [ParcelItems.name_of(item), count], ToastLayer.Severity.SUCCESS, "", 0.0, ParcelItems.icon_of(item))
	return result

## SEN-C-776: the blueprints this farm does not keep yet (not from the start, not claimed), in the rules' order.
func claimable_blueprints() -> Array:
	var rules := ParcelFarm.rules()
	var out := []
	for id: String in rules.get("economy", {}).get("blueprints", {}):
		if not ParcelFarm.blueprint_owned(rules, farm, id): out.append(id)
	return out

## SEN-C-777: the blueprints Scott's greeting offers: at most TAKE_KEYS of claimable_blueprints, those that can be taken now
## first (the rules' order), then those waiting for a level (the nearest level first). Taking one brings the next.
func offered_blueprints() -> Array:
	var all := claimable_blueprints()
	var now := all.filter(func(id: String): return claim_gap(id).is_empty())
	var later := all.filter(func(id: String): return not claim_gap(id).is_empty())
	var rules := ParcelFarm.rules()
	later.sort_custom(func(a: String, b: String):
		var la := ParcelFarm.blueprint_level(rules, a)
		var lb := ParcelFarm.blueprint_level(rules, b)
		return la < lb or (la == lb and all.find(a) < all.find(b)))
	return (now + later).slice(0, TAKE_KEYS)

## Why a blueprint cannot be taken now, the grey key's text: below its level the blueprint and the level it needs
## (`Barn Blueprint · Farm Lv3`, copy finalised per C-776#65 / C-45); "" when it can be taken.
func claim_gap(id: String) -> String:
	var level := ParcelFarm.blueprint_level(ParcelFarm.rules(), id)
	return LINES.take_level % [blueprint_name(id), level] if ParcelFarm.farm_level(farm) < level else ""

## A blueprint's key: `Take Barn Blueprint`.
static func claim_label(id: String) -> String:
	return LINES.take_key % blueprint_name(id)

## The blueprint's name as the bag names it (`Barn Blueprint`).
static func blueprint_name(id: String) -> String:
	return ParcelItems.name_of(str(ParcelFarm.rules().get("buildings", {}).get(id, {}).get("blueprint", id)))

## C-197: Jasmine's seed aid, asked once as her greeting opens when the save qualifies. Given: her line says so and a toast
## names what came in. Refused (another device took it, or the save changed): nothing is said; the greeting stays.
func claim_seed_aid() -> Dictionary:
	if busy: return {}
	var aid: Dictionary = ParcelFarm.rules().get("seed_aid", {})
	if aid.is_empty(): return {}
	busy = true
	var result: Dictionary = await store.send(farm_version, [{"type": "claim_seed_aid"}])
	busy = false
	if not is_inside_tree(): return result
	_adopt(result)
	if not result.get("ok", false): return result
	aid_given = {"item": aid.item, "amount": int(aid.amount)}
	toast.show_toast("Received %s ×%d" % [ParcelItems.name_of(str(aid.item)), int(aid.amount)], ToastLayer.Severity.SUCCESS, "", 0.0, ParcelItems.icon_of(str(aid.item)))
	if card != null and is_instance_valid(card): _greet()
	return result

## Takes Scott's free blueprint for `id` (SEN-C-776: kept for good, on the bag's Blueprints page).
func claim_blueprint(id := BLUEPRINT) -> Dictionary:
	if busy: return {}
	var item := str(ParcelFarm.rules().get("buildings", {}).get(id, {}).get("blueprint", id))
	var result := await _send({"type": "claim_blueprint", "blueprint": id})
	if result.get("ok", false):
		toast.show_toast("Received %s ×1" % ParcelItems.name_of(item), ToastLayer.Severity.SUCCESS, "", 0.0, ParcelItems.icon_of(item))
	_greet()
	return result

## SEN-C-776: Scott's land sheet over the greeting, as his upgrade sheet opens (a drawer).
func open_land() -> void:
	if farm.is_empty(): return
	land_sheet = LandSheet.new(farm)
	land_sheet.close_requested.connect(func(): stack.close_drawer())
	land_sheet.expand_requested.connect(expand_land)
	var sheet := land_sheet
	sheet.button.unavailable_pressed.connect(func(reason: String):
		if reason != sheet.button.text: toast.show_toast(reason, ToastLayer.Severity.INFO))
	_hand_over(land_sheet)
	_switching = true
	stack.open_drawer(land_sheet, {"animate_out": true})
	_switching = false
	_place_toast()

## SEN-C-776: `expand_land` (the server prices it); bought, `Land +30` and the sheet follows the save.
func expand_land() -> Dictionary:
	if busy: return {}
	var cells := int(ParcelFarm.next_land(ParcelFarm.rules(), farm).get("cells", 0))
	var result := await _send({"type": "expand_land"})
	if result.get("ok", false): toast.show_toast(LINES.land_added % cells, ToastLayer.Severity.SUCCESS)
	return result

func _send(command: Dictionary) -> Dictionary:
	busy = true
	var result: Dictionary = await store.send(farm_version, [command])
	busy = false
	if not is_inside_tree(): return result
	_adopt(result)
	if result.get("ok", false): return result
	if result.get("code") == "VERSION_CONFLICT": toast.show_toast("Your farm was updated. Try again.", ToastLayer.Severity.INFO)
	elif result.get("code") == "DAILY_LIMIT": pass   # SEN-C-778: the row redrawn from the answer says `Sold out today`
	else: toast.show_toast("That didn't work.", ToastLayer.Severity.REFUSED)
	return result

## Whether this parcel's player has met the keeper on this device.
func met(role: String) -> bool:
	return bool(_met().get(parcel_id, {}).get(role, false))

func mark_met(role: String) -> void:
	var all := _met()
	var mine: Dictionary = all.get(parcel_id, {})
	mine[role] = true
	all[parcel_id] = mine
	DirAccess.make_dir_recursive_absolute(_met_path.get_base_dir())
	var file := FileAccess.open(_met_path, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(all))
	file.close()

func _met() -> Dictionary:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(_met_path)) if FileAccess.file_exists(_met_path) else null
	return raw if raw is Dictionary else {}

## The counter closing goes back to the greeting; the greeting closing leaves. The board has no greeting: closing it leaves.
func _on_layer_closed(layer: int, _content: Control) -> void:
	if layer == ModalStack.Layer.DRAWER:
		counter = null
		lock_card = null   # SEN-C-818: it went with the counter
		upgrade_sheet = null
		kitchen_sheet = null
		animals_sheet = null
		land_sheet = null
		board = null
		if who == BOARD or is_stall(): close()
		elif is_inside_tree(): _greet_again.call_deferred()
	elif layer == ModalStack.Layer.CARD:
		card = null
		if not _switching and not stack.has_drawer(): close()

func _greet_again() -> void:
	if not stack.has_card() and is_inside_tree(): _greet()

func close() -> void:
	if is_queued_for_deletion(): return
	queue_free()
	closed.emit()

## Back: a board sheet goes back a page (BOARD-3 to its request, the others to the list), else the top layer closes;
## false when nothing was open.
func step_back() -> bool:
	if lock_card != null and is_instance_valid(lock_card) and lock_card.back(): return true   # SEN-C-818
	if level_card != null:
		close_level_card(upgrade_sheet)
		return true
	if board != null and is_instance_valid(board) and board.page != "list":
		if board.page == "drop": board.open_request(int(board.focus.get("id", 0)))
		else: board.back_to_list()
		return true
	return stack.back()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed(&"ui_cancel"):
		if not step_back(): close()
		get_viewport().set_input_as_handled()

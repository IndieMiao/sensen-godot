extends "res://scenes/dynamic_farm/shop_panel.gd"
## Jasmine's counter on the dynamic farm map (C-59): the main farm's counter drawer (P0CounterDrawer, an outpost's
## Sell here half) rebuilt from the same kit pieces for the parcel's own save. The main counter is not touched: it
## reads the P0 view, this one the parcel farm (C-58). Top to bottom: UiKeeperBar (market tint) · `Coins` ·
## divider · `Bag` · the selected stack's card (UiInfoSheet: `12 each`, Sell / Sell All · N coins, as P0's
## counter_sell) · the five-column grid with only what Jasmine buys (LOCK-15: an outpost shows what it buys).
## Prices are the rules' (assets/farm/data/dynamic_farm.json, C-58); the server ignores any price in a request.
## C-149: a shelf over the divider, as the P0 counter's Buy page (FARM-6 / NPC-2): one UiShopRow per `buy_prices` item
## (`Bag ×3`, `9 coins`, stepper + Buy, or the grey `Need 4 more coins`; copy as PM finalised it on C-149#10).
## Buttons only report (`sell_requested`, `buy_requested`); the town sends the command.
## C-186 (C-185 §3.3 D–E, MS-15 / MS-02): a sale floats `+N` over its key and up to three coins fly to the Coins row, which
## bumps and rolls as the first lands; a purchase rolls the coins down (they flash, nothing pops); a tap on a grey
## `Need N more coins` shakes the key and flashes the Coins number `action/danger` (no toast: the key already says it).
## C-211 (MS-15's rest): a stack sold out folds its card away (height to 0 in 200, exit) while its grid icon fades (120);
## a purchase rolls the shelf row's `Bag ×N` up to the new count. Reduced (C-678): the card and the icon fade out (120)
## where they are, then the card closes; the count changes at once.
## C-231 (0.4.7): one row per seed the rules sell (carrot, wheat, potato, cabbage, corn, pumpkin); the shelf shows at most
## SHELF_ROWS of them and scrolls the rest (LOCK-15: no more than four rows; P0's counter shelf scrolls the same way).
## Below a crop's level (`crops.<crop>.min_level`) its Buy is grey `Farm Lv2 needed` (Scott's key's copy, C-192); a tap
## shakes it without flashing the coins. C-309 (0.4.8): the pineapple, sweet potato, strawberry and melon rows follow the same
## way (`Farm Lv5 needed` .. `Farm Lv7 needed`).
## C-232 (0.4.7): once the player has been to the Aquatic Park pier (the save's `fishing.gifted_at`), the shelf also has the
## tackle (`economy.buy_prices` rods and baits, limits in `fishing.goods`): a rod is a one-off row (no stepper) until owned,
## then its row goes; baits step up to what the coins and the day's limit cover. Below the item's farm level the key is the
## grey `Farm Lv4 needed`, a used-up day `Sold out today` (C-261: a tap on either only shakes it, as a crop's level key; the
## coins flash only on `Need N more coins`); the effect line `Longer bite window` for a rod (C-232#28),
## P0's `Faster bites` / `More Rare fish` for a bait. More than SHELF_ROWS rows scroll in a shelf 3½ rows high (C-238).
## C-238 (0.4.7 run-through, C-231's V-778 / V-805): 2½ rows hid four of the six seeds and did not read as a list that
## scrolls, so the shelf now stands three rows open and shows 3½ past that (LOCK-15: no more than four rows; the half row
## says it scrolls).
## SEN-C-684 (design SEN-C-682 D-1848, owner SEN-Q-1079; LOCK-15 / LOCK-16 reconsidered, dynamic farm only): no longer a
## bottom drawer but the 336-wide modal panel (shop_panel.gd) — `hero_market`, the name tag `Jasmine's Market` (the keeper
## bar's title before) and ✕ (its Close), over the counter's scrim (0.18). Top to bottom: the keeper bar (portrait,
## `Market · Jasmine`, the bubble, the market tint) · `Coins` (it stays: the room's coins pill is under the scrim) · the
## shelf · divider · `Bag` · the grid, scrolling in the panel (a row and a half at least, on a short screen) · the picked
## stack's card at the foot, the fixed decision area. On a screen under 700 high the shelf shows 2½ rows past three. The
## top stays where the panel opened; the card coming and going moves the foot. Rows, words, keys and states unchanged.
## SEN-C-775 (batch 2; LOCK-15 reused as it stands): the twelve new seeds are rows like the others; every seed waits for its
## Farming level (`skills.farming`, grey `Farming Lv4 needed`), the tackle for its Fishing level (`Fishing Lv5 needed`), both
## before the coins as the server checks. The fruit tree saplings are one-off rows (no stepper) from their farm level on,
## priced as the server prices the next one (×1.1 a tree of that kind), `Farming Lv6 needed` until Farming is there.
## SEN-C-778 (final plan §14 R47 / R48; LOCK-15's attributes unchanged, LOCK-17 / LOCK-19 reconsidered on SEN-Q-1231): the
## shelf is one shop's (`shop`, the rules' `economy.shops`): Jasmine's (MARKET_SHOP) keeps the seeds from planting level 2
## on, the three starter seeds go to the home stall and the tackle to the pier's tackle stall. A stall is this panel with no
## keeper (stall()): no keeper bar, greeting or Bag half, as LOCK-17's Home Stall (it sells, it does not buy): the name tag,
## `Coins` and the shelf. A stall's day limit (Timber, Stone) reads as the bait's: the stepper stops at what is left and a
## used-up day is the grey `Sold out today`.
## SEN-C-831 (final plan R18: flour, yarn and the like are kept as inputs, Sell All skips them): a processed good another recipe takes
## (ParcelProcessing.is_material: wheat and corn flour, beet sugar, cotton cloth, yarn) has only Sell on its card, one at a time.
## SEN-C-818 (design SEN-C-799 v4 §2, owner SEN-Q-1290 A; LOCK-15 reconsidered, dynamic farm only): what is locked is not for
## sale. A locked stack keeps its cell with the lock pill at its top left; its card says `5 locked` under the price (the lock
## itself, `24 locked` with 12 held) and Sell / Sell All take only the unlocked part (`Sell All · 140 coins` for 7 of 12).
## Nothing unlocked: the keys are `Unlock` (unlocks at once, as the lock card's) and the grey `All locked` (a tap only shakes
## it, MS-02; the coins do not flash). Holding a cell 450 ms (GestureArbiter CELL `lift`, not the release's long_press)
## asks for the lock card (`lock_requested`); the town opens it over the panel and sends.

signal sell_requested(item_id: String, count: int)
signal buy_requested(item_id: String, count: int)
## SEN-C-818: a long press on a cell (`lock_requested`) and the card's Unlock (`unlock_requested`); the town sends.
signal lock_requested(item_id: String)
signal unlock_requested(item_id: String)

const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const LockCard = preload("res://scenes/dynamic_farm/lock_card.gd")
const ROW_H := 58.0
## C-232: up to this many shelf rows stand open; more scroll in a shelf ROWS_SHOWN rows high (the half row says it scrolls).
const SHELF_ROWS := 3
const ROWS_SHOWN := 3.5
## SEN-C-684 (SEN-C-682 §1): on a screen less than SHORT_SCREEN high, ROWS_SHORT rows past SHELF_ROWS (C-232's height).
const ROWS_SHORT := 2.5
const SHORT_SCREEN := 700.0
const _MAX_STEP := 99
const _COLUMNS := 5

var farm := {}
var prices := {}
## SEN-C-778: whose shelf this is (ParcelFarm.MARKET_SHOP: Jasmine's; else an `economy.shops` stall's).
var shop := ParcelFarm.MARKET_SHOP
## SEN-C-778: false for a stall: it only sells, so it has no Bag half.
var buys := true
## Item id → coins each on Jasmine's shelf (C-149 `economy.buy_prices`).
var buy_prices := {}
var shelf: VBoxContainer
## C-232: the shelf's scroll (rows past SHELF_ROWS); its height follows the rows shown.
var shelf_scroll: TouchScrollContainer
## C-232: the server's clock (the day's bait limit); the town sets its server_now.
var now_ms: Callable = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
var keeper_bar: UiKeeperBar
var sheet: UiInfoSheet
var grid: UiInventoryGrid
var coins: UiFactRow
var _empty: Label
var _rows := {}   # item id -> UiShopRow
var _qty := {}    # item id -> stepper count
## Where the last Sell / Sell All key was (global), for the coins that fly from it (C-186 MS-15).
var sell_point := Vector2.INF
## A sale's coins are on their way: refresh() leaves the number for the roll.
var _rolling := false
## The sold-out card folding away (its clip, which holds the sheet until it is done), else null.
var _fold: Control

## npc: {name, role, title, look}; prices: item id → coins each (sold here); buy_prices_: item id → coins each (bought).
## SEN-C-684: the npc's title is the panel's name tag.
func _init(farm_: Dictionary, prices_: Dictionary, npc: Dictionary, portrait: Texture2D, buy_prices_ := {}, shop_ := ParcelFarm.MARKET_SHOP) -> void:
	super(str(npc.get("title", "")), UiArt.hero("market"))
	name = "Counter"
	shop = shop_
	buys = not npc.is_empty()
	scrim.color = UiKit.alpha(UiTokens.COLOR_SCRIM, UiTokens.OPACITY_SCRIM_COUNTER)
	prices = prices_
	buy_prices = buy_prices_
	keeper_bar = UiKeeperBar.new(UiKeeperBar.Role.MARKET)
	keeper_bar.in_panel = true
	keeper_bar.portrait = portrait
	keeper_bar.title = str(npc.get("title", ""))
	keeper_bar.keeper = "%s · %s" % [str(npc.get("role", "")), str(npc.get("name", ""))]
	keeper_bar.visible = buys   # SEN-C-778: a stall has no keeper (LOCK-17)
	body.add_child(keeper_bar)
	coins = UiFactRow.new("Coins", "0")
	coins.icon = UiArt.COIN
	body.add_child(coins)
	shelf_scroll = TouchScrollContainer.new()
	shelf_scroll.name = "Shelf"
	shelf_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shelf_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	body.add_child(shelf_scroll)
	shelf = VBoxContainer.new()
	shelf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shelf.add_theme_constant_override(&"separation", 0)
	shelf_scroll.add_child(shelf)
	# SEN-C-775: the saplings after the plain price list (their price grows with the trees; ParcelFarm.sapling_price).
	# SEN-C-778: Jasmine's shelf only (until the farmers market); a stall sells its own goods.
	var shelf_ids_ := buy_prices.keys()
	for type: String in ParcelFarm.rules().get("buildings", {}) if shop == ParcelFarm.MARKET_SHOP else {}:
		var b: Dictionary = ParcelFarm.rules().buildings[type]
		if b.has("sapling") and not shelf_ids_.has(b.blueprint): shelf_ids_.append(b.blueprint)
	for id in shelf_ids_:
		var row := UiShopRow.new()
		row.name = "Buy_%s" % id
		row.custom_minimum_size.x = 0.0   # the panel's 312, not the drawer's 336
		row.bought.connect(func(item: String, qty: int): buy_requested.emit(item, qty))
		row.quantity_changed.connect(func(item: String, qty: int):
			_qty[item] = qty
			_show_row(item))
		shelf.add_child(row)
		_rows[id] = row
	var line := ColorRect.new()
	line.color = UiTokens.COLOR_BORDER
	line.custom_minimum_size.y = 1.0
	line.visible = buys
	body.add_child(line)
	var bag_label := UiKit.label("Bag", UiTokens.STYLE_C14_XB)
	bag_label.name = "BagLabel"
	bag_label.visible = buys
	body.add_child(bag_label)
	_empty = UiKit.label("Nothing to sell", UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	body.add_child(_empty)
	grid = UiInventoryGrid.new()
	grid.name = "Grid"
	# SEN-C-684: the grid as tall as its rows; the panel scrolls it (UiModalPanel.scrolling), giving way on a short screen.
	grid.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.sell_mode = true
	grid.can_sell = func(_it: Dictionary) -> bool: return true
	grid.on_select = func(it: Dictionary): select(str(it.id))
	grid.selection_cleared.connect(func(): if _fold == null: sheet.close())
	grid.cell_gesture.connect(func(it: Dictionary, o: Dictionary):
		if o.get("kind") == &"lift" and ParcelFarm.lockable(ParcelFarm.rules(), str(it.id)):
			if OS.has_feature("mobile"): Input.vibrate_handheld(UiBagSlot.HOLD_BUZZ_MS)
			lock_requested.emit(str(it.id)))
	grid.visible = buys
	scrolling(grid)
	scroll_box().visible = buys   # SEN-C-778: a stall's panel ends at its shelf
	sheet = UiInfoSheet.new()
	sheet.rules = func(id: String, _c: StringName, _o: Dictionary) -> Dictionary: return spec(id)
	sheet.action_requested.connect(func(a: StringName, id: String, p: Dictionary):
		if a == &"unlock":
			unlock_requested.emit(id)
			return
		sell_point = _key_point(a)
		sell_requested.emit(id, int(p.get("count", 1))))
	# SEN-C-818: the grey `All locked` only shakes (MS-02), the coins stay as they are.
	sheet.unavailable_requested.connect(func(_a: StringName, _id: String, reason: String):
		var key := _key_named(reason)
		if key != null: refuse(key, false))
	sheet.visible = false
	body.add_child(sheet)
	resized.connect(_fit_shelf)
	refresh(farm_)

## SEN-C-778: an unmanned stall (LOCK-17: no keeper bar, no greeting): `title` its name tag (`Home Stall`), the shelf
## `shop`'s goods (ParcelFarm.shop_prices), nothing bought from the bag.
static func stall(farm_: Dictionary, title_: String, shop_: String) -> UiModalPanel:
	var panel = load("res://scenes/dynamic_farm/parcel_counter.gd").new(farm_, {}, {}, null, ParcelFarm.shop_prices(ParcelFarm.rules(), shop_), shop_)
	panel.name = "Stall"
	panel.title = title_
	return panel

func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE and shelf_scroll != null: _fit_shelf()

func action_area() -> Control: return sheet if sheet != null and sheet.is_visible_in_tree() else null

## M-06 on opening: the grid's cells.
func entering() -> Array: return grid.cells()

## What Jasmine buys from the bag, in the rules' price order.
func sellable() -> Array:
	return prices.keys().filter(func(id): return int(farm.get("bag", {}).get(id, 0)) > 0)

## New farm from the store: coins, the grid and the open card follow it; the selection stays while it can be sold.
func refresh(farm_: Dictionary) -> void:
	farm = farm_
	# The row's value is always the farm's; a count still running (coins in flight, a roll) keeps its number drawn.
	var drawn := coins_label().text
	coins.value = str(int(farm.get("coins", 0)))
	if _rolling or UiMotion.rolling(coins_label()): coins_label().text = drawn
	var items := sellable().map(func(id): return {id = id, icon = ParcelItems.icon_of(id),
		qty = int(farm.bag[id]), rarity = 0, kind = "", tab = &"", locked = ParcelFarm.locked(farm, id)})
	# The stacks leaving the grid (sold out): their icons fade where they were (MS-15).
	var leaving := []
	for id in grid.shown_items().map(func(it): return str(it.id)):
		if int(farm.get("bag", {}).get(id, 0)) <= 0 and grid.cell_for(id) != null: leaving.append(grid.cell_for(id))
	if is_inside_tree():   # a 120 fade: reduced motion keeps it (C-678)
		for cell: UiItemCell in leaving: _fade_icon(cell)
	# The open card's stack sold out: it folds away (the grid dropping its selection then leaves the card to the fold).
	if sheet.is_open() and _fold == null and int(farm.get("bag", {}).get(sheet.item_id(), 0)) <= 0: fold_sheet()
	grid.capacity = maxi(_COLUMNS, ceili(items.size() / float(_COLUMNS)) * _COLUMNS)
	grid.items = items
	_empty.visible = buys and items.is_empty()
	for id in _rows: _show_row(id)
	_fit_shelf()
	if sheet.is_open() and _fold == null:
		if int(farm.get("bag", {}).get(sheet.item_id(), 0)) > 0: sheet.refresh()
		else:
			sheet.close()
			grid.clear_selection()
	elif _fold != null: grid.clear_selection()

## MS-15: the sold-out stack's card folds away — clipped to a box that shrinks from its height to 0 (200, exit) as it
## fades, the rows under it rising with it; then it closes. Reduced (C-678, C-84 §5): it only fades (120) where it
## stands, then closes. Off screen: it closes at once.
func fold_sheet() -> void:
	if not sheet.is_visible_in_tree():
		sheet.close()
		return
	var h := sheet.size.y
	var w := sheet.size.x
	_fold = Control.new()
	_fold.name = "SheetFold"
	_fold.clip_contents = true
	_fold.mouse_filter = Control.MOUSE_FILTER_STOP   # its keys take no taps while it goes
	_fold.custom_minimum_size.y = h
	body.add_child(_fold)
	body.move_child(_fold, sheet.get_index())
	sheet.reparent(_fold, false)
	sheet.position = Vector2.ZERO
	sheet.size = Vector2(w, h)
	var shield := Control.new()
	shield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shield.mouse_filter = Control.MOUSE_FILTER_STOP
	_fold.add_child(shield)
	var tw := UiMotion.tween(_fold, UiTokens.MOTION_EASING_EXIT)
	if UiMotion.reduced:
		tw.tween_property(sheet, "modulate:a", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
	else:
		tw.tween_property(_fold, "custom_minimum_size:y", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS))
		tw.parallel().tween_property(sheet, "modulate:a", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS))
	tw.tween_callback(_end_fold)
	_fold.set_meta(&"_ui_fold", tw)

## The fold is over (or cut short by another pick): the card is back in its place, closed.
func _end_fold() -> void:
	if _fold == null: return
	var fold := _fold
	_fold = null
	UiMotion._kill(fold, &"_ui_fold")
	var at := fold.get_index()
	sheet.reparent(body, false)
	body.move_child(sheet, at)
	sheet.modulate.a = 1.0
	sheet.close()
	fold.queue_free()

## A stack leaving the grid: its icon fades out (120) over where its cell drew it.
func _fade_icon(cell: UiItemCell) -> void:
	if cell.icon == null or cell._icon == null or not cell._icon.is_visible_in_tree(): return
	var ghost := TextureRect.new()
	ghost.name = "SoldGhost"
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.texture = cell.icon
	ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ghost.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var at := cell._icon.get_global_rect()
	ghost.top_level = true   # drawn where the cell is, whatever holds it
	add_child(ghost)
	ghost.global_position = at.position
	ghost.size = at.size
	var tw := UiMotion.tween(ghost, UiTokens.MOTION_EASING_STANDARD)
	tw.tween_property(ghost, "modulate:a", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
	tw.tween_callback(ghost.queue_free)

## C-211 (MS-15): a purchase rolls the shelf row's `Bag ×N` from `before` up to the bag's count now (400; it bumps).
func roll_bag(id: String, before: int) -> void:
	var row: UiShopRow = _rows.get(id)
	if row == null: return
	UiMotion.roll(row._effect, float(before), float(int(farm.get("bag", {}).get(id, 0))), "Bag ×%d")

## The Coins row's number (rolls, flashes) and its icon (the coins' landing).
func coins_label() -> Label: return coins._value
func coins_icon() -> Control: return coins._icon

## The sheet key `action` (&"sell" / &"sell_all") on screen, else the sheet's middle, else INF.
func _key_point(action: StringName) -> Vector2:
	var want := "Sell" if action == &"sell" else "Sell All"
	for b in sheet.find_children("*", "UiCommandButton", true, false):
		var key := b as UiCommandButton
		if key.is_visible_in_tree() and (key.label == want or (action == &"sell_all" and key.label.begins_with(want))):
			return key.get_global_rect().get_center()
	return sheet.get_global_rect().get_center() if sheet.is_visible_in_tree() else Vector2.INF

## MS-15: `+N` rises over the key, coins fly to the Coins row; as the first lands its icon bumps and the number rolls
## from `before` to `after` (400). Reduced: only the number (set at once).
func celebrate_sale(before: int, after: int) -> void:
	var gain := after - before
	var at := sell_point if sell_point != Vector2.INF else coins.get_global_rect().get_center()
	if gain > 0 and is_inside_tree():
		var f := UiGainFloat.new("+%d" % gain, UiGainFloat.Tone.COINS, UiArt.COIN)
		f.name = "SaleFloat"
		f.theme = UiKit.theme()
		add_child(f)   # over the panel (the panel is the screen's size)
		f.play(at - global_position - Vector2(0, UiTokens.SPACE_S5))
	_rolling = true
	coins.value = str(after)
	coins_label().text = str(before)   # the row's value is the new sum; its number counts up to it as the coins land
	UiDrawer.coins_fly(self, gain, at, coins_icon(), func():
		_rolling = false
		UiMotion.roll(coins_label(), float(before), float(int(farm.get("coins", after))), "%d", coins_icon()))

## A purchase: the coins roll down to what is left (MS-03: they flash, nothing pops).
func roll_coins(before: int) -> void:
	_rolling = false
	UiMotion.roll(coins_label(), float(before), float(int(farm.get("coins", 0))))

func select(id: String) -> void:
	_end_fold()
	sheet.open(id, &"counter_sell")

## The selected stack's card, as P0's counter_sell: `12 each`, Sell (one) and Sell All · N coins; SEN-C-831: an input good only Sell.
## SEN-C-818: a lock adds `N locked` under the price, the keys count the unlocked part only; nothing unlocked, Unlock · `All locked`.
func spec(id: String) -> Dictionary:
	var count := int(farm.get("bag", {}).get(id, 0))
	var each := sell_each(id)
	var locked := ParcelFarm.locked(farm, id)
	var free := ParcelFarm.unlocked(farm, id)
	var facts := ["%d each" % each]
	if locked > 0: facts.append(LockCard.COPY.counter_locked % locked)
	var out := {id = id, title = ParcelItems.name_of(id), icon = ParcelItems.icon_of(id), quantity = count,
		info = false, facts = facts, buttons = []}
	if count > 0 and each > 0 and free <= 0:
		out.buttons = [{id = &"unlock", label = LockCard.COPY.unlock, kind = &"secondary", sends = true, payload = {}},
			{id = &"sell_all", label = LockCard.COPY.all_locked, kind = &"unavailable", payload = {}}]
	elif count > 0 and each > 0:
		out.buttons = [{id = &"sell", label = "Sell", kind = &"secondary", sends = true, payload = {count = 1}},
			{id = &"sell_all", label = "Sell All · %d coins" % (free * each), kind = &"primary", sends = true, payload = {count = free}}]
		if Processing.is_material(ParcelFarm.rules(), id): out.buttons.resize(1)
	return out

## The card's key reading `text` on screen (its label or its grey reason), else null.
func _key_named(text: String) -> UiCommandButton:
	for b in sheet.find_children("*", "UiCommandButton", true, false):
		var key := b as UiCommandButton
		if key.is_visible_in_tree() and (key.label == text or key.reason == text): return key
	return null

## Coins Jasmine pays for one `id`: the price list's, SEN-C-830 with the rise of a price-raising tool in the bag (the gold bell
## collar's Milk +15%, the server's sellPrice); 0 when she does not buy it.
func sell_each(id: String) -> int:
	var each := int(prices.get(id, 0))
	var percent := Kitchen.sell_bonus_percent(ParcelFarm.rules(), id, farm.get("bag", {}))
	return roundi(float(each) * (100 + percent) / 100.0) if each > 0 and percent > 0 else each

## The shelf's row for an item, null when Jasmine does not sell it.
func row_of(id: String) -> UiShopRow:
	return _rows.get(id, null)

## How many of `id` the coins cover (the stepper's top), at least 1 so the row still draws its stepper; C-232: no more than
## the day's bait limit leaves; SEN-C-778: nor a stall's day limit (Timber, Stone).
func affordable(id: String) -> int:
	var each := unit_price(id)
	var top := clampi(int(farm.get("coins", 0)) / each, 1, _MAX_STEP) if each > 0 else 1
	var left := Fishing.can_buy(ParcelFarm.rules(), farm, id, int(now_ms.call()))
	if left >= 0: top = clampi(left, 1, top)
	var day_left := ParcelFarm.shop_left(ParcelFarm.rules(), farm, id, int(now_ms.call()))
	return clampi(day_left, 1, top) if day_left >= 0 else top

## C-232: whether the shelf shows `id` now: always, unless it is tackle (fishing.goods) and the player has not been to the
## pier yet, or a rod already owned. SEN-C-778: the tackle stall stands at the pier, so there only an owned rod goes.
## SEN-C-775: a sapling from its farm level on.
## SEN-C-777 (R21): what only the workbench takes (the copper and iron ingots, not Timber or Stone) from the farm level of the first
## thing made of it (Lv8).
func on_shelf(id: String) -> bool:
	if not ParcelFarm.sapling_tree(ParcelFarm.rules(), id).is_empty(): return level_needed(id) == 0
	var from := 0
	for c: Dictionary in ParcelFarm.rules().get("processing", {}).get("crafts", {}).values():
		if c.items.has(id): from = int(c.min_level) if from == 0 else mini(from, int(c.min_level))
	for b: Dictionary in ParcelFarm.rules().get("buildings", {}).values():
		if b.get("materials", {}).has(id): from = 0   # Timber and Stone build from the start
	if from > 0: return ParcelFarm.farm_level(farm) >= from
	var g: Dictionary = ParcelFarm.rules().get("fishing", {}).get("goods", {}).get(id, {})
	if g.is_empty(): return true
	if shop == ParcelFarm.MARKET_SHOP and farm.get("fishing", {}).get("gifted_at") == null: return false
	return not g.has("max_owned") or int(farm.get("bag", {}).get(id, 0)) < int(g.max_owned)

## The shelf's rows on show, in the rules' order.
func shelf_ids() -> Array:
	return _rows.keys().filter(func(id): return (_rows[id] as Control).visible)

## The shelf as tall as its rows, shelf_rows() of them (scrolling past them).
func _fit_shelf() -> void:
	shelf_scroll.custom_minimum_size.y = shelf_rows(shelf_ids().size()) * ROW_H

## How many of `n` shelf rows show: up to SHELF_ROWS all of them, past that ROWS_SHOWN (C-238), ROWS_SHORT on a screen
## under SHORT_SCREEN high (SEN-C-684).
func shelf_rows(n: int) -> float:
	if n <= SHELF_ROWS: return float(n)
	return minf(float(n), ROWS_SHORT if short_screen() else ROWS_SHOWN)

## SEN-C-684: the screen is under SHORT_SCREEN high (a 360 × 640 phone); off the tree, not.
func short_screen() -> bool:
	return is_inside_tree() and get_viewport_rect().size.y < SHORT_SCREEN

## A shelf row, as P0's counter_buy (F-07) in the copy PM finalised on C-149#10 (C-45 / Q-61): the name, `Bag ×N` under
## it, the price for the chosen count (`9 coins`, `18 coins`), then stepper + Buy, or the grey `Need N more coins`.
## No grow-time line and no `2 × 9 coins` working.
## C-232 tackle: the effect on the third line; below its farm level `Farm Lv4 needed`, the day's baits bought `Sold out
## today`, both before the coins (the server checks them first).
func buy_spec(id: String, qty := 1) -> Dictionary:
	var each := unit_price(id)
	qty = maxi(1, qty)
	var short := each * qty - int(farm.get("coins", 0))
	var button := {id = &"buy", label = "Buy", kind = &"secondary", payload = {}} if short <= 0 \
		else {id = &"buy", label = "Need %d more coins" % short, kind = &"unavailable", payload = {}, coins_short = true}
	# C-231: below the crop's level the level comes first, as the server checks it first; C-232's tackle limits next.
	var level := level_needed(id)
	var rules := ParcelFarm.rules()
	var g: Dictionary = rules.get("fishing", {}).get("goods", {}).get(id, {})
	var skill := skill_needed(id)
	if level > 0:
		button = {id = &"buy", label = "Farm Lv%d needed" % level, kind = &"unavailable", payload = {}}
	elif g.has("min_level") and ParcelFarm.farm_level(farm) < int(g.min_level):
		button = {id = &"buy", label = "Farm Lv%d needed" % int(g.min_level), kind = &"unavailable", payload = {}}
	elif not skill.is_empty():
		button = {id = &"buy", label = "%s Lv%d needed" % [Skills.NAMES[skill.skill], int(skill.need)], kind = &"unavailable", payload = {}}
	elif (g.has("daily") and Fishing.can_buy(rules, farm, id, int(now_ms.call())) == 0) \
			or ParcelFarm.shop_left(rules, farm, id, int(now_ms.call())) == 0:
		# SEN-C-778: a stall's used-up day (Timber, Stone) as the bait's.
		button = {id = &"buy", label = "Sold out today", kind = &"unavailable", payload = {}}
	var facts := ["Bag ×%d" % int(farm.get("bag", {}).get(id, 0))]
	var effect := tackle_effect(id)
	if effect != "": facts.append(effect)
	# SEN-C-775 (R3): a seed's row says how much Farming its harvest gives now (`High XP` / `Mid XP` / `Low XP`); a seed
	# still locked by a level shows only that (C-775#43).
	var crop := ""
	for c: String in rules.get("crops", {}): if str(rules.crops[c].seed) == id: crop = c
	var tag := Skills.xp_tag(rules, farm, crop) if level == 0 and skill.is_empty() else ""
	if tag != "": facts.append(tag)
	return {id = id, title = ParcelItems.name_of(id), icon = ParcelItems.icon_of(id), info = false, facts = facts,
		price = {each = each, total = each * qty, text = "%d coins" % (each * qty), line = ""},
		buttons = [button]}

## Coins for one `id`: the price list's, a sapling's next price (SEN-C-775), 0 when neither.
func unit_price(id: String) -> int:
	var tree := ParcelFarm.sapling_tree(ParcelFarm.rules(), id)
	return ParcelFarm.sapling_price(ParcelFarm.rules(), farm, tree) if not tree.is_empty() else int(buy_prices.get(id, 0))

## SEN-C-775: the skill level `id` waits for, {skill, need} ({} when there): a seed's Farming level, a sapling's Farming
## level, a rod's or bait's Fishing level (server farm.ts buy, fishing.ts goodsRefusal).
func skill_needed(id: String) -> Dictionary:
	var rules := ParcelFarm.rules()
	var need := ParcelFarm.seed_skill(rules, id)
	var skill := "farming"
	var tree := ParcelFarm.sapling_tree(rules, id)
	if not tree.is_empty(): need = int(rules.buildings[tree].sapling.farming)
	var g: Dictionary = rules.get("fishing", {}).get("goods", {}).get(id, {})
	if g.has("fishing"):
		need = int(g.fishing)
		skill = "fishing"
	return {"skill": skill, "need": need} if Skills.level(rules, farm, skill) < need else {}

## C-232: a rod's or bait's effect, as PM finalised it on C-232#28 (C-45 ③: no numbers): the rods by their place in the
## rules, worst to best `Short` / `Longer` / `Longest bite window`; the baits P0's `Faster bites` / `More Rare fish`; "".
const ROD_EFFECTS := ["Short bite window", "Longer bite window", "Longest bite window"]
static func tackle_effect(id: String) -> String:
	var f: Dictionary = ParcelFarm.rules().get("fishing", {})
	if f.is_empty(): return ""
	for i in (f.rods as Array).size():
		if f.rods[i].id == id: return ROD_EFFECTS[mini(i, ROD_EFFECTS.size() - 1)]
	if f.baits.has(id): return "More Rare fish" if int(f.baits[id].shift[f.baits[id].shift.size() - 1]) > 0 else "Faster bites"
	return ""

func _show_row(id: String) -> void:
	var row := _rows[id] as UiShopRow
	row.visible = on_shelf(id)
	if not row.visible: return
	var top := affordable(id)
	var qty := clampi(int(_qty.get(id, 1)), 1, top)
	_qty[id] = qty
	# The row's new stepper takes its old count, capped at `top` (the wallet shrank under it): the same as qty here.
	# C-232: a rod is one-off (no stepper), as P0's counter_buy.
	var g: Dictionary = ParcelFarm.rules().get("fishing", {}).get("goods", {}).get(id, {})
	var spec := buy_spec(id, qty)
	# SEN-C-775: a sapling is one at a time too.
	row.show_spec(spec, int(g.get("max_owned", 0)) == 1 or not ParcelFarm.sapling_tree(ParcelFarm.rules(), id).is_empty(), top)
	if row.buy != null and row.buy.is_unavailable():
		# C-261: only `Need N more coins` flashes the coins; a farm level's or the day's limit's key only shakes.
		var coins_short := bool((spec.buttons as Array).front().get("coins_short", false))
		row.buy.unavailable_pressed.connect(func(_r: String): refuse(row.buy, coins_short))

## The farm level `id`'s seed waits for (C-231, its crop's `min_level`; SEN-C-775: a sapling's), or 0 when the farm is there.
func level_needed(id: String) -> int:
	var level := ParcelFarm.seed_level(ParcelFarm.rules(), id)
	var tree := ParcelFarm.sapling_tree(ParcelFarm.rules(), id)
	if not tree.is_empty(): level = int(ParcelFarm.rules().buildings[tree].sapling.min_level)
	return level if ParcelFarm.farm_level(farm) < level else 0

## MS-02: the grey key shakes and the Coins number flashes `action/danger` (120); the key's own text says why.
## C-231: a key waiting for a farm level only shakes (the coins are not what is short); C-261: the tackle's level and
## `Sold out today` keys too.
func refuse(key: Control, coins_short := true) -> void:
	UiMotion.shake(key)
	if coins_short: UiMotion.flash(coins_label(), UiTokens.COLOR_ACTION_DANGER)

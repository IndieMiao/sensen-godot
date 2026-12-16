extends VBoxContainer
## The blueprint book (C-228, 0.4.7; design SEN-C-227 D-555, README §3, figure 1; owner SEN-Q-344): the blueprints in
## the bag on one page, in the rules' `buildings` order whatever can be built, so any one is placed first. C-302 (SEN-C-294
## R2 / figure 3, owner SEN-Q-462): no longer its own modal panel but the bag's Blueprints page (ParcelFarming's bag,
## LOCK-12 C-L4: `Items · Blueprints` tabs on its band), its content unchanged: one column of 248 × 128 cards scrolling
## past MAX_SCREEN of the screen's height. A card: the building on blueprint paper with `×N` (the blueprints in the bag),
## its name, its materials as NEED-TILE S (LOCK-10) and one key: `Place` (primary, the host starts the placement) or
## the reason it cannot (`Need 6 more Stone`, `Farm Lv3 needed`) in the neutral look, which only shakes when tapped
## (C-185 M-02's exception) and flashes the short tile. `No blueprints` alone when the bag has none. The bag's ✕, scrim
## and Android Back close it. C-229: while a building stands, a full-width secondary `Arrange` key (44 high) under the
## cards (under `No blueprints` too) asks the host for the arrange mode (SEN-C-800: the edit mode, moving and demolishing).
## C-704 (SEN-C-701 design v2 §2 / §4, owner SEN-Q-1125; LOCK-10 and LOCK-12 as it scopes them, dynamic farm only; this
## replaces C-228 / C-302's "the gap stays on the grey key"): a card's materials sit in UiNeedGrid's columns (the card's
## 124-wide column takes two), a name too wide for its column on its own line; `Place` stays at the column's foot. Short
## of materials the key is a grey `Place` with no gap written (the amber tile shows it); `Farm Lv3 needed` and, in the
## cottage, `Place outdoors` stay on the key (gates before gaps). The card stays 248 wide; its height follows what it holds.
## SEN-C-776 (LOCK-12 reconsidered, owner SEN-Q-1231; final plan §9 R23–R28): the page lists the blueprints kept for good
## (from the start or claimed at Scott's), not bag items. A card's tiles are this parcel's price for one more (its coins
## as a Coins tile, then its materials; × 1.25 for each already standing here) and its paper's badge says how many stand
## on this parcel (`2 built`, none at 0). The parcel's land used up greys the key `Land full` (a gate before a gap).
## SEN-C-795 (R17 per building, owner SEN-Q-1231 / SEN-Q-1254 A; SEN-C-771 v2 §8 entry 甲; LOCK-12 reconsidered for it, LOCK-10
## reused): after the blueprints, one upgrade card per level a livestock building on this parcel can go up to (`Coop Lv2`, `Coop
## Lv3` each its own card), shown from the farm level that level opens at: the paper with the building and how many here are at the
## level under it (`2 at Lv1`), the level's effect (`Holds 10 · Egg +15%`), its price as NEED-TILE S and `Upgrade`, grey when
## something is short (the amber tile shows it). Upgrade asks the host (`upgrade_requested`) to let the player pick which one. Copy
## for PM (C-45).

signal place_requested(type: String)
signal arrange_requested
## SEN-C-795: an upgrade card's Upgrade: pick a `type` building at `level` − 1 to take to `level`.
signal upgrade_requested(type: String, level: int)

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
## A card's grey key when the type is at its limit (as Scott's key words it).
const LEVEL_NEEDED := "Farm Lv%d needed"
## SEN-C-775 (C-775#48): a fruit tree's sapling below its Farming level (the server's SKILL_LOW), PM's words (C-775#43).
const FARMING_NEEDED := "Farming Lv%d needed"
## SEN-C-776: the paper's badge (how many stand on this parcel) and the grey key when the land is used up; copy for PM (C-45).
const BUILT := "%d built"
const LAND_FULL := "Land full"
## SEN-C-795: an upgrade card's name, its effect line, the paper's badge and its key; copy for PM (C-45).
const UPGRADE_NAME := "%s Lv%d"
const UPGRADE_EFFECT := "Holds %d · %s +%d%%"
const UPGRADE_AT := "%d at Lv%d"
const UPGRADE := "Upgrade"

## C-353: a card's grey key in the cottage (ParcelCottage's bag) for a blueprint that could be placed on the farm: no
## placement starts indoors.
const OUTDOORS := "Place outdoors"
## The key's verb: ready it places; short of materials it is the same word, grey (C-704).
const PLACE := "Place"

const CARD := Vector2(248, 128)
const CARD_GAP := 10
const CARD_RADIUS := 16.0
const CARD_PAD := 8.0
## The blueprint paper (README §3): #4F7FB3 with thin white lines every GRID px.
const PAPER := Vector2(92, 112)
const PAPER_COLOR := Color("4F7FB3")
const PAPER_LINE := Color(1, 1, 1, 0.28)
const PAPER_GRID := 12.0
const PAPER_RADIUS := 10.0
const KEY_H := 32.0
## The panel is never taller than this share of the screen; the cards scroll inside it.
const MAX_SCREEN := 0.8
const EMPTY := "No blueprints"
const ARRANGE := "Arrange"
const ARRANGE_H := 44.0

## The bag is closing (into a placement or the arrange mode): the keys no longer answer.
var closing := false
## The entries shown (the host's book_entries()): [{type, name, count, materials: [{item, name, icon, have, need}],
## reason}], reason "" when it can be placed.
var entries: Array = []
## SEN-C-795: the upgrade cards shown (upgrade_entries_for), their cards and keys by id (`coop@2`).
var upgrades: Array = []
var upgrade_cards: Array[Control] = []
var upgrade_keys := {}
var scroll: TouchScrollContainer
var cards: Array[Control] = []
## Each card's key, by type.
var keys := {}
## The Arrange key (C-229), or null when no building stands.
var arrange_key: UiCommandButton
var _list: VBoxContainer
var _thumbs: Callable

## The book's cards for the save `farm` (C-228, SEN-C-227 README §3): every type of `rules.buildings`, in that order,
## whose blueprint the farm keeps (SEN-C-776: from the start or claimed; SEN-C-775: a fruit tree whose sapling the bag
## holds) and that has art here, as {type, name, count
## (standing on this parcel), materials: [{item, name, icon, have, need}], reason}. `materials` is this parcel's price for
## one more: a COINS tile first when it costs coins, then its materials (ParcelFarm.building_price). `reason` is "" when
## it can be placed, the level that allows one more (`Farm Lv3 needed`) when the type is at its limit, a sapling's Farming level
## (`Farming Lv6 needed`, SEN-C-775) below it, LAND_FULL when the
## parcel's land (core cells `core`, < 1 the rules' default) has no room for its footprint, else PLACE when something is
## short (C-704: the grey verb, the gap is on the tiles; gap() still words it). A type at a limit no level raises (the
## cottage once built; SEN-C-872: any cottage on a bought parcel, ParcelFarm.building_cap) is left out: nothing could
## place it. `name_of` and `icon_of` (item id -> String / Texture2D) name and draw the materials. C-353: the farm's book and the cottage's Blueprints page both read it.
static func entries_for(rules: Dictionary, farm: Dictionary, name_of: Callable, icon_of: Callable, core := -1) -> Array:
	if farm.is_empty(): return []
	var bag: Dictionary = farm.get("bag", {})
	var types: Dictionary = rules.get("buildings", {})
	var level := ParcelFarm.farm_level(farm)
	var out := []
	for type: String in types:
		var tree: bool = (types[type] as Dictionary).has("sapling")
		if (tree and int(bag.get(types[type].blueprint, 0)) <= 0) or (not tree and not ParcelFarm.blueprint_owned(rules, farm, type)) \
				or Building.kind(type).is_empty(): continue
		var standing := ParcelFarm.standing(farm, type)
		var reason := ""
		if standing >= ParcelFarm.building_cap(rules, farm, type, level):
			var from := level_allowing(rules, farm, type, standing + 1)
			if from <= 0: continue
			reason = LEVEL_NEEDED % from
		var sapling: Dictionary = types[type].get("sapling", {})
		if reason == "" and not sapling.is_empty() and ParcelFarm.Skills.level(rules, farm, "farming") < int(sapling.farming):
			reason = FARMING_NEEDED % int(sapling.farming)
		var price := ParcelFarm.building_price(rules, type, standing)
		var materials := []
		if int(price.coins) > 0:
			materials.append({"item": ParcelFarm.COINS, "name": "Coins", "icon": UiArt.COIN, "have": int(farm.get("coins", 0)),
				"need": int(price.coins)})
		for item: String in price.materials:
			materials.append({"item": item, "name": name_of.call(item), "icon": icon_of.call(item),
				"have": int(bag.get(item, 0)), "need": int(price.materials[item])})
		if reason == "":
			var rule: Dictionary = types[type]
			var cells := ParcelFarm.own_cells(Vector2i(int(rule.width), int(rule.depth)), rule.get("cutouts", [])).size()
			if not ParcelFarm.land_refusal(rules, farm, cells, core).is_empty(): reason = LAND_FULL
		if reason == "" and gap(rules, farm, type, name_of) != "": reason = PLACE
		out.append({"type": type, "name": Building.kind(type).name, "count": standing, "materials": materials, "reason": reason})
	return out

## C-181: the first thing this parcel's price for one more `type` still lacks in `farm` (SEN-C-776: its materials in the
## rules' order, then its coins), as P0's `Need N more Timber`; "" when the farm has it all (the key places, and the
## server takes it).
static func gap(rules: Dictionary, farm: Dictionary, type: String, name_of: Callable) -> String:
	if type.is_empty() or not rules.get("buildings", {}).has(type): return ""
	var bag: Dictionary = farm.get("bag", {})
	var price := ParcelFarm.building_price(rules, type, ParcelFarm.standing(farm, type))
	for item: String in price.materials:
		var short := int(price.materials[item]) - int(bag.get(item, 0))
		if short > 0: return "Need %d more %s" % [short, name_of.call(item)]
	var coins := int(price.coins) - int(farm.get("coins", 0))
	if coins > 0: return "Need %d more coins" % coins
	return ""

## SEN-C-795: the upgrade cards for the save `farm`: for each livestock type with `levels`, in the rules' order, each level from
## Lv2 that the farm has reached (its `farm_level`) and that a building of the type standing here can go up to now (one stands at
## the level under it), as {type, level, id ("coop@2"), name (`Coop Lv2`), effect (`Holds 10 · Egg +15%`), count (how many stand
## at the level under it), materials: [{item, name, icon, have, need}] (coins first), reason ("" or UPGRADE when something is
## short: the grey verb, the gap on the tiles)}. `name_of` / `icon_of` name and draw the items.
static func upgrade_entries_for(rules: Dictionary, farm: Dictionary, name_of: Callable, icon_of: Callable) -> Array:
	if farm.is_empty(): return []
	var bag: Dictionary = farm.get("bag", {})
	var level := ParcelFarm.farm_level(farm)
	var out := []
	for type: String in rules.get("buildings", {}):
		var rule: Dictionary = rules.buildings[type].get("livestock", {})
		var levels: Array = rule.get("levels", [])
		if levels.is_empty() or Building.kind(type).is_empty(): continue
		var at := {}
		for b: Dictionary in ParcelFarm.buildings_of(farm):
			if str(b.get("type", "")) != type: continue
			var n := ParcelFarm.house_level(rule, b)
			at[n] = int(at.get(n, 0)) + 1
		for i in levels.size():
			var to := i + 2
			var step: Dictionary = levels[i]
			if level < int(step.farm_level) or int(at.get(to - 1, 0)) < 1: continue
			var materials := []
			if int(step.coins) > 0:
				materials.append({"item": ParcelFarm.COINS, "name": "Coins", "icon": UiArt.COIN, "have": int(farm.get("coins", 0)), "need": int(step.coins)})
			for item: String in step.materials:
				materials.append({"item": item, "name": name_of.call(item), "icon": icon_of.call(item), "have": int(bag.get(item, 0)),
					"need": int(step.materials[item])})
			var short := materials.any(func(m: Dictionary): return int(m.have) < int(m.need))
			var house := str(Building.kind(type).name)
			out.append({"type": type, "level": to, "id": "%s@%d" % [type, to], "name": UPGRADE_NAME % [house, to],
				"effect": UPGRADE_EFFECT % [int(step.capacity), name_of.call(str(rule.product)), int(step.bonus_percent)],
				"count": int(at.get(to - 1, 0)), "materials": materials, "reason": UPGRADE if short else ""})
	return out

## The lowest farm level whose limit for `type` on `farm` (ParcelFarm.building_cap) is at least `want`, or 0 when none is.
static func level_allowing(rules: Dictionary, farm: Dictionary, type: String, want: int) -> int:
	var level := 1
	while true:
		if ParcelFarm.building_cap(rules, farm, type, level) >= want: return level
		if ParcelFarm.next_level(rules, level).is_empty(): return 0
		level += 1
	return 0

## C-353: `entries` as the cottage shows them: a card that could be placed has the grey OUTDOORS key instead (nothing
## is placed indoors); a level gate stays. C-704: a card short of materials says OUTDOORS too (a gate before a gap; its
## tiles still show what is short).
static func indoors(entries_: Array) -> Array:
	var out := []
	for entry: Dictionary in entries_:
		var e := entry.duplicate()
		if str(e.get("reason", "")) in ["", PLACE, LAND_FULL]: e.reason = OUTDOORS
		out.append(e)
	return out

## `thumbs`: type -> Texture2D (the building drawn once, BlueprintThumbs), or an empty Callable for none.
## `arrange`: a building stands, so the Arrange key shows (C-229). `upgrades_`: SEN-C-795's upgrade cards (upgrade_entries_for),
## after the blueprints'.
func _init(entries_: Array = [], thumbs := Callable(), arrange := false, upgrades_: Array = []) -> void:
	name = "BlueprintBook"
	theme = UiKit.theme()
	add_theme_constant_override(&"separation", int(UiTokens.SPACE_S5))
	entries = entries_
	upgrades = upgrades_
	_thumbs = thumbs
	if entries.is_empty() and upgrades.is_empty():
		var empty := UiKit.label(EMPTY, UiTokens.STYLE_BODY_B14, UiTokens.COLOR_TEXT_SECONDARY)
		empty.name = "Empty"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(CARD.x, CARD.y * 0.75)
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(empty)
		_add_arrange(arrange)
		return
	scroll = TouchScrollContainer.new()
	scroll.name = "Cards"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override(&"separation", CARD_GAP)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	for entry: Dictionary in entries:
		var card := _card(entry)
		_list.add_child(card)
		cards.append(card)
	for entry: Dictionary in upgrades:
		var card := _card(entry)
		_list.add_child(card)
		upgrade_cards.append(card)
	_add_arrange(arrange)
	_fit_scroll()

## C-229 (SEN-C-227 README §3): the full-width secondary Arrange key at the bottom.
func _add_arrange(shown: bool) -> void:
	if not shown: return
	arrange_key = UiCommandButton.new(ARRANGE, UiCommandButton.Kind.SECONDARY)
	arrange_key.name = "Arrange"
	arrange_key.custom_minimum_size = Vector2(CARD.x, ARRANGE_H)
	arrange_key.activated.connect(func(): if not closing: arrange_requested.emit())
	add_child(arrange_key)

## C-302 (D5, V-1179 / V-1192 / V-1195): back from a placement's Cancel the list returns to where it was scrolled. The
## list gets its final height only after its cards (and their NEED-TILE grids) and the bag around it are laid
## out, and a pass in between can make it fit whole for a moment, which clamps the scroll to 0. So the page holds the
## wanted position, every frame and on every change of the scroll's range, setting it as far as the range allows, until
## the player moves the list themselves (a drag, the wheel or a pan on it: _on_scroll_input, scroll_started), or
## HOLD_MAX_MS after it was shown.
const HOLD_MAX_MS := 3000
var _want_scroll := -1
var _restore_from := 0

func scroll_to(at: int) -> void:
	_want_scroll = at if scroll != null and at > 0 else -1
	_restore_from = Time.get_ticks_msec()
	set_process(_want_scroll >= 0)
	_apply_scroll()

## True while the page still holds a restored position (QA).
func restoring() -> bool: return _want_scroll >= 0

func _apply_scroll() -> void:
	if _want_scroll < 0 or scroll == null: return
	if scroll.scroll_vertical != _want_scroll: scroll.scroll_vertical = _want_scroll

func _process(_delta: float) -> void:
	if _want_scroll < 0:
		set_process(false)
		return
	_apply_scroll()
	if Time.get_ticks_msec() - _restore_from >= HOLD_MAX_MS: end_hold("time")

## Ends the hold (`why` for the debug line): the list stays where it is.
func end_hold(why: String) -> void:
	if _want_scroll < 0: return
	if OS.is_debug_build():
		var bar := scroll.get_v_scroll_bar()
		print("BLUEPRINT_SCROLL hold ended (%s) want=%d got=%d range=%d" % [why, _want_scroll, scroll.scroll_vertical,
			int(maxf(0.0, bar.max_value - bar.page))])
	_want_scroll = -1
	set_process(false)

## The player's own scrolling on the list ends the hold: a drag (touch or a held mouse), the wheel, a trackpad pan.
func _on_scroll_input(e: InputEvent) -> void:
	if _want_scroll < 0: return
	var mine := e is InputEventScreenDrag or e is InputEventPanGesture \
		or (e is InputEventMouseMotion and (e as InputEventMouseMotion).button_mask != 0) \
		or (e is InputEventMouseButton and (e as InputEventMouseButton).button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN])
	if mine: end_hold("player")

func _ready() -> void:
	if _want_scroll >= 0: _restore_from = Time.get_ticks_msec()   # the hold counts from when the page is shown
	if scroll != null:
		scroll.get_v_scroll_bar().changed.connect(_apply_scroll)
		scroll.scroll_started.connect(func(): end_hold("drag"))   # the player's own drag wins
		scroll.gui_input.connect(_on_scroll_input)
	get_viewport().size_changed.connect(_fit_scroll)
	_fit_scroll()
	# A materials grid knows its height (a name on its own line) only after its first layout; the list's height follows it.
	if _list != null: _list.minimum_size_changed.connect(_fit_scroll, CONNECT_DEFERRED)

## The list as tall as its cards, at most what leaves the panel within MAX_SCREEN of the screen.
func _fit_scroll() -> void:
	if scroll == null: return
	# A card whose tiles fold their names grows past CARD.y, so the list's own height counts once laid out.
	var shown := entries.size() + upgrades.size()
	var want := maxf(shown * CARD.y + maxi(shown - 1, 0) * CARD_GAP, _list.get_combined_minimum_size().y)
	var screen := get_viewport().get_visible_rect().size.y if is_inside_tree() else 800.0
	var chrome := UiTokens.SIZE_PANEL_HEADER_H + UiTokens.SIZE_PANEL_PAD_TOP + UiTokens.SPACE_S8
	if arrange_key != null: chrome += ARRANGE_H + UiTokens.SPACE_S5
	scroll.custom_minimum_size = Vector2(CARD.x, minf(want, maxf(CARD.y, screen * MAX_SCREEN - chrome)))

## The card of `type`, or null.
func card_of(type: String) -> Control:
	for i in entries.size():
		if entries[i].type == type: return cards[i]
	return null

## SEN-C-795: the upgrade card `id` (`coop@2`), or null.
func upgrade_card(id: String) -> Control:
	for i in upgrades.size():
		if upgrades[i].id == id: return upgrade_cards[i]
	return null

func _card(entry: Dictionary) -> Control:
	var upgrade := entry.has("level")
	var card := PanelContainer.new()
	card.name = ("Upgrade_%s_%d" % [entry.type, int(entry.level)]) if upgrade else "Card_%s" % entry.type
	card.custom_minimum_size = CARD
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, CARD_RADIUS, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	card.add_theme_stylebox_override(&"panel", box.with_margins(CARD_PAD, CARD_PAD, 12.0, CARD_PAD))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	card.add_child(row)
	var paper := _Paper.new()
	paper.name = "Paper"
	paper.custom_minimum_size = PAPER
	paper.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(paper)
	var thumb := TextureRect.new()
	thumb.name = "Thumb"
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _thumbs.is_valid(): thumb.texture = _thumbs.call(entry.type)
	paper.add_child(thumb)
	var count := PanelContainer.new()
	count.name = "Count"
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.add_theme_stylebox_override(&"panel", UiClay.padded(UiClay.glass_dark(9.0), 6.0, 0.0))
	count.custom_minimum_size.y = 18
	count.visible = int(entry.count) > 0
	var n := UiKit.label((UPGRADE_AT % [int(entry.count), int(entry.level) - 1]) if upgrade else BUILT % int(entry.count), UiTokens.STYLE_C11_XB, Color.WHITE)
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count.add_child(n)
	# Pinned to the paper's bottom-right corner, 4 in; it grows up and left to its own size.
	count.anchor_left = 1.0
	count.anchor_top = 1.0
	count.anchor_right = 1.0
	count.anchor_bottom = 1.0
	count.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	count.grow_vertical = Control.GROW_DIRECTION_BEGIN
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: count.set_offset(side, -4.0)
	paper.add_child(count)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override(&"separation", 4)
	row.add_child(col)
	var title := UiKit.label(str(entry.name), UiTokens.STYLE_ROW_TITLE_XB15)
	title.name = "Name"
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	col.add_child(title)
	if upgrade:
		var effect := UiKit.label(str(entry.effect), UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_TEXT_SECONDARY)
		effect.name = "Effect"
		effect.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(effect)
	var tiles: Array = []
	for m: Dictionary in entry.get("materials", []):
		var tile := UiNeedTile.new(str(m.name), int(m.have), int(m.need), UiNeedTile.Size.S, m.get("icon"))
		tile.name = "Need_%s" % m.item
		tiles.append(tile)
	if not tiles.is_empty():
		var grid := UiNeedTile.grid(tiles)   # C-704: the column's 124 takes two columns of 62
		grid.name = "Materials"
		col.add_child(grid)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)
	var key := UiCommandButton.new(UPGRADE if upgrade else PLACE, UiCommandButton.Kind.PRIMARY, true)
	key.name = "Key"
	key.custom_minimum_size.y = KEY_H
	key.reason = str(entry.get("reason", ""))
	key.fit_text = true
	var type := str(entry.type)
	key.unavailable_pressed.connect(func(_r: String): _refused(key, tiles))
	col.add_child(key)
	if upgrade:
		var to := int(entry.level)
		key.activated.connect(func(): if not closing: upgrade_requested.emit(type, to))
		upgrade_keys[str(entry.id)] = key
	else:
		key.activated.connect(func(): if not closing: place_requested.emit(type))
		keys[type] = key
	return card

## A grey key shakes (M-02) and the first short material's tile flashes amber; nothing is sent.
func _refused(key: Control, tiles: Array) -> void:
	UiHandInRow.refuse(key, tiles)

## The blueprint paper: the colour, its thin white grid, rounded corners.
class _Paper extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _draw() -> void:
		var box := StyleBoxFlat.new()
		box.bg_color = PAPER_COLOR
		box.set_corner_radius_all(int(PAPER_RADIUS))
		box.anti_aliasing = true
		draw_style_box(box, Rect2(Vector2.ZERO, size))
		var x := PAPER_GRID
		while x < size.x:
			draw_line(Vector2(x, 2), Vector2(x, size.y - 2), PAPER_LINE, 1.0)
			x += PAPER_GRID
		var y := PAPER_GRID
		while y < size.y:
			draw_line(Vector2(2, y), Vector2(size.x - 2, y), PAPER_LINE, 1.0)
			y += PAPER_GRID

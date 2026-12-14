extends VBoxContainer
## SEN-C-816 (design SEN-C-784 v5, D-2207, docs/design/C-784/README.md; owner SEN-Q-1283 A, with SEN-Q-1255's
## wireframe and SEN-Q-1280's "超过6个的可以左右切换"; LOCK-12 and LOCK-16 reconsidered, dynamic farm only): the bag's
## Items · Animals page, the farm's bag and the cottage's alike. Two white blocks of the bag's round slots (UiBagSlot),
## 3 × 2 to a page, their heights fixed:
##   In Bag        the bag's animals, one slot per kind (`x2`), the picture the one that goes out next (first in, first
##                 out), the new-thing dot on a kind that came in since the bag was last opened (`fresh`);
##   On this farm  the animal houses of the parcel the player stands on, one slot per house with its level and count
##                 under it (`Lv 1 · 4/6`, grey when full; SEN-C-795's levels, written as its `Coop · Lv 1`), a kind's
##                 houses highest level first, then as built; a tap opens one: the block then holds its residents by
##                 kind (`‹  Coop · Lv 2`, `10/10` on the right) and `‹` goes back to the list.
## Each block always has its page dots under it (one page: one dot); past six, a sideways swipe over the block (more
## than 8 px across) or a tap on a dot turns its page, the other block staying where it is.
## Placing: press an animal and move it (more than 8 px, up or down) or hold it 450 ms (LOCK-12's lift) and it lifts:
## its picture follows the finger, its count drops by one; the houses that take it get the green ring, the others fade
## (40 %) and say why under them (`Full`), and when this parcel has no house of its kind the lower block's foot says
## `Coop needed`. Over a ringed house it grows ×1.12; held 0.5 s at the lower block's side edge its page turns. Let go
## on a ringed house: `place_requested(kind, building)` and the page waits (three dots on the house, nothing lifts or
## turns) until the owner calls refresh() with the server's answer or fail(). Let go on a faded house: it shakes
## (LOCK-10) and the animal flies home; anywhere else it flies home. Tapping works too: tap the animal (ring), then a
## ringed house; tap the animal again or empty space to let go.
## Taking back: with a house open, lift a resident (the same way) and the upper block turns green; let go in it:
## `stow_requested(building)` (the server takes the kind's last one in), three dots on the resident meanwhile. Or tap
## the resident, then the upper block.
## Off the player's own farm (`away`) the lower block only says `Only on your farm` and the bag's animals do not lift
## (a press shakes them). No animals and no houses: the page says only `No animals`.
## The page shows `model` (model_of builds it from the rules and the save); it works out nothing of its own beyond the
## rings and reasons, which the server checks again (C-784 §8).

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")

signal place_requested(kind: String, building: int)
signal stow_requested(building: int)

## Player-visible words (SEN-C-784 §9 drafts; PM finalises them per SEN-C-45), in English (LOCK-23).
const COPY := {"in_bag": "In Bag", "on_farm": "On this farm", "none": "No animals", "no_houses": "No animal houses",
	"away": "Only on your farm", "full": "Full", "needed": "%s needed", "count": "%d/%d", "house_line": "Lv %d · %d/%d",
	"open": "‹  %s · Lv %d",
	"placed": "%s placed in %s", "moved": "%s moved to Bag", "gain": "+%d %s", "place_failed": "Couldn't place. Try again.",
	"move_failed": "Couldn't move. Try again."}
## The server's refusals that say the save is not what the page showed (a house filled or gone, the animal gone; C-784
## §4: no toast, the refreshed page shows why).
const STALE_CODES := ["NO_BUILDING", "NOT_LIVESTOCK", "HOUSE_FULL", "NO_ANIMAL", "NO_ANIMALS", "VERSION_CONFLICT"]
## The key an animal kind's count takes in the bag's seen record (BagSeen, next to the items): its new-thing dot.
const SEEN_PREFIX := "animal:"
## The kinds in the page's order (C-784 §2: chicken, then cow, sheep): each a livestock house type, its animal's name
## (Scott's Animals sheet's rows, animals_sheet.gd ROWS) and its house's.
const KINDS := [{"type": "coop", "name": "Chicken", "house": "Coop"}, {"type": "barn", "name": "Cow", "house": "Barn"},
	{"type": "sheep_pen", "name": "Sheep", "house": "Sheep Pen"}]
## Configurable defaults (C-784 §2, §4): 3 × 2 slots a page, their gaps, the line under a house, the block's padding,
## the gap between the blocks, the dots, the lower block's foot (the `Coop needed` chip's own room, off the second
## row: V-2831's 10 px), how far a finger moves before it is a drag, the hold that lifts, the edge that turns a page
## while dragging and how long it is held there.
const COLUMNS := 3
const PER_PAGE := 6
const SLOT_GAP := 6
const ROW_GAP := 8
const LINE_H := 18.0
const PAD := 6.0
const PAD_FOOT := 8.0
const BLOCK_GAP := 10
const CAPTION_H := 20.0
const DOTS_H := 12.0
const DOT_D := 8.0
const DOT_STEP := 16.0
const FOOT_H := 26.0
const DRAG_PX := 8.0
const HOLD_MS := 450
const EDGE_PX := 28.0
const EDGE_MS := 500
const HOUSE_ICON := 64.0
const GHOST_D := 60.0
const GHOST_ICON := 52.0
const OVER_SCALE := 1.12
const FADED := 0.4
const BLOCK_RADIUS := 16.0
const FLY_MS := 160.0
## How fast the page scrolls (px a frame) once a drag has been held at the scroll's edge EDGE_MS.
const EDGE_SCROLL_PX := 8

var model := {}
## Look -> Texture2D (an animal's picture), type -> Texture2D (a house's); invalid draws none.
var pictures := Callable()
var house_pictures := Callable()
## The page of each block, the open house (building id, 0 the list).
var bag_page := 0
var house_page := 0
var open_house := 0
## The animal picked by a tap ({} none): {from: "bag" / "house", kind}.
var picked := {}
## The animal being dragged ({} none): {from, kind, look, over (building id, or -1 the upper block, 0 nothing), ghost}.
var lifted := {}
## The command out ({} none): {from, kind, building}.
var pending := {}
## Where the overlay (the dragged picture, the edge arrow) is drawn: the bag panel, else this page.
var overlay: Control
## The blocks, their parts, and the slots shown: bag_slots[kind] and house_slots[building id] (the list) or
## resident_slots[kind] (a house open). Tests read them.
var upper: PanelContainer
var lower: PanelContainer
var bag_slots := {}
var house_slots := {}
var resident_slots := {}
var foot_chip: Control
var _upper_pager: Control
var _lower_pager: Control
var _upper_dots: Control
var _lower_dots: Control
var _back: Control
var _empty: Label
## The press being watched: {at (global), from ("bag" / "house" / "resident" / "upper" / "lower"), key (kind or
## building id), ms, axis ("" / "x" / "y")}.
var _press := {}
var _edge := {}
## Held at the scroll's top or bottom edge while dragging (C-784 §2: on a short screen the page scrolls only then):
## {dir, ms}.
var _vedge := {}
var _arrow: Control

func _init(model_ := {}, pictures_ := Callable(), house_pictures_ := Callable()) -> void:
	name = "AnimalsPage"
	pictures = pictures_
	house_pictures = house_pictures_
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_constant_override(&"separation", BLOCK_GAP)
	model = model_
	_build()

## What the page shows for a save (pure; tests read it): {away, bag: [{kind, name, look, n, fresh}], houses: [{id, type,
## name, level, have, cap, rows: [{kind, name, look, n}]}]}. `bag_animals` is the save's (type -> looks, the first goes out
## first), `buildings` this parcel's, `own` whether the player stands on their own farm, `fresh` the kinds new since the
## bag was last opened (kind -> true). A house's places are what its own level holds (SEN-C-795, ParcelFarm.house_capacity);
## a kind's houses go highest level first, then in the order they were built (C-784 §2).
static func model_of(rules: Dictionary, bag_animals: Dictionary, buildings: Array, own: bool, fresh := {}) -> Dictionary:
	var bag := []
	var houses := []
	for k: Dictionary in KINDS:
		var looks: Array = bag_animals.get(k.type, [])
		if not looks.is_empty():
			bag.append({"kind": k.type, "name": k.name, "look": str(looks[0]), "n": looks.size(), "fresh": fresh.has(k.type)})
	if own:
		for k: Dictionary in KINDS:
			var rule: Dictionary = rules.get("buildings", {}).get(k.type, {}).get("livestock", {})
			if rule.is_empty(): continue
			var kind_houses := []
			for b: Dictionary in buildings:
				if str(b.get("type", "")) != k.type or not b.get("animals") is Array: continue
				var herd: Array = b.animals
				var rows := []
				if not herd.is_empty(): rows.append({"kind": k.type, "name": k.name, "look": str(herd.back()), "n": herd.size()})
				var level := ParcelFarm.house_level(rule, b)
				kind_houses.append({"id": int(b.get("id", 0)), "type": k.type, "name": k.house, "level": level, "have": herd.size(),
					"cap": ParcelFarm.house_capacity(rule, level), "rows": rows, "built": kind_houses.size()})
			kind_houses.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return int(a.level) > int(b.level) or (int(a.level) == int(b.level) and int(a.built) < int(b.built)))
			for h: Dictionary in kind_houses:
				h.erase("built")
				houses.append(h)
	return {"away": not own, "bag": bag, "houses": houses}

## The bag's counts as the seen record keeps them (BagSeen): the items, and each animal kind as `animal:<type>`.
static func seen_counts(bag: Dictionary, bag_animals: Dictionary) -> Dictionary:
	var out := bag.duplicate()
	for type: String in bag_animals:
		if bag_animals[type] is Array and not (bag_animals[type] as Array).is_empty(): out[SEEN_PREFIX + type] = (bag_animals[type] as Array).size()
	return out

## The animal kinds among a fresh record's ids (kind -> true).
static func fresh_kinds(fresh: Dictionary) -> Dictionary:
	var out := {}
	for id: String in fresh:
		if id.begins_with(SEEN_PREFIX): out[id.trim_prefix(SEEN_PREFIX)] = true
	return out

## The animal's and the house's English names (KINDS) for a type.
static func names_of(type: String) -> Dictionary:
	for k: Dictionary in KINDS:
		if k.type == type: return k
	return {"type": type, "name": type.capitalize(), "house": type.capitalize()}

## The toast after placing: `Chicken placed in Coop`.
static func placed_line(kind: String) -> String:
	var k := names_of(kind)
	return COPY.placed % [k.name, k.house]

## The toast after taking one back: `Chicken moved to Bag`, with what it had laid (`gains`, item -> count, named by
## `names`) after a dot as the harvest toast writes it: `Chicken moved to Bag · +1 Egg` (PM, C-816#45).
static func moved_line(kind: String, gains: Dictionary, names: Callable) -> String:
	var line: String = COPY.moved % names_of(kind).name
	for id: String in gains:
		if int(gains[id]) > 0: line += " · " + COPY.gain % [int(gains[id]), str(names.call(id))]
	return line

## The page in the bag panel, in place of the item slots: a scroll as high as the slots' box was (`height`, All's rows,
## so the panel, the band and the tabs stay where they are), the page scrolling inside it when it is taller.
static func holder(page: Control, height: float) -> ScrollContainer:
	var scroll := TouchScrollContainer.new()
	scroll.name = "AnimalsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.custom_minimum_size.y = height
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(page)
	return scroll

## Why `house` cannot take an animal of `kind` (C-784 §4's order after the parcel checks): "" it can, "-" it is another
## kind's house (faded, nothing written), `Full`.
static func reason(house: Dictionary, kind: String) -> String:
	if str(house.get("type", "")) != kind: return "-"
	if int(house.get("have", 0)) >= int(house.get("cap", 0)): return COPY.full
	return ""

## The lower block's foot while an animal of `kind` is in hand and this parcel has no house of its kind
## (`Coop needed`), else "".
static func needed(model_: Dictionary, kind: String) -> String:
	if bool(model_.get("away", false)): return ""
	for h: Dictionary in model_.get("houses", []):
		if str(h.type) == kind: return ""
	for k: Dictionary in KINDS:
		if k.type == kind: return COPY.needed % k.house
	return ""

## The server's answer (or a new save): the command is over and the page shows `model_`; the pages stay where they
## were (back inside the new counts), an open house that is gone shows the list.
func refresh(model_: Dictionary) -> void:
	model = model_
	pending = {}
	picked = {}
	_drop_ghost()
	if open_house != 0 and _house(open_house).is_empty(): open_house = 0
	_build()

## The command failed (C-784 §4 B6): the animal is back where it was, the counts as before.
func fail() -> void:
	pending = {}
	_build()

## How many pages a block of `n` has (always at least one, SEN-Q-1280).
static func pages(n: int) -> int:
	return maxi(1, ceili(float(n) / PER_PAGE))

func _bag_rows() -> Array: return model.get("bag", [])
func _houses() -> Array: return model.get("houses", [])

func _house(id: int) -> Dictionary:
	for h: Dictionary in _houses():
		if int(h.id) == id: return h
	return {}

## The animal in hand (lifted or picked), {} none.
func _hand() -> Dictionary:
	return lifted if not lifted.is_empty() else picked

# ---------------------------------------------------------------- building

func _build() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	bag_slots = {}
	house_slots = {}
	resident_slots = {}
	foot_chip = null
	_back = null
	upper = null
	lower = null
	_empty = null
	bag_page = clampi(bag_page, 0, pages(_bag_rows().size()) - 1)
	house_page = clampi(house_page, 0, pages(_houses().size()) - 1)
	if _bag_rows().is_empty() and _houses().is_empty() and not bool(model.get("away", false)):
		# D4: nothing at all.
		_empty = _note(COPY.none, false)
		_empty.custom_minimum_size.y = _block_h(false) + _block_h(true) + BLOCK_GAP
		add_child(_empty)
		return
	upper = _block("Upper")
	add_child(upper)
	lower = _block("Lower")
	add_child(lower)
	_fill_upper()
	_fill_lower()

## A white block: caption row, a pager (fixed height, its own clip), for the lower one a foot, the page dots.
func _block(id: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = id
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.name = "Rows"
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override(&"separation", int(PAD))
	card.add_child(v)
	return card

func _style(card: PanelContainer, drop: bool) -> void:
	var box := UiStyleBox.make(UiTokens.COLOR_ACTION_PRIMARY_TINT if drop else UiTokens.COLOR_SURFACE_RAISED, BLOCK_RADIUS,
		UiPalette.primary() if drop else UiTokens.COLOR_BORDER, 2.0 if drop else float(UiTokens.STROKE_DEFAULT))
	card.add_theme_stylebox_override(&"panel", box.with_margins(PAD, PAD, PAD, PAD_FOOT))

## A block's fixed height inside its padding: caption, two rows (with the lines under the houses), the foot, the dots.
static func _block_h(lower_: bool) -> float:
	return CAPTION_H + PAD + _pager_h(lower_) + PAD + (FOOT_H + PAD if lower_ else 0.0) + DOTS_H + PAD + PAD_FOOT

static func _pager_h(lower_: bool) -> float:
	return (UiTokens.SIZE_PANEL_SLOT + (LINE_H if lower_ else 0.0)) * 2.0 + ROW_GAP

func _rows(card: PanelContainer) -> VBoxContainer: return card.get_node("Rows") as VBoxContainer

func _clear(card: PanelContainer) -> void:
	for c in _rows(card).get_children():
		_rows(card).remove_child(c)
		c.queue_free()

func _caption(card: PanelContainer, text: String, right := "", right_dim := false) -> HBoxContainer:
	var head := HBoxContainer.new()
	head.name = "Head"
	head.custom_minimum_size.y = CAPTION_H
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var c := UiKit.label(text, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
	c.name = "Caption"
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(c)
	if right != "":
		var r := UiKit.label(right, UiTokens.STYLE_C13_XB, UiTokens.COLOR_DISABLED_INK if right_dim else UiTokens.COLOR_SECONDARY)
		r.name = "Count"
		r.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		head.add_child(r)
	_rows(card).add_child(head)
	return head

func _pager(card: PanelContainer, lower_: bool) -> Control:
	var p := Control.new()
	p.name = "Pager"
	p.clip_contents = true
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size.y = _pager_h(lower_)
	_rows(card).add_child(p)
	return p

func _dots(card: PanelContainer, n: int, current: int) -> Control:
	var d := _PageDots.new(n, current)
	d.name = "Dots"
	_rows(card).add_child(d)
	return d

func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.name = "Grid"
	g.columns = COLUMNS
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.add_theme_constant_override(&"h_separation", SLOT_GAP)
	g.add_theme_constant_override(&"v_separation", ROW_GAP)
	return g

## Puts `grid` in `pager`, centred across, at the top.
func _hold(pager: Control, grid: Control) -> void:
	pager.add_child(grid)
	var w := grid.get_combined_minimum_size().x
	grid.anchor_left = 0.5
	grid.anchor_right = 0.5
	grid.offset_left = -w * 0.5
	grid.offset_right = w * 0.5
	grid.offset_top = 0.0

func _fill_upper() -> void:
	_clear(upper)
	var hand := _hand()
	_style(upper, not hand.is_empty() and str(hand.from) == "house")
	_caption(upper, COPY.in_bag)
	_upper_pager = _pager(upper, false)
	var rows := _bag_rows()
	if rows.is_empty():
		# V-2828 S4: no empty slots under `No animals`.
		var none := _note(COPY.none, false)
		none.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_upper_pager.add_child(none)
	else:
		_hold(_upper_pager, _bag_grid(bag_page))
	_upper_dots = _dots(upper, pages(rows.size()), bag_page)

func _bag_grid(page: int) -> GridContainer:
	var g := _grid()
	var rows := _bag_rows().slice(page * PER_PAGE, page * PER_PAGE + PER_PAGE)
	var hand := _hand()
	for r: Dictionary in rows:
		var kind := str(r.kind)
		var n := int(r.n)
		var out := (not lifted.is_empty() and str(lifted.from) == "bag" and str(lifted.kind) == kind) \
			or (not pending.is_empty() and str(pending.from) == "bag" and str(pending.kind) == kind)
		if out: n -= 1
		var slot := _slot({"id": kind, "icon": _picture(str(r.look)), "qty": n} if n > 0 else {})
		slot.name = "Bag_" + kind
		slot.is_new = bool(r.get("fresh", false)) and n > 0
		if not picked.is_empty() and str(picked.from) == "bag" and str(picked.kind) == kind: slot.state = UiBagSlot.State.SELECTED
		bag_slots[kind] = slot
		g.add_child(_cell(slot, false))
	for i in PER_PAGE - rows.size(): g.add_child(_cell(_slot({}), false))
	return g

func _fill_lower() -> void:
	_clear(lower)
	_style(lower, false)
	foot_chip = null
	if bool(model.get("away", false)):
		_caption(lower, COPY.on_farm)
		var p := _pager(lower, true)
		var note := _note(COPY.away, true)
		note.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p.add_child(note)
		_foot()
		_lower_pager = p
		_lower_dots = _dots(lower, 1, 0)
		return
	var house := _house(open_house)
	if not house.is_empty():
		var head := _caption(lower, COPY.open % [str(house.name), int(house.get("level", 1))], COPY.count % [int(house.have), int(house.cap)],
			int(house.have) >= int(house.cap))
		_back = head.get_node("Caption")
		_lower_pager = _pager(lower, true)
		_hold(_lower_pager, _resident_grid(house))
		_foot()
		_lower_dots = _dots(lower, 1, 0)
		return
	_caption(lower, COPY.on_farm)
	_lower_pager = _pager(lower, true)
	if _houses().is_empty():
		var none := _note(COPY.no_houses, false)
		none.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_lower_pager.add_child(none)
	else:
		_hold(_lower_pager, _house_grid(house_page))
	_foot()
	_lower_dots = _dots(lower, pages(_houses().size()), house_page)

## The lower block's foot: `Coop needed` while an animal of a kind this parcel has no house for is in hand.
func _foot() -> void:
	var foot := CenterContainer.new()
	foot.name = "Foot"
	foot.custom_minimum_size.y = FOOT_H
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows(lower).add_child(foot)
	var hand := _hand()
	if hand.is_empty() or str(hand.from) != "bag": return
	var line := needed(model, str(hand.kind))
	if line == "": return
	var chip := PanelContainer.new()
	chip.name = "Needed"
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_WARNING_TINT, FOOT_H * 0.5).with_margins(10.0, 2.0, 10.0, 2.0))
	var l := UiKit.label(line, UiTokens.STYLE_C13_XB, UiTokens.COLOR_WARNING)
	l.name = "Text"
	chip.add_child(l)
	foot.add_child(chip)
	foot_chip = chip

func _house_grid(page: int) -> GridContainer:
	var g := _grid()
	var houses := _houses().slice(page * PER_PAGE, page * PER_PAGE + PER_PAGE)
	var hand := _hand()
	var placing := not hand.is_empty() and str(hand.from) == "bag"
	for h: Dictionary in houses:
		var id := int(h.id)
		var slot := _slot({"id": str(id), "icon": house_pictures.call(str(h.type)) if house_pictures.is_valid() else null, "qty": 0})
		slot.name = "House_%d" % id
		var icon := slot.get("_icon") as Control
		if icon != null:
			icon.custom_minimum_size = Vector2.ONE * HOUSE_ICON
			icon.size = Vector2.ONE * HOUSE_ICON
			icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
		var full := int(h.have) >= int(h.cap)
		var line := COPY.house_line % [int(h.get("level", 1)), int(h.have), int(h.cap)]
		var tone := UiTokens.COLOR_DISABLED_INK if full else UiTokens.COLOR_TEXT_SECONDARY
		if placing:
			var why := reason(h, str(hand.kind))
			if why == "":
				slot.state = UiBagSlot.State.SELECTED
			else:
				slot.modulate.a = FADED
				if why != "-":
					line = why
					tone = UiTokens.COLOR_WARNING
				else:
					tone = UiTokens.COLOR_DISABLED_INK
		if not pending.is_empty() and int(pending.building) == id and str(pending.from) == "bag": _busy(slot)
		if not lifted.is_empty() and int(lifted.get("over", 0)) == id and reason(h, str(lifted.kind)) == "": _grow(slot, true)
		house_slots[id] = slot
		g.add_child(_cell(slot, true, line, tone))
	for i in PER_PAGE - houses.size(): g.add_child(_cell(_slot({}), true))
	return g

func _resident_grid(house: Dictionary) -> GridContainer:
	var g := _grid()
	var rows: Array = house.get("rows", [])
	for r: Dictionary in rows.slice(0, PER_PAGE):
		var kind := str(r.kind)
		var n := int(r.n)
		var out := (not lifted.is_empty() and str(lifted.from) == "house" and str(lifted.kind) == kind) \
			or (not pending.is_empty() and str(pending.from) == "house" and str(pending.kind) == kind)
		if out: n -= 1
		var slot := _slot({"id": kind, "icon": _picture(str(r.look)), "qty": n} if n > 0 else {})
		slot.name = "Resident_" + kind
		if not picked.is_empty() and str(picked.from) == "house" and str(picked.kind) == kind: slot.state = UiBagSlot.State.SELECTED
		if not pending.is_empty() and str(pending.from) == "house" and str(pending.kind) == kind: _busy(slot)
		resident_slots[kind] = slot
		g.add_child(_cell(slot, true))
	for i in PER_PAGE - mini(rows.size(), PER_PAGE): g.add_child(_cell(_slot({}), true))
	return g

func _slot(item: Dictionary) -> UiBagSlot:
	var slot := UiBagSlot.new(item)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE   # the page reads the finger (drags, swipes, taps)
	return slot

## A slot, and under a house the line (`4/6`, or why it cannot take the one in hand): the cell LINE_H taller than the
## slot whatever the line's font measures, the line centred in that strip.
func _cell(slot: UiBagSlot, with_line: bool, line := "", tone := UiTokens.COLOR_TEXT_SECONDARY) -> Control:
	var cell := Control.new()
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.custom_minimum_size = Vector2(UiTokens.SIZE_PANEL_SLOT, UiTokens.SIZE_PANEL_SLOT + (LINE_H if with_line else 0.0))
	cell.add_child(slot)
	if with_line:
		var l := UiKit.label(line, UiTokens.STYLE_TYPE_MICRO, tone)
		l.name = "Line"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.anchor_left = 0.0
		l.anchor_right = 1.0
		l.anchor_top = 1.0
		l.anchor_bottom = 1.0
		l.offset_top = -LINE_H * 0.5
		l.offset_bottom = -LINE_H * 0.5
		l.grow_vertical = Control.GROW_DIRECTION_BOTH
		cell.add_child(l)
	return cell

func _note(text: String, warn: bool) -> Label:
	var l := UiKit.label(text, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_WARNING if warn else UiTokens.COLOR_TEXT_MUTED)
	l.name = "Note"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _picture(look: String) -> Texture2D:
	return pictures.call(look) if pictures.is_valid() and look != "" else null

## The command's three dots on `slot` (the Animals sheet's buying mark), its picture faint under them.
func _busy(slot: UiBagSlot) -> void:
	var icon := slot.get("_icon") as Control
	if icon != null: icon.modulate.a = 0.35
	var dots := _SlotDots.new()
	dots.name = "Dots"
	dots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	slot.add_child(dots)

func _grow(slot: Control, on: bool) -> void:
	slot.pivot_offset = slot.custom_minimum_size * 0.5
	slot.scale = Vector2.ONE * (OVER_SCALE if on else 1.0)

# ---------------------------------------------------------------- the finger

func _gui_input(e: InputEvent) -> void:
	var touch := DisplayServer.is_touchscreen_available()
	var at := Vector2.ZERO
	if touch and e is InputEventScreenTouch:
		if e.index != 0: return
		at = get_global_transform_with_canvas() * e.position
		if e.pressed: down(at)
		else: up(at)
	elif touch and e is InputEventScreenDrag:
		if e.index != 0: return
		move(get_global_transform_with_canvas() * e.position)
	elif not touch and e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		at = get_global_transform_with_canvas() * e.position
		if e.pressed: down(at)
		else: up(at)
	elif not touch and e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		move(get_global_transform_with_canvas() * e.position)
	else:
		return
	# A press on a block's empty space passes on (the bag's scroll on a short screen) unless it turns into a swipe; one on
	# a slot, a dot or `‹` stays here, and so does everything while an animal is in hand.
	if not lifted.is_empty() or (not _press.is_empty() and (str(_press.from) not in ["upper", "lower"] or str(_press.axis) == "x")):
		accept_event()

## A finger comes down at `at` (canvas coordinates).
func down(at: Vector2) -> void:
	_press = {}
	if not pending.is_empty(): return
	var hit := _hit(at)
	if hit.is_empty(): return
	_press = {"at": at, "from": hit.from, "key": hit.get("key"), "ms": Time.get_ticks_msec(), "axis": ""}
	if hit.from == "bag" and bool(model.get("away", false)): UiMotion.shake(bag_slots.get(hit.key))

## The finger moves to `at`.
func move(at: Vector2) -> void:
	if not lifted.is_empty():
		_follow(at)
		return
	if _press.is_empty() or str(_press.axis) != "": return
	var d: Vector2 = at - _press.at
	if d.length() <= DRAG_PX: return
	if absf(d.x) > absf(d.y):
		_press.axis = "x"
	else:
		_press.axis = "y"
		if _liftable(): _lift(at)

## The finger comes up at `at`.
func up(at: Vector2) -> void:
	var press := _press
	_press = {}
	_edge = {}
	_vedge = {}
	_show_arrow(null)
	if not lifted.is_empty():
		_let_go(at)
		return
	if press.is_empty(): return
	if str(press.axis) == "x":
		var dx: float = at.x - press.at.x
		var turn := 1 if dx < 0.0 else -1
		if str(press.from) in ["bag", "upper"]: turn_bag_page(bag_page + turn)
		elif str(press.from) in ["house", "lower"] and open_house == 0: turn_house_page(house_page + turn)
		return
	if str(press.axis) == "":
		tap(at)

func _process(_delta: float) -> void:
	if not _press.is_empty() and str(_press.axis) == "" and lifted.is_empty() \
			and Time.get_ticks_msec() - int(_press.ms) >= HOLD_MS and _liftable():
		_press.axis = "y"
		_lift(_press.at)
	if not _vedge.is_empty() and Time.get_ticks_msec() - int(_vedge.ms) >= EDGE_MS:
		var scroll := _scroller()
		if scroll != null: scroll.scroll_vertical += int(_vedge.dir) * EDGE_SCROLL_PX
	if not _edge.is_empty() and Time.get_ticks_msec() - int(_edge.ms) >= EDGE_MS:
		var to := house_page + int(_edge.dir)
		_edge = {"dir": _edge.dir, "ms": Time.get_ticks_msec() + 1_000_000}   # once per stay at the edge
		turn_house_page(to)

## What is under `at`: {from: "bag", key: kind} / {from: "house", key: id} / {from: "resident", key: kind} / {from:
## "back"} / {from: "upper_dot" / "lower_dot", key: page} / {from: "upper"} / {from: "lower"}; {} nothing of the page.
func _hit(at: Vector2) -> Dictionary:
	for kind: String in bag_slots:
		var s: UiBagSlot = bag_slots[kind]
		if not s.item.is_empty() and _inside(s, at): return {"from": "bag", "key": kind}
	for id: int in house_slots:
		if _inside(house_slots[id], at): return {"from": "house", "key": id}
	for kind: String in resident_slots:
		var s: UiBagSlot = resident_slots[kind]
		if not s.item.is_empty() and _inside(s, at): return {"from": "resident", "key": kind}
	if _back != null and _back.get_global_rect().grow(8.0).has_point(at): return {"from": "back"}
	for pair in [[_upper_dots, "upper_dot"], [_lower_dots, "lower_dot"]]:
		var d := pair[0] as Control
		if d != null and is_instance_valid(d) and d.get_global_rect().grow(10.0).has_point(at):
			var page: int = d.call("page_at", at.x - d.get_global_rect().position.x)
			if page >= 0: return {"from": pair[1], "key": page}
	if upper != null and upper.get_global_rect().has_point(at): return {"from": "upper"}
	if lower != null and lower.get_global_rect().has_point(at): return {"from": "lower"}
	return {}

## A slot's touch area: its disc, at least 44 across (UiBagSlot._has_point).
static func _inside(c: Control, at: Vector2) -> bool:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree(): return false
	var r := c.get_global_rect()
	return at.distance_to(r.get_center()) <= maxf(minf(r.size.x, r.size.y), UiTokens.SIZE_TOUCH_MIN) * 0.5

func _liftable() -> bool:
	if _press.is_empty(): return false
	if str(_press.from) == "bag": return not bool(model.get("away", false))
	return str(_press.from) == "resident"

## A tap at `at` (C-784 §4 B7, §5): pick, place, open, go back, take back.
func tap(at: Vector2) -> void:
	if not pending.is_empty(): return
	var hit := _hit(at)
	var from := str(hit.get("from", ""))
	match from:
		"bag":
			# A resident picked: anywhere in In Bag takes it back.
			if not picked.is_empty() and str(picked.from) == "house":
				_stow(str(picked.kind))
				return
			if bool(model.get("away", false)): return
			var kind := str(hit.key)
			picked = {} if not picked.is_empty() and str(picked.from) == "bag" and str(picked.kind) == kind else {"from": "bag", "kind": kind}
			if not picked.is_empty() and open_house != 0: open_house = 0
			_build()
		"house":
			var id := int(hit.key)
			if not picked.is_empty() and str(picked.from) == "bag":
				var h := _house(id)
				if reason(h, str(picked.kind)) == "": _place(str(picked.kind), id)
				else: UiMotion.shake(house_slots.get(id))
				return
			open_house = id
			picked = {}
			_build()
		"resident":
			var kind := str(hit.key)
			picked = {} if not picked.is_empty() and str(picked.from) == "house" and str(picked.kind) == kind else {"from": "house", "kind": kind}
			_build()
		"back":
			open_house = 0
			picked = {}
			_build()
		"upper_dot":
			turn_bag_page(int(hit.key))
		"lower_dot":
			if open_house == 0: turn_house_page(int(hit.key))
		"upper":
			if not picked.is_empty() and str(picked.from) == "house": _stow(str(picked.kind))
			elif not picked.is_empty():
				picked = {}
				_build()
		_:
			if not picked.is_empty():
				picked = {}
				_build()

## Turns the In Bag block to `page` (inside its pages), its grid sliding in from the side it comes from.
func turn_bag_page(page: int) -> void:
	var to := clampi(page, 0, pages(_bag_rows().size()) - 1)
	if to == bag_page or _bag_rows().is_empty(): return
	var dir := signi(to - bag_page)
	bag_page = to
	_slide(_upper_pager, _bag_grid(bag_page), dir)
	(_upper_dots as _PageDots).current = bag_page

## Turns the On this farm block (the list) to `page`.
func turn_house_page(page: int) -> void:
	var to := clampi(page, 0, pages(_houses().size()) - 1)
	if to == house_page or open_house != 0 or _houses().is_empty(): return
	var dir := signi(to - house_page)
	house_page = to
	house_slots = {}
	_slide(_lower_pager, _house_grid(house_page), dir)
	(_lower_dots as _PageDots).current = house_page

func _slide(pager: Control, grid: GridContainer, dir: int) -> void:
	var old: Array = pager.get_children()
	if pager == _upper_pager:
		var kept := {}
		for kind: String in bag_slots:
			if grid.is_ancestor_of(bag_slots[kind]): kept[kind] = bag_slots[kind]
		bag_slots = kept
	_hold(pager, grid)
	var w := pager.size.x
	for c: Control in old:
		if UiMotion.reduced or not is_inside_tree():
			c.queue_free()
			continue
		var tw := UiMotion.tween(c, UiTokens.MOTION_EASING_STANDARD)
		tw.tween_property(c, "position:x", c.position.x - dir * w, UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS))
		tw.tween_callback(c.queue_free)
	if UiMotion.reduced or not is_inside_tree(): return
	var home := grid.position.x
	grid.position.x = home + dir * w
	var tin := UiMotion.tween(grid, UiTokens.MOTION_EASING_STANDARD)
	tin.tween_property(grid, "position:x", home, UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS))

# ---------------------------------------------------------------- the animal in hand

func _lift(at: Vector2) -> void:
	var from := "bag" if str(_press.from) == "bag" else "house"
	var kind := str(_press.key)
	var look := ""
	if from == "bag":
		for r: Dictionary in _bag_rows():
			if str(r.kind) == kind: look = str(r.look)
	else:
		for r: Dictionary in _house(open_house).get("rows", []):
			if str(r.kind) == kind: look = str(r.look)
	picked = {}
	lifted = {"from": from, "kind": kind, "look": look, "over": 0}
	if from == "bag": open_house = 0
	_build()
	var ghost := _Ghost.new(_picture(look))
	ghost.name = "Lifted"
	_layer().add_child(ghost)
	lifted.ghost = ghost
	_follow(at)

## The dragged picture under the finger (its centre a little above it, the finger off its top half), what it is over.
func _follow(at: Vector2) -> void:
	var ghost := lifted.get("ghost") as Control
	if ghost != null and is_instance_valid(ghost):
		ghost.global_position = at - Vector2(GHOST_D * 0.5, GHOST_D * 0.5 + 22.0)
	_watch_scroll_edge(at)
	var over := 0
	if str(lifted.from) == "bag":
		for id: int in house_slots:
			if _inside(house_slots[id], at): over = id
		_watch_edge(at)
	elif upper != null and upper.get_global_rect().has_point(at):
		over = -1
	if over != int(lifted.over):
		var was := int(lifted.over)
		lifted.over = over
		if was > 0 and house_slots.has(was): _grow(house_slots[was], false)
		if over > 0 and reason(_house(over), str(lifted.kind)) == "": _grow(house_slots[over], true)

## Held at the lower block's left or right edge with a page that way: the arrow lights and the page turns in 0.5 s.
func _watch_edge(at: Vector2) -> void:
	var dir := 0
	if lower != null and lower.get_global_rect().has_point(at):
		var r := lower.get_global_rect()
		if at.x >= r.end.x - EDGE_PX and house_page < pages(_houses().size()) - 1: dir = 1
		elif at.x <= r.position.x + EDGE_PX and house_page > 0: dir = -1
	if dir == 0:
		_edge = {}
		_show_arrow(null)
	elif _edge.is_empty() or int(_edge.dir) != dir:
		_edge = {"dir": dir, "ms": Time.get_ticks_msec()}
		_show_arrow(dir)

## The scroll the page sits in (the bag's holder), null when none.
func _scroller() -> ScrollContainer:
	var n := get_parent()
	while n != null:
		if n is ScrollContainer: return n as ScrollContainer
		n = n.get_parent()
	return null

func _watch_scroll_edge(at: Vector2) -> void:
	var scroll := _scroller()
	var dir := 0
	if scroll != null:
		var r := scroll.get_global_rect()
		if at.y <= r.position.y + EDGE_PX and scroll.scroll_vertical > 0: dir = -1
		elif at.y >= r.end.y - EDGE_PX and r.size.y < size.y: dir = 1
	if dir == 0: _vedge = {}
	elif _vedge.is_empty() or int(_vedge.dir) != dir: _vedge = {"dir": dir, "ms": Time.get_ticks_msec()}

func _show_arrow(dir) -> void:
	if _arrow != null and is_instance_valid(_arrow): _arrow.queue_free()
	_arrow = null
	if dir == null or lower == null: return
	_arrow = _EdgeArrow.new(int(dir))
	_arrow.name = "EdgeArrow"
	_layer().add_child(_arrow)
	var r := lower.get_global_rect()
	_arrow.global_position = Vector2(r.end.x - _arrow.size.x * 0.5 if dir > 0 else r.position.x - _arrow.size.x * 0.5,
		r.get_center().y - _arrow.size.y * 0.5)

func _let_go(at: Vector2) -> void:
	_follow(at)
	var hand := lifted
	var over := int(hand.over)
	if str(hand.from) == "bag" and over > 0:
		if reason(_house(over), str(hand.kind)) == "":
			_fly(house_slots.get(over), true)
			lifted = {}
			_place(str(hand.kind), over)
			return
		UiMotion.shake(house_slots.get(over))
	elif str(hand.from) == "house" and over == -1:
		_fly(upper, true)
		lifted = {}
		_stow(str(hand.kind))
		return
	_fly(bag_slots.get(str(hand.kind)) if str(hand.from) == "bag" else resident_slots.get(str(hand.kind)), false)
	lifted = {}
	_build()

func _place(kind: String, building: int) -> void:
	picked = {}
	pending = {"from": "bag", "kind": kind, "building": building}
	_build()
	place_requested.emit(kind, building)

func _stow(kind: String) -> void:
	picked = {}
	pending = {"from": "house", "kind": kind, "building": open_house}
	_build()
	stow_requested.emit(open_house)

## The dragged picture goes into `to` (shrinking) or back home, then is gone.
func _fly(to: Control, into: bool) -> void:
	var ghost := lifted.get("ghost") as Control
	lifted.erase("ghost")
	if ghost == null or not is_instance_valid(ghost): return
	if UiMotion.reduced or to == null or not is_instance_valid(to) or not ghost.is_inside_tree():
		ghost.queue_free()
		return
	var target := to.get_global_rect().get_center() - ghost.size * 0.5
	ghost.pivot_offset = ghost.size * 0.5
	var tw := UiMotion.tween(ghost, UiTokens.MOTION_EASING_STANDARD)
	tw.tween_property(ghost, "global_position", target, UiMotion.secs(FLY_MS))
	if into: tw.parallel().tween_property(ghost, "scale", Vector2.ONE * 0.5, UiMotion.secs(FLY_MS))
	tw.tween_callback(ghost.queue_free)

func _drop_ghost() -> void:
	var ghost = lifted.get("ghost")
	if ghost is Node and is_instance_valid(ghost): (ghost as Node).queue_free()
	lifted = {}
	_edge = {}
	_vedge = {}
	_show_arrow(null)

func _layer() -> Control:
	if overlay != null and is_instance_valid(overlay): return overlay
	var n := get_parent()
	while n != null:
		if n is UiModalPanel: return n as Control
		n = n.get_parent()
	return self

func _exit_tree() -> void:
	_drop_ghost()

# ---------------------------------------------------------------- drawn parts

## Page dots under a block (SEN-Q-1280): one per page, the current one `text/secondary`, the others `action/disabled`.
class _PageDots extends Control:
	var count := 1
	var current := 0:
		set(v):
			current = v
			queue_redraw()
	func _init(n: int, cur: int) -> void:
		count = maxi(1, n)
		current = cur
		custom_minimum_size = Vector2(0, DOTS_H)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _x0() -> float: return size.x * 0.5 - DOT_STEP * (count - 1) * 0.5
	## The page whose dot is at `x` (this control's), -1 none.
	func page_at(x: float) -> int:
		for i in count:
			if absf(x - (_x0() + DOT_STEP * i)) <= DOT_STEP * 0.5: return i
		return -1
	func _draw() -> void:
		for i in count:
			draw_circle(Vector2(_x0() + DOT_STEP * i, size.y * 0.5), DOT_D * 0.5,
				UiTokens.COLOR_TEXT_SECONDARY if i == current else UiTokens.COLOR_ACTION_DISABLED, true, -1.0, true)

## The command's three dots on a slot (the Animals sheet's, dark on the light disc).
class _SlotDots extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var mid := size * 0.5
		for i in 3:
			draw_circle(Vector2(mid.x + (i - 1) * 11.0, mid.y), 3.5, Color(UiTokens.COLOR_SECONDARY, [1.0, 0.7, 0.4][i]), true, -1.0, true)

## The animal in hand: its picture on a white disc (Ø60, a little smaller than a slot) with a soft shadow.
class _Ghost extends Control:
	var tex: Texture2D
	func _init(t: Texture2D) -> void:
		tex = t
		size = Vector2.ONE * GHOST_D
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_level = true
		z_index = 10
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c + Vector2(0, 6), GHOST_D * 0.45, UiTokens.COLOR_SHADOW_FLOAT, true, -1.0, true)
		draw_circle(c, GHOST_D * 0.5, UiTokens.COLOR_SURFACE_RAISED, true, -1.0, true)
		if tex != null: draw_texture_rect(tex, Rect2(c - Vector2.ONE * GHOST_ICON * 0.5, Vector2.ONE * GHOST_ICON), false)

## Held at a block's edge with a page that way: a green disc with a chevron where the page turns (C-784 P4).
class _EdgeArrow extends Control:
	var dir := 1
	func _init(d: int) -> void:
		dir = d
		size = Vector2(44, 44)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_level = true
		z_index = 9
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 16.0, UiPalette.primary(), true, -1.0, true)
		var s := float(dir)
		draw_polyline(PackedVector2Array([c + Vector2(-4 * s, -7), c + Vector2(4 * s, 0), c + Vector2(-4 * s, 7)]),
			UiTokens.COLOR_SURFACE_RAISED, 3.0, true)

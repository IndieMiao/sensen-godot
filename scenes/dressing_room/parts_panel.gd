extends Control
## The dressing room's sheet in UI v3 (C-108; C-85 page ②-A/B, owner-approved in Q-124; LOCK-22 lifted in C-82#19),
## with the shop in it since SEN-C-508 (SEN-C-502 scheme A, the owner's Q-816): the parts the player owns and those on
## sale share one grid. Part ids are internal values and never reach the screen.
##   sheet   `surface/paper` to the screen's foot, radius 20 at the top, a soft shadow upwards
##   band    the `surface/header` band, 60 high (SEN-C-615: the chips 8 clear of its top and foot, as Buy in the buy bar;
##           52 before): the hero object (72, C-86's hanger) out over its top edge at the left;
##           five tabs from x 96 to 12 from the right, Ø44 chips (white 55 %; the open one white with a 3 lime ring),
##           each a C-86 tab icon 22 (the open one in colour, the others desaturated and darker, C-I4). Hair, Outfits,
##           Shoes; Bags with Sling / Backpack / Shoulder / Waist; Accessories (Glasses until SEN-C-508; its icon the
##           necklace of the same art set, V-1782's broader icon) with Glasses / Masks / Headsets / Handheld. Each of
##           those is its own slot (Handheld: both hands), worn together. A sub-category shows only with a part the
##           player owns or one on sale; with two or more, a segmented row (UiSegmentTab) under the title picks one, and
##           the sheet stands at its most (300, `wants_tall`)
##   title   the open tab's name (Hair, Bags, …) 16 ExtraBold, 20 in, 6 under the band; at its right, with parts on
##           sale, the `Owned` switch (off: the grid shows what is on sale too; on: only the player's own)
##   grid    Ø72 round cells, four to a row 12 apart (rows 14 apart), 18 in: the part's rendered thumbnail on
##           #ECEBE5, its name in 12 Bold under it; the worn one white with a 3 lime ring and its name in deep green
##           ExtraBold; while it loads, a lime arc turns on it over the dimmed thumbnail (②-B). The player's own parts
##           come first, then those on sale: a white price tag (coin + price, 12 ExtraBold) over the circle's foot,
##           deep orange digits when the coins fall short (still free to try on). An effect part (the pack's tier 1)
##           has a gold ✦ badge at its top right and a gold edge inside its circle, its price in gold. Just bought, the
##           tag turns to a lime tick and fades out after a second (SEN-C-502 c)
## Motion (② 动效): the sheet rises 40 and fades in over 260 (cubic out), the hero object drops in from 12 lower at
## ×0.6 after 80 (M-06, 320 back out); a tab switch slides the grid 16 in the switch's direction as it fades in (M-09,
## 120); choosing a part grows its ring in (M-03, 120); cells press with M-01.

signal selection_failed(message: String)
signal selection_started
## Only when the player taps a tab or a sub-category: setup()'s first one and direct calls from tests or previews do
## not emit it — the room should open on the whole figure, not zoomed on the head. The sub-category's first slot.
signal slot_changed(slot: StringName)
## A part was put on (or the slot emptied, part "") by a tap on a cell.
signal part_chosen(slot: StringName, part_id: String)
## The sheet wants another height (a tab with or without its sub-category row).
signal layout_changed

const WardrobeShop = preload("res://modules/avatar/wardrobe_shop.gd")

const HERO := 72.0
const HERO_LEFT := 12.0
const HERO_OVER := 34.0
const TABS_LEFT := 96.0
const TABS_RIGHT := 12.0
const CHIP := 44.0
const CHIP_RING := 3.0
const CHIP_ICON := 22.0
## SEN-C-615 (the owner's C-611#4): the tab chips stand 8 clear of the band's top and foot, like Buy (44) in the buy
## bar (60, 8 over and under it); the band grows to hold them. The sheet keeps its height, so its grid starts 8 lower.
const TAB_PAD := 8.0
const BAND_H := CHIP + TAB_PAD * 2.0
const TITLE_TOP := 6.0          # under the band
const GRID_TOP := 34.0          # under the band
const SUBS_H := 34.0            # the sub-category row (UiSegmentTab's track)
const SUBS_GAP := 10.0          # its foot → the grid
const GRID_SIDE := 18.0
const CELL := 72.0
const CELL_GAP_X := 12.0
const CELL_GAP_Y := 14.0
const CELL_LABEL_GAP := 4.0
const CELL_RING := 3.0
const COLUMNS := 4
## The cell's thumbnail box inside the circle (the design's 56 × 46, kept square for the renders: 52).
const THUMB := 52.0
const SHEET_SHADOW := Color(0.102, 0.078, 0.039, 0.18)
const SLOT_TINT := Color("ECEBE5")
const SELECTED_INK := Color("3F5A12")
const CHIP_IDLE := Color(1, 1, 1, 0.55)
## SEN-C-502 c: the price tag and the effect part's gold.
const TAG_H := 18.0
const TAG_ICON := 12.0
const TAG_FONT := 12
const GOLD := UiTokens.COLOR_GOLD_DEEP
const GOLD_INK := UiTokens.COLOR_GOLD_INK
## `深橙`: the price of a part the coins fall short of.
const SHORT_INK := Color("C45A12")
const BADGE := 18.0
const ICON_NONE := preload("res://assets/ui/icons/none.svg")
const HERO_ART := preload("res://assets/ui/v3/hero/hero_dressing.png")
const ACCESSORIES_ART := preload("res://assets/ui/v3/items/icon_item_copper_necklace.png")
const CHECK_ICON := preload("res://assets/ui/kit_icons/check.svg")
const _DESATURATE := preload("res://scenes/dressing_room/tab_icon.gdshader")

## The five tabs and their sub-categories (SEN-C-502 c). `icon`: a C-86 tab icon by name, or `art` a texture.
const TABS := [
	{key = &"hair", label = "Hair", icon = "dress_hair", subs = [{label = "Hair", slots = [&"hairHat"]}]},
	{key = &"outfits", label = "Outfits", icon = "dress_cloth", subs = [{label = "Outfits", slots = [&"cloth"]}]},
	{key = &"shoes", label = "Shoes", icon = "dress_shoes", subs = [{label = "Shoes", slots = [&"shoes"]}]},
	{key = &"bags", label = "Bags", icon = "dress_bag", subs = [
		{label = "Sling", slots = [&"messengerBag"]},
		{label = "Backpack", slots = [&"backpack"]},
		{label = "Shoulder", slots = [&"shoulderBag"]},
		{label = "Waist", slots = [&"pocketBag"]}]},
	{key = &"accessories", label = "Accessories", icon = "", subs = [
		{label = "Glasses", slots = [&"glass"]},
		{label = "Masks", slots = [&"mask"]},
		{label = "Headsets", slots = [&"headset"]},
		{label = "Handheld", slots = [&"handleft", &"handright"]}]},
]

## The slot's tab name, as before SEN-C-508 (the Couldn't-load toast and the parts' fallback names use it).
const SLOT_LABELS := {
	&"hairHat": "Hair",
	&"cloth": "Outfits",
	&"shoes": "Shoes",
	&"messengerBag": "Bags",
	&"glass": "Glasses",
	&"backpack": "Backpack",
	&"shoulderBag": "Shoulder Bag",
	&"pocketBag": "Waist Bag",
	&"mask": "Mask",
	&"headset": "Headset",
	&"handleft": "Handheld",
	&"handright": "Handheld",
}
## An on-demand pack part has no name yet (SEN-C-502 known gap 1; names and prices by SEN-C-503, the copy by PM under
## SEN-C-45): `<noun> <n>`, n its place among the slot's pack parts — the same part keeps the same name.
const PACK_NOUNS := {
	&"hairHat": "Hair", &"cloth": "Outfit", &"shoes": "Shoes", &"messengerBag": "Sling", &"backpack": "Backpack",
	&"shoulderBag": "Shoulder Bag", &"pocketBag": "Waist Bag", &"glass": "Glasses", &"mask": "Mask",
	&"headset": "Headset", &"handleft": "Handheld", &"handright": "Handheld",
}

const PART_LABELS := {
	"hairhat0": "Silver Crop",
	"hairhat20": "Playful Hood",
	"hairhat41": "Chestnut Long",
	"hairhat43": "Blonde Bob",
	"hairhat51": "Straw Bucket",
	"hairhat70": "Propeller Cap",
	"cloth0": "Mint Casual",
	"cloth1": "Cream Suit",
	"cloth1_1": "Blue Stripe",
	"cloth11": "Garden Apron",
	"cloth28": "Navy Utility",
	"cloth42": "Blue Overalls",
	"shoes0": "Gray Sneakers",
	"shoes1": "Cream Loafers",
	"shoes2": "Coral Sneakers",
	# A cell's name line is 72 + 12 wide at 12 Bold (about 14 characters); a longer name cuts with …. Keep new names
	# within 14 characters.
	"shoes3": "Black Runners",
	"shoes4": "Graffiti Tops",
	"shoes5": "Sand Boots",
	"messengerbag1": "Coral Satchel",
	"messengerbag2": "Court Sling",
	"messengerbag3": "Explorer Kit",
	"messengerbag4": "Playful Pack",
	"glass0": "Classic Black",
	"glass1": "Minimal Square",
	"glass3": "Gold Rounds",
	"glass5": "Lime Frames",
	"glass8": "Sharp Shades",
}

var rig: AvatarRig
var thumbnailer: PartThumbnailer
## SEN-C-508: the shop (wardrobe_shop.gd); null: only the parts the player owns, no prices.
var shop: RefCounted: set = set_shop
## The open sub-category's first slot (the camera frames by it).
var current_slot: StringName = &""
## The open tab's key, and the sub-category open in each tab (key -> index into TABS[i].subs).
var current_tab: StringName = &""
var _sub_of: Dictionary = {}
## `Owned` on: only the player's own parts.
var owned_only := false
var sheet: Panel
var band: Panel
var hero: TextureRect
var tabs: Control
var title: Label
var owned_toggle: Button
var subs: UiSegmentTab
var scroll: ScrollContainer
var grid: GridContainer
var _interaction_enabled := true
var _compact := false
var _tab_buttons: Dictionary = {}
var _choice_buttons: Dictionary = {}
var _slot_order: Array[StringName] = []
## The open tab's visible sub-categories (indices into its TABS subs).
var _visible_subs: Array[int] = []
## Bumped by every _show_slot; a thumbnail arriving late checks it is still for the slot on screen, or a quick run
## of tab taps would put the last slot's pictures on the new buttons.
var _slot_generation := 0
## The slot's cells were just made: its worn cell shows its ring at once, without M-03.
var _first_state := true
## slot -> the slot's on-demand pack parts (catalogue order), read once.
static var _pack_parts: Dictionary = {}

func _init() -> void:
	name = "Drawer"
	mouse_filter = Control.MOUSE_FILTER_STOP
	sheet = Panel.new()
	sheet.name = "Sheet"
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = UiTokens.COLOR_SURFACE_PAPER
	box.corner_radius_top_left = UiTokens.RADIUS_XL
	box.corner_radius_top_right = UiTokens.RADIUS_XL
	box.shadow_color = SHEET_SHADOW
	box.shadow_size = 24
	box.shadow_offset = Vector2(0, -6)
	box.anti_aliasing = true
	sheet.add_theme_stylebox_override(&"panel", box)
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(sheet)
	band = Panel.new()
	band.name = "Band"
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bb := StyleBoxFlat.new()
	bb.bg_color = UiTokens.COLOR_SURFACE_HEADER
	bb.corner_radius_top_left = UiTokens.RADIUS_XL
	bb.corner_radius_top_right = UiTokens.RADIUS_XL
	bb.anti_aliasing = true
	band.add_theme_stylebox_override(&"panel", bb)
	band.set_anchors_preset(Control.PRESET_TOP_WIDE)
	band.offset_bottom = BAND_H
	add_child(band)
	title = UiKit.label("", UiTokens.STYLE_TYPE_HEADLINE)
	title.name = "SlotTitle"
	title.position = Vector2(20, BAND_H + TITLE_TOP)
	add_child(title)
	owned_toggle = _OwnedToggle.new()
	owned_toggle.name = "OwnedToggle"
	owned_toggle.visible = false
	owned_toggle.toggled.connect(_on_owned_toggled)
	add_child(owned_toggle)
	scroll = TouchScrollContainer.new()
	scroll.name = "PartsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_top = BAND_H + GRID_TOP - CELL_RING   # the worn cell's ring is not cut at the top
	add_child(scroll)
	var pad := MarginContainer.new()
	pad.name = "GridPad"
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override(&"margin_left", int(GRID_SIDE))
	pad.add_theme_constant_override(&"margin_right", int(GRID_SIDE))
	pad.add_theme_constant_override(&"margin_top", int(CELL_RING))
	pad.add_theme_constant_override(&"margin_bottom", int(UiTokens.SPACE_PAGE))
	scroll.add_child(pad)
	grid = GridContainer.new()
	grid.name = "PartsGrid"
	grid.columns = COLUMNS
	grid.mouse_filter = Control.MOUSE_FILTER_PASS
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override(&"h_separation", int(CELL_GAP_X))
	grid.add_theme_constant_override(&"v_separation", int(CELL_GAP_Y))
	pad.add_child(grid)
	tabs = Control.new()
	tabs.name = "SlotTabs"
	tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tabs.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tabs.offset_left = TABS_LEFT
	tabs.offset_right = -TABS_RIGHT
	tabs.offset_top = (BAND_H - CHIP) * 0.5
	tabs.offset_bottom = tabs.offset_top + CHIP
	tabs.resized.connect(_place_tabs)
	add_child(tabs)
	hero = UiKit.icon(HERO_ART, HERO)
	hero.name = "Hero"
	hero.position = Vector2(HERO_LEFT, -HERO_OVER)
	hero.size = Vector2(HERO, HERO)
	add_child(hero)
	resized.connect(_fit_columns)
	resized.connect(_place_owned_toggle)

func setup(p_rig: AvatarRig) -> void:
	rig = p_rig
	for c in tabs.get_children():
		tabs.remove_child(c)
		c.queue_free()
	_tab_buttons.clear()
	_slot_order.clear()
	for tab in TABS:
		var art: Texture2D = ACCESSORIES_ART if str(tab.icon).is_empty() else UiArt.color(str(tab.icon))
		var chip := _SlotChip.new(art, _DESATURATE)
		chip.name = "Tab_" + String(tab.key)
		chip.tooltip_text = str(tab.label)
		chip.pressed.connect(_show_tab.bind(tab.key, true))
		tabs.add_child(chip)
		_tab_buttons[tab.key] = chip
		for sub in tab.subs:
			for slot in sub.slots: _slot_order.append(slot)
	_place_tabs()
	rig.slot_applied.connect(_on_slot_applied)
	rig.part_load_failed.connect(_on_part_load_failed)
	rig.busy_changed.connect(_on_busy_changed)
	if Avatar.loader != null and not Avatar.loader.pack_ready.is_connected(_on_pack_ready):
		Avatar.loader.pack_ready.connect(_on_pack_ready)
	_show_tab(TABS[0].key)

func set_shop(v: RefCounted) -> void:
	if shop != null and shop.changed.is_connected(_on_shop_changed): shop.changed.disconnect(_on_shop_changed)
	shop = v
	if shop != null: shop.changed.connect(_on_shop_changed)

## The shop's answer came (or changed): the open tab drawn again, where the player was in it.
func _on_shop_changed() -> void:
	if rig == null or current_tab == &"" or not is_inside_tree(): return
	var keep := scroll.scroll_vertical
	_show_tab(current_tab, false, true)
	scroll.set_deferred(&"scroll_vertical", keep)

## ② 动效 1: the sheet rises 40 and fades in (260, cubic out); the hero object drops in after 80 (M-06).
func play_enter() -> void:
	if UiMotion.reduced:
		modulate.a = 0.0
		UiMotion.tween(self, UiTokens.MOTION_EASING_LINEAR).tween_property(self, "modulate:a", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
		return
	var rest := position.y
	position.y = rest + 40.0
	modulate.a = 0.0
	var tw := UiMotion.tween(self, UiTokens.MOTION_EASING_STANDARD)
	tw.tween_property(self, "position:y", rest, UiMotion.secs(UiTokens.MOTION_DURATION_MODERATE_MS))
	tw.parallel().tween_property(self, "modulate:a", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_MODERATE_MS))
	hero.pivot_offset = Vector2(HERO * 0.5, HERO)
	hero.scale = Vector2.ONE * 0.6
	hero.position.y = -HERO_OVER + 12.0
	var hw := UiMotion.tween(hero, UiTokens.MOTION_EASING_POP)
	hw.tween_interval(UiMotion.secs(80))
	hw.tween_property(hero, "scale", Vector2.ONE, UiMotion.secs(UiTokens.MOTION_DURATION_EMPHASIS_MS))
	hw.parallel().tween_property(hero, "position:y", -HERO_OVER, UiMotion.secs(UiTokens.MOTION_DURATION_EMPHASIS_MS))

func set_interaction_enabled(enabled: bool) -> void:
	_interaction_enabled = enabled
	owned_toggle.disabled = not enabled
	if subs != null:
		for b in subs.tabs(): b.disabled = not enabled
	_refresh_state()

## Shorter screens: nothing changes in the cells (they stay Ø72); the sheet is shorter and its grid scrolls sooner.
func set_compact(compact: bool) -> void:
	_compact = compact

func refresh() -> void:
	_refresh_state()

## The open tab has its sub-category row: the sheet stands at its most (SEN-C-502 c: 300, the room's SHEET_MAX).
func wants_tall() -> bool:
	return _visible_subs.size() > 1

## Every slot the player can open now: each tab's visible sub-categories' slots.
func visible_slot_names() -> Array[StringName]:
	var result: Array[StringName] = []
	for tab in TABS:
		for i in _subs_shown(tab):
			for slot in tab.subs[i].slots: result.append(slot)
	return result

func choice_buttons() -> Dictionary: return _choice_buttons

## The cells' gaps share the width left on a wider screen, four to a row at least 12 apart.
func _fit_columns() -> void:
	var inner := size.x - GRID_SIDE * 2.0
	var gap := maxf(CELL_GAP_X, floorf((inner - CELL * COLUMNS) / float(COLUMNS - 1)))
	grid.add_theme_constant_override(&"h_separation", int(gap))

func _place_tabs() -> void:
	var n := tabs.get_child_count()
	if n == 0: return
	var w := tabs.size.x
	var step := (w - CHIP) / float(maxi(1, n - 1)) if n > 1 else 0.0
	for i in n:
		var chip := tabs.get_child(i) as Control
		chip.size = Vector2(CHIP, CHIP)
		chip.position = Vector2(roundf(step * i) if n > 1 else (w - CHIP) * 0.5, 0.0)

## `Owned` at the title row's right, 18 in (its 28 pill centred on the title; 44 to touch).
func _place_owned_toggle() -> void:
	var s := owned_toggle.custom_minimum_size
	owned_toggle.size = s
	var title_mid := BAND_H + TITLE_TOP + maxf(title.size.y, 22.0) * 0.5
	owned_toggle.position = Vector2(size.x - GRID_SIDE - s.x + _OwnedToggle.INSET, title_mid - s.y * 0.5)

func _tab_def(key: StringName) -> Dictionary:
	for tab in TABS:
		if tab.key == key: return tab
	return {}

## The tab and sub-category holding `slot` ([key, index]), or [&"", -1].
func _where(slot: StringName) -> Array:
	for tab in TABS:
		for i in tab.subs.size():
			if slot in tab.subs[i].slots: return [tab.key, i]
	return [&"", -1]

## The tab's sub-categories that show: one with a part the player owns or one on sale (SEN-C-502 c). The first always
## shows, so a tab never opens empty.
func _subs_shown(tab: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for i in tab.subs.size():
		if i == 0 or _has_choices(tab.subs[i]): out.append(i)
	return out

func _has_choices(sub: Dictionary) -> bool:
	for slot in sub.slots:
		if not Avatar.catalog.parts_for_slot(slot).is_empty(): return true
		for meta in pack_parts(slot):
			if _owns(meta.id) or _on_sale(meta.id): return true
		if rig != null and not String(rig.desired_part(slot)).is_empty(): return true
	return false

## Opens the tab and sub-category holding `slot` (tests, previews; a tap on a tab goes through _show_tab).
func _show_slot(slot: StringName, user_initiated := false) -> void:
	var at := _where(slot)
	if at[0] == &"": return
	_sub_of[at[0]] = at[1]
	_show_tab(at[0], user_initiated)

func _show_tab(key: StringName, user_initiated := false, redraw := false) -> void:
	var tab := _tab_def(key)
	if tab.is_empty(): return
	var previous := current_tab
	current_tab = key
	var was_tall := wants_tall()
	_visible_subs = _subs_shown(tab)
	var sub_index: int = _sub_of.get(key, 0)
	if not sub_index in _visible_subs: sub_index = _visible_subs[0]
	_sub_of[key] = sub_index
	title.text = str(tab.label)
	title.size = title.get_minimum_size()
	_build_subs()
	_open_sub(sub_index, user_initiated, redraw)
	if user_initiated and previous != &"" and previous != key:
		_slide_grid(TABS.find(tab) > TABS.find(_tab_def(previous)))
	if was_tall != wants_tall(): layout_changed.emit()

## The sub-category row for the open tab: shown with two or more sub-categories.
func _build_subs() -> void:
	if subs != null:
		remove_child(subs)
		subs.queue_free()
		subs = null
	var tab := _tab_def(current_tab)
	var on_sale: bool = shop != null and shop.has_parcel() and not shop.prices.is_empty()
	owned_toggle.visible = on_sale
	_place_owned_toggle()
	var top := BAND_H + GRID_TOP - CELL_RING
	if _visible_subs.size() > 1:
		var labels: Array = []
		for i in _visible_subs: labels.append(str(tab.subs[i].label))
		subs = UiSegmentTab.new(labels, _visible_subs.find(int(_sub_of[current_tab])))
		subs.name = "SubTabs"
		subs.position = Vector2(GRID_SIDE, BAND_H + GRID_TOP)
		subs.size = Vector2(maxf(0.0, size.x - GRID_SIDE * 2.0), SUBS_H)
		subs.set_anchors_preset(Control.PRESET_TOP_WIDE, true)
		subs.offset_left = GRID_SIDE
		subs.offset_right = -GRID_SIDE
		subs.offset_top = BAND_H + GRID_TOP
		subs.offset_bottom = BAND_H + GRID_TOP + SUBS_H
		for b in subs.tabs():
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.disabled = not _interaction_enabled
		subs.changed.connect(func(i: int): _open_sub(_visible_subs[i], true))
		add_child(subs)
		top = BAND_H + GRID_TOP + SUBS_H + SUBS_GAP - CELL_RING
	scroll.offset_top = top

## The sub-category's cells: the player's own parts first (the builtin ones in the catalogue's order, then the bought
## ones), then those on sale unless `Owned` is on; a part worn but neither (a tester's outfit) still shows, so the
## worn ring is never lost. An optional slot starts with its `None`.
func _open_sub(index: int, user_initiated := false, redraw := false) -> void:
	var tab := _tab_def(current_tab)
	var sub: Dictionary = tab.subs[index]
	var previous_slot := current_slot
	_sub_of[current_tab] = index
	current_slot = sub.slots[0]
	if subs != null and subs.selected != _visible_subs.find(index): subs.selected = _visible_subs.find(index)
	if user_initiated: slot_changed.emit(current_slot)
	for c in grid.get_children():
		grid.remove_child(c)
		c.queue_free()
	_choice_buttons.clear()
	_first_state = true
	_slot_generation += 1
	var optional := true
	for slot in sub.slots:
		var def := Avatar.slot_table.slot(slot)
		if def != null and def.required: optional = false
	if optional: _add_choice(sub.slots[0], "", _none_label(sub.slots[0]))
	for row in choices(sub):
		_add_choice(row.slot, row.id, part_label(row.slot, row.id))
	_refresh_state()
	if not redraw: scroll.scroll_vertical = 0
	if user_initiated and previous_slot != current_slot and _where(previous_slot)[0] == current_tab:
		_slide_grid(_slot_order.find(current_slot) > _slot_order.find(previous_slot))
	_fill_thumbnails(_slot_generation)

## [{slot, id}] for the sub-category's cells (None aside), in the order they show.
func choices(sub: Dictionary) -> Array:
	var own: Array = []
	var sale: Array = []
	var seen := {}
	for slot in sub.slots:
		for meta in Avatar.catalog.parts_for_slot(slot):
			own.append({slot = slot, id = meta.id})
			seen[meta.id] = true
	for slot in sub.slots:
		for meta in pack_parts(slot):
			if _owns(meta.id):
				own.append({slot = slot, id = meta.id})
				seen[meta.id] = true
			elif _on_sale(meta.id) and not owned_only:
				sale.append({slot = slot, id = meta.id})
				seen[meta.id] = true
	var out := own + sale
	if rig != null:
		for slot in sub.slots:
			var worn := String(rig.desired_part(slot))
			if not worn.is_empty() and not seen.has(worn): out.append({slot = slot, id = worn})
	return out

func _owns(id: String) -> bool:
	return shop.owns(id) if shop != null else Avatar.owns_part(id)

func _on_sale(id: String) -> bool:
	return shop != null and shop.on_sale(id)

## The slot's on-demand pack parts in the catalogue's order (SEN-C-429: unreleased, out of every pool).
static func pack_parts(slot: StringName) -> Array:
	if _pack_parts.is_empty() and Avatar.catalog != null:
		for id in Avatar.catalog.all_ids():
			var meta: PartCatalog.AvatarPartMeta = Avatar.catalog.part(id)
			if meta == null or not meta.unreleased: continue
			if not _pack_parts.has(meta.slot): _pack_parts[meta.slot] = []
			_pack_parts[meta.slot].append(meta)
		_pack_parts[&""] = []   # read once, even with no pack parts at all
	return _pack_parts.get(slot, [])

func _on_owned_toggled(on: bool) -> void:
	owned_only = on
	if current_tab != &"": _open_sub(int(_sub_of[current_tab]), false)
	if not UiMotion.reduced:   # M-09: the grid fades in again (120)
		var pad := grid.get_parent() as Control
		pad.modulate.a = 0.0
		UiMotion.tween(pad, UiTokens.MOTION_EASING_STANDARD).tween_property(pad, "modulate:a", 1.0,
			UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))

## M-09 (tabs): the new grid comes 16 in from the side the switch went towards and fades in, 120. The pad's side
## margins move, not the grid: the pad lays the grid out and would put it back (a moved grid stayed 18 off, SEN-C-508).
func _slide_grid(forward: bool) -> void:
	if UiMotion.reduced: return
	var pad := grid.get_parent() as MarginContainer
	var from := 16.0 if forward else -16.0
	pad.modulate.a = 0.0
	var tw := UiMotion.tween(pad, UiTokens.MOTION_EASING_STANDARD)
	tw.tween_method(func(t: float):
		pad.modulate.a = t
		var dx := roundi((1.0 - t) * from)
		pad.add_theme_constant_override(&"margin_left", int(GRID_SIDE) + dx)
		pad.add_theme_constant_override(&"margin_right", int(GRID_SIDE) - dx), 0.0, 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))

func _add_choice(slot: StringName, part_id: String, label: String) -> void:
	var cell := _PartCell.new(label)
	cell.focus_mode = Control.FOCUS_NONE
	# A short press is the cell's; a drag goes on to the ScrollContainer.
	cell.mouse_filter = Control.MOUSE_FILTER_PASS
	cell.tooltip_text = label
	if part_id.is_empty():
		cell.thumb = ICON_NONE
		cell.none = true
	else:
		cell.effect = WardrobeShop.is_effect(part_id)
	cell.set_meta(&"part_id", part_id)
	cell.set_meta(&"slot", slot)
	cell.pressed.connect(_select_part.bind(slot, part_id))
	grid.add_child(cell)
	_choice_buttons[part_id] = cell

## Renders the thumbnails one by one and fills them in. Serial on purpose: one SubViewport is shared, and one part a
## frame keeps the frame time in hand (a slot opened for the first time fills in over a few frames). An on-demand
## part whose pack is not here yet is asked for (PartLoader.fetch) and drawn once its pack comes (_on_pack_ready).
func _fill_thumbnails(generation: int) -> void:
	if thumbnailer == null:
		return
	for part_id in _choice_buttons.keys():
		if part_id.is_empty():
			continue
		var cell := _choice_buttons.get(part_id) as _PartCell
		if not is_instance_valid(cell) or cell.thumb != null:
			continue
		if Avatar.loader != null and not Avatar.loader.is_available(part_id):
			Avatar.loader.fetch(part_id)
			continue
		var texture: Texture2D = await thumbnailer.thumbnail(part_id)
		# The player may have switched slots meanwhile: then this batch is dropped.
		if generation != _slot_generation or not is_inside_tree():
			return
		cell = _choice_buttons.get(part_id) as _PartCell
		if texture != null and is_instance_valid(cell):
			cell.thumb = texture

func _on_pack_ready(_pack: String) -> void:
	if is_inside_tree(): _fill_thumbnails(_slot_generation)

func _select_part(slot: StringName, part_id: String) -> void:
	if not _interaction_enabled or rig == null:
		return
	selection_started.emit()
	if part_id.is_empty():
		var sub: Dictionary = _tab_def(current_tab).subs[int(_sub_of[current_tab])]
		for s in sub.slots: rig.unequip(s)
	else:
		rig.equip(slot, part_id)
	_refresh_state()
	part_chosen.emit(slot, part_id)

func _refresh_state() -> void:
	for key in _tab_buttons:
		var chip := _tab_buttons[key] as _SlotChip
		chip.disabled = not _interaction_enabled
		chip.selected = key == current_tab
	if rig == null or current_slot == &"":
		return
	var loading := rig.is_busy()
	var coins: int = shop.coins if shop != null else -1
	for part_id in _choice_buttons:
		var cell := _choice_buttons[part_id] as _PartCell
		cell.disabled = not _interaction_enabled
		var slot: StringName = cell.get_meta(&"slot")
		var on: bool
		if part_id.is_empty():
			on = true
			var sub: Dictionary = _tab_def(current_tab).subs[int(_sub_of[current_tab])]
			for s in sub.slots: on = on and String(rig.desired_part(s)).is_empty()
		else:
			on = part_id == rig.desired_part(slot)
		cell.loading = on and loading and not part_id.is_empty()
		if on != cell.worn: cell.select(on, on and not _first_state)
		var price: int = shop.price(part_id) if _on_sale(part_id) else 0
		cell.set_price(price, price > 0 and coins >= 0 and coins < price)
	_first_state = false
	# The `Selected: X` line is gone for good: the worn cell has its ring, the figure wears it, and a busy Done shows
	# its three dots.

## Just bought (SEN-C-502 c): the cell's tag turns to a lime tick, then fades out after a second.
func mark_bought(part_id: String) -> void:
	var cell := _choice_buttons.get(part_id) as _PartCell
	if is_instance_valid(cell): cell.show_bought()

func _on_slot_applied(_slot: StringName, _part_id: String) -> void:
	_refresh_state()

func _on_busy_changed(_busy: bool) -> void:
	_refresh_state()

func _on_part_load_failed(slot: StringName, part_id: String, _err: int) -> void:
	var label := part_label(slot, part_id)
	selection_failed.emit(L10n.format_text("Couldn't load %s. Previous look kept.", label))
	# AvatarRig rolls `desired` back only after the signal; read the final target on the next frame.
	call_deferred("_refresh_state")

func _slot_label(slot: StringName) -> String:
	return String(SLOT_LABELS.get(slot, L10n.text("Other")))

## The name a part shows under its cell, in the bar and the dialogs: the authored ones (PART_LABELS), a builtin
## part's `<tab> Style <n>`, an on-demand pack part's `<noun> <n>`.
static func part_label(slot: StringName, part_id: String) -> String:
	if PART_LABELS.has(part_id): return String(PART_LABELS[part_id])
	var meta: PartCatalog.AvatarPartMeta = Avatar.catalog.part(part_id) if Avatar.catalog != null else null
	if meta != null and meta.unreleased:
		var n := pack_parts(meta.slot).find(meta) + 1
		return "%s %d" % [String(PACK_NOUNS.get(meta.slot, "Style")), maxi(n, 1)]
	var index := -1
	var parts: Array = Avatar.catalog.parts_for_slot(slot) if Avatar.catalog != null else []
	for i in parts.size():
		if parts[i].id == part_id:
			index = i
			break
	return L10n.format_text("%s Style %d", [String(SLOT_LABELS.get(slot, L10n.text("Other"))), maxi(index + 1, 1)])

static func _none_label(slot: StringName) -> String:
	match slot:
		&"glass":
			return L10n.text("No Glasses")
		&"messengerBag":
			return L10n.text("No Bag")
		_:
			return L10n.text("None")

## A slot tab: a Ø44 chip on the band, white 55 % with the icon desaturated and darker (C-I4); the open one white,
## its icon in colour, a 3 `action/primary` ring round it. Presses with M-01; selecting plays M-03 (120).
class _SlotChip extends Button:
	var selected := false: set = set_selected
	var _icon: TextureRect
	var _ring := 0.0

	func _init(tex: Texture2D, shader: Shader) -> void:
		focus_mode = Control.FOCUS_NONE
		flat = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(CHIP, CHIP)
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		_icon = UiKit.icon(tex, CHIP_ICON)
		_icon.name = "Icon"
		_icon.position = Vector2.ONE * (CHIP - CHIP_ICON) * 0.5
		_icon.size = Vector2.ONE * CHIP_ICON
		_icon.pivot_offset = _icon.size * 0.5
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter(&"amount", 1.0)
		_icon.material = m
		add_child(_icon)
		UiMotion.press_feedback(self)

	func set_selected(v: bool) -> void:
		if v == selected and is_inside_tree(): return
		selected = v
		(_icon.material as ShaderMaterial).set_shader_parameter(&"amount", 0.0 if v else 1.0)
		if not is_inside_tree() or UiMotion.reduced:
			_ring = 1.0 if v else 0.0
			queue_redraw()
			return
		var tw := UiMotion.tween(self, UiTokens.MOTION_EASING_STANDARD if v else UiTokens.MOTION_EASING_EXIT)
		tw.tween_method(func(t: float):
			_ring = t
			queue_redraw(), _ring, 1.0 if v else 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
		if v:
			var pop := UiMotion.tween(_icon, UiTokens.MOTION_EASING_POP)
			pop.tween_property(_icon, "scale", Vector2.ONE * 1.06, UiMotion.secs(60))
			pop.tween_property(_icon, "scale", Vector2.ONE, UiMotion.secs(60))

	func icon_rect() -> TextureRect: return _icon
	func ring() -> float: return _ring

	func _draw() -> void:
		var c := size * 0.5
		var r := CHIP * 0.5
		draw_circle(c, r, CHIP_IDLE.lerp(Color.WHITE, _ring), true, -1.0, true)
		if _ring > 0.0:
			var ring_col := UiTokens.COLOR_ACTION_PRIMARY
			ring_col.a *= _ring
			draw_arc(c, r + CHIP_RING * 0.5, 0.0, TAU, 48, ring_col, CHIP_RING, true)

## A part: the Ø72 circle (#ECEBE5; worn: white with a 3 lime ring) with the thumbnail, the name under it in 12 Bold
## (worn: deep green ExtraBold), … when it does not fit. `loading`: the thumbnail at 45 % and a lime arc turning on it.
## SEN-C-508 (SEN-C-502 c): `price` > 0 draws the white price tag over the circle's foot (coin + price, 12 ExtraBold;
## gold for an effect part, deep orange when `short`); `effect` the gold ✦ badge at the top right and a gold edge inside
## the circle; show_bought() turns the tag to a lime tick, which fades out after a second.
class _PartCell extends Button:
	var thumb: Texture2D: set = set_thumb
	var none := false
	var effect := false: set = set_effect
	var price := 0
	var short := false
	var _bought := 0.0   # the tick's opacity while it shows
	var loading := false: set = set_loading
	var worn := false
	var name_label: Label
	var _ring := 0.0
	var _spin := 0.0
	var _thumb_scale := 1.0

	func _init(label: String) -> void:
		flat = true
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		custom_minimum_size = Vector2(CELL, CELL + CELL_LABEL_GAP + 17.0)
		clip_contents = false
		name_label = UiKit.label(label, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
		name_label.name = "Name"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_label.position = Vector2(-CELL_GAP_X * 0.5, CELL + CELL_LABEL_GAP)
		name_label.size = Vector2(CELL + CELL_GAP_X, 17.0)
		name_label.clip_text = true
		add_child(name_label)
		button_down.connect(func(): UiMotion.press(self, true))
		button_up.connect(func(): UiMotion.press(self, false))

	func set_thumb(v: Texture2D) -> void:
		thumb = v
		queue_redraw()

	func set_effect(v: bool) -> void:
		effect = v
		queue_redraw()

	func set_price(p: int, is_short: bool) -> void:
		if p == price and is_short == short: return
		price = p
		short = is_short
		queue_redraw()

	func show_bought() -> void:
		price = 0
		_bought = 1.0
		queue_redraw()
		if not is_inside_tree(): return
		var tw := UiMotion.tween(self, UiTokens.MOTION_EASING_EXIT)
		tw.tween_interval(1.0)
		tw.tween_method(func(t: float):
			_bought = t
			queue_redraw(), 1.0, 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS))

	func bought_tick() -> float: return _bought

	func set_loading(v: bool) -> void:
		if v == loading: return
		loading = v
		set_process(v)
		queue_redraw()

	func _ready() -> void:
		set_process(loading)

	func _process(delta: float) -> void:
		_spin = fmod(_spin + delta * TAU / 0.6, TAU)   # one turn in 600 ms (② 动效 2), linear
		queue_redraw()

	## Worn or not; `animate` plays M-03 (the ring 0 → 1 and the thumbnail ×1.06, 120).
	func select(v: bool, animate: bool) -> void:
		worn = v
		name_label.add_theme_color_override(&"font_color", SELECTED_INK if v else UiTokens.COLOR_TEXT_SECONDARY)
		if v: name_label.add_theme_font_override(&"font", load("res://assets/ui/fonts/nunito_w800.tres"))
		else: name_label.remove_theme_font_override(&"font")
		if not animate or not is_inside_tree() or UiMotion.reduced:
			_ring = 1.0 if v else 0.0
			_thumb_scale = 1.0
			queue_redraw()
			return
		var tw := UiMotion.tween(self, UiTokens.MOTION_EASING_STANDARD if v else UiTokens.MOTION_EASING_EXIT)
		tw.tween_method(func(t: float):
			_ring = t
			_thumb_scale = 1.0 + 0.06 * t * (1.0 - t) * 4.0 if v else 1.0
			queue_redraw(), _ring, 1.0 if v else 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))

	func ring() -> float: return _ring

	func _draw() -> void:
		var c := Vector2(CELL * 0.5, CELL * 0.5)
		var r := CELL * 0.5
		draw_circle(c, r, SLOT_TINT.lerp(Color.WHITE, _ring), true, -1.0, true)
		if _ring > 0.0:
			var ring_col := UiTokens.COLOR_ACTION_PRIMARY
			ring_col.a *= _ring
			draw_arc(c, r + CELL_RING * 0.5, 0.0, TAU, 64, ring_col, CELL_RING, true)
		if thumb != null:
			var side := (THUMB * 0.62 if none else THUMB) * _thumb_scale
			var tint := Color(1, 1, 1, 0.45 if loading else 1.0)
			draw_texture_rect(thumb, Rect2(c - Vector2.ONE * side * 0.5, Vector2.ONE * side), false, tint)
		if effect:
			draw_arc(c, r - 1.5, 0.0, TAU, 64, GOLD, 1.5, true)
		if loading:
			draw_arc(c, 11.0, _spin, _spin + TAU * 0.62, 24, UiTokens.COLOR_ACTION_PRIMARY, 3.0, true)
		if price > 0:
			_draw_tag(c)
		elif _bought > 0.0:
			var tick_c := Vector2(c.x, CELL - TAG_H * 0.5 + 2.0)
			draw_circle(tick_c, TAG_H * 0.5 + 1.0, Color(1, 1, 1, _bought), true, -1.0, true)
			draw_circle(tick_c, TAG_H * 0.5 - 1.0, Color(UiTokens.COLOR_ACTION_PRIMARY, _bought), true, -1.0, true)
			draw_texture_rect(CHECK_ICON, Rect2(tick_c - Vector2.ONE * 6.0, Vector2.ONE * 12.0), false, Color(1, 1, 1, _bought))
		if effect:
			var bc := Vector2(CELL - BADGE * 0.5 - 1.0, BADGE * 0.5 + 1.0)
			draw_circle(bc, BADGE * 0.5 + 1.5, Color.WHITE, true, -1.0, true)
			draw_circle(bc, BADGE * 0.5, GOLD, true, -1.0, true)
			_draw_sparkle(bc, 5.5, Color.WHITE)

	## The price tag: a white pill centred on the circle's foot, a 12 coin and the price.
	func _draw_tag(c: Vector2) -> void:
		var font: Font = load("res://assets/ui/fonts/nunito_w800.tres")
		var text := str(price)
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_FONT).x
		var w := 6.0 + TAG_ICON + 3.0 + tw + 7.0
		var rect := Rect2(c.x - w * 0.5, CELL - TAG_H + 2.0, w, TAG_H)
		var box := StyleBoxFlat.new()
		box.bg_color = Color.WHITE
		box.set_corner_radius_all(int(TAG_H * 0.5))
		box.shadow_color = Color(0, 0, 0, 0.12)
		box.shadow_size = 2
		box.shadow_offset = Vector2(0, 1)
		box.anti_aliasing = true
		draw_style_box(box, rect)
		draw_texture_rect(UiArt.COIN, Rect2(rect.position + Vector2(6.0, (TAG_H - TAG_ICON) * 0.5), Vector2.ONE * TAG_ICON), false)
		var ink := SHORT_INK if short else (GOLD_INK if effect else UiTokens.COLOR_TEXT_PRIMARY)
		var baseline := rect.position.y + (TAG_H + font.get_ascent(TAG_FONT) - font.get_descent(TAG_FONT)) * 0.5
		draw_string(font, Vector2(rect.position.x + 6.0 + TAG_ICON + 3.0, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_FONT, ink)

	## ✦ : a four-point star.
	func _draw_sparkle(at: Vector2, r: float, col: Color) -> void:
		var k := r * 0.32
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(k, -k), at + Vector2(r, 0), at + Vector2(k, k),
			at + Vector2(0, r), at + Vector2(-k, k), at + Vector2(-r, 0), at + Vector2(-k, -k)]), col)

## `Owned` (SEN-C-502 A-1 ②): a 28 high white pill with a fine edge, a 14 ring and the word; on, the ring fills lime with
## a white tick and the pill takes the primary tint, the word deep green. 44 to touch. Toggles.
class _OwnedToggle extends Button:
	const H := 28.0
	const RING := 14.0
	const PAD_L := 8.0
	const PAD_R := 12.0
	const GAP := 6.0
	## The pill's right edge sits this far inside the toggle's box (its hit area is wider than the pill).
	const INSET := 0.0
	const WORD := "Owned"

	func _init() -> void:
		toggle_mode = true
		focus_mode = Control.FOCUS_NONE
		flat = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		text = ""   # the word is drawn in _draw (a Button's own text would set its width)
		tooltip_text = WORD
		var font: Font = load("res://assets/ui/fonts/nunito_w800.tres")
		var tw := font.get_string_size(L10n.text(WORD), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		custom_minimum_size = Vector2(ceilf(PAD_L + RING + GAP + tw + PAD_R), UiTokens.SIZE_TOUCH_MIN)
		toggled.connect(func(_on): queue_redraw())
		UiMotion.press_feedback(self)


	func _draw() -> void:
		var font: Font = load("res://assets/ui/fonts/nunito_w800.tres")
		var on := button_pressed
		var rect := Rect2(0, (size.y - H) * 0.5, size.x, H)
		var box := StyleBoxFlat.new()
		box.bg_color = UiTokens.COLOR_ACTION_PRIMARY_TINT if on else Color.WHITE
		box.border_color = UiTokens.COLOR_ACTION_PRIMARY if on else UiTokens.COLOR_BORDER
		box.set_border_width_all(1)
		box.set_corner_radius_all(int(H * 0.5))
		box.anti_aliasing = true
		draw_style_box(box, rect)
		var rc := Vector2(PAD_L + RING * 0.5, size.y * 0.5)
		if on:
			draw_circle(rc, RING * 0.5, UiTokens.COLOR_ACTION_PRIMARY, true, -1.0, true)
			draw_texture_rect(CHECK_ICON, Rect2(rc - Vector2.ONE * 5.0, Vector2.ONE * 10.0), false)
		else:
			draw_arc(rc, RING * 0.5 - 0.75, 0.0, TAU, 32, UiTokens.COLOR_ACTION_DISABLED_INK, 1.5, true)
		var ink := SELECTED_INK if on else UiTokens.COLOR_TEXT_SECONDARY
		var baseline := size.y * 0.5 + (font.get_ascent(12) - font.get_descent(12)) * 0.5
		draw_string(font, Vector2(PAD_L + RING + GAP, baseline), L10n.text(WORD), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)

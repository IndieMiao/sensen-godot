extends UiDrawer
## Scott's farm upgrade sheet (C-152): the main farm's HOME-1 (p0_home_panel.gd, Figma 482:152) rebuilt from the same
## kit pieces for the parcel's own save; the P0 sheet is not touched. Top to bottom: `Farm Lv1 → Lv2` · Needs (NEED-TILEs:
## each material the next level takes, then Coins) · What changes (Max Energy, and Wells on a level that adds one) · the
## Upgrade key with the first gap on it (LOCK-10: `Need 2 more Timber`, materials before coins as the server refuses) ·
## Close. At the top level: `Farm Lv5`, `Highest level for now`, no key.
## Numbers are the rules' (`farm_levels`, `energy.per_level`, assets/farm/data/dynamic_farm.json); the key only reports
## (`upgrade_requested`), the town sends `upgrade_farm`.
## C-186 (C-185 §3.4 / MS-17): while an upgrade is out the sheet holds its level (`hold`); on success hand_in() plays the
## three needs going in, the town shows the level-up card, and release() fades the next level in (120). A tap on the grey
## key shakes it and flashes the first short need's ring (MS-02); its toast is the town's, only when it differs from the key.
## C-704 (SEN-C-701 design v2 §3–4, owner SEN-Q-1125; LOCK-10 as it scopes it, dynamic farm only): the needs (still
## NEED-TILE L) in UiNeedGrid's four equal columns over the page's width (82 each), a name too wide for its column on its
## own line; short of materials or coins the key is a grey `Upgrade` (no gap written: the amber tile shows it, so the
## town has no toast for it); a tap on it shakes it and flashes the first short tile amber (UiHandInRow.refuse). The
## page, What changes, the full-width key at its foot and Close are unchanged.
## SEN-C-754 (the dynamic farm's batch 1, C-748 §4 R7, R10; LOCK-10 reused): the needs are the next level's goods (other
## skills' products; `@fish` one tile `Fish`, all fish counted), Timber and Stone, then a tile per skill level it asks
## (`Farming` have Lv / need Lv, the skill's icon), then Coins; the key stays C-704's grey `Upgrade` while any is short.
## What changes adds a row per skill the level opens (R6: `Cooking`, `Opens`); Max Energy +15 a level (R39).
## SEN-C-776 (R23, R29): wells are no level reward any more (no Wells row); a level that opens a land step has `Land +30`,
## `at Scott's` (the step this parcel's cap gives; copy for PM, C-45).

signal upgrade_requested

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const HEIGHT := 440.0
## SEN-C-754: more needs than one row of four (goods, Timber, Stone, skills, Coins) or more than two What changes rows
## make the sheet taller by a tile row / a change row each, so What changes stays on the page.
const TILE_ROW := 150.0
const CHANGE_ROW := 31.0
const TOP_HEIGHT := 200.0
const WELL := "well"
const ParcelSkills = preload("res://modules/dynamic_farm/parcel_skills.gd")
## SEN-C-754: a skill tile's id is SKILL_TILE + the skill; FISH_ANY's tile is `Fish`.
const SKILL_TILE := "skill:"
## Player-visible copy after P0's HOME-1, as PM finalised it on SEN-C-152#29 (C-45): no footer line under the key.
## SEN-C-754's `Fish` and `Opens` until PM finalises them.
const COPY := {"title": "Farm Lv%d → Lv%d", "top": "Farm Lv%d", "top_line": "Highest level for now", "needs": "Needs",
	"fish": "Fish", "opens": "Opens", "land": "Land +%d", "land_note": "at Scott's", "land_label": "Land",
	"changes": "What changes", "energy": "Max Energy %d", "wells": "Wells %d", "now": "now %d", "upgrade": "Upgrade",
	"short": "Need %d more %s", "coins": "Need %d more coins", "close": "Close",
	# C-186 level-up card rows (C-185 fig-06: `Max Energy  200 → 210`, `Wells  1 → 2`), the gift row `+1 Well Blueprint`.
	"energy_label": "Max Energy", "wells_label": "Wells", "change": "%d → %d", "gift": "+%d %s"}

var farm := {}
var title: Label
var subtitle: Label
var needs: VBoxContainer
var changes: VBoxContainer
var button: UiCommandButton
var _tiles: UiNeedGrid
var _rows: VBoxContainer
## C-186: an upgrade is out; refresh() keeps the farm but leaves the level drawn until release().
var hold := false

func _init(farm_: Dictionary) -> void:
	super(HEIGHT)
	pad = 16.0
	title = UiKit.label("", UiTokens.STYLE_C14_XB)
	title.name = "Title"
	body.add_child(title)
	subtitle = UiKit.label(COPY.top_line, UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	body.add_child(subtitle)
	needs = VBoxContainer.new()
	needs.name = "Needs"
	needs.add_theme_constant_override(&"separation", 10)
	_gap(needs, 4.0)
	needs.add_child(UiKit.label(COPY.needs, UiTokens.STYLE_C12_XB))
	_tiles = UiNeedTile.grid([])
	needs.add_child(_tiles)
	body.add_child(needs)
	changes = VBoxContainer.new()
	changes.name = "Changes"
	changes.add_theme_constant_override(&"separation", 6)
	_gap(changes, 12.0)
	changes.add_child(UiKit.label(COPY.changes, UiTokens.STYLE_C12_XB))
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 6)
	changes.add_child(_rows)
	body.add_child(changes)
	var room := Control.new()
	room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(room)
	button = UiCommandButton.new(COPY.upgrade)
	button.name = "Upgrade"
	button.sends = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.activated.connect(func(): upgrade_requested.emit())
	button.unavailable_pressed.connect(func(_r: String): refuse())
	body.add_child(button)
	_gap(body, 6.0)
	var close := UiDismissButton.new(COPY.close)
	close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	body.add_child(close)
	refresh(farm_)

## A toast sits over the key (q(16)), or at the foot at the top level.
func action_area() -> Control: return button if button != null and button.is_visible_in_tree() else null

## What the sheet shows for a farm (pure; tests read it): {title, top, tiles: [{id, name, have, need}],
## changes: [{icon, text, note}], reason}. `reason` is "" when the upgrade can go, else the key's grey words: short of a
## material or coins its own verb `Upgrade` (C-704: the gap is not written; the tiles show it).
static func model(rules: Dictionary, farm_: Dictionary) -> Dictionary:
	var level := ParcelFarm.farm_level(farm_)
	var next := ParcelFarm.next_level(rules, level)
	if next.is_empty(): return {"title": COPY.top % level, "top": true, "tiles": [], "changes": [], "reason": ""}
	var bag: Dictionary = farm_.get("bag", {})
	var tiles: Array = []
	for item: String in next.items:
		tiles.append({"id": item, "name": COPY.fish if item == ParcelFarm.FISH_ANY else ParcelItems.name_of(item),
			"have": ParcelFarm.level_item_have(rules, bag, item), "need": int(next.items[item])})
	for skill: String in next.get("skills", {}):
		tiles.append({"id": SKILL_TILE + skill, "name": ParcelSkills.NAMES.get(skill, skill), "have": ParcelSkills.level(rules, farm_, skill),
			"need": int(next.skills[skill])})
	tiles.append({"id": "coins", "name": "Coins", "have": int(farm_.get("coins", 0)), "need": int(next.coins)})
	var reason := COPY.upgrade if tiles.any(func(t: Dictionary): return int(t.have) < int(t.need)) else ""
	var probe := farm_.duplicate()
	probe.level = int(next.level)
	var energy_now := ParcelFarm.max_energy(rules, farm_)
	var energy_next := ParcelFarm.max_energy(rules, probe)
	var out_changes: Array = [{"icon": "energy", "text": COPY.energy % energy_next, "note": COPY.now % energy_now,
		"label": COPY.energy_label, "from": energy_now, "to": energy_next}]
	if rules.buildings.has(WELL):
		var wells_now := ParcelFarm.building_max(rules, WELL, level)
		var wells_next := ParcelFarm.building_max(rules, WELL, int(next.level))
		if wells_next > wells_now:
			out_changes.append({"icon": "water", "text": COPY.wells % wells_next, "note": COPY.now % wells_now,
				"label": COPY.wells_label, "from": wells_now, "to": wells_next})
	# SEN-C-776 (R29): the land step this level opens, bought at Scott's.
	var land: Dictionary = rules.get("land", {})
	if not land.is_empty():
		for offer: Dictionary in ParcelFarm.Land.offers(land, ParcelFarm.land_cap(rules, farm_)):
			if int(offer.level) == int(next.level) and int(offer.cells) > 0:
				out_changes.append({"icon": "field", "text": COPY.land % int(offer.cells), "note": COPY.land_note,
					"label": COPY.land_label, "value": "+%d" % int(offer.cells)})
	# SEN-C-754 (R6): the skills this level opens.
	for skill: String in ParcelSkills.SKILLS:
		if ParcelSkills.open_level(rules, skill) == int(next.level) and not rules.get("skills", {}).is_empty():
			out_changes.append({"icon": SKILL_TILE + skill, "text": ParcelSkills.NAMES[skill], "note": COPY.opens,
				"label": ParcelSkills.NAMES[skill], "value": COPY.opens})
	return {"title": COPY.title % [level, int(next.level)], "top": false, "tiles": tiles, "changes": out_changes, "reason": reason}

## New farm from the store: the tiles, the rows and the key follow it.
func refresh(farm_: Dictionary) -> void:
	farm = farm_
	if hold: return
	var m := model(ParcelFarm.rules(), farm)
	title.text = str(m.title)
	subtitle.visible = bool(m.top)
	needs.visible = not bool(m.top)
	changes.visible = not bool(m.top)
	button.visible = not bool(m.top)
	var rows := ceili(float((m.tiles as Array).size()) / float(UiNeedGrid.COLUMNS))
	height = TOP_HEIGHT if bool(m.top) else HEIGHT + TILE_ROW * maxi(0, rows - 1) + CHANGE_ROW * maxi(0, (m.changes as Array).size() - 2)
	for c in _tiles.get_children():
		_tiles.remove_child(c)
		c.queue_free()
	for t: Dictionary in m.tiles:
		var icon := UiArt.COIN if t.id == "coins" else icon_of(str(t.id))
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.L, icon)
		tile.name = ("Need_%s" % t.id).validate_node_name()
		_tiles.add_child(tile)
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	for c: Dictionary in m.changes: _rows.add_child(_change_row(c))
	button.reason = str(m.reason)

## The level-up card's rows for an upgrade from `farm_` (C-185 fig-06): each change `label  from → to` with its icon, then
## the level's gift (`+1 Well Blueprint`, its item icon), from the rules only.
static func level_rows(rules: Dictionary, farm_: Dictionary) -> Array:
	var m := model(rules, farm_)
	var out: Array = []
	for c: Dictionary in m.changes:
		out.append({"icon": icon_of(str(c.icon)), "label": str(c.get("label", "")),
			"value": str(c.value) if c.has("value") else COPY.change % [int(c.get("from", 0)), int(c.get("to", 0))]})
	return out

## A tile's or row's icon: a skill's (SKILL_TILE + skill), any fish's, P0's change icons (energy, water), else the item's.
static func icon_of(id: String) -> Texture2D:
	if id.begins_with(SKILL_TILE):
		var skill := id.substr(SKILL_TILE.length())
		return ParcelItems.icon_of(str(ParcelSkills.ICONS.get(skill, skill)))
	if id == ParcelFarm.FISH_ANY: return P0Logic.icon("fish")
	if id in ["energy", "water", "field"]: return P0Logic.icon(id)
	return ParcelItems.icon_of(id)

## MS-17: the needs go in left to right, `motion/stagger/reward` (60) apart, each ring and icon shrinking to 0.6 and fading
## (cubic in) within 200; all in ≤ 320. Returns how long that takes in ms (0 when reduced or nothing is drawn); the
## caller waits on its own clock, as the sheet may be closed (and its tiles freed) meanwhile.
func hand_in() -> float:
	var tiles: Array = []
	if _tiles != null: tiles = _tiles.get_children()
	if UiMotion.reduced or tiles.is_empty() or not is_inside_tree(): return 0.0
	var total := 0.0
	var i := 0
	for t in tiles:
		var tile := t as Control
		tile.pivot_offset = tile.size * 0.5
		var tw := UiMotion.tween(tile, UiTokens.MOTION_EASING_EXIT)
		var delay := UiTokens.MOTION_STAGGER_MS_REWARD * mini(i, 2)
		tw.tween_interval(UiKit.secs(delay))
		var ms := minf(UiTokens.MOTION_DURATION_BASE_MS, UiTokens.MOTION_DURATION_EMPHASIS_MS - delay)
		tw.tween_property(tile, ^"scale", Vector2.ONE * UiTokens.MOTION_SCALE_FLY_END, UiKit.secs(ms))
		tw.parallel().tween_property(tile, ^"modulate:a", 0.0, UiKit.secs(ms))
		total = maxf(total, delay + ms)
		i += 1
	return total

## The upgrade went through and its card closed: the next level, faded in over 120.
func release() -> void:
	hold = false
	refresh(farm)
	if UiMotion.reduced or not is_inside_tree(): return
	body.modulate.a = 0.0
	UiMotion.tween(body, UiTokens.MOTION_EASING_STANDARD).tween_property(body, ^"modulate:a", 1.0, UiKit.secs(UiTokens.MOTION_DURATION_FAST_MS))

## MS-02: the grey key shakes and the first short need flashes amber (120; C-704, no longer `action/danger`).
func refuse() -> void:
	UiHandInRow.refuse(button, _tiles.get_children())

## One What changes row, as HOME-1's: icon 16 · what (fills) · the value it replaces.
static func _change_row(c: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	row.custom_minimum_size = Vector2(0, 25)
	var icon := UiKit.icon(icon_of(str(c.icon)), 16)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var text := UiKit.label(str(c.text), UiTokens.STYLE_C12_XB)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(text)
	var note := UiKit.label(str(c.note), UiTokens.STYLE_C11_B, UiTokens.COLOR_SECONDARY)
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(note)
	return row

func _gap(parent: Control, h: float) -> void:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size.y = h
	parent.add_child(c)

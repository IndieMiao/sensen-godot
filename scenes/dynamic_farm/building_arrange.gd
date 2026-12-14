extends Control
## The arrange mode (C-229, 0.4.7; design SEN-C-227 D-555 README §5, figure 3; owner SEN-Q-344 D1–D3): moving built
## buildings, after P0's Decorate (p0_farm_decor.gd). SEN-C-800 makes it the farm's edit mode (design SEN-C-783 v3, owner
## SEN-Q-1264 A): moving, turning and demolishing are kept on this phone as a draft until `Save` sends them all at once.
##
## Over the scene, its own canvas layer's full rect, passing what it does not take to the scene. Every building has a
## marker over it (LOCK-07's icon button sizes: a 28 cream clay disc, a 22 four-way arrow, a 44 hit area) that pops in
## from 0.6 (200, each 40 later by its distance from the screen's middle); the selected one is gold. A tap on a marker
## or on a building's cells selects it and slides its card up (220): its picture, name (a shed's with its level,
## `Coop · Lv 1`), at most two facts (`4 Sheep`, `1 Wool on the ground`) and `Demolish` (secondary) + `Move` (primary);
## the cottage has `Move` only (it is never demolished). C-247: the facts follow the clock: a drop laid while the card is
## up shows on it within the second (V-779). A tap on open ground, ✕ or Back folds the card.
## A drag on the scene pans the camera (LOCK-01's modal edit exception: no stick). C-254: a marker keeps off the top bar
## (LOCK-06): the host puts it just under the bar, or none once its building is up behind it. C-288 (G05): two fingers
## pinch and pan (host.camera_gesture), as in the placement preview; once a second finger is down the touch never ends in
## a tap, so a pinch never picks a building.
##
## SEN-C-800 the draft (README §2–§5): Move's preview (the host's) puts a building down here only (`put`); its marker gets
## an amber dot (changed, not saved) until it stands where and as it stood in the save again. Demolish asks first
## (`Demolish Coop?`: what comes into the bag, the fifth of building it again and the drops laid; in grey what is on its
## way and will be lost) with `Cancel` / `Demolish`; demolished, the building shrinks away, its place keeps a dashed
## outline (the host's) and a restore marker (a counter-clockwise arrow) that brings it back, grey while another building
## stands there (a tap shakes it and says why above the bar). SEN-C-816: a shed with animals is demolished too, its animals
## going into the bag (a row on the question, `3 Hens`; C-800's grey `Has animals` is gone). The bottom is `Done` while nothing changed, else
## `Cancel · Save`; `Save` asks the host to send the whole draft (`command`), and while it is out nothing answers.
## `Cancel` (or Back) with changes asks `Discard changes?` (`Keep editing` / `Discard`). The host shows a failed Save above
## the bar (`caption`, until the next thing done) and rings a refused building's marker red for RING_MS.
## Copy (LOCK-23) is English, PM finalises it on SEN-C-45.
## SEN-C-795 (R17 per building, SEN-C-771 v2 §8 entry 甲, owner SEN-Q-1308; LOCK-01's modal edit exception reused): the
## Blueprints page's upgrade card opens this mode to pick which building goes up (`pick`): only the buildings that can go to
## that level have markers, a tap on another one does nothing; the card's name says its level (`Coop · Lv 1`), its facts the
## animals, then the level's price as NEED-TILE S (LOCK-10, folding alike) and one `Upgrade` (grey while something is short,
## the amber tile showing it), which asks the host (`upgrade_requested`). With only one to pick its card is up at once.

signal done
signal move_requested(id: int)
signal save_requested
## The draft changed: the host draws the scene from `draft()` again; `gone` are the buildings demolished just now.
signal changed(gone: Array)
## SEN-C-795: Upgrade on a picked building's card.
signal upgrade_requested(id: int)

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const MOVE_ICON := preload("res://assets/ui/icons/lucide/move.svg")
const RESTORE_ICON := preload("res://assets/ui/icons/lucide/rotate-ccw.svg")
## The marker (LOCK-07 icon button): visual disc, glyph and hit area.
const MARKER_DISC := 28.0
const MARKER_GLYPH := 22.0
const MARKER_HIT := 44.0
## The marker sits this far over the building's top (m).
const MARKER_LIFT := 0.35
## Markers pop 0.6 → 1 over POP_MS, each STAGGER_MS later by its distance from the middle (README §8).
const POP_FROM := 0.6
const POP_MS := 200.0
const STAGGER_MS := 40.0
## The card slides up over this long (README §8).
const CARD_MS := 220.0
const CARD_W := 320.0
const THUMB := Vector2(72, 80)
## A press that moves less than this is a tap; past it the drag pans.
const TAP_SLOP := 12.0
## SEN-C-800 (README §9): the changed dot (diameter, white edge), the refused ring (width, how long).
const DOT_D := 8.0
const DOT_EDGE := 1.5
const RING_W := 2.0
const RING_MS := 1200.0
## Copy (LOCK-23, English by default; PM finalises it on C-45).
const DONE := "Done"
const MOVE := "Move"
const DEMOLISH := "Demolish"
const CANCEL := "Cancel"
const SAVE := "Save"
const DEMOLISH_ASK := "Demolish %s?"
const ON_GROUND := "%d %s on the ground"
const LOST := "%d %s on its way will be lost"
const LEVEL := "%s · Lv %d"
const DISCARD_ASK := "Discard changes?"
const KEEP_EDITING := "Keep editing"
const DISCARD := "Discard"
const SAVE_FAILED := "Couldn't save. Try again."
const SAVE_REFUSED := "Couldn't save · %s"
const FARM_CHANGED := "Your farm changed"
## SEN-C-795: the pick card's key.
const UPGRADE := "Upgrade"
## The animals' names, one and many (README §6 `4 Sheep`).
const ANIMALS := {"hen_white": ["Hen", "Hens"], "hen_brown": ["Hen", "Hens"], "cow": ["Cow", "Cows"], "sheep": ["Sheep", "Sheep"]}

## The host (dynamic_farm.gd): saved_farm(), marker_point(id) -> Vector2 or null, spot_point(building) -> Vector2 or null,
## thumb(type), item_name(id), item_icon(id), now_ms(), building_at_screen(screen) -> id or 0, pan(from, to),
## camera_gesture(from, to, factor), restore_reason(id) -> String.
var host: Node
var tray: UiPlaceBar
## Building id -> its marker: the draft's standing buildings, and the demolished ones' restore markers.
var markers := {}
## The selected building's id, 0 for none.
var selected := 0
## The card while up, else null; `asking` what it asks: "" (the building's card), "demolish" or "discard".
var card: PanelContainer
var asking := ""
var move_key: UiCommandButton
var demolish_key: UiCommandButton
## The card's facts, the question's rows (for tests).
var facts: Array[String] = []
var returns: Array[String] = []
var lost: Array[String] = []
## SEN-C-800 the draft: building id -> {x, y, rotation} where it was put down (only while that is not where and as it
## stands in the save), and the ids demolished, in the order demolished.
var moves := {}
var demolished: Array[int] = []
## Save is out: nothing answers until the host's `saved`.
var saving := false
## SEN-C-800 (V-2849): a Save given up on (no answer in time, not in the parcel read) is still out: the draft holds still
## (no picking, moving or demolishing; Save says it could not save) until it answers; Cancel can still let it go.
var waiting := false
## The card's text column (name, then the facts) while the building's card is up.
var _text: VBoxContainer
var _press := Vector2.ZERO
var _last := Vector2.ZERO
var _finger := -1
var _dragged := false
var _tick := 0.0
## C-288: the fingers down (index -> position) and whether this touch became a two-finger gesture.
var _touches := {}
var _two_finger := false

## SEN-C-795: picking a building to upgrade to `pick_level` (0: editing); only `picks` (building ids) have markers.
var pick_level := 0
var picks: Array[int] = []
var upgrade_key: UiCommandButton
## The pick card's price tiles (tests).
var upgrade_tiles: Array = []

func _init(host_: Node) -> void:
	host = host_
	name = "BuildingArrange"
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tray = UiPlaceBar.new()
	tray.theme = UiKit.theme()
	tray.confirmed.connect(_on_tray_confirmed)
	tray.cancelled.connect(func(): if not saving: ask_discard())
	add_child(tray)
	_refresh_tray()

func _ready() -> void:
	tray.safe_bottom = _safe_bottom()
	refresh()

# ------------------------------------------------------------------ the draft (SEN-C-800)

## The save with the draft on it (ParcelFarm.layout_draft): what the scene shows.
func draft() -> Dictionary:
	return ParcelFarm.layout_draft(host.saved_farm(), moves, demolished)

func has_changes() -> bool: return not moves.is_empty() or not demolished.is_empty()

## Building `id` as the draft has it (moved, or demolished: where it stood), {} for none.
func spot_of(id: int) -> Dictionary:
	for b: Dictionary in ParcelFarm.buildings_of(ParcelFarm.layout_draft(host.saved_farm(), moves, [])):
		if int(b.id) == id: return b
	return {}

## Building `id` as the save has it, {} for none.
func saved_of(id: int) -> Dictionary:
	for b: Dictionary in ParcelFarm.buildings_of(host.saved_farm()):
		if int(b.id) == id: return b
	return {}

## Building `id` put down at `at`, turned `rotation` (Move's preview): kept in the draft, or let go of when that is where
## and as it stands in the save (its dot goes).
func put(id: int, at: Vector2i, rotation: int) -> void:
	var b := saved_of(id)
	if b.is_empty(): return
	_act()
	if Building.at_of(b) == at and int(b.rotation) == posmod(rotation, 4): moves.erase(id)
	else: moves[id] = {"x": at.x, "y": at.y, "rotation": posmod(rotation, 4)}
	changed.emit([])
	refresh()

## Demolish on the question: building `id` goes from the draft (it shrinks away; its place keeps a restore marker).
func demolish(id: int) -> void:
	if demolished.has(id) or saved_of(id).is_empty(): return
	_act()
	close_card()
	demolished.append(id)
	changed.emit([id])
	refresh()

## The restore marker: building `id` comes back where it was, unless the draft has something there now (the marker shakes
## and the reason shows above the bar).
func restore(id: int) -> bool:
	if not demolished.has(id): return false
	_act()
	var why: String = host.restore_reason(id)
	if why != "":
		if markers.has(id): UiMotion.shake(markers[id])
		tray.caption = why
		return false
	demolished.erase(id)
	changed.emit([])
	refresh()
	return true

## The draft let go of: everything as the save has it (Discard, a refused Save).
func clear_draft() -> void:
	if not has_changes(): return
	moves.clear()
	demolished.clear()
	close_card()
	changed.emit([])
	refresh()

## The save changed under the draft (a reply came): buildings gone from it leave the draft, a move to where one stands
## now is no move.
func sync_saved() -> void:
	for id: int in moves.keys():
		var b := saved_of(id)
		if b.is_empty() or (Building.at_of(b) == Vector2i(int(moves[id].x), int(moves[id].y)) and int(b.rotation) == int(moves[id].rotation)):
			moves.erase(id)
	demolished.assign(demolished.filter(func(id: int): return not saved_of(id).is_empty()))

## The Save's command (README §4): every building moved to where it ends, the demolished in the order demolished.
func command() -> Dictionary:
	var out := []
	var ids: Array = moves.keys()
	ids.sort()
	for id: int in ids:
		if demolished.has(id): continue
		out.append({"building": id, "x": int(moves[id].x), "y": int(moves[id].y), "rotation": int(moves[id].rotation)})
	return {"type": "save_layout", "moves": out, "demolish": demolished.duplicate()}

## A refused Save's building: its marker ringed red for RING_MS.
func ring(id: int) -> void:
	var marker = markers.get(id)
	if marker == null: return
	marker.refused = true
	get_tree().create_timer(UiMotion.secs(RING_MS)).timeout.connect(func(): if is_instance_valid(marker): marker.refused = false)

## The next thing done takes the failed Save's line (README §4: it stays until then).
func _act() -> void:
	tray.caption = ""

# ------------------------------------------------------------------ markers and the tray

## Markers follow the draft (a building put down, demolished or back); the card follows its building or folds.
func refresh() -> void:
	var standing := {}
	for b: Dictionary in ParcelFarm.buildings_of(draft()):
		if pick_level == 0 or int(b.id) in picks: standing[int(b.id)] = b
	var wanted := standing.duplicate()
	for id: int in demolished: wanted[id] = true
	for id: int in markers.keys():
		if wanted.has(id) and (markers[id] as _Marker).restore == demolished.has(id): continue
		(markers[id] as Control).queue_free()
		markers.erase(id)
	var fresh: Array = []
	for id: int in wanted:
		if markers.has(id): continue
		var marker := _Marker.new()
		marker.name = ("Restore%d" if demolished.has(id) else "Marker%d") % id
		marker.restore = demolished.has(id)
		add_child(marker)
		move_child(marker, 0)
		markers[id] = marker
		fresh.append(marker)
	for id: int in markers:
		var marker: _Marker = markers[id]
		marker.changed = moves.has(id) and not marker.restore
		marker.grey = marker.restore and host.restore_reason(id) != ""
	_place_markers()
	_pop(fresh)
	_refresh_tray()
	if selected != 0 and not standing.has(selected): close_card()
	elif card != null and asking == "": _fill_card()

## `Done` while nothing changed; `Cancel · Save` once something did (README §8 D3).
func _refresh_tray() -> void:
	var dirty := has_changes()
	tray.cancel = CANCEL if dirty else ""
	tray.confirm = SAVE if dirty else DONE

func _on_tray_confirmed() -> void:
	if saving: return
	if waiting:
		tray.caption = SAVE_FAILED
		return
	if not has_changes():
		done.emit()
		return
	_act()
	save_requested.emit()

func _pop(fresh: Array) -> void:
	if fresh.is_empty() or UiMotion.reduced or not is_inside_tree(): return
	var middle := get_viewport_rect().size * 0.5
	var far := 1.0
	for m: Control in fresh: far = maxf(far, (m.position + m.size * 0.5).distance_to(middle))
	for m: Control in fresh:
		var order := (m.position + m.size * 0.5).distance_to(middle) / far * float(fresh.size() - 1)
		m.pivot_offset = m.size * 0.5
		m.scale = Vector2.ONE * POP_FROM
		var tw := UiMotion.tween(m, UiTokens.MOTION_EASING_STANDARD)
		tw.tween_interval(UiMotion.secs(STAGGER_MS * order))
		tw.tween_property(m, "scale", Vector2.ONE, UiMotion.secs(POP_MS))

func _process(delta: float) -> void:
	_place_markers()
	_tick += delta
	if _tick >= 1.0 or _tick < 0.0:
		_tick = 0.0
		if card != null and asking == "": _refresh_facts()

func _place_markers() -> void:
	for id: int in markers:
		var marker: _Marker = markers[id]
		var at: Variant = host.spot_point(spot_of(id)) if marker.restore else host.marker_point(id)
		marker.visible = at is Vector2
		if at is Vector2: marker.position = (at as Vector2) - marker.size * 0.5
		marker.selected = id == selected

# ------------------------------------------------------------------ the card

## SEN-C-795: picking which building goes to `level` (the ids that can, `ids`); one alone has its card up at once.
func pick(level: int, ids: Array) -> void:
	pick_level = level
	picks.clear()
	for id in ids: picks.append(int(id))
	refresh()
	if picks.size() == 1: select(picks[0])

## SEN-C-795: the buildings of `state` that can go to `level` of `type` now: standing at the level under it.
static func pickable(rules: Dictionary, state: Dictionary, type: String, level: int) -> Array:
	var rule: Dictionary = rules.get("buildings", {}).get(type, {}).get("livestock", {})
	var out := []
	for b: Dictionary in ParcelFarm.buildings_of(state):
		if str(b.get("type", "")) == type and not rule.is_empty() and ParcelFarm.house_level(rule, b) == level - 1: out.append(int(b.id))
	return out

## Selects building `id` and opens its card (`id` 0 folds it).
func select(id: int) -> void:
	if waiting: return
	if id == 0 or not markers.has(id) or demolished.has(id):
		close_card()
		return
	_act()
	selected = id
	asking = ""
	_fill_card()

## The selected building as the draft has it, {} for none.
func building() -> Dictionary:
	return {} if selected == 0 or demolished.has(selected) else spot_of(selected)

## Folds the card (or a question back to nothing); false when none was up.
func close_card() -> bool:
	if card == null:
		selected = 0
		return false
	card.queue_free()
	card = null
	_text = null
	asking = ""
	selected = 0
	move_key = null
	demolish_key = null
	upgrade_key = null
	tray.visible = true
	_place_markers()
	return true

## Back in the mode: the Demolish question goes back to the card, the card folds, Discard's question keeps editing; with
## nothing up and changes made it asks Discard's question. False when there was nothing to do (the host ends the mode).
func back() -> bool:
	if saving: return true
	if card != null and asking == "demolish":
		asking = ""
		_fill_card()
		return true
	if close_card(): return true
	if has_changes():
		ask_discard()
		return true
	return false

func _new_card(card_name: String) -> VBoxContainer:
	var slide := card == null
	if card != null: card.queue_free()
	_text = null
	card = PanelContainer.new()
	card.name = card_name
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE, UiTokens.RADIUS_CARD)
		.with_margins(UiTokens.SPACE_PAGE, UiTokens.SPACE_ROW, UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE))
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 1.0
	card.anchor_bottom = 1.0
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.offset_left = -CARD_W * 0.5
	card.offset_right = CARD_W * 0.5
	card.offset_bottom = -UiTokens.SPACE_PAGE - _safe_bottom()
	card.offset_top = card.offset_bottom
	add_child(card)
	tray.visible = false
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", UiTokens.SPACE_S8)
	card.add_child(col)
	if slide and not UiMotion.reduced and is_inside_tree():
		var rise := 80.0
		card.modulate.a = 0.0
		var at := card.offset_bottom
		card.offset_bottom = at + rise
		card.offset_top = card.offset_bottom
		var tw := UiMotion.tween(card, UiTokens.MOTION_EASING_STANDARD).set_parallel(true)
		tw.tween_property(card, "offset_bottom", at, UiMotion.secs(CARD_MS))
		tw.tween_property(card, "offset_top", at, UiMotion.secs(CARD_MS))
		tw.tween_property(card, "modulate:a", 1.0, UiMotion.secs(CARD_MS))
	return col

## A row of two keys at the card's foot: `left` (secondary), `right` (primary, wider when `wide`).
func _keys(col: VBoxContainer, left: UiCommandButton, right: UiCommandButton, wide := false) -> void:
	var keys := HBoxContainer.new()
	keys.add_theme_constant_override(&"separation", 8)
	col.add_child(keys)
	for key: UiCommandButton in [left, right]:
		if key == null: continue
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		keys.add_child(key)
	if wide: right.size_flags_stretch_ratio = 1.4

## The building's card: picture, name (with a shed's level), facts, Demolish (not the cottage's, nor a type the rules no
## longer have) and Move.
func _fill_card() -> void:
	var b := building()
	if b.is_empty():
		close_card()
		return
	var col := _new_card("BuildingCard")
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	col.add_child(row)
	var thumb := TextureRect.new()
	thumb.name = "Thumb"
	thumb.custom_minimum_size = THUMB
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture = host.thumb(str(b.type))
	row.add_child(thumb)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(text)
	var title := UiKit.label(card_title(b), UiTokens.STYLE_ROW_TITLE_XB15)
	title.name = "Name"
	text.add_child(title)
	_text = text
	_show_facts(building_facts(b))
	if pick_level > 0:
		_fill_upgrade(col, b)
		return
	demolish_key = null
	var refusal := ParcelFarm.demolish_refusal(ParcelFarm.rules(), b)
	if refusal.code == "":
		demolish_key = UiCommandButton.new(DEMOLISH, UiCommandButton.Kind.SECONDARY)
		demolish_key.name = "Demolish"
		demolish_key.activated.connect(_ask_demolish)
	move_key = UiCommandButton.new(MOVE, UiCommandButton.Kind.PRIMARY)
	move_key.name = "Move"
	var id := selected
	move_key.activated.connect(func(): if not saving: move_requested.emit(id))
	_keys(col, demolish_key, move_key, true)

## SEN-C-795: the pick card's foot: the level's price as NEED-TILE S (folding alike, C-795#34) and `Upgrade` (grey while
## something is short).
func _fill_upgrade(col: VBoxContainer, b: Dictionary) -> void:
	var rules := ParcelFarm.rules()
	var rule := ParcelFarm.livestock_of(rules, b)
	var step := ParcelFarm.next_house_level(rule, ParcelFarm.house_level(rule, b))
	var farm: Dictionary = host.saved_farm()
	upgrade_tiles = []
	if not step.is_empty():
		if int(step.coins) > 0:
			upgrade_tiles.append(UiNeedTile.new("Coins", int(farm.get("coins", 0)), int(step.coins), UiNeedTile.Size.S, UiArt.COIN))
		for item: String in step.materials:
			upgrade_tiles.append(UiNeedTile.new(host.item_name(item), int(farm.get("bag", {}).get(item, 0)), int(step.materials[item]),
				UiNeedTile.Size.S, host.item_icon(item)))
		for i in upgrade_tiles.size(): upgrade_tiles[i].name = "Need%d" % i
	if not upgrade_tiles.is_empty():
		var grid := UiNeedTile.grid(upgrade_tiles)
		grid.uniform = true
		grid.name = "Price"
		col.add_child(grid)
	upgrade_key = UiCommandButton.new(UPGRADE, UiCommandButton.Kind.PRIMARY)
	upgrade_key.name = "Upgrade"
	var refusal := ParcelFarm.upgrade_refusal(rules, farm, b, selected)
	upgrade_key.reason = "" if refusal.code == "" else UPGRADE
	var id := selected
	upgrade_key.activated.connect(func(): if not saving: upgrade_requested.emit(id))
	upgrade_key.unavailable_pressed.connect(func(_r: String): UiHandInRow.refuse(upgrade_key, upgrade_tiles))
	_keys(col, null, upgrade_key)
	move_key = null
	demolish_key = null

## The card's name line: the type's name, a shed's with its level (README §2 ②, `Coop · Lv 1`; a saved building without
## a level is Lv 1).
static func card_title(b: Dictionary) -> String:
	var name_ := str(Building.kind(str(b.type)).get("name", b.type))
	if not Building.kind(str(b.type)).get("livestock", false): return name_
	return LEVEL % [name_, maxi(1, int(b.get("level", 1)))]

## The fact lines under the name.
func _show_facts(lines: Array[String]) -> void:
	facts = lines
	for old: Node in _text.get_children():
		if old.name.begins_with("Fact"):
			_text.remove_child(old)
			old.queue_free()
	for i in facts.size():
		var fact := UiKit.label(facts[i], UiTokens.STYLE_BODY_B14, UiTokens.COLOR_TEXT_SECONDARY)
		fact.name = "Fact%d" % (i + 1)
		_text.add_child(fact)

## C-247: a drop laid (its ready_at passed) while the card is up: the facts say so now, not on reopening (V-779).
func _refresh_facts() -> void:
	if not is_instance_valid(_text) or selected == 0: return
	var b := building()
	if b.is_empty(): return
	var now := building_facts(b)
	if now != facts: _show_facts(now)

## The card's facts: the animals (`4 Sheep`), the drops on the ground (`1 Wool on the ground`).
func building_facts(b: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var animals: Array = b.get("animals", [])
	if not animals.is_empty(): out.append(animal_line(animals))
	var laid := {}
	var now: int = host.now_ms()
	for d: Dictionary in ParcelFarm.drops_in(draft(), int(b.id)):
		if int(d.ready_at) <= now: laid[str(d.item)] = int(laid.get(str(d.item), 0)) + int(d.amount)
	for item: String in laid: out.append(ON_GROUND % [int(laid[item]), host.item_name(item)])
	return out.slice(0, 2)

## `4 Sheep`, `3 Hens` (the first animal's kind names them all).
static func animal_line(animals: Array) -> String:
	var names: Array = ANIMALS.get(str(animals[0]), [str(animals[0]), str(animals[0])])
	return "%d %s" % [animals.size(), names[0] if animals.size() == 1 else names[1]]

## Demolish's question (README §5 ②): `Demolish Coop?`, what comes into the bag (the fifth back, the drops laid; SEN-C-816:
## its animals), what is on its way and will be lost in grey, Cancel / Demolish.
func _ask_demolish() -> void:
	var b := building()
	if b.is_empty() or saving: return
	_act()
	asking = "demolish"
	var col := _new_card("DemolishCard")
	var title := UiKit.label(DEMOLISH_ASK % str(Building.kind(str(b.type)).get("name", b.type)), UiTokens.STYLE_ROW_TITLE_XB15)
	title.name = "Question"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var now: int = host.now_ms()
	var farm := draft()
	returns = []
	var given: Dictionary = ParcelFarm.demolish_returns(ParcelFarm.rules(), farm, selected, now)
	for item: String in given:
		var coins := item == ParcelFarm.COINS
		var line := "%d %s" % [int(given[item]), "Coins" if coins else host.item_name(item)]
		returns.append(line)
		var row := HBoxContainer.new()
		row.name = "Return"
		row.add_theme_constant_override(&"separation", 8)
		var icon: Texture2D = UiArt.COIN if coins else host.item_icon(item)
		if icon != null: row.add_child(UiKit.icon(icon, 28))
		row.add_child(UiKit.label(line, UiTokens.STYLE_BODY_B14))
		col.add_child(row)
	# SEN-C-816: its animals go into the bag (`3 Hens`, with the first one's picture).
	var animals: Array = b.get("animals", []) if b.get("animals") is Array else []
	if not animals.is_empty():
		var line := animal_line(animals)
		returns.append(line)
		var row := HBoxContainer.new()
		row.name = "Animals"
		row.add_theme_constant_override(&"separation", 8)
		var picture: Texture2D = host.animal_picture(str(animals[0])) if host.has_method(&"animal_picture") else null
		if picture != null: row.add_child(UiKit.icon(picture, 28))
		row.add_child(UiKit.label(line, UiTokens.STYLE_BODY_B14))
		col.add_child(row)
	lost = []
	var going: Dictionary = ParcelFarm.demolish_lost(farm, selected, now)
	for item: String in going:
		var line := LOST % [int(going[item]), host.item_name(item)]
		lost.append(line)
		var gone := UiKit.label(line, UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_TEXT_SECONDARY)
		gone.name = "Lost"
		gone.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(gone)
	var cancel := UiCommandButton.new(CANCEL, UiCommandButton.Kind.SECONDARY)
	cancel.name = "Cancel"
	cancel.activated.connect(back)
	var ok := UiCommandButton.new(DEMOLISH, UiCommandButton.Kind.PRIMARY)
	ok.name = "DemolishConfirm"
	var id := selected
	ok.activated.connect(func(): demolish(id))
	_keys(col, cancel, ok)
	demolish_key = null
	move_key = null

## Cancel with changes (README §2 ⑨): `Discard changes?`, Keep editing / Discard; without changes the mode just ends.
func ask_discard() -> void:
	if not has_changes():
		done.emit()
		return
	_act()
	close_card()
	asking = "discard"
	var col := _new_card("DiscardCard")
	var title := UiKit.label(DISCARD_ASK, UiTokens.STYLE_ROW_TITLE_XB15)
	title.name = "Question"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var keep := UiCommandButton.new(KEEP_EDITING, UiCommandButton.Kind.SECONDARY)
	keep.name = "KeepEditing"
	keep.activated.connect(close_card)
	var discard := UiCommandButton.new(DISCARD, UiCommandButton.Kind.PRIMARY)
	discard.name = "Discard"
	discard.activated.connect(func():
		close_card()
		done.emit())
	_keys(col, keep, discard)

# ------------------------------------------------------------------ input

## A tap picks the building under it (a marker first; a restore marker brings its building back), open ground folds the
## card; a drag pans. While Save is out the scene takes no touch.
func _unhandled_input(event: InputEvent) -> void:
	if not visible: return
	if saving or waiting:
		if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseButton:
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() == 1 and _finger == -1:
				_finger = event.index
				_begin(event.position)
			elif _touches.size() >= 2:
				_two_finger = true
				_dragged = true
		else:
			_touches.erase(event.index)
			if event.index == _finger:
				_finger = -1
				if not _two_finger: _end(event.position)
			if _touches.is_empty(): _two_finger = false
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _touches.has(event.index):
			if _two_finger and _touches.size() >= 2:
				var points := _touches.values()
				var from := ((points[0] as Vector2) + (points[1] as Vector2)) * 0.5
				var spread := (points[0] as Vector2).distance_to(points[1] as Vector2)
				_touches[event.index] = event.position
				points = _touches.values()
				var to := ((points[0] as Vector2) + (points[1] as Vector2)) * 0.5
				var now := (points[0] as Vector2).distance_to(points[1] as Vector2)
				host.camera_gesture(from, to, spread / maxf(now, 1.0) if spread > 1.0 else 1.0)
			else:
				_touches[event.index] = event.position
				if event.index == _finger and not _two_finger: _drag(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMagnifyGesture:
		if _touches.size() < 2: host.camera_gesture(event.position, event.position, 1.0 / maxf(event.factor, 0.01))
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if event.pressed: host.camera_gesture(event.position, event.position, 0.92 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.08)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_finger = 999
			_begin(event.position)
		elif _finger == 999:
			_finger = -1
			_end(event.position)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and _finger == 999:
		_drag(event.position)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touches.clear()
		_finger = -1
		_two_finger = false

func _begin(at: Vector2) -> void:
	_press = at
	_last = at
	_dragged = false

func _drag(at: Vector2) -> void:
	if not _dragged and at.distance_to(_press) < TAP_SLOP: return
	_dragged = true
	host.pan(_last, at)
	_last = at

func _end(at: Vector2) -> void:
	if _dragged: return
	tap(at)

## A tap at `screen`: the marker under it (a restore marker restores), else the building on that cell, else nothing (the
## card folds).
func tap(screen: Vector2) -> void:
	if saving or waiting: return
	for id: int in markers:
		var m: Control = markers[id]
		if m.visible and Rect2(m.position, m.size).has_point(screen):
			if demolished.has(id): restore(id)
			else: select(id)
			return
	var id: int = host.building_at_screen(screen)
	if id != 0 and (pick_level == 0 or id in picks): select(id)
	else: close_card()

func _safe_bottom() -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).w

## A building's marker (LOCK-07 icon button sizes): a cream clay disc with the four-way arrow, gold while selected;
## SEN-C-800: an amber dot at its top right while the draft moved it (`changed`); a demolished building's restore marker
## has the counter-clockwise arrow (`restore`), greyed while it cannot come back (`grey`); a refused Save rings it red
## (`refused`).
class _Marker extends Control:
	var selected := false:
		set(value):
			if selected == value: return
			selected = value
			queue_redraw()
	var changed := false:
		set(value):
			if changed == value: return
			changed = value
			queue_redraw()
	var restore := false:
		set(value):
			if restore == value: return
			restore = value
			queue_redraw()
	var grey := false:
		set(value):
			if grey == value: return
			grey = value
			queue_redraw()
	var refused := false:
		set(value):
			if refused == value: return
			refused = value
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2.ONE * MARKER_HIT
		size = custom_minimum_size

	func _draw() -> void:
		var middle := size * 0.5
		var r := MARKER_DISC * 0.5
		var a := 0.5 if grey else 1.0
		draw_circle(middle + Vector2(0, 1.5), r, Color(0, 0, 0, 0.18 * a))
		draw_circle(middle, r, Color(UiTokens.COLOR_GOLD if selected else UiTokens.COLOR_SURFACE_RAISED, a))
		draw_arc(middle, r - 0.5, 0, TAU, 32, Color(UiTokens.COLOR_GOLD_DEEP if selected else UiTokens.COLOR_BORDER, a), 1.0, true)
		var g := MARKER_GLYPH
		draw_texture_rect(RESTORE_ICON if restore else MOVE_ICON, Rect2(middle - Vector2.ONE * g * 0.5, Vector2.ONE * g), false,
			Color(UiTokens.COLOR_GOLD_INK if selected else UiTokens.COLOR_HUD_CLAY_INK, a))
		if refused: draw_arc(middle, r + RING_W * 0.5, 0, TAU, 40, UiTokens.COLOR_DANGER, RING_W, true)
		if changed:
			var dot := middle + Vector2(r, -r) * 0.72
			draw_circle(dot, DOT_D * 0.5 + DOT_EDGE, Color.WHITE)
			draw_circle(dot, DOT_D * 0.5, UiTokens.COLOR_BAR_IN_USE)

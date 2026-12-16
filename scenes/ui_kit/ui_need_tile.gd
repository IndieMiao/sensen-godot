class_name UiNeedTile
extends BaseButton
## NEED-TILE (SGODOT-222; Gensen Refactor/NeedTile 1090:78003, LOCK-10): every have / need (materials, coins,
## skill totals, stamps) is an icon inside a ring plus one line `Name have/need`.
##   met    have ≥ need: full green ring, ink number (a surplus is written as is, 5/4)
##   short  have < need: amber arc + amber have number, warm core
##   count  usage or collection counts (Meals 100/300, Fish-dex 12/20): green partial arc, ink number
## The ring is have ÷ need rounded DOWN to 10 % and capped at 100 %, like the main's Progress variants.
## L 64 (panels) · M 48 (cards, recipes) · S 36 (list rows, hint cards, the HUD Energy panel). Tiles of a free group go
## in UiNeedTile.group() (wrap layout); a card that lists what it takes and has one key to hand it in (the HAND-IN row,
## UiHandInRow) lays them in UiNeedTile.grid(): equal columns, so they line up from card to card. Tapping emits `pressed`;
## the host shows a UiNeedSource (one line + Show, guide only).
## C-696 (owner SEN-Q-1115 / Q-1117, C-695 v7): the dynamic farm's Request Board lays its tiles in UiNeedGrid's four equal
## columns; a tile there is told its column's width (fit_width) and, when `Name have/need` does not fit in it with
## FIT_ROOM to spare, puts the name on its own centred line above `have/need`, wrapping the name too when it alone is
## wider. C-704 (owner SEN-Q-1125, SEN-C-701 design v2): the same grid on Scott's Upgrade Farm, Kitchen Upgrades and
## Animals and on the bag's Blueprints page. There a gap of materials or coins is no longer written on the key: the key
## keeps its own verb in the grey look and the amber tile shows what is short; a gate a tile cannot show (`Farm Lv4
## needed`, `Coop full`) still goes on the key (UiCommandButton.reason). P0's main farm keeps the gap on its keys.

enum Size { L, M, S }
enum State { MET, SHORT, COUNT }

const _LABEL_GAP := {Size.L: 6, Size.M: 5, Size.S: 4}   # ring → label gap in each main
const _NAME_GAP := 3                                    # "Name" → "have/need"
## C-704 (V-2538 on C-696): `Name have/need` stays on one line only with this much of its column to spare (C-695 v7's
## list: 78 columns fold above about 74), so the list and the request sheet fold alike.
const FIT_ROOM := 4.0

var size_class: Size = Size.L
var icon: Texture2D: set = set_icon
var item_name := "": set = set_item_name
var have := 0: set = set_have
var need := 1: set = set_need
## Usage / collection count (green partial arc) instead of a requirement.
var counting := false: set = set_counting

var _ring: _Ring
var _icon: TextureRect
var _name: Label
var _have: Label
var _need: Label
var _col: VBoxContainer
var _line: HBoxContainer
## The column width the tile is laid out in (UiNeedGrid), 0 when it is not in one.
var _fit_w := 0.0
## one_line_width() when the tile was last fitted: the same column looks again once the words measure otherwise.
var _fit_line := 0.0

func _init(name_: String = "", have_ := 0, need_ := 1, size_: Size = Size.L, icon_: Texture2D = null, counting_ := false) -> void:
	size_class = size_
	focus_mode = Control.FOCUS_NONE
	var col := VBoxContainer.new()
	_col = col
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override(&"separation", _LABEL_GAP[size_class])
	add_child(col)
	_ring = _Ring.new()
	_ring.tile = self
	var side := ring_side()
	_ring.custom_minimum_size = Vector2(side, side)
	_ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_ring)
	var glyph := icon_side()
	_icon = UiKit.icon(null, glyph)
	_icon.position = Vector2(side - glyph, side - glyph) * 0.5
	_icon.size = Vector2(glyph, glyph)
	_ring.add_child(_icon)
	var line := HBoxContainer.new()
	_line = line
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	line.add_theme_constant_override(&"separation", _NAME_GAP)
	col.add_child(line)
	var small := size_class == Size.S
	_name = UiKit.label("", UiTokens.STYLE_C11_XB if small else UiTokens.STYLE_CAPTION_XB12)
	line.add_child(_name)
	var count := HBoxContainer.new()
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.add_theme_constant_override(&"separation", 0)
	line.add_child(count)
	_have = UiKit.label("", UiTokens.STYLE_C11_XB if small else UiTokens.STYLE_CAPTION_XB12)
	_need = UiKit.label("", UiTokens.STYLE_C11_B if small else UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_SECONDARY)
	count.add_child(_have)
	count.add_child(_need)
	item_name = name_
	have = have_
	need = need_
	icon = icon_
	counting = counting_
	resized.connect(func(): col.size = size)

func set_icon(v: Texture2D) -> void: icon = v; _refresh()
func set_item_name(v: String) -> void: item_name = v; _refresh()
func set_have(v: int) -> void: have = v; _refresh()
func set_need(v: int) -> void: need = v; _refresh()
func set_counting(v: bool) -> void: counting = v; _refresh()

func state() -> State:
	if counting: return State.COUNT
	return State.MET if have >= need else State.SHORT

## Ring fill 0..1: have ÷ need rounded down to 10 % (the main's Progress steps); met is always full.
func progress() -> float:
	if state() == State.MET: return 1.0
	if need <= 0: return 1.0
	return minf(1.0, floorf(float(have) * 10.0 / float(need)) / 10.0)

## A small mark at the ring's top-right (the Fish-dex badge on the profile's Fish tile, 283 PROFILE-1-DEX): `side`
## square, its top-left at `at` from the ring's top-left (it may stand out of the ring). Returns it.
func add_corner(tex: Texture2D, side: float, at: Vector2) -> TextureRect:
	var r := UiKit.icon(tex, side)
	r.name = "Corner"
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size = Vector2(side, side)
	r.position = at
	_ring.add_child(r)
	return r

func ring_side() -> float:
	return float({Size.L: UiTokens.SIZE_NEED_TILE_RING_L, Size.M: UiTokens.SIZE_NEED_TILE_RING_M,
		Size.S: UiTokens.SIZE_NEED_TILE_RING_S}[size_class])

func ring_stroke() -> float:
	return float({Size.L: UiTokens.SIZE_NEED_TILE_STROKE_L, Size.M: UiTokens.SIZE_NEED_TILE_STROKE_M,
		Size.S: UiTokens.SIZE_NEED_TILE_STROKE_S}[size_class])

func icon_side() -> float:
	return float({Size.L: UiTokens.SIZE_NEED_TILE_ICON_L, Size.M: UiTokens.SIZE_NEED_TILE_ICON_M,
		Size.S: UiTokens.SIZE_NEED_TILE_ICON_S}[size_class])

## C-696: lay the tile out inside a column `w` wide (UiNeedGrid): `Name have/need` on one line when it fits within
## `w` − FIT_ROOM (C-704), else the name on its own centred line (wrapped within that room when it alone is wider) and
## `have/need` under it. 0: one line.
func fit_width(w: float) -> void:
	var line := one_line_width()
	if is_equal_approx(w, _fit_w) and is_equal_approx(line, _fit_line): return
	_fit_w = w
	_fit_line = line
	_restack()

## `Name have/need`'s width on one line, measured afresh wherever the name stands. SEN-C-869: a label's cached minimum
## size can still be its old text's when the tile is first fitted (on the bag's Blueprints page `Timber 400/8` read as
## 56 for its real 72, so it stayed on one line and ran into `Stone 400/4`), so the labels' own sizes are asked here.
func one_line_width() -> float:
	return _name.get_minimum_size().x + _NAME_GAP + _have.get_minimum_size().x + _need.get_minimum_size().x

## The width `Name have/need` may take on one line in its column (fit_width − FIT_ROOM); 0 when it is in no column.
func fit_room() -> float: return maxf(1.0, _fit_w - FIT_ROOM) if _fit_w > 0.0 else 0.0

## Whether the name stands on its own line (fit_width found `Name have/need` too wide for the column).
func stacked() -> bool: return _name != null and _name.get_parent() == _col

func _restack() -> void:
	if _line == null: return
	if _name.get_parent() != _line:
		_name.get_parent().remove_child(_name)
		_line.add_child(_name)
		_line.move_child(_name, 0)
	_name.autowrap_mode = TextServer.AUTOWRAP_OFF
	_name.custom_minimum_size.x = 0.0
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name.size_flags_horizontal = Control.SIZE_FILL
	var room := fit_room()
	if room > 0.0 and one_line_width() > room:
		_line.remove_child(_name)
		_col.add_child(_name)
		_col.move_child(_name, 1)
		_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		if _name.get_minimum_size().x > room:
			_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_name.custom_minimum_size.x = room
	update_minimum_size()

## SEN-C-795: the name on its own centred line above `have/need` even when one line would fit (UiNeedGrid.uniform: the
## tiles of a grid fold alike once one of them does). Wrapped within the column's room as fit_width does when it alone is wider.
func stack() -> void:
	if _line == null or stacked(): return
	_line.remove_child(_name)
	_col.add_child(_name)
	_col.move_child(_name, 1)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var room := fit_room()
	if room > 0.0 and _name.get_minimum_size().x > room:
		_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_name.custom_minimum_size.x = room
	update_minimum_size()

## C-704 (SEN-C-701 design v2 §7): tiles in equal columns (UiNeedGrid): `columns` at most, fewer when one would be
## narrower than `min_column` (the Blueprints card's 124: two).
static func grid(tiles: Array, columns := UiNeedGrid.COLUMNS, min_column := UiNeedGrid.MIN_COLUMN) -> UiNeedGrid:
	var g := UiNeedGrid.new(tiles, columns)
	g.min_column = min_column
	return g

## Tiles of one group in a wrap layout (gap 10 across, 12 down), so long labels never collide.
static func group(tiles: Array) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override(&"h_separation", int(UiTokens.SIZE_NEED_TILE_GAP_X))
	flow.add_theme_constant_override(&"v_separation", int(UiTokens.SIZE_NEED_TILE_GAP_Y))
	for t in tiles: flow.add_child(t)
	return flow

func _get_minimum_size() -> Vector2:
	if _ring == null: return Vector2.ZERO
	var content := (get_child(0) as Control).get_combined_minimum_size()
	return Vector2(maxf(content.x, UiTokens.SIZE_TOUCH), maxf(content.y, UiTokens.SIZE_TOUCH))

func _refresh() -> void:
	if _ring == null: return
	_icon.texture = icon
	_name.text = item_name
	_have.text = str(have)
	_need.text = "/%d" % need
	if _fit_w > 0.0: _restack()
	_have.add_theme_color_override(&"font_color", UiTokens.COLOR_WARNING if state() == State.SHORT else UiTokens.COLOR_TEXT)
	_ring.queue_redraw()
	update_minimum_size()

class _Ring extends Control:
	var tile: UiNeedTile

	func _draw() -> void:
		var side := tile.ring_side()
		var t := tile.ring_stroke()
		var c := Vector2(side, side) * 0.5
		var r := side * 0.5
		var short := tile.state() == UiNeedTile.State.SHORT
		draw_arc(c, r - t * 0.5, 0.0, TAU, 64, UiTokens.COLOR_BORDER, t, true)
		var p := tile.progress()
		if p > 0.0:
			draw_arc(c, r - t * 0.5, -PI * 0.5, -PI * 0.5 + TAU * p, maxi(8, int(64 * p)),
				UiTokens.COLOR_AMBER if short else UiPalette.primary(), t, true)
		draw_circle(c, r - t, UiTokens.COLOR_WARM if short else UiTokens.COLOR_TILE_CORE, true, -1.0, true)

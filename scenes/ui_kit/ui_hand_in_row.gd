class_name UiHandInRow
extends VBoxContainer
## HAND-IN row (C-704; SEN-C-701 design v2 §2, owner SEN-Q-1125; first drawn as the Request Board's compact row, C-696 /
## C-695 v7): every card that lists what it takes and has one key to hand it in.
##   top     an optional picture (40), the card's lines (its title; under it what it gives) and, top right, the key
##           (Compact/Command, KEY_W wide at least, 44 hit area) centred beside the lines, KEY_GAP from them; a title
##           that meets a long grey key folds onto two lines, the key keeps its size
##   needs   NEED_TOP under them: NEED-TILEs in UiNeedGrid's four equal columns over the row's whole width, each tile
##           centred in its column, the fifth starting the next line under the first; fewer columns when one would be
##           narrower than UiNeedGrid.MIN_COLUMN. A name too wide for its column goes on its own line (UiNeedTile)
## The key: ready, the primary verb (`Buy`); short of materials or coins, the same verb in the grey look and no gap
## written (the amber tile shows it); a gate the tiles cannot show (`Farm Lv4 needed`, `Coop full`) written on the key,
## gates before gaps as the server refuses. A tap on a grey key shakes it and flashes the first short tile amber
## (refuse(), MS-02), no toast. The Request Board (UiBoardCard, compact) builds its top line with top_row() and its
## needs with UiNeedTile.grid(); Scott's Kitchen Upgrades and Animals cards are this row; Upgrade Farm and the bag's
## Blueprints cards use the grid and refuse() only (their keys keep their places).

const KEY_W := 104.0
const KEY_GAP := 8
const NEED_TOP := 4
const LINE_GAP := 3
const PICTURE := 40.0

var top: HBoxContainer
var lines: VBoxContainer
## The needs' box (NEED_TOP above the grid, named "Needs"), hidden when there are none.
var needs: MarginContainer
## The key (or what stands in its place, `Built`), null when there is none.
var key: Control
var picture: Control
var _grid: UiNeedGrid

func _init() -> void:
	name = "HandIn"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 0)
	lines = new_lines()
	top = top_row(lines)
	add_child(top)
	needs = MarginContainer.new()
	needs.name = "NeedsBox"
	needs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	needs.add_theme_constant_override(&"margin_top", NEED_TOP)
	needs.add_theme_constant_override(&"margin_bottom", 0)
	needs.visible = false
	add_child(needs)

## The left lines' column: fills the room the key leaves, centred beside it, LINE_GAP between its lines.
static func new_lines() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = "Lines"
	v.add_theme_constant_override(&"separation", LINE_GAP)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v

## The top line: `lines_` and, when given, the key at its right end (place_key).
static func top_row(lines_: Control, key_: Control = null) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Top"
	row.add_theme_constant_override(&"separation", KEY_GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lines_)
	if key_ != null: place_key(row, key_)
	return row

## `key_` at the right end of `row`, centred beside the lines; a command key is compact and at least KEY_W wide.
static func place_key(row: HBoxContainer, key_: Control) -> void:
	key_.size_flags_horizontal = Control.SIZE_SHRINK_END
	key_.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if key_ is UiCommandButton:
		var b := key_ as UiCommandButton
		b.compact = true
		b.min_width = maxf(b.min_width, KEY_W)
	if key_.get_parent() != null: key_.get_parent().remove_child(key_)
	row.add_child(key_)

## The picture (40 square) at the top line's left, centred beside the lines.
func set_picture(p: Control) -> void:
	if picture != null and picture.get_parent() == top: top.remove_child(picture)
	picture = p
	if p == null: return
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(p)
	top.move_child(p, 0)

## The key (or `Built`) at the top right; null takes it away.
func set_key(k: Control) -> void:
	if key != null and key.get_parent() == top: top.remove_child(key)
	key = k
	if k != null: place_key(top, k)

## The needs as NEED-TILEs in equal columns (none hides the part). Returns the grid (null when there are none).
func set_tiles(tiles: Array, columns := UiNeedGrid.COLUMNS) -> UiNeedGrid:
	for c in needs.get_children():
		needs.remove_child(c)
		c.queue_free()
	_grid = null
	needs.visible = not tiles.is_empty()
	if tiles.is_empty(): return null
	_grid = UiNeedTile.grid(tiles, columns)
	_grid.name = "Needs"
	needs.add_child(_grid)
	return _grid

func grid() -> UiNeedGrid: return _grid

func need_tiles() -> Array: return _grid.tiles() if _grid != null else []

## MS-02 for a grey key (SEN-C-701 design v2 §2): `key_` shakes and the first short tile of `tiles` flashes amber; no
## toast, nothing sent.
static func refuse(key_: Control, tiles: Array) -> void:
	if key_ != null: UiMotion.shake(key_)
	for t in tiles:
		var tile := t as UiNeedTile
		if tile != null and is_instance_valid(tile) and tile.state() == UiNeedTile.State.SHORT:
			flash(tile)
			return

## One short tile's amber flash: the whole tile (ring, icon and words) tinted `amber` for `motion/duration/fast` (120).
static func flash(tile: Control) -> void:
	if tile == null or not tile.is_inside_tree(): return
	tile.modulate = UiTokens.COLOR_AMBER
	var tw := UiMotion.tween(tile, UiTokens.MOTION_EASING_LINEAR)
	tw.tween_interval(UiKit.secs(UiTokens.MOTION_DURATION_FAST_MS))
	tw.tween_callback(func(): tile.modulate = Color.WHITE)

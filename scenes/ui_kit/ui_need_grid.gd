class_name UiNeedGrid
extends Container
## NEED-TILEs in equal columns (C-696, owner SEN-Q-1115 “材料一行4个, 居中,平均分布, 等宽, 长名字折行处理” and SEN-Q-1117
## “详情也做替换”, C-695 v7 design): the width is shared by `columns` equal columns (a 312 row: 78 each; the 336 sheet:
## 84); each tile is centred in its column, the fifth starts the next line from the first column so the columns line up,
## the tiles of a line are top-aligned and the lines are SIZE_NEED_TILE_GAP_Y apart. Every tile is told its column's width
## (UiNeedTile.fit_width), so a long name goes on its own line under the ring and wraps within the column. The Request
## Board's rows and its request sheet (BOARD-1) use it; other screens keep UiNeedTile.group's wrap.
## C-704 (SEN-C-701 design v2 §2, owner SEN-Q-1125): every HAND-IN row (UiHandInRow: Scott's Upgrade Farm, Kitchen
## Upgrades and Animals, the bag's Blueprints page) uses it too, through UiNeedTile.grid(). With `min_column` set, a
## width that leaves a column narrower than that takes fewer columns (the Blueprints card's 124: two of 62).

## The HAND-IN row's columns and the narrowest column before it takes fewer (SEN-C-701 design v2 §2).
const COLUMNS := 4
const MIN_COLUMN := 62.0
## How far under a whole number of `min_column` a width may fall and still take it (C-707): a scaled 124 laid out as
## 123.99 keeps its two columns of 62. A tenth of a pixel, as a Control's float32 size cannot carry 0.01 exactly.
const FIT_SLACK := 0.1

var columns := COLUMNS
## The narrowest column (0: always `columns`).
var min_column := 0.0
## SEN-C-795: once one tile's name folds onto its own line, every tile's does (UiNeedTile.stack), so a card's tiles read
## alike (`Coins` / `3000/2400` beside `Stone` / `30/20`). Off: each tile folds on its own, as before.
var uniform := false
var _height := 0.0

func _init(tiles: Array = [], columns_ := 4) -> void:
	columns = maxi(1, columns_)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for t in tiles: add_child(t)

func tiles() -> Array:
	return get_children().filter(func(c): return c is Control and (c as Control).visible)

## How many columns the current width takes: `columns`, fewer when one would be narrower than `min_column` (a width
## FIT_SLACK short of a whole number of them still takes it).
func column_count() -> int:
	if min_column <= 0.0 or size.x <= 0.0: return columns
	return clampi(int(floor((size.x + FIT_SLACK) / min_column)), 1, columns)

## One column's width.
func column_width() -> float: return size.x / float(column_count())

func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN: _sort()

func _sort() -> void:
	var w := column_width()
	var n := column_count()
	var all := tiles()
	if w <= 0.0: return
	for t in all:
		if t.has_method(&"fit_width"): t.fit_width(w)
	if uniform and all.any(func(t): return t.has_method(&"stacked") and t.stacked()):
		for t in all:
			if t.has_method(&"stack"): t.stack()
	var y := 0.0
	for start in range(0, all.size(), n):
		var line := all.slice(start, start + n)
		var h := 0.0
		for t: Control in line: h = maxf(h, t.get_combined_minimum_size().y)
		for i in line.size():
			var t := line[i] as Control
			var m := t.get_combined_minimum_size()
			fit_child_in_rect(t, Rect2(Vector2(w * i + (w - m.x) * 0.5, y), m))
		y += h + UiTokens.SIZE_NEED_TILE_GAP_Y
	var height := maxf(0.0, y - UiTokens.SIZE_NEED_TILE_GAP_Y) if not all.is_empty() else 0.0
	if not is_equal_approx(height, _height):
		_height = height
		update_minimum_size()

func _get_minimum_size() -> Vector2:
	if _height > 0.0 or tiles().is_empty(): return Vector2(0.0, _height)
	# Before the first layout: the lines at the tiles' own heights.
	var all := tiles()
	var n := column_count()
	var y := 0.0
	for start in range(0, all.size(), n):
		var h := 0.0
		for t: Control in all.slice(start, start + n): h = maxf(h, t.get_combined_minimum_size().y)
		y += h + UiTokens.SIZE_NEED_TILE_GAP_Y
	return Vector2(0.0, y - UiTokens.SIZE_NEED_TILE_GAP_Y)

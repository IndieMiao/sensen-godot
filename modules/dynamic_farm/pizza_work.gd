extends RefCounted
## The pizza being made on this device (C-439; SEN-C-435 S02), as SEN-C-437 judges it (docs/plans/C-437.md): the
## player's actions on the dough in order, what they add up to (the sauce and cheese paint, the toppings and pinches on
## the dough), and the 36 cells the server scores (cell i is ring floor(i / 12), 0 innermost, of three equal rings;
## sector i % 12, sector k from +x counter-clockwise [30k°, 30k+30°); the left half x < 0 is sectors 3–8; sauce values
## by `ingredients.sauces` order). Points are the dough's: x right, y up, radius 1.
## An action is
##   {k: "sauce", c: code, p: [x, y, …]}  a ladle stroke (later strokes cover earlier ones)
##   {k: "cheese", p: [x, y, …]}           a stroke of cheese
##   {k: "top", id, x, y, r}               a topping put down (r: its turn, degrees)
##   {k: "season", id, x, y}               a pinch of a seasoning
##   {k: "after", id, x, y}                SEN-C-781: something put on after the oven (a leaf, a shaving, the burrata)
##   {k: "line", id, p: [x, y, …]}         SEN-C-781: a stroke drawn (a bacon strip, the crust, a balsamic zigzag)
##   {k: "mv", i, x, y}                    topping, pinch or stroke i (its action's index) dragged to x, y (a stroke by its
##                                         middle, all of it moved alike)
##   {k: "off", i}                         topping, pinch or stroke i dragged off the dough
## Undo takes the last action back; Clear takes them all. Saved as is in the shift's snapshot (C-435 §8.2).
## The dough (SEN-C-481, GEN-003): a new pizza starts as a ball in its bowl (BALL), is put on the board (BOARD) and rolled
## out there (`rolled` 0 → 1) until it is flat (FLAT); only flat dough takes sauce, cheese and toppings. Not sent: the
## server judges only what is on the dough. A snapshot from before it is flat dough.
## The paint's look (SEN-C-481, GEN-004): beside each sauce sample's value (what is scored) the way the last stroke over it
## went (`sauce_way`, as cos 2θ / sin 2θ so a stroke and its way back are the same line): the sauce is drawn streaked
## along the strokes that laid it; it never changes what counts as painted.

const SECTORS := 12
const RINGS := 3
const CELLS := 36
## A topping this close to the dividing line counts on both halves (server EDGE_X).
const EDGE_X := 0.06
## The paint raster over the dough's square [-1, 1]²: RASTER × RASTER samples; a sample counts as painted at PAINTED,
## a cell when at least half its samples are (the server's "一格有一半以上被涂到才算").
const RASTER := 48
const PAINTED := 0.5
## The dough's face, in dough radii: the dough art (pizza_dough.gd) is light up to about 0.95 of its radius, its edge past
## that. The sauce is scored on the face only (SEN-C-505 V-1790: painted to the light edge is painted all over); the
## server's FACE.
const FACE := 0.95
## Brush radii in dough radii (the dough is 1): the sauce ladle's spread and the cheese's.
const SAUCE_BRUSH := 0.17
const CHEESE_BRUSH := 0.15
## Points along a stroke at most this far apart (in dough radii) before the gap is filled.
const STROKE_STEP := 0.06
## SEN-C-781: a drawn stroke keeps at most this many points (the server takes 64: past it every other point goes and
## the spacing doubles, so a long stroke round the rim is kept whole); a pizza takes at most MAX_LINES strokes (the server
## 32); a stroke's points stay within LINE_REACH of the middle when it is moved.
const LINE_POINTS := 48
const MAX_LINES := 24
const LINE_REACH := 0.99
const BALL := "ball"
const BOARD := "board"
const FLAT := "flat"
## A stamp this strong turns the sample's streaks to its stroke's way.
const WAY_AT := 0.25

var actions: Array = []
## The sauce rasters, one after the other per code (1 …): 0 … 1 per sample (one array: painting writes in place).
var sauce := PackedFloat32Array()
var cheese := PackedFloat32Array()
## The toppings and pinches on the dough now: {i (action index), k ("top"/"season"/"after"/"line"), id, x, y, r, u}; `u` is true
## once cheese has been spread over it (SEN-C-753: under the cheese; put down or moved again it is on top). A stroke
## (SEN-C-781) has its points `pts` too ([x, y, …]); its x, y are their middle (what counts for its half and the cheese).
var pieces: Array = []
## Per sauce sample, the way of the last stroke over it (cos 2θ, sin 2θ); (1, 0) where none has been.
var sauce_way := PackedVector2Array()
## The dough: BALL, BOARD or FLAT, and how far it has been rolled out on the board (0 – 1).
var dough := BALL
var rolled := 0.0
var _sauces := 1

func _init(sauce_kinds := 1) -> void:
	_sauces = maxi(1, sauce_kinds)
	_clear_rasters()

func _clear_rasters() -> void:
	sauce = PackedFloat32Array()
	sauce.resize(_sauces * RASTER * RASTER)
	cheese = PackedFloat32Array()
	cheese.resize(RASTER * RASTER)
	sauce_way = PackedVector2Array()
	sauce_way.resize(RASTER * RASTER)
	sauce_way.fill(Vector2(1, 0))
	pieces = []

func is_flat() -> bool:
	return dough == FLAT

func is_empty() -> bool:
	return pieces.is_empty() and not _painted(cheese) and not _painted(sauce)

## The raster of sauce code `code` (a copy, for drawing).
func sauce_raster(code: int) -> PackedFloat32Array:
	var n := RASTER * RASTER
	return sauce.slice((code - 1) * n, code * n)

func sauce_kinds() -> int: return _sauces

func _painted(r: PackedFloat32Array) -> bool:
	for v in r: if v >= PAINTED: return true
	return false

## A stroke starts (sauce `code` or cheese); add_point extends it.
func begin_stroke(kind: String, code := 0) -> void:
	var a := {"k": kind, "p": []}
	if kind == "sauce": a.c = clampi(code, 1, _sauces)
	actions.append(a)

func add_point(x: float, y: float) -> void:
	if actions.is_empty(): return
	var a: Dictionary = actions.back()
	if not a.k in ["sauce", "cheese"]: return
	var p: Array = a.p
	var way := Vector2.ZERO
	if p.size() >= 2:
		var last := Vector2(p[-2], p[-1])
		var to := Vector2(x, y)
		if to.distance_to(last) > 0.0001: way = Vector2.from_angle(2.0 * (to - last).angle())
		var n := int(ceil(last.distance_to(to) / STROKE_STEP))
		for s in range(1, n):
			var q := last.lerp(to, float(s) / n)
			_stamp(a, q.x, q.y, way)
	_stamp(a, x, y, way)
	p.append_array([snappedf(x, 0.001), snappedf(y, 0.001)])

## A stroke that never reached the dough is not kept (nothing to undo).
func end_stroke() -> void:
	if not actions.is_empty() and actions.back().k in ["sauce", "cheese"] and actions.back().p.is_empty(): actions.pop_back()

func place(id: String, x: float, y: float, rot := 0.0, kind := "top") -> int:
	var a := {"k": kind, "id": id, "x": snappedf(x, 0.001), "y": snappedf(y, 0.001)}
	if kind == "top": a.r = snappedf(rot, 1.0)
	actions.append(a)
	pieces.append({"i": actions.size() - 1, "k": kind, "id": id, "x": a.x, "y": a.y, "r": float(a.get("r", 0.0)), "u": false})
	return actions.size() - 1

## SEN-C-781: a stroke of a drag-line ingredient begins at x, y; add_line_point draws it on, end_line keeps it (one that
## never went anywhere is not kept). Returns its action index.
func begin_line(id: String, x: float, y: float) -> int:
	if pieces.filter(func(q): return q.k == "line").size() >= MAX_LINES: return -1
	actions.append({"k": "line", "id": id, "p": [snappedf(x, 0.001), snappedf(y, 0.001)]})
	pieces.append({"i": actions.size() - 1, "k": "line", "id": id, "x": snappedf(x, 0.001), "y": snappedf(y, 0.001), "r": 0.0, "u": false,
		"pts": actions.back().p})
	return actions.size() - 1

## The stroke under way goes on to x, y (points closer than STROKE_STEP to the last are not kept; at most LINE_POINTS).
func add_line_point(x: float, y: float) -> void:
	if actions.is_empty() or actions.back().k != "line": return
	var a: Dictionary = actions.back()
	var p: Array = a.p
	if Vector2(p[-2], p[-1]).distance_to(Vector2(x, y)) < STROKE_STEP * int(a.get("s", 1)): return
	p.append_array([snappedf(x, 0.001), snappedf(y, 0.001)])
	if p.size() >= LINE_POINTS * 2:
		# Too many points: every other one goes (the first and the last kept), in place (the piece shares the array).
		var kept: Array = []
		var n := p.size() / 2
		for j in n:
			if j % 2 == 0 or j == n - 1: kept.append_array([p[2 * j], p[2 * j + 1]])
		p.clear()
		p.append_array(kept)
		a.s = int(a.get("s", 1)) * 2
	_line_middle(pieces.back())

func end_line() -> void:
	if actions.is_empty() or actions.back().k != "line": return
	if actions.back().p.size() < 4:
		actions.pop_back()
		pieces.pop_back()

## A stroke's x, y: the middle of its points; `ax`, `ay` the point of it nearest that middle (where the cheese is looked
## for: a ring round the rim is under the cheese only if the cheese reaches the rim).
static func _line_middle(piece: Dictionary) -> void:
	var p: Array = piece.pts
	var at := Vector2.ZERO
	for j in range(0, p.size() - 1, 2): at += Vector2(p[j], p[j + 1])
	at /= maxf(1.0, p.size() / 2.0)
	piece.x = snappedf(at.x, 0.001)
	piece.y = snappedf(at.y, 0.001)
	var near := Vector2(p[0], p[1])
	for j in range(0, p.size() - 1, 2):
		if Vector2(p[j], p[j + 1]).distance_to(at) < near.distance_to(at): near = Vector2(p[j], p[j + 1])
	piece.ax = near.x
	piece.ay = near.y

## Whether stroke (or piece) `i` moved to x, y keeps all of it on the dough (a piece always does).
func move_fits(i: int, x: float, y: float) -> bool:
	for piece: Dictionary in pieces:
		if int(piece.i) != i or not piece.has("pts"): continue
		var d := Vector2(x, y) - Vector2(piece.x, piece.y)
		for j in range(0, piece.pts.size() - 1, 2):
			if (Vector2(piece.pts[j], piece.pts[j + 1]) + d).length() > LINE_REACH: return false
	return true

func move(i: int, x: float, y: float) -> void:
	actions.append({"k": "mv", "i": i, "x": snappedf(x, 0.001), "y": snappedf(y, 0.001)})
	for piece: Dictionary in pieces:
		if piece.i != i: continue
		if piece.has("pts"):
			# A stroke moves by its middle, every point alike.
			var d := Vector2(actions.back().x, actions.back().y) - Vector2(piece.x, piece.y)
			var moved: Array = []
			for j in range(0, piece.pts.size() - 1, 2): moved.append_array([snappedf(piece.pts[j] + d.x, 0.001), snappedf(piece.pts[j + 1] + d.y, 0.001)])
			piece.pts = moved
			piece.ax = float(piece.ax) + d.x
			piece.ay = float(piece.ay) + d.y
		piece.x = actions.back().x; piece.y = actions.back().y; piece.u = false

func remove(i: int) -> void:
	actions.append({"k": "off", "i": i})
	pieces = pieces.filter(func(p): return p.i != i)

## How many of one topping (or pinches of a seasoning) are on the dough: every piece put down and not taken off counts
## once (T-01, GEN-009); with `half` ("L" / "R") those that count on that half as the server counts them (a piece on the
## dividing line, within EDGE_X, counts on both).
func count(id: String, half := "") -> int:
	var n := 0
	for p: Dictionary in pieces:
		if p.id == id and (half == "" or halves_at(float(p.x)).has(half)): n += 1
	return n

## The piece nearest the point within `reach` (dough radii), -1 for none: what a press and drag on the dough moves.
func piece_at(x: float, y: float, reach := 0.13) -> int:
	var best := -1
	var near := reach
	for piece: Dictionary in pieces:
		var d := Vector2(piece.x, piece.y).distance_to(Vector2(x, y))
		# A stroke (SEN-C-781) is taken by any of its points, not its middle (a ring's middle is the pizza's).
		if piece.has("pts"):
			d = INF
			for j in range(0, piece.pts.size() - 1, 2): d = minf(d, Vector2(piece.pts[j], piece.pts[j + 1]).distance_to(Vector2(x, y)))
		if d <= near: near = d; best = int(piece.i)
	return best

func undo() -> bool:
	if actions.is_empty(): return false
	actions.pop_back()
	rebuild()
	return true

## Clear: everything off the dough (the dough stays as it is).
func clear() -> void:
	actions = []
	_clear_rasters()

## Everything worked out again from the actions (after undo, or a snapshot read back).
func rebuild() -> void:
	_clear_rasters()
	var kept := actions
	actions = []
	for a: Dictionary in kept:
		match str(a.get("k", "")):
			"sauce", "cheese":
				actions.append({"k": a.k, "p": []} if a.k == "cheese" else {"k": a.k, "c": clampi(int(a.get("c", 1)), 1, _sauces), "p": []})
				var p: Array = a.get("p", [])
				for j in range(0, p.size() - 1, 2): add_point(float(p[j]), float(p[j + 1]))
			"top", "season", "after":
				place(str(a.id), float(a.x), float(a.y), float(a.get("r", 0.0)), a.k)
			"line":
				var p: Array = a.get("p", [])
				if p.size() < 4 or begin_line(str(a.id), float(p[0]), float(p[1])) < 0: continue
				for j in range(2, p.size() - 1, 2):
					actions.back().p.append_array([float(p[j]), float(p[j + 1])])
				_line_middle(pieces.back())
			"mv": move(int(a.i), float(a.x), float(a.y))
			"off": remove(int(a.i))

## One brush stamp at x, y: a soft disc; sauce of another code under it gives way (the later stroke covers). `way` is the
## stroke's (cos 2θ, sin 2θ) there, ZERO at its first point.
func _stamp(a: Dictionary, x: float, y: float, way := Vector2.ZERO) -> void:
	var cheese_stroke: bool = a.k == "cheese"
	var radius := CHEESE_BRUSH if cheese_stroke else SAUCE_BRUSH
	var step := 2.0 / RASTER
	var c0 := maxi(0, int((x - radius + 1.0) / step))
	var c1 := mini(RASTER - 1, int((x + radius + 1.0) / step))
	var r0 := maxi(0, int((1.0 - y - radius) / step))
	var r1 := mini(RASTER - 1, int((1.0 - y + radius) / step))
	var cells := sample_cells()
	for row in range(r0, r1 + 1):
		for col in range(c0, c1 + 1):
			var i := row * RASTER + col
			if cells[i] < 0: continue
			var p := sample_point(i)
			var d := p.distance_to(Vector2(x, y))
			if d >= radius: continue
			var v := 1.0 if d < radius * 0.6 else (radius - d) / (radius * 0.4)
			if cheese_stroke:
				cheese[i] = maxf(cheese[i], v)
				if v >= 1.0: _cover(i)
			else:
				var code: int = a.c
				for k in _sauces:
					var at := k * RASTER * RASTER + i
					sauce[at] = maxf(sauce[at], v) if k == code - 1 else minf(sauce[at], 1.0 - v)
				if way != Vector2.ZERO and v >= WAY_AT: sauce_way[i] = way

## Cheese spread fully over sample `i` covers the pieces lying on it (SEN-C-753: under the cheese).
func _cover(i: int) -> void:
	for piece: Dictionary in pieces:
		if not piece.u and sample_at(float(piece.get("ax", piece.x)), float(piece.get("ay", piece.y))) == i: piece.u = true

## The raster sample a point of the dough is in.
static func sample_at(x: float, y: float) -> int:
	var step := 2.0 / RASTER
	return clampi(int((1.0 - y) / step), 0, RASTER - 1) * RASTER + clampi(int((x + 1.0) / step), 0, RASTER - 1)

## Whether the piece of action `i` is under the cheese.
func under_cheese(i: int) -> bool:
	for piece: Dictionary in pieces:
		if int(piece.i) == i: return piece.u == true
	return false

## The sauce grid SEN-C-437 takes: per cell the code covering at least half of it, else 0.
func sauce_grid() -> Array:
	var out: Array = []
	out.resize(CELLS)
	out.fill(0)
	var fractions: Array = []
	for k in _sauces: fractions.append(_cell_fractions(sauce_raster(k + 1)))
	for cell in CELLS:
		var best := 0.0
		for k in _sauces:
			if fractions[k][cell] >= 0.5 and fractions[k][cell] > best: best = fractions[k][cell]; out[cell] = k + 1
	return out

## SEN-C-505: what the server scores the sauce by (it weighs each cell by its area): per sauce code (1 …) the share of each
## cell's samples on the dough's face (within FACE) painted with it, to 0.001; a sample painted with two counts for the
## stronger only.
func sauce_shares() -> Array:
	var n := RASTER * RASTER
	var hit: Array = []
	for k in _sauces:
		var h := PackedFloat32Array(); h.resize(CELLS); hit.append(h)
	var all := PackedFloat32Array(); all.resize(CELLS)
	var cells := sample_cells()
	for i in n:
		var c := cells[i]
		if c < 0 or sample_point(i).length() > FACE: continue
		all[c] += 1.0
		var best := -1
		for k in _sauces:
			if sauce[k * n + i] >= PAINTED and (best < 0 or sauce[k * n + i] > sauce[best * n + i]): best = k
		if best >= 0: hit[best][c] += 1.0
	return hit.map(func(h: PackedFloat32Array):
		var out: Array = []
		for c in CELLS: out.append(snappedf(h[c] / all[c], 0.001) if all[c] > 0.0 else 0.0)
		return out)

func cheese_grid() -> Array:
	var f := _cell_fractions(cheese)
	var out: Array = []
	for cell in CELLS: out.append(1 if f[cell] >= 0.5 else 0)
	return out

## Per cell, the share of its samples painted.
func _cell_fractions(r: PackedFloat32Array) -> PackedFloat32Array:
	var hit := PackedFloat32Array(); hit.resize(CELLS)
	var all := PackedFloat32Array(); all.resize(CELLS)
	var cells := sample_cells()
	for i in r.size():
		var c := cells[i]
		if c < 0: continue
		all[c] += 1.0
		if r[i] >= PAINTED: hit[c] += 1.0
	for c in CELLS: hit[c] = hit[c] / all[c] if all[c] > 0.0 else 0.0
	return hit

## The toppings and pinches as SEN-C-437 takes them: [[id, x, y, under], …] (SEN-C-753: under is 1 for a piece the cheese
## covers when handed over, judged against its placement); `layered` false leaves it off (SEN-C-781: what goes on after the
## oven is never under the cheese).
func points(kind: String, layered := true) -> Array:
	return pieces.filter(func(p): return p.k == kind).map(func(p): return [p.id, p.x, p.y, 1 if p.u else 0] if layered else [p.id, p.x, p.y])

## SEN-C-781: the strokes as the server takes them: [{id, pts: [[x, y], …], under}, …] (under: its middle under the cheese).
func strokes() -> Array:
	return pieces.filter(func(p): return p.k == "line").map(func(p):
		var pts: Array = []
		for j in range(0, p.pts.size() - 1, 2): pts.append([p.pts[j], p.pts[j + 1]])
		return {"id": p.id, "pts": pts, "under": 1 if p.u else 0})

func to_dict() -> Dictionary:
	return {"actions": actions.duplicate(true), "dough": dough, "rolled": snappedf(rolled, 0.001)}

static func from_dict(d: Variant, sauce_kinds: int) -> RefCounted:
	var w = load("res://modules/dynamic_farm/pizza_work.gd").new(sauce_kinds)
	if d is Dictionary:
		var kept := str(d.get("dough", FLAT))
		w.dough = kept if kept in [BALL, BOARD, FLAT] else FLAT
		w.rolled = 1.0 if w.dough == FLAT else clampf(float(d.get("rolled", 0.0)), 0.0, 1.0)
		if w.dough == BALL: w.rolled = 0.0
	if d is Dictionary and d.get("actions") is Array:
		w.actions = d.actions.filter(func(a): return a is Dictionary)
		# Anything on the dough means it was flat (a snapshot cannot hold paint on a ball).
		if not w.actions.is_empty(): w.dough = FLAT; w.rolled = 1.0
		w.rebuild()
	return w

# ---------------------------------------------------------------- the cells
## Which of the 36 cells a point of the dough (x right, y up, radius 1) is in; -1 off the dough.
static func cell_at(x: float, y: float) -> int:
	var r := sqrt(x * x + y * y)
	if r > 1.0: return -1
	var deg := fposmod(rad_to_deg(atan2(y, x)), 360.0)
	return mini(RINGS - 1, int(r * RINGS)) * SECTORS + mini(SECTORS - 1, int(deg / 30.0))

## The cell is on the left half (sectors 3–8, x < 0).
static func left_cell(i: int) -> bool:
	var s := i % SECTORS
	return s >= 3 and s <= 8

## The halves a topping at x counts on.
static func halves_at(x: float) -> Array:
	return ["L", "R"] if absf(x) < EDGE_X else ["L"] if x < 0.0 else ["R"]

## The raster sample i's point on the dough.
static func sample_point(i: int) -> Vector2:
	var step := 2.0 / RASTER
	return Vector2(-1.0 + (i % RASTER + 0.5) * step, 1.0 - (i / RASTER + 0.5) * step)

static var _sample_cells := PackedInt32Array()
## Each raster sample's cell (-1 off the dough), worked out once.
static func sample_cells() -> PackedInt32Array:
	if _sample_cells.is_empty():
		_sample_cells.resize(RASTER * RASTER)
		for i in RASTER * RASTER:
			var p := sample_point(i)
			_sample_cells[i] = cell_at(p.x, p.y)
	return _sample_cells

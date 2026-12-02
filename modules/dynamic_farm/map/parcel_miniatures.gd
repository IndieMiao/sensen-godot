extends Node
## C-314 (SEN-C-200 3b/3c, owner SEN-C-303#3): every claimed parcel the map has a C-312 `mini` for (own or someone
## else's) stands on the tilted map as a miniature put together from the C-313 parts the owner approved (Q-476, Q-484):
## the clearing tier's base (tiers set by the server's map_mini.tier_min_tilled, approved in Q-485) and one part per main
## building (cottage, coop, barn, sheep pen) at its place and turn in the farm. The parcel's own 3D building goes, the
## miniature stands where it was; selecting the parcel keeps it a miniature. The camera never moves for it (LOCK-08).
## Parcels nobody owns (C-286's offered houses among them) have no farm, so they never get one: their gold 3D house, the
## ring on it and the claim celebration stay as they were.
##
## The server sends grid cells, not places (docs/plans/C-312.md): each parcel's farm JSON (the dataset's farms/<id>.json,
## the same file the farm opens) gives the grid's UTM origin, turn and real cell size, read once per parcel and kept.
## Only this node computes positions; the native layer draws what it is sent (ParcelMapController.kt, docs/plans/C-314.md
## for the axis conventions shared with the C-313 kit).
const Contract := preload("res://modules/dynamic_farm/map/geo_contract.gd")
const RULES := "res://assets/farm/data/dynamic_farm.json"
## The C-313 parts (assets/dynamic_farm/map_miniatures/, packaged for Mapbox by tools/android/setup_android_build.sh).
const BASES := ["base_1", "base_2", "base_3"]
const BUILDINGS := ["cottage", "coop", "barn", "sheep_pen"]
## C-313 kit: the base is 16 × 16 units with its deck at 0.5; buildings are authored in cells (one unit a cell).
const BASE_UNITS := 16.0
const BASE_DECK := 0.5
## ParcelPayload.miniatures' bounds: a part's scale stays within (0, 100].
const MAX_SCALE := 100.0
## Defaults, config.json `miniatures` overrides: the most parts sent at once (SEN-C-200 §3 budget: about 200 on screen;
## the nearest to the view first, the selected parcel and the home before them), and how much larger than its true size
## each building stands (1 = the farm's own proportions).
const MAX_PARTS := 200
const MAX_PARTS_LIMIT := 2000
const BUILDING_SCALE := 1.0
## Farm JSONs read at once, and how many parcels' frames are kept.
const MAX_FETCHES := 4
const MAX_FRAMES := 600
## A farm JSON that fails is tried this many times per map visit.
const MAX_TRIES := 2
## Mapbox's model-rotation z turns clockwise seen from above (its mercator frame has y pointing south, docs/plans/C-314.md).
const YAW_CLOCKWISE := true
## UTM zone 10N (EPSG:32610), the datasets' frame (tools/dynamic_farm_gen/src/geo.ts).
const UTM_CRS := "EPSG:32610"
const A := 6378137.0
const F := 1.0 / 298.257223563
const K0 := 0.9996
const LON0 := -123.0
const FALSE_EASTING := 500000.0

var api: Node # geo_api.gd (the selection's)
var bridge: MapBridge
## The selection controller: its manifest (the map's release) and release_base() (earlier releases, C-113).
var selector: Node
var max_parts := MAX_PARTS
var building_scale := BUILDING_SCALE
## C-312 map_mini.types shared with the server: the building types the map shows, in order.
var types: Array = BUILDINGS.duplicate()
var _frames := {} # "<release>|<id>" -> frame (see frame()); oldest first
var _tries := {}
var _loading := {}
var _queue: Array = []
var _parts := {} # "<release>|<id>" -> [mini, parts] last built
var _epoch := 0
var _generation := -1
var _sent := ""
var _claims: Node
var _selected := ""
var _center := PackedFloat64Array()
var _key := []

func _init() -> void:
	var parser := JSON.new()
	if FileAccess.file_exists(RULES) and parser.parse(FileAccess.get_file_as_string(RULES)) == OK and parser.data is Dictionary:
		var listed = parser.data.get("map_mini", {}).get("types") if parser.data.get("map_mini") is Dictionary else null
		if listed is Array: types = listed.filter(func(t): return t in BUILDINGS)

## config.json `miniatures`: {max_parts, building_scale}; anything missing or odd keeps the default.
func configure(config: Dictionary) -> void:
	var raw = config.get("miniatures")
	if not raw is Dictionary: return
	var parts = raw.get("max_parts")
	if (parts is int or parts is float) and is_finite(float(parts)): max_parts = int(clampf(float(parts), 0, MAX_PARTS_LIMIT))
	var scale = raw.get("building_scale")
	if (scale is int or scale is float) and is_finite(float(scale)): building_scale = clampf(float(scale), 0.5, 3.0)

## Sends this generation the miniatures of `claims`' parcels (owners with a mini); reads farm JSONs still missing.
## Cheap when nothing changed: call it from every render.
func sync(generation: int, claims: Node, selected: String, center := PackedFloat64Array()) -> void:
	if bridge == null or claims == null or generation <= 0: return
	_claims = claims; _selected = selected
	if not center.is_empty(): _center = center
	var key := [generation, claims.revision, selected, _frames.size(), _center]
	if key == _key: return
	_key = key
	if generation != _generation: _generation = generation; _sent = ""
	_build()

## The view moved: with more parts than max_parts the nearest change.
func recenter(center: PackedFloat64Array) -> void:
	if center.size() == 2: _center = center
	if _claims != null: sync(_generation, _claims, _selected, center)

## Leaving the map: reads in flight are retired; frames already read stay for the next visit.
func pause() -> void:
	_epoch += 1; _loading = {}; _queue = []; _tries = {}; _generation = -1; _sent = ""; _key = []

func _build() -> void:
	var map_release := str(selector.manifest.get("dataset_version", "")) if selector != null else ""
	if map_release.is_empty(): return
	var home := str(_claims.mine.get("parcel_id", ""))
	var rows: Array = [] # [order, distance, id, parts]
	var wanted: Array = []
	for id in _claims.owners:
		var row: Dictionary = _claims.owners[id]
		var mini = row.get("mini")
		if not row.get("owner") in ["mine", "other"] or not mini is Dictionary or mini.is_empty(): continue
		var release := str(mini.get("dataset_version", map_release))
		if release != map_release and str(selector.release_base(release)).is_empty(): continue # Its grid is not served.
		var key := release + "|" + str(id)
		var order := 0 if id == _selected else 1 if id == home else 2
		if not _frames.has(key):
			if not _loading.has(key) and int(_tries.get(key, 0)) < MAX_TRIES: wanted.append([order, key, str(id), release])
			continue
		var frame: Dictionary = _frames[key]
		if frame.is_empty(): continue
		var built: Array = _parts.get(key, [])
		if built.is_empty() or built[0] != mini:
			built = [mini.duplicate(true), parts(mini, frame, types, building_scale)]; _parts[key] = built
		var list: Array = built[1]
		if list.is_empty(): continue
		rows.append([order, _distance(list[0]), str(id), list])
	rows.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array = []
	var used := 0
	for row in rows:
		if used + row[3].size() > max_parts: continue # Smaller parcels further out may still fit.
		used += row[3].size()
		out.append({"block_id": row[2], "parts": row[3]})
	var payload := JSON.stringify({"parcels": out}, "", false, true)
	if payload != _sent:
		_sent = payload
		bridge.set_parcel_miniatures(_generation, payload)
	wanted.sort_custom(func(a, b): return a[0] < b[0])
	for w in wanted:
		if not _queue.any(func(q): return q[1] == w[1]): _queue.append(w)
	_queue.sort_custom(func(a, b): return a[0] < b[0])
	_pump()

func _distance(part: Array) -> float:
	if _center.size() != 2: return 0.0
	var dx := (float(part[1]) - _center[0]) * cos(deg_to_rad(_center[1]))
	return dx * dx + pow(float(part[2]) - _center[1], 2.0)

func _pump() -> void:
	while _loading.size() < MAX_FETCHES and not _queue.is_empty():
		var next: Array = _queue.pop_front()
		if _frames.has(next[1]) or _loading.has(next[1]): continue
		_read(next[1], next[2], next[3])

func _read(key: String, id: String, release: String) -> void:
	if api == null or selector == null: return
	var epoch := _epoch
	_loading[key] = true
	_tries[key] = int(_tries.get(key, 0)) + 1
	var map_release := str(selector.manifest.get("dataset_version", ""))
	var farm: Dictionary = await api.request(Contract.farm_path(id), "", "" if release == map_release else str(selector.release_base(release)))
	if epoch != _epoch: return
	_loading.erase(key)
	var code := str(farm.get("code", ""))
	if code == "superseded": _tries[key] = int(_tries[key]) - 1 # The map's reads were cut off (Retry): not a failure.
	# Transport failures are tried again (on the next sync); an answer that is not this parcel's farm is not.
	var retry: bool = farm.get("ok") == false and code not in ["http", "integrity", "invalid_response"] and int(_tries[key]) < MAX_TRIES
	if not retry:
		_frames.erase(key)
		_frames[key] = frame(farm, id, release)
		while _frames.size() > MAX_FRAMES:
			var oldest = _frames.keys()[0]
			_frames.erase(oldest); _parts.erase(oldest)
	_key = []
	if _claims != null and _generation > 0: sync(_generation, _claims, _selected, _center)
	_pump()

## What the map needs of a farm JSON: the grid's UTM origin (grid point 0, 0), its turn, the real cell size and the core
## cells' box [min x, min y, max x, max y) in cells. {} for anything that is not this parcel's farm in this release.
static func frame(farm: Variant, id: String, release: String) -> Dictionary:
	if not farm is Dictionary or not Contract.farm_matches(farm, id, release): return {}
	var t = farm.get("source_transform")
	if not t is Dictionary or t.get("crs") != UTM_CRS: return {}
	var origin = t.get("origin_m")
	if not origin is Array or origin.size() != 2 or not _finite(origin[0]) or not _finite(origin[1]) or not _finite(t.get("rotation_deg")): return {}
	var cell = farm.get("source_cell_m")
	if not _finite(cell) or float(cell) <= 0.0 or float(cell) > 10.0: return {}
	var grid = farm.get("grid")
	if not grid is Dictionary or not _whole(grid.get("width"), 1, 544) or not _whole(grid.get("height"), 1, 544): return {}
	var zones = farm.get("zones")
	var runs = zones.get("core", {}).get("runs") if zones is Dictionary and zones.get("core") is Dictionary else null
	if not runs is Array or runs.is_empty(): return {}
	var box := [INF, INF, -INF, -INF]
	for run in runs:
		if not run is Array or run.size() < 3 or not _whole(run[0], 0, int(grid.height) - 1) or not _whole(run[1], 0, int(grid.width) - 1) \
			or not _whole(run[2], 1, int(grid.width) - int(run[1])): return {}
		box = [minf(box[0], run[1]), minf(box[1], run[0]), maxf(box[2], float(run[1]) + float(run[2])), maxf(box[3], float(run[0]) + 1.0)]
	return {"origin": [float(origin[0]), float(origin[1])], "rotation": float(t.rotation_deg), "cell": float(cell), "box": box}

## A C-312 mini as the map keeps it, {} if anything is off: {tier 1–3, buildings [[type, x, y, turn]], dataset_version?}.
static func parse_mini(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not _whole(raw.get("tier"), 1, 3): return {}
	var list = raw.get("buildings")
	if not list is Array or list.size() > 16: return {}
	var buildings: Array = []
	for b in list:
		if not b is Array or b.size() != 4 or not b[0] is String or b[0].length() > 40 or not _whole(b[3], 0, 3): return {}
		if not _finite(b[1]) or not _finite(b[2]) or float(b[1]) < 0.0 or float(b[2]) < 0.0 or float(b[1]) > 10000.0 or float(b[2]) > 10000.0: return {}
		buildings.append([b[0], float(b[1]), float(b[2]), int(b[3])])
	var out := {"tier": int(raw.tier), "buildings": buildings}
	if raw.has("dataset_version"):
		if not Contract.valid_dataset(raw.dataset_version): return {}
		out["dataset_version"] = raw.dataset_version
	return out

## One parcel's parts for the native model layer: [model, lng, lat, yaw, [scale x, y, z], lift] each, the base first.
## Positions follow the farm grid exactly (C-312 cells through the farm's UTM frame); the base covers the core's box,
## a building stands on the base's deck at its footprint's middle, turned as in the farm (docs/plans/C-314.md).
static func parts(mini: Dictionary, frame: Dictionary, shown: Array = BUILDINGS, scale := BUILDING_SCALE) -> Array:
	if frame.is_empty() or not _whole(mini.get("tier"), 1, 3): return []
	var box: Array = frame.box
	var cell: float = frame.cell
	var w: float = (box[2] - box[0]) * cell
	var d: float = (box[3] - box[1]) * cell
	# The kit's base is square; stretched to the box, its long side along the model's x. Its height takes the short
	# side's stretch, so it reads the same whichever axis order Mapbox scales in (x, then the model's z or its y).
	var turn := 0 if w >= d else 1
	var long := maxf(w, d) / BASE_UNITS
	var short := minf(w, d) / BASE_UNITS
	if short <= 0.0 or long > MAX_SCALE: return [] # Native refuses the whole batch over its bounds.
	var out: Array = [[BASES[int(mini.tier) - 1]] + _place(frame, (box[0] + box[2]) * 0.5, (box[1] + box[3]) * 0.5, turn)
		+ [[long, short, short], 0.0]]
	var deck := BASE_DECK * short
	var size := cell * scale
	for b in mini.get("buildings", []):
		if not b[0] in shown or not b[0] in BUILDINGS: continue
		out.append([b[0]] + _place(frame, float(b[1]), float(b[2]), int(b[3])) + [[size, size, size], deck])
	return out

## [lng, lat, yaw] of grid point (x, y) for a model turned `turn` quarters in the farm (FarmBuilding.transform: the
## model's front, +Z, faces −y on the grid at 0, +x at 1). The grid lies turned rotation_deg anticlockwise from east.
static func _place(frame: Dictionary, x: float, y: float, turn: int) -> Array:
	var r := deg_to_rad(float(frame.rotation))
	var c: float = frame.cell
	var e: float = frame.origin[0] + (x * cos(r) - y * sin(r)) * c
	var n: float = frame.origin[1] + (x * sin(r) + y * cos(r)) * c
	var ll := utm_to_lonlat(e, n)
	var anticlockwise := float(frame.rotation) + turn * 90.0
	return [ll[0], ll[1], fposmod(-anticlockwise if YAW_CLOCKWISE else anticlockwise, 360.0)]

## UTM zone 10N easting/northing (metres) to WGS84 [lng, lat]: Krüger's series (Karney 2011), the inverse of the
## generator's toUtm(), sub-millimetre inside the zone.
static func utm_to_lonlat(easting: float, northing: float) -> PackedFloat64Array:
	var n := F / (2.0 - F)
	var n2 := n * n; var n3 := n2 * n; var n4 := n3 * n; var n5 := n4 * n; var n6 := n5 * n
	var a_hat := (A / (1.0 + n)) * (1.0 + n2 / 4.0 + n4 / 64.0 + n6 / 256.0)
	var beta := [
		n / 2.0 - 2.0 * n2 / 3.0 + 37.0 * n3 / 96.0 - n4 / 360.0 - 81.0 * n5 / 512.0 + 96199.0 * n6 / 604800.0,
		n2 / 48.0 + n3 / 15.0 - 437.0 * n4 / 1440.0 + 46.0 * n5 / 105.0 - 1118711.0 * n6 / 3870720.0,
		17.0 * n3 / 480.0 - 37.0 * n4 / 840.0 - 209.0 * n5 / 4480.0 + 5569.0 * n6 / 90720.0,
		4397.0 * n4 / 161280.0 - 11.0 * n5 / 504.0 - 830251.0 * n6 / 7257600.0,
		4583.0 * n5 / 161280.0 - 108847.0 * n6 / 3991680.0,
		20648693.0 * n6 / 638668800.0,
	]
	var e := sqrt(F * (2.0 - F))
	var xi := northing / (K0 * a_hat)
	var eta := (easting - FALSE_EASTING) / (K0 * a_hat)
	var xi_p := xi; var eta_p := eta
	for j in range(1, 7):
		xi_p -= beta[j - 1] * sin(2.0 * j * xi) * cosh(2.0 * j * eta)
		eta_p -= beta[j - 1] * cos(2.0 * j * xi) * sinh(2.0 * j * eta)
	var tau_p := sin(xi_p) / sqrt(sinh(eta_p) * sinh(eta_p) + cos(xi_p) * cos(xi_p))
	var lam := atan2(sinh(eta_p), cos(xi_p))
	var tau := tau_p
	for i in 5: # Newton on tau: converges to double precision in two or three steps.
		var s := sinh(e * _atanh(e * tau / sqrt(1.0 + tau * tau)))
		var tp := tau * sqrt(1.0 + s * s) - s * sqrt(1.0 + tau * tau)
		tau += (tau_p - tp) / sqrt(1.0 + tp * tp) * (1.0 + (1.0 - e * e) * tau * tau) / ((1.0 - e * e) * sqrt(1.0 + tau * tau))
	return PackedFloat64Array([LON0 + rad_to_deg(lam), rad_to_deg(atan(tau))])

static func _atanh(x: float) -> float: return 0.5 * log((1.0 + x) / (1.0 - x))

static func _finite(v: Variant) -> bool: return (v is int or v is float) and is_finite(float(v))

static func _whole(v: Variant, low: int, high: int) -> bool:
	return _finite(v) and float(v) == floorf(float(v)) and float(v) >= low and float(v) <= high

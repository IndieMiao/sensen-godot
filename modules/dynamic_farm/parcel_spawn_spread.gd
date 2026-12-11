extends RefCounted
## C-731 (SEN-C-532#89 observation B): players who come into a shared room no longer all stand on the door's one spot,
## where the figures and names piled up (a tap on them opened the player's own emote ring, or went through a name to the
## door's `Map` strip). The client names its places on the visit's first join, in order: the door's spawn first, then
## places round it, nearest first; the server (rooms.ts freePlace, q(311)) stands the newcomer on the first nobody in the
## layer is near (SPAWN_FREE_M) and says where in `joined.spawn`. A lone player still comes in at the door.
## The places are picked from the floor the spawn reaches (the room's walkable grid, so walls, the counter and the tables
## shape them), the nearest walk first: within Settings.reach_m's walk of the spawn (not round the counter to the staff
## side), no nearer the door than the spawn (clear of the door and its `Map`
## strip), clear of the keepers and seats, with a cell of floor round them, and apart from each other as the camera sees
## them: side by side `spacing_m` (two bodies' width and a gap), or one behind the other `depth_m` (the one behind shows
## its head and name over the one in front). The numbers are the room's to set (Settings).

## The server reads at most this many (rooms.ts SPAWN_CANDIDATES_MAX): the spawn and twelve places.
const MAX := 13

## How the places are spread (C-731's defaults; a room may hand in its own).
class Settings extends RefCounted:
	## Side by side on screen (across the camera's view), places at least this far apart (m).
	var spacing_m := 0.75
	## Or one behind the other (along the camera's view), at least this far (m).
	var depth_m := 1.4
	## No place further than this walk from the spawn (m, along the grid's four directions).
	var reach_m := 5.5
	## No place this near a keeper or a seat (m).
	var clear_of_m := 0.6

## The floor's right and behind as a camera looking back along `cam_dir` (from what it looks at towards the camera, as
## P0Room's _cam_dir) sees them (unit, y 0): behind is its forward laid flat, right its x axis.
static func axes(cam_dir: Vector3) -> Array[Vector3]:
	var behind := Vector3(-cam_dir.x, 0, -cam_dir.z).normalized()
	var right := behind.cross(Vector3.UP).normalized()
	return [right, behind]

## Whether two floor points are apart enough for the spread: side by side s.spacing_m, or one behind the other s.depth_m.
static func apart(a: Vector3, b: Vector3, right: Vector3, behind: Vector3, s: Settings) -> bool:
	var d := b - a
	return absf(d.dot(right)) >= s.spacing_m or absf(d.dot(behind)) >= s.depth_m

## The places to send, in the same space as `spawn` (x / z): `spawn` first, then up to MAX - 1 more from `candidates`
## (floor points, tried in their order: candidates() gives the nearest walk first), each `apart` from the spawn and
## every place already taken.
static func places(spawn: Vector3, candidates: Array, right: Vector3, behind: Vector3, s: Settings = null) -> Array[Vector2]:
	if s == null: s = Settings.new()
	var taken: Array[Vector3] = [spawn]
	for p in candidates:
		if taken.size() >= MAX: break
		if taken.all(func(t: Vector3) -> bool: return apart(t, p, right, behind, s)): taken.append(p)
	var out: Array[Vector2] = []
	for t in taken: out.append(Vector2(t.x, t.z))
	return out

## The floor points a newcomer may stand on in `bp` (world, at the spawn's height), the nearest walk from `spawn` first:
## the centres of the cells it reaches (one flood, 4-neighbour as P0RoomNav walks) within s.reach_m of walking, with
## floor all round them, no nearer `door` than the spawn, and s.clear_of_m from each of `avoid` (world points: the
## keepers, the seats).
static func candidates(bp: FarmBlueprint, spawn: Vector3, door: Vector3, avoid: Array, s: Settings = null) -> Array:
	if s == null: s = Settings.new()
	var out: Array = []
	var origin := P0RoomNav.nearest_walkable(bp, spawn)
	if origin == Vector3.INF: return out
	var start := bp.world_to_cell(origin)
	var steps := {start: 0}
	var queue: Array[Vector2i] = [start]
	var i := 0
	var from_door := _flat(spawn, door) - 0.01
	var most := int(floor(s.reach_m / maxf(bp.cell_m, 0.01)))
	while i < queue.size():
		var c := queue[i]
		i += 1
		var w := bp.cell_to_world(c)
		w.y = spawn.y
		if _flat(w, door) >= from_door and _open(bp, c) and avoid.all(func(a: Vector3) -> bool: return _flat(w, a) >= s.clear_of_m):
			out.append(w)
		if int(steps[c]) >= most: continue
		for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + step
			if steps.has(n) or not bp.is_walkable(n): continue
			steps[n] = int(steps[c]) + 1
			queue.append(n)
	return out

## The cell and the eight round it are floor.
static func _open(bp: FarmBlueprint, c: Vector2i) -> bool:
	for j in range(-1, 2):
		for k in range(-1, 2):
			if not bp.is_walkable(c + Vector2i(k, j)): return false
	return true

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

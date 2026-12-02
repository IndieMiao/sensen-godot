extends SceneTree
## C-373 end to end on a real dynamic farm room server: Washington Square at a few frames a second, the player standing
## still, must keep its room connection for E2E_SECONDS (default 300) without the server closing it as idle.
##
##   cd server && PORT=3987 QA_PARCEL_ONLINE=1 PARCEL_GEOMETRY=0 GOOGLE_CLIENT_IDS= ./node_modules/.bin/tsx tools/dynamicfarm_qa_server.ts
##   SENSEN_LANGUAGE=en SENSEN_OFFLINE=1 E2E_BASE=http://127.0.0.1:3987/v1 E2E_FRAME_MS=500 E2E_SECONDS=300 \
##     godot --headless --path . -s res://tools/dev/c373_slow_frames_e2e.gd
##
## E2E_FRAME_MS (default 500, 2 frames a second) blocks each frame that long, as a software-rendered emulator does: Godot
## then clamps every frame's delta to max_physics_steps_per_frame / physics_ticks_per_second (8/60 s), so the frames'
## deltas add up to far less than the real time (printed). The server (P0 room hub) closes a connection that sent
## nothing for 30 s (LIMITS.idle_ms). Checked: no drop and no second join for the whole stay; the room's pings went out
## at most ~10.5 s of real time apart (watched on the connection's next-ping time). Against a build before C-373 the same
## run drops the connection (pings ~37 s apart at 2 frames a second): the script reports what it saw either way.
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_outpost.tscn"
const DIR := "user://c373_slow_frames_e2e"
const PARCEL := "p-3512001"
var checks := 0
var failures := 0

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

## Blocks every frame `frame_ms` and adds up the deltas Godot hands out.
class Slow extends Node:
	var frame_ms := 500
	var frames := 0
	var deltas := 0.0
	func _process(dt: float) -> void:
		frames += 1
		deltas += dt
		OS.delay_msec(frame_ms)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("ok   " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _until(cond: Callable, seconds := 10.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call(): return true
		await process_frame
	return bool(cond.call())

func _account(client: ApiClient, nickname: String) -> String:
	var email := "c373-%s-%d@example.com" % [nickname.to_lower(), Time.get_unix_time_from_system()]
	var r: ApiClient.Response = await client.request("POST", "/auth/email/register", {"email": email, "password": "correct horse battery", "display_name": nickname})
	if not r.is_success(): print("register %s: %d %s" % [nickname, r.status, r.json])
	return str(r.json.get("token", ""))

## The connection's ping schedule, read without touching it: it rises when a ping goes out. This build's next-ping time,
## or before C-373 the countdown (back up to 10 s at each ping).
func _ping_mark(o: P0Online) -> float:
	return float(o.get("_ping_at")) if "_ping_at" in o else float(o.get("_ping_left"))

func _run() -> void:
	var base := OS.get_environment("E2E_BASE") if OS.has_environment("E2E_BASE") else "http://127.0.0.1:3987/v1"
	var frame_ms := int(OS.get_environment("E2E_FRAME_MS")) if OS.has_environment("E2E_FRAME_MS") else 500
	var seconds := int(OS.get_environment("E2E_SECONDS")) if OS.has_environment("E2E_SECONDS") else 300
	_clean()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var mia := ApiClient.new(base, ApiClient.make_http_transport(root))
	mia.token = await _account(mia, "Mia")
	_check(mia.token != "", "an account signed up on %s" % base)
	var store := LocalStore.new(PARCEL, DIR)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": 1795392000000}), 3)
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "met_path": DIR.path_join("met.json"), "client": mia})
	router.stack.append(room)
	root.add_child(room)
	_check(await _until(func(): return room.online != null and room.online.epoch > 0), "joined Washington Square's room")
	var drops: Array = []
	var joins: Array = []
	var start := Time.get_ticks_msec()
	room.online.connection_changed.connect(func(c):
		if not c: drops.append(Time.get_ticks_msec() - start)
		print("connected=%s at %.1f s" % [c, (Time.get_ticks_msec() - start) / 1000.0]))
	room.online.joined.connect(func(info): joins.append(info))
	room.online.failed.connect(func(code): print("failed %s" % code))

	var slow := Slow.new()
	slow.frame_ms = frame_ms
	root.add_child(slow)
	var pings: Array = []
	var mark := _ping_mark(room.online)
	var end := start + seconds * 1000
	while Time.get_ticks_msec() < end:
		await process_frame
		var m := _ping_mark(room.online)
		if m > mark and room.online.epoch > 0: pings.append(Time.get_ticks_msec())
		mark = m
	var real_s := (Time.get_ticks_msec() - start) / 1000.0
	slow.queue_free()
	print("stay %.1f s real, %d frames (%.2f a second), the frames' deltas add up to %.1f s" % [real_s, slow.frames, slow.frames / real_s, slow.deltas])
	var gaps: Array = []
	var at := start
	for p in pings:
		gaps.append((int(p) - at) / 1000.0)
		at = int(p)
	var widest := 0.0
	for g in gaps: widest = maxf(widest, float(g))
	print("pings %d, real seconds apart: %s" % [pings.size(), ", ".join(gaps.map(func(g): return "%.1f" % g))])
	_check(drops.is_empty() and joins.is_empty(), "no drop and no rejoin in %d s at %d ms a frame (drops at %s ms)" % [seconds, frame_ms, drops])
	_check(not pings.is_empty() and widest <= 11.0, "pings at most 11 s of real time apart (widest %.1f s)" % widest)
	_check(room.online.epoch > 0, "still in the room at the end")
	room.online.stop()
	router.pop_instance()
	await process_frame
	RouterFixture.restore(root, router, real_router)
	_clean()
	print("C373_SLOW_FRAMES_E2E checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))

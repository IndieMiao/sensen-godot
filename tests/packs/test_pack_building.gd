extends GdUnitTestSuite
## SEN-C-427 (Q-686, Q-721): a blueprint building whose art is in an on-demand pack. Not mounted: it stands as its map
## miniature at true size (never FarmLivestock's block placeholder, LOCK-24); mounted: its own model replaces it, as
## see-through as the placement preview drew the miniature. A failed download keeps the miniature and says the copy PM
## set (C-427#5) once; asked again, it comes in. The existing buildings are untouched.

const Livestock = preload("res://modules/dynamic_farm/farm_livestock.gd")
const PackBuilding = preload("res://modules/dynamic_farm/farm_pack_building.gd")
const DIR := "user://test_pack_building"
const MINI := "res://assets/dynamic_farm/map_miniatures/sheep_pen.glb"
const CELL_M := 0.8

signal gate(result: Dictionary)

var asked: Array[String] = []
## The content version of the manifest in use, as the fake pack service reports it.
var version := 1
## A new path each test: a loaded scene stays in the resource cache after its file goes.
var scene := ""

func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	scene = DIR + "/yard_%d.tscn" % Time.get_ticks_usec()
	asked = []
	Livestock._art = {"version": 1, "buildings": {
		"fx_yard": {"name": "Yard", "scene": scene, "pack": "fx_yard", "miniature": MINI},
		"fx_bare": {"name": "Bare", "scene": scene, "pack": "fx_bare"}}}
	version = 1
	var fetcher := PackBuilding.Fetcher.new()
	fetcher.repo.refresh = func() -> Dictionary: return {"ok": true}
	fetcher.repo.version = func() -> int: return version
	fetcher.repo.ensure = func(pack: String) -> Dictionary:
		asked.append(pack)
		var result: Dictionary = await gate
		return result
	PackBuilding.fetcher = fetcher

func after_test() -> void:
	Livestock._art = {}
	PackBuilding.fetcher = PackBuilding.Fetcher.new()
	DirAccess.remove_absolute(scene)
	DirAccess.remove_absolute(DIR)

## The building's own art arriving with its pack: a yard with one mesh.
func _mount() -> void:
	var yard := Node3D.new()
	yard.name = "Yard"
	var mesh := MeshInstance3D.new()
	mesh.name = "Barn"
	mesh.mesh = BoxMesh.new()
	yard.add_child(mesh)
	mesh.owner = yard
	var packed := PackedScene.new()
	packed.pack(yard)
	yard.free()
	assert_int(ResourceSaver.save(packed, scene)).is_equal(OK)

func _waiting(model: Node) -> Node:
	return model.find_child("PackBuilding", true, false)

func _until(done: Callable, frames := 120) -> void:
	for i in frames:
		if done.call(): return
		await get_tree().process_frame

func test_the_miniature_stands_in_until_the_pack_is_mounted() -> void:
	var model: Node3D = auto_free(Livestock.model("fx_yard", Vector2i(6, 6), CELL_M))
	add_child(model)
	var waiting := _waiting(model)
	assert_object(waiting).is_not_null()
	var mini := waiting.get_node_or_null("Miniature") as Node3D
	assert_object(mini).is_not_null()
	assert_vector(mini.scale).is_equal(Vector3.ONE * CELL_M)
	assert_object(model.find_child("Placeholder", true, false)).is_null()
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		assert_bool(mesh.mesh is BoxMesh or mesh.mesh is PlaneMesh or mesh.mesh is CylinderMesh).is_false()
	await get_tree().process_frame
	assert_array(asked).is_equal(["fx_yard"])
	Livestock.see_through(model)   # the placement's preview
	var swapped: Array = []
	waiting.swapped.connect(func(m): swapped.append(m))
	_mount()
	gate.emit({"ok": true})
	await _until(func(): return not swapped.is_empty())
	assert_int(swapped.size()).is_equal(1)
	assert_object(waiting.get_node_or_null("Miniature")).is_null()
	var barn := model.find_child("Barn", true, false) as MeshInstance3D
	assert_object(barn).is_not_null()
	assert_float(barn.transparency).is_equal_approx(0.4, 0.001)
	assert_vector((model.find_child("Yard", true, false) as Node3D).scale).is_equal(Vector3.ONE * CELL_M)

func test_a_failed_download_keeps_the_miniature_and_says_so_once() -> void:
	var model: Node3D = auto_free(Livestock.model("fx_yard", Vector2i(6, 6), CELL_M))
	add_child(model)
	var waiting := _waiting(model)
	var said: Array = []
	waiting.download_failed.connect(func(text): said.append(text))
	await get_tree().process_frame
	gate.emit({"ok": false, "code": "NETWORK", "error": "offline"})
	await _until(func(): return not said.is_empty())
	assert_array(said).is_equal(["Download failed. Please try again."])
	assert_object(waiting.get_node_or_null("Miniature")).is_not_null()
	PackBuilding.fetcher.fetch("fx_yard")   # asked again (the retry timer's call), still offline: no second toast
	gate.emit({"ok": false, "code": "NETWORK", "error": "offline"})
	for i in 3: await get_tree().process_frame
	assert_int(said.size()).is_equal(1)
	_mount()
	PackBuilding.fetcher.fetch("fx_yard")   # the network is back
	gate.emit({"ok": true})
	await _until(func(): return waiting.get_node_or_null("Miniature") == null)
	assert_object(model.find_child("Barn", true, false)).is_not_null()
	assert_array(asked).is_equal(["fx_yard", "fx_yard", "fx_yard"])

func test_a_pack_over_the_ask_size_or_no_pack_service_is_not_a_failure() -> void:
	var model: Node3D = auto_free(Livestock.model("fx_yard", Vector2i(6, 6), CELL_M))
	add_child(model)
	var said: Array = []
	_waiting(model).download_failed.connect(func(text): said.append(text))
	await get_tree().process_frame
	gate.emit({"ok": false, "code": "NEEDS_CONFIRMATION"})
	PackBuilding.fetcher.fetch("fx_yard")
	gate.emit({"ok": false, "code": "DISABLED"})
	for i in 3: await get_tree().process_frame
	assert_array(said).is_empty()

func test_without_a_miniature_the_footprint_stays_bare() -> void:
	var model: Node3D = auto_free(Livestock.model("fx_bare", Vector2i(3, 3), CELL_M))
	var waiting := _waiting(model)
	assert_object(waiting).is_not_null()
	assert_int(waiting.get_child_count()).is_equal(0)
	assert_object(model.find_child("Placeholder", true, false)).is_null()

func test_a_mounted_pack_or_art_without_a_pack_builds_as_before() -> void:
	_mount()
	var model: Node3D = auto_free(Livestock.model("fx_yard", Vector2i(6, 6), CELL_M))
	assert_object(_waiting(model)).is_null()
	assert_object(model.find_child("Yard", true, false)).is_not_null()
	Livestock._art = {}
	for type in ["coop", "barn", "sheep_pen"]:
		assert_bool(PackBuilding.waits(Livestock.building_art(type))).override_failure_message(type).is_false()
		assert_str(str(Livestock.building_art(type).get("pack", ""))).is_empty()

## SEN-C-430#7: several buildings of one pack in the scene, the download fails: the line is said once for the pack (not
## once a building, left to the toast's 2 s de-duplication), and one retry is pending for the pack, not one a building.
func test_buildings_of_one_pack_say_a_failure_once_and_retry_once() -> void:
	var said: Array = []
	var models: Array = []
	for i in 3:
		var model: Node3D = auto_free(Livestock.model("fx_yard", Vector2i(6, 6), CELL_M))
		add_child(model)
		_waiting(model).download_failed.connect(func(text): said.append(text))
		models.append(model)
	await get_tree().process_frame
	assert_array(asked).is_equal(["fx_yard"])   # one fetch for the three
	gate.emit({"ok": false, "code": "NETWORK", "error": "offline"})
	await _until(func(): return not said.is_empty())
	for i in 3: await get_tree().process_frame
	assert_array(said).is_equal(["Download failed. Please try again."])
	assert_dict(PackBuilding.fetcher._retrying).is_equal({"fx_yard": true})
	PackBuilding.fetcher.retry("fx_yard")   # the timer's call
	await get_tree().process_frame
	assert_array(asked).is_equal(["fx_yard", "fx_yard"])
	gate.emit({"ok": false, "code": "NETWORK", "error": "offline"})
	for i in 3: await get_tree().process_frame
	assert_int(said.size()).is_equal(1)
	# The scene goes: nothing waits for the pack, so a pending retry asks for nothing, and a new scene says it again.
	for model in models: remove_child(model)
	PackBuilding.fetcher.retry("fx_yard")
	await get_tree().process_frame
	assert_int(asked.size()).is_equal(2)
	assert_dict(PackBuilding.fetcher._told).is_empty()
	var again: Node3D = auto_free(Livestock.model("fx_yard", Vector2i(6, 6), CELL_M))
	add_child(again)
	_waiting(again).download_failed.connect(func(text): said.append(text))
	await get_tree().process_frame
	gate.emit({"ok": false, "code": "NETWORK", "error": "offline"})
	await _until(func(): return said.size() == 2)
	assert_int(said.size()).is_equal(2)

## SEN-C-430#7: the pack mounts without the building's scene (MISSING): said once, no retry every RETRY_S; asked for
## again once the manifest changes.
func test_a_pack_without_the_buildings_scene_waits_for_a_new_manifest() -> void:
	var said: Array = []
	var model: Node3D = auto_free(Livestock.model("fx_yard", Vector2i(6, 6), CELL_M))
	add_child(model)
	var waiting := _waiting(model)
	waiting.download_failed.connect(func(text): said.append(text))
	await get_tree().process_frame
	gate.emit({"ok": true})   # mounted, but the scene is not in it
	await _until(func(): return not said.is_empty())
	assert_array(said).is_equal(["Download failed. Please try again."])
	assert_dict(PackBuilding.fetcher._retrying).is_empty()
	PackBuilding.fetcher.fetch("fx_yard")   # anyone asking again under the same manifest: nothing fetched
	PackBuilding.fetcher.manifest_changed(1)
	await get_tree().process_frame
	assert_array(asked).is_equal(["fx_yard"])
	assert_object(waiting.get_node_or_null("Miniature")).is_not_null()
	version = 2
	_mount()
	PackBuilding.fetcher.manifest_changed(2)
	await get_tree().process_frame
	assert_array(asked).is_equal(["fx_yard", "fx_yard"])
	gate.emit({"ok": true})
	await _until(func(): return waiting.get_node_or_null("Miniature") == null)
	assert_object(model.find_child("Barn", true, false)).is_not_null()
	assert_int(said.size()).is_equal(1)

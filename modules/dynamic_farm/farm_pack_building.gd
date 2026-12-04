extends Node3D
## SEN-C-427 (owner's Q-686; PM's Q-721: the mechanism, ready for the next new blueprint building): a building whose art
## comes in an on-demand pack, its art entry's `pack` (assets/farm/data/dynamic_farm_art.json). Until the pack is
## mounted the building stands as its map miniature, the entry's `miniature` (an owner-approved C-313 part: authored in
## cells, its pivot on the footprint's middle at the ground, +Z the front, as FarmLivestock.model's frame), never a block
## or placeholder (LOCK-24); without a miniature the footprint stays bare (its walls and name stay, plan SEN-C-419 §3).
## Once the pack is mounted the building's own model replaces it. A failed download keeps the miniature and says
## DOWNLOAD_FAILED once (download_failed: the scene shows it, the player stays where they are); the pack is asked for again
## every RETRY_S while the building stands, so it comes in by itself once the network is back.
##
## The next building's card adds its pack root to the on-demand directories (tools/android/dynamic_farm_export.py
## ON_DEMAND, PackManifest.ON_DEMAND_ROOTS) and its art entry's `pack` and `miniature`.

signal download_failed(text: String)
## The building's own model replaced the miniature.
signal swapped(model: Node3D)

## The copy PM set per C-45 (C-427#5), word for word.
const DOWNLOAD_FAILED := "Download failed. Please try again."
const RETRY_S := 30.0

## Fetches packs for every building, one fetch per pack at a time; it outlives the scenes, which listen to it.
class Fetcher extends RefCounted:
	signal mounted(pack: String)
	signal failed(pack: String, code: String)
	var repo := ContentRepo.new()
	var _fetching := {}

	func fetch(pack: String) -> void:
		if _fetching.has(pack): return
		_fetching[pack] = true
		var result: Dictionary = await repo.fetch(pack)
		_fetching.erase(pack)
		if result.get("ok", false): mounted.emit(pack)
		else: failed.emit(pack, str(result.get("code", "NETWORK")))

static var fetcher := Fetcher.new()

var type := ""
var pack := ""
## The art's own scene (in the pack).
var scene := ""
## () -> Node3D: the building's own model once its art is here.
var build := Callable()
## How see-through the placement's preview draws it (FarmLivestock.see_through), kept for the model swapped in; < 0: opaque.
var see_through := -1.0
## Packs.ensure_pack codes that are no download failure: a pack over the ask size waits for the player (Q-686; no
## building pack comes near it), and a process without the pack service (tests, tools).
const QUIET := ["NEEDS_CONFIRMATION", "DISABLED"]
var _told := false
var _retrying := false

## The art entry's `scene` is not here yet: its pack is not mounted (in the editor the pack's art sits in the project).
static func waits(art: Dictionary) -> bool:
	return str(art.get("pack", "")) != "" and not ResourceLoader.exists(str(art.get("scene", "")))

## The waiting building: its miniature at `p_cell_m` a cell; `p_build` makes its own model once the pack is mounted.
static func make(p_type: String, art: Dictionary, p_cell_m: float, p_build: Callable) -> Node3D:
	var node := new()
	node.name = "PackBuilding"
	node.type = p_type
	node.pack = str(art.get("pack", ""))
	node.scene = str(art.get("scene", ""))
	node.build = p_build
	var mini := miniature(art, p_cell_m)
	if mini != null: node.add_child(mini)
	return node

## The building's map miniature at its true size (one unit a cell), or null when it has none.
static func miniature(art: Dictionary, p_cell_m: float) -> Node3D:
	var path := str(art.get("miniature", ""))
	if path == "" or not ResourceLoader.exists(path): return null
	var scene = load(path)
	if not scene is PackedScene: return null
	var mini: Node3D = (scene as PackedScene).instantiate()
	mini.name = "Miniature"
	mini.scale = Vector3.ONE * p_cell_m
	return mini

func _ready() -> void:
	fetcher.mounted.connect(_on_mounted)
	fetcher.failed.connect(_on_failed)
	fetcher.fetch(pack)

func _on_mounted(p: String) -> void:
	if p != pack or not build.is_valid(): return
	if not ResourceLoader.exists(scene):   # mounted without the building's scene: the manifest's pack is not this art's
		_on_failed(pack, "MISSING")
		return
	var model = build.call()
	if not model is Node3D: return
	for child in get_children():
		remove_child(child)
		child.free()
	add_child(model)
	if see_through >= 0.0:
		for mesh: GeometryInstance3D in model.find_children("*", "GeometryInstance3D", true, false):
			mesh.transparency = see_through
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fetcher.mounted.disconnect(_on_mounted)
	fetcher.failed.disconnect(_on_failed)
	swapped.emit(model)

func _on_failed(p: String, code: String) -> void:
	if p != pack: return
	if code in QUIET: return   # asking again would answer the same: the miniature stays, nothing is said
	if not _told:
		_told = true
		download_failed.emit(DOWNLOAD_FAILED)
	if is_inside_tree() and not _retrying:   # one retry pending per building, however many buildings heard it
		_retrying = true
		get_tree().create_timer(RETRY_S).timeout.connect(_retry)

func _retry() -> void:
	_retrying = false
	if is_inside_tree() and fetcher.mounted.is_connected(_on_mounted): fetcher.fetch(pack)

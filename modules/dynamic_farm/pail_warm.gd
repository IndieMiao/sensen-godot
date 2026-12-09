extends Node3D
## C-632 (V-2155 of C-606): the pail's looks drawn once, unseen, while one's own parcel loads, so the first Fill and the
## first Water after installing do not stand still. The parcel draws with 2× MSAA (dynamic_farm._take_parcel_aa), not
## the project's 4×, so a mesh made in it has no pipeline built ahead for the frame it is drawn in (farm_warmup.gd,
## C-377): the frame that first draws a look builds its pipeline then and there. On a tablet's first run (Huawei
## MRR-W39) that was about 100 ms three times over a round: the pail coming into the hand at the start of a Fill (its
## staves and bail, shadowed), the water in it at 0.94 s into the Fill (the meniscus), and the pour at 0.87 s into the
## first Water (pour_water.gdshader); a later start, its pipelines in the cache, did not stop (C-606's frame gaps).
## Making the pail with the player does not help: hidden, it is not drawn.
## V-2221 (vivo S10, a first run): the end of the first Water still stood 167 ms (55 ms once cached): the watered cell's
## soil fading to wet on a block of its own and the drops splashing off it (ParcelCropArt.water_looks) are drawn there
## for the first time too, so they are drawn here with the pail's.
## So each of the pail gesture's meshes (PAIL_GESTURE: the pail, its water, the pour) and the watered cell's looks are
## drawn once in the parcel's own view, as they will be drawn there: their meshes and materials, shadowed as they are,
## under the parcel's camera, sun and MSAA. Each is a speck AT in front of the camera (subpixel, as
## parcel_pier._warm_surface's), the pour at its first beat (nothing of it out yet), the drops ever splashing about it. The parcel places them (dynamic_farm._place) with the player, a new look a frame behind its
## loading layer; once all were drawn (DRAWN_FRAMES) this goes.

## Where the specks stand, in the camera's space, and how big each is at most (m).
const AT := Vector3(0, 0, -2.0)
const SPECK_M := 0.0001
## Frames all of them are shown for before this goes (one drawn is enough; the rest is margin).
const DRAWN_FRAMES := 3

const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")

var _shown_frames := 0

## The specks of every mesh in `gesture` (the pail gesture's scene) and of a watered cell's looks, under a node to put
## in front of the camera.
static func make(gesture: PackedScene) -> Node3D:
	var warm: Node3D = load("res://modules/dynamic_farm/pail_warm.gd").new()
	warm.name = "PailWarm"
	warm.position = AT
	var source := gesture.instantiate()
	for node in source.find_children("*", "MeshInstance3D", true, false):
		var piece := node as MeshInstance3D
		if piece.mesh == null: continue
		var speck := MeshInstance3D.new()
		speck.name = piece.name
		speck.mesh = piece.mesh
		speck.material_override = piece.material_override
		for i in piece.get_surface_override_material_count():
			speck.set_surface_override_material(i, piece.get_surface_override_material(i))
		speck.cast_shadow = piece.cast_shadow
		speck.custom_aabb = piece.custom_aabb
		speck.scale = Vector3.ONE * (SPECK_M / maxf(1.0, piece.get_aabb().size.length()))
		warm.add_child(speck)
	source.free()
	for look in CropArt.water_looks():
		look.scale = Vector3.ONE * (SPECK_M / maxf(1.0, look.get_aabb().size.length()))
		if look is CPUParticles3D:
			# about the speck and at its scale, splashing on while shown (a cell's splash is one burst in the world)
			look.local_coords = true
			look.one_shot = false
			look.emitting = true
		warm.add_child(look)
	return warm

func _process(_delta: float) -> void:
	if get_children().any(func(speck: Node) -> bool: return not (speck as Node3D).visible):
		_shown_frames = 0
		return
	_shown_frames += 1
	if _shown_frames >= DRAWN_FRAMES: queue_free()

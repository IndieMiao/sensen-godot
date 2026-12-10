class_name FishingPresentation
extends Node3D
## Shared local/remote pose rendering; only server-confirmed state can show a catch.

var remote := false
## The side close-up from cast to result (Journey's pond and street). False: the camera stays with its owner, which
## frames the cast itself (P0 pond, camera unification: the walking camera's size, pitch and yaw, panned only).
var close_up := true
## The P0 pond's float and line at the walking scale (不知火舞 on 231, 2026-10-09): the float 1.6× (about 12 px), with
## a ring of RING_PX ink drawn over everything (it reads through the player's head), and a line of a fixed screen
## width in ink. Defaults keep Journey's float and its 12 mm cream line.
var float_scale := 1.0
var float_ring := false
var line_px := 0.0   # 0: the line is 12 mm wide in the world
var line_color := Color("f5e9c9")
## The water's height where the splash and rings sit (C-232: the Aquatic Park bay lies 1.45 m under the pier's deck);
## Journey's and P0's ponds keep 0.085.
var water_y := 0.085
## A remote player's float height over its line's landing (Journey's and P0's ponds 0.11; C-329: the pier's bay is lower).
var remote_landing_y := 0.11
const RING_PX := 1.5
const RING_GAP_PX := 1.5
const RING_INK := Color("#2F3A33CC")   # ink, 80 %
## The landed fish's arc from the water to the hand, seconds.
const CATCH_LIFT_S := 1.25
## The P0 pond's catch pops at the walking scale (美术总监 / 不知火舞 on 231, 2026-10-09): the fish grows to this scale
## in CATCH_POP_S as it leaves the water, holds it in flight and is back to its own size CATCH_POP_S before it reaches
## the hand; only the fish, not the camera. 1 keeps Journey's pond, the street and remote players' fish as they were.
var catch_pop := 1.0
const CATCH_POP_S := 0.15
## C-351 (the owner on SEN-Q-534 ③; SEN-C-298 §2.4; LOCK-24 复议): SEN-C-349's splash at the float, by phase. Off by
## default: only the dynamic farm's pier turns it on (P0's pond, Journey and remote players elsewhere stay as they were).
## Waiting (the float on the water, a bite still to come): its WAIT rings; the bite: BITE, then WAIT again while the float
## stays down; the reel's start (the rod's lift): LIFT, then REEL, at full while held and 60 % let go; a landed fish:
## BREACH where it leaves the water, toward the hand; one that got away (a missed bite too): ESCAPE where the float was.
## A line brought in (Stop) or a cast turned down: nothing. One splash per float at a time (the splash replaces itself);
## the white ring stays for the cast's landing only. Each one-off plays its sound from `splash_sounds` (local player only).
var splash_fx := false
## C-359: the splash's scene as its host holds it (the pier, for as long as it stands), so its shaders outlive each cast
## and are not built again at the next one's first rings and spray; null: loaded here (freed with the last splash).
var splash_scene: PackedScene
## C-359: the landing's white ring's material as its host holds it (landing_ring_material(), the pier's for as long as it
## stands), so its shader is not built again at each cast's landing; null: a new one for this cast.
var ring_material: StandardMaterial3D
## C-368: the rod's, the line's and every oval's (the float, the reel, its crank, the landed fish) materials and the ovals'
## sphere as their host holds them (fishing_kit(), the pier's for as long as it stands), so their shaders outlive each cast
## and are not built again in the next one's first frame; empty: new ones for this cast. The host's line colour is the
## kit's (`line_color` is not applied to a held line material).
var kit: Dictionary = {}
## The water's own height under the splash (SEN-C-349's handoff: the splash sits at the actual water line); INF: water_y.
var splash_water_y := INF
## The splashes' sounds, by the name Sfx plays (C-692): the one-offs "bite", "lift", "breach", "escape" (none: silent);
## "reel" the reel's loop (P5), heard while the REEL splash plays, full while held and 60 % let go as the splash, faded
## out with it. Only the angler's own (local, splash_fx) presentation is heard.
var splash_sounds: Dictionary = {}
## What the splash and sounds did, in order ("splash wait", "sound bite"...), for tests; the pier hands in its own array.
var fx_log: Array = []
## The log keeps this many latest entries (a long session fishes on).
const FX_LOG_MAX := 64
## C-692 (SEN-C-690 P5): the reel's loop let go, of its level held (-10 / -14 dB, as the REEL splash's 100 % / 60 %).
const REEL_LET_GO := 0.6
## How far the reel's float strays from where the line landed (the fish's sideways pull, ±0.375 m, and the pull back,
## 0.2 m), so the gauge (anchored where the line landed) is kept clear of the rings wherever the float is.
const FX_SWAY_M := 0.43
## Space left between the reel's outer ring and the gauge, px.
const FX_GAUGE_MARGIN_PX := 4.0
const Splash = preload("res://assets/dynamic_farm/fishing_splash/fishing_splash.gd")
const SPLASH_SCENE := "res://assets/dynamic_farm/fishing_splash/fishing_splash.tscn"
## The ovals' colours by role: the float and its cap, the reel, its drum and crank, the landed fish, its fin and eye.
const OVAL_COLORS := {"float": Color("fff2d1"), "float_cap": Color("db654f"), "reel": Color("706c52"), "reel_drum": Color("c5aa6d"),
	"crank": Color("414e44"), "fish": Color("a7c1a5"), "fin": Color("91b8aa"), "eye": Color("233f3d")}
## C-368: how big each of KitWarm's pieces is (metres): far under a pixel at the pier camera's ~2 cm per pixel.
const WARM_SCALE := 0.0001
## The cast's float meets the water this far into the cast (the white ring's moment).
const CAST_LANDS_S := 0.85
const FX_NAMES := {Splash.Effect.WAIT: "wait", Splash.Effect.REEL: "reel", Splash.Effect.BITE: "bite",
	Splash.Effect.LIFT: "lift", Splash.Effect.BREACH: "breach", Splash.Effect.ESCAPE: "escape"}
var remote_state: Dictionary = {}
var panel: FishingPanel
var actor: Node3D
var rig: AvatarRig
var camera: Camera3D
var bobber_position := Vector3.ZERO
var rod_tip := Vector3.ZERO
var hand_position := Vector3.ZERO
var line_points := PackedVector3Array()
var rod_points := PackedVector3Array()
var pull := 0.0
var _skeleton: Skeleton3D
var _animation: AnimationPlayer
var _poses: Array[Transform3D] = []
var _bones: Dictionary = {}
var _hidden: Array = []
var _rig_transform: Transform3D
var _camera_transform: Transform3D
var _camera_size := 6.0
var _camera_offset := 0.0
var _camera_near := 0.05
var _camera_far := 32.0
var _forward := Vector3.FORWARD
var _side := Vector3.LEFT
var _landing := Vector3.ZERO
var _rod := ImmediateMesh.new()
var _line := ImmediateMesh.new()
var _rod_material: StandardMaterial3D
var _line_material: StandardMaterial3D
var _bobber: Node3D
var _ring: MeshInstance3D
var _ring_material: ShaderMaterial
var _reel: Node3D
var _crank: Node3D
var _crank_angle := 0.0
var _catch: Node3D
var _catch_material: StandardMaterial3D
var _splash: MeshInstance3D
var _splash_material: StandardMaterial3D
var _water: FishingWater
var _clock := 0.0
var _phase := ""
var _phase_age := 0.0
var _cast_age := 10.0
var _splash_age := 10.0
var _finished := false
var _fx: Node3D
var _fx_effect: int = Splash.Effect.OFF
## Seconds the one-off splash now playing has left (0: none; the loop for the phase may take over).
var _fx_shot_s := 0.0
## Where the splash sits: the float on the water, or where a landed fish came out.
var _fx_at := Vector3.INF
## This cast was reeled (playing), so its settling still fights; a missed bite's settling does not.
var _fx_fought := false
var _audible := false
var _reel_sound: SfxLoop   # C-692: the reel's loop (local player, with a "reel" sound)
var _reel_heard := false
var _built := false

func configure(value: FishingPanel, player: Node3D, avatar: AvatarRig, cam: Camera3D, obscuring_ui: Array) -> void:
	panel = value
	panel.cast_started.connect(_start_cast)
	actor = player
	rig = avatar
	camera = cam
	process_priority = 50
	_rig_transform = rig.transform
	_camera_transform = cam.transform
	_camera_size = cam.size
	_camera_offset = cam.v_offset
	_camera_near = cam.near
	_camera_far = cam.far
	for node in obscuring_ui:
		if is_instance_valid(node):
			_hidden.append({"node": node, "visible": node.visible})
			node.hide()
	_landing = panel.landing + Vector3.UP * 0.11
	_prepare_actor()
	_water = get_parent().find_child(panel.site_id, true, false) as FishingWater
	if not _built: _build()
	_frame_camera(1.0)
	step(0.0)

func configure_remote(state: Dictionary, player: Node3D, avatar: AvatarRig, cam: Camera3D) -> void:
	remote = true
	remote_state = state
	actor = player
	rig = avatar
	camera = cam
	process_priority = 110
	_rig_transform = rig.transform
	_landing = Vector3(state.target[0], remote_landing_y, state.target[1])
	_cast_age = float(state.get("cast_age", 10))
	_prepare_actor()
	if not _built: _build()
	step(0)

func _prepare_actor() -> void:
	_forward = (_landing - actor.global_position) * Vector3(1, 0, 1)
	_forward = _forward.normalized()
	_side = Vector3.UP.cross(_forward).normalized()
	rig.global_basis = Basis(Vector3.UP, atan2(_forward.x, _forward.z))
	_skeleton = rig.skeleton
	_animation = rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _animation: _animation.pause()
	if _skeleton:
		for index in _skeleton.get_bone_count():
			_poses.append(_skeleton.get_bone_pose(index))
			_bones[str(_skeleton.get_bone_name(index))] = index

func _start_cast() -> void:
	_cast_age = 0

## C-368: builds its rod, line, float, reel, fish and splash now, ahead of configure() (which then only sets them up):
## a host can do it in a quiet frame, with this in the tree and hidden, rather than in the cast's own frame (V-1325:
## 10-25 ms of a phone's main thread). Its properties (kit, float_scale, splash_fx...) must be set first.
func prebuild() -> void:
	if not _built: _build()

func _build() -> void:
	_built = true
	_rod_material = kit.rod if kit.has("rod") else rod_material()
	_line_material = kit.line if kit.has("line") else line_material(line_color)
	for spec in [[_rod, _rod_material, "Rod"], [_line, _line_material, "FishingLine"]]:
		var mesh := MeshInstance3D.new()
		mesh.name = spec[2]
		mesh.mesh = spec[0]
		mesh.material_override = spec[1]
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mesh)
	_bobber = Node3D.new()
	_bobber.name = "Float"
	add_child(_bobber)
	_oval(_bobber, Vector3(0.07, 0.11, 0.07), Vector3.ZERO, "float")
	_oval(_bobber, Vector3(0.055, 0.06, 0.055), Vector3(0, 0.075, 0), "float_cap")
	_bobber.scale = Vector3.ONE * float_scale
	if float_ring:
		_ring = MeshInstance3D.new()
		_ring.name = "FloatRing"
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		_ring.mesh = quad
		_ring_material = ShaderMaterial.new()
		_ring_material.shader = preload("res://modules/fishing/fishing_float_ring.gdshader")
		_ring_material.render_priority = Material.RENDER_PRIORITY_MAX
		_ring_material.set_shader_parameter("width_px", RING_PX)
		_ring_material.set_shader_parameter("ink", RING_INK)
		_ring.material_override = _ring_material
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ring)
	_reel = Node3D.new()
	_reel.name = "FishingReel"
	add_child(_reel)
	_oval(_reel, Vector3(0.07, 0.045, 0.07), Vector3.ZERO, "reel")
	_oval(_reel, Vector3(0.055, 0.05, 0.055), Vector3.ZERO, "reel_drum")
	_crank = Node3D.new()
	_reel.add_child(_crank)
	_oval(_crank, Vector3(0.018, 0.025, 0.018), Vector3(0.035, 0.09, 0), "crank")
	_catch = Node3D.new()
	_catch.name = "LandedFish"
	add_child(_catch)
	_catch_material = _oval(_catch, Vector3(0.23, 0.10, 0.07), Vector3.ZERO, "fish").material_override
	_oval(_catch, Vector3(0.07, 0.13, 0.045), Vector3(0.24, 0, 0), "fin")
	_oval(_catch, Vector3.ONE * 0.018, Vector3(-0.14, 0.025, 0.065), "eye")
	_catch.hide()
	_splash = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.11
	torus.outer_radius = 0.13
	torus.rings = 28
	torus.ring_segments = 6
	_splash.mesh = torus
	_splash_material = ring_material if ring_material != null else landing_ring_material()
	_splash.material_override = _splash_material
	_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_splash)
	if splash_fx:
		var scene := splash_scene if splash_scene != null else load(SPLASH_SCENE) as PackedScene
		_fx = scene.instantiate() as Node3D
		_fx.name = "Splash"
		add_child(_fx)   # its play() needs its materials, taken on _ready (V-1176)
		if not remote:
			_audible = true   # its one-offs through Sfx's voices on the SFX bus (C-689, C-692)
			if str(splash_sounds.get("reel", "")) != "":
				_reel_sound = SfxLoop.make(self, str(splash_sounds.reel))

## C-359: the white ring's material (a new one each cast unless the host hands one in: `ring_material`).
static func landing_ring_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color("e6f4e5")
	return material

## C-381: everything the kit's materials set on a new StandardMaterial3D (rod_material, line_material, oval_material
## are made from these and their colour alone): with the engine, they decide the shaders the kit builds. kit_digest()
## reads them, so a changed kit has another digest (test_parcel_pier_splash checks the materials have nothing else).
const ROD_LOOK := {"vertex_color_use_as_albedo": true, "roughness": 0.65}
const LINE_LOOK := {"shading_mode": BaseMaterial3D.SHADING_MODE_UNSHADED, "cull_mode": BaseMaterial3D.CULL_DISABLED}
const OVAL_LOOK := {"roughness": 0.65}

## C-368: the rod's material (its colours are the mesh's).
static func rod_material() -> StandardMaterial3D:
	return _material(ROD_LOOK)

## C-368: the line's material, in `color`.
static func line_material(color: Color) -> StandardMaterial3D:
	return _material(line_look(color))

## C-368: an oval's material in `color`. (Not the rod's shader with white vertex colours: under GL Compatibility
## GlesAlbedo swaps every vertex-coloured StandardMaterial3D for a matte one, which would change the ovals' look.)
static func oval_material(color: Color) -> StandardMaterial3D:
	return _material(oval_look(color))

## C-381: the line's material's settings in `color` (an opaque line has no transparency).
static func line_look(color: Color) -> Dictionary:
	var look := LINE_LOOK.duplicate()
	look["albedo_color"] = color
	if color.a < 1.0: look["transparency"] = BaseMaterial3D.TRANSPARENCY_ALPHA
	return look

## C-381: an oval's material's settings in `color`.
static func oval_look(color: Color) -> Dictionary:
	var look := OVAL_LOOK.duplicate()
	look["albedo_color"] = color
	return look

## C-381: the kit a host holds with its line in `line` (fishing_kit), as its materials' settings and the steps KitWarm
## draws it in (each step's pieces and shadow pass): what decides the shaders its drawing builds, besides the engine.
static func kit_looks(line: Color) -> Dictionary:
	var ovals := {}
	for role: String in OVAL_COLORS: ovals[role] = oval_look(OVAL_COLORS[role])
	return {"rod": ROD_LOOK, "line": line_look(line), "ovals": ovals, "steps": KitWarm.STEPS}

## C-381: a short digest of `looks` (kit_looks): another kit (a material's setting, a colour or a step changed) has
## another one.
static func digest_of(looks: Dictionary) -> String:
	return var_to_str(looks).sha256_text().substr(0, 16)

## C-381: the digest of the kit a host holds with its line in `line` (parcel_pier's kit_warm_key).
static func kit_digest(line: Color) -> String:
	return digest_of(kit_looks(line))

static func _material(look: Dictionary) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	for property: String in look: material.set(property, look[property])
	return material

## C-368: the sphere every oval is scaled from.
static func oval_mesh() -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1
	sphere.height = 2
	sphere.radial_segments = 12
	sphere.rings = 6
	return sphere

## C-368: everything a cast builds its rod, line and ovals from, for a host to hold across casts (`kit`): the same
## materials and sphere a cast makes for itself, the line in `line` (the host's `line_color`).
static func fishing_kit(line: Color) -> Dictionary:
	var kit := {}
	complete_kit(kit, line)
	return kit

## C-368: the kit's parts, in the order KitWarm draws them: "rod" (its material), "ovals" (every oval's material and
## their sphere), "line" (its material).
const KIT_PARTS: Array[String] = ["rod", "ovals", "line"]

## C-368 (V-1347): adds `part` (KIT_PARTS) to `kit` unless it has it already: its materials are made only now, so a host
## that builds its kit part by part after its way in makes (and, under Forward Mobile, compiles) nothing in those frames.
static func add_kit_part(kit: Dictionary, part: String, line: Color) -> void:
	match part:
		"rod":
			if not kit.has("rod"): kit["rod"] = rod_material()
		"line":
			if not kit.has("line"): kit["line"] = line_material(line)
		"ovals":
			if kit.has("ovals"): return
			var ovals := {}
			for role: String in OVAL_COLORS: ovals[role] = oval_material(OVAL_COLORS[role])
			kit["ovals"] = ovals
			kit["sphere"] = oval_mesh()

## C-368: every part `kit` still lacks (a cast is about to be built from it).
static func complete_kit(kit: Dictionary, line: Color) -> void:
	for part in KIT_PARTS: add_kit_part(kit, part, line)

## C-368: draws a kit's materials in front of the camera it is put under, one shader pass at a time, as a cast draws
## them (the rod, with colours and normals; every oval on the kit's sphere, then one casting only its shadow; the line),
## so a renderer that builds a shader on its first draw has them before the first cast; then it goes.
## V-1347: it holds nothing until its host starts it (start(), once the host is ready): each step then makes its part of
## the kit (add_kit_part, unless the host has needed it meanwhile) and its pieces in its own frame, `gap` frames apart.
## Q-619: or every step at once (draw_now(), a hot host's way in); a cast waiting for it draws the rest one a frame (hurry()).
## Unseen: each piece is WARM_SCALE across.
class KitWarm extends Node3D:
	## The steps: [kit part, pieces' shadow casting] (the ovals' shadow pass apart from their colour pass).
	const STEPS := [["rod", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF], ["ovals", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF],
		["ovals", GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY], ["line", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF]]
	## Every step drawn (a gap after the last), just before it goes.
	signal finished
	## The host's kit (filled in place) and its line colour.
	var kit: Dictionary = {}
	var line := Color.BLACK
	var active := false
	var gap := 1
	## Steps drawn so far.
	var step := 0
	## Every step drawn and finished said (it goes then).
	var done := false
	var _wait := 0
	func _init(kit_held: Dictionary = {}, line_color := Color.BLACK) -> void:
		name = "FishingKitWarm"
		kit = kit_held
		line = line_color
	func start() -> void:
		if active: return
		active = true
		_wait = gap
	## C-368 (Q-619): every step at once, in this frame (a host's way in, when the shaders are known to be built quickly:
	## its own frame then draws them); it goes a frame later, saying finished.
	func draw_now() -> void:
		for s in STEPS:
			FishingPresentation.add_kit_part(kit, s[0], line)
			for piece in pieces(s[0], int(s[1])): add_child(piece)
		step = STEPS.size()
		active = true
		_wait = 1
	## C-368 (Q-619): the steps still to draw (a cast is waiting for them), one a frame from now on.
	func hurry() -> int:
		active = true
		gap = 1
		_wait = 0
		return STEPS.size() - step
	func _process(_dt: float) -> void:
		if not active: return
		if _wait > 0:
			_wait -= 1
			return
		if step >= STEPS.size():
			done = true
			finished.emit()
			queue_free()
			active = false
			return
		var part: String = STEPS[step][0]
		FishingPresentation.add_kit_part(kit, part, line)
		for piece in pieces(part, int(STEPS[step][1])): add_child(piece)
		step += 1
		_wait = gap - 1
	## A step's pieces, shown: the rod's and the line's on a triangle of their own; the ovals' on the kit's sphere, every
	## one for their colour pass, one for their shadow pass.
	func pieces(part: String, shadow: int) -> Array[MeshInstance3D]:
		var out: Array[MeshInstance3D] = []
		match part:
			"rod":
				var rod := ImmediateMesh.new()
				rod.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
				for v in [Vector3.ZERO, Vector3.RIGHT, Vector3.UP]:
					rod.surface_set_color(Color("b88a51"))
					rod.surface_set_normal(Vector3.BACK)
					rod.surface_add_vertex(v)
				rod.surface_end()
				out.append(_piece(rod, kit.rod, "Rod", shadow))
			"line":
				var tri := ImmediateMesh.new()
				tri.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
				for v in [Vector3.ZERO, Vector3.RIGHT, Vector3.UP]: tri.surface_add_vertex(v)
				tri.surface_end()
				out.append(_piece(tri, kit.line, "FishingLine", shadow))
			"ovals":
				if shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
					out.append(_piece(kit.sphere, kit.ovals.values()[0], "OvalShadow", shadow))
				else:
					for role: String in kit.ovals: out.append(_piece(kit.sphere, kit.ovals[role], role, shadow))
		return out
	func _piece(mesh: Mesh, material: Material, piece_name: String, shadow: int) -> MeshInstance3D:
		var piece := MeshInstance3D.new()
		piece.name = piece_name
		piece.mesh = mesh
		piece.material_override = material
		piece.scale = Vector3.ONE * FishingPresentation.WARM_SCALE
		piece.cast_shadow = shadow as GeometryInstance3D.ShadowCastingSetting
		return piece

func _oval(parent: Node3D, radii: Vector3, position_at: Vector3, role: String) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.mesh = kit.sphere if kit.has("sphere") else oval_mesh()
	mesh.scale = radii
	mesh.position = position_at
	var material: StandardMaterial3D = kit.ovals[role] if kit.has("ovals") else oval_material(OVAL_COLORS[role])
	material.albedo_color = OVAL_COLORS[role]   # a held fish's body keeps the last catch's tier colour till now
	mesh.material_override = material
	parent.add_child(mesh)
	return mesh

func _process(dt: float) -> void:
	if remote:
		if not _finished: step(minf(dt, 0.1))
		return
	if _finished or not is_instance_valid(panel): return
	if not panel.visible:
		finish()
		return
	step(minf(dt, 0.1))

func step(dt: float) -> void:
	if _finished or not is_instance_valid(actor) or not is_instance_valid(camera): return
	_clock += dt
	_phase_age += dt
	_cast_age += dt
	_splash_age += dt
	var current_phase := str(remote_state.get("phase", "waiting")) if remote else panel.phase
	var held := bool(remote_state.get("held", false)) if remote else panel.held
	var model: Dictionary = remote_state if remote else panel.model
	var result: Dictionary = remote_state if remote else panel.last_result()
	var first := _phase == ""
	var changed := _phase != current_phase
	if changed:
		_phase = current_phase
		_phase_age = float(remote_state.get("age", 0)) if remote else 0
		if _phase == "casting": _cast_age = float(remote_state.get("cast_age", 0)) if remote else 0
		if not splash_fx:   # C-351: the splash has its own bite, lift and breach
			if _phase == "hook": _splash_age = 0
			if _phase == "playing": _splash_age = 0
			if _phase == "result": _splash_age = 0   # a landed fish leaves the water: one splash where it came out
		if _phase == "error": _cast_age = 10
	var fighting := _phase in ["playing", "settling"]
	if fighting and held: _crank_angle += dt * 10.0
	var tension := 1.0 if fighting and held else 0.12 if fighting else 0.0
	pull = lerpf(pull, tension, 1.0 - exp(-dt * 12.0))
	var elevation := lerpf(0.35, 1.16, pull)
	var sweep := sin(_clock * 2.4) * 0.025
	if _phase in ["ready", "error", "result"]: elevation = 0.85
	if _cast_age < 0.95:
		if _cast_age < 0.25: elevation = lerpf(0.85, 1.85, _cast_age / 0.25)
		else: elevation = lerpf(1.85, 0.35, smoothstep(0, 1, (_cast_age - 0.25) / 0.45))
	if _phase == "playing" and _phase_age < 0.3: elevation += sin(_phase_age / 0.3 * PI) * 0.45
	var grip_local := Vector3(-0.15, 1.04 + pull * 0.16, 0.38 - pull * 0.02)
	if _cast_age < 0.25: grip_local.z -= sin(_cast_age / 0.25 * PI * 0.5) * 0.16
	var grip := rig.to_global(grip_local)
	var rod_direction := (_forward * cos(elevation) + Vector3.UP * sin(elevation) + _side * sweep).normalized()
	_pose_body(grip, rod_direction, dt)
	# The grip follows the posed hand, so the pole never floats beside an idle arm.
	var wrist := _bones.get("Wrist_R", -1) as int
	if _skeleton and wrist >= 0: grip = _skeleton.to_global(_global_pose(wrist).origin) + _forward * 0.065
	hand_position = grip
	_reel.global_position = grip - rod_direction * 0.12 + _side * 0.075
	_reel.global_basis = Basis(Quaternion(Vector3.UP, _side))
	_crank.rotation.y = _crank_angle
	var pole := PackedVector3Array()
	for i in 13:
		var t := float(i) / 12.0
		var bend := (0.03 + pull * 0.50 + (0.045 * sin(_clock * 11.0) if fighting else 0.0)) * t * t
		pole.append(grip + rod_direction * 1.8 * t + (_forward - Vector3.UP * 0.75) * bend)
	rod_points = pole
	rod_tip = pole[-1]
	_draw_rod(pole)
	var active_float := _phase in ["casting", "waiting", "hook", "playing", "settling"]
	bobber_position = _landing + Vector3.UP * sin(_clock * 3.5) * 0.025
	if fighting:
		bobber_position += _side * (float(model.get("fish", 0.5)) - 0.5) * 0.75
		bobber_position -= _forward * pull * 0.20
		bobber_position.y += sin(_clock * 10.0) * 0.025
	if _phase == "hook": bobber_position.y -= 0.07 + sin(_clock * 16) * 0.04
	if _cast_age < 0.9:
		var flight := clampf((_cast_age - 0.25) / 0.65, 0, 1)
		bobber_position = grip.lerp(_landing, flight) + Vector3.UP * sin(flight * PI) * 1.2
		if _cast_age - dt < 0.85 and _cast_age >= 0.85: _splash_age = 0
	var landed: bool = _phase == "result" and model.get("outcome") == "caught" and result.get("outcome") == "caught"
	var lifting := landed and _phase_age < CATCH_LIFT_S
	if lifting:
		active_float = true
		var lift := smoothstep(0, 1, _phase_age / CATCH_LIFT_S)
		bobber_position = _landing.lerp(grip + Vector3.UP * 0.25, lift) + Vector3.UP * sin(lift * PI) * 1.7
		_catch.global_position = bobber_position - Vector3.UP * 0.15
		_catch.rotation = Vector3(0, _clock * 3.0, sin(_clock * 17) * 0.3)
		_catch.scale = Vector3.ONE * catch_scale(_phase_age)
		var id := str(result.get("fish_id", ""))
		var tier := int(result.get("tier", FishingModel.fish(id).get("tier", 1)))
		_catch_material.albedo_color = [Color("a7c1a5"), Color("71aaba"), Color("e4ba63"), Color("bcb8df")][clampi(tier - 1, 0, 3)]
	_catch.visible = landed and _phase_age < CATCH_LIFT_S
	_bobber.visible = active_float and not _catch.visible
	# A larger float floats as high: the same share of it stays under the water line.
	_bobber.global_position = bobber_position + Vector3.UP * 0.055 * (float_scale - 1.0)
	if _ring != null: _place_ring()
	if not active_float: bobber_position = rod_tip - Vector3.UP * 0.3
	_draw_line(rod_tip, bobber_position, 0.025 if pull > 0.5 else 0.22)
	# The water's splash and rings stay where the float is on the water; a landed fish's float is in the air on its way
	# to the hand, so they stay where it came out and fade there (the user 11-08, SGODOT-447: they followed the float).
	var on_water := _landing if lifting else bobber_position
	_splash.visible = _splash_age < 0.75 and active_float
	_splash.global_position = Vector3(on_water.x, water_y, on_water.z)
	_splash.scale = Vector3.ONE * (0.5 + _splash_age * 4.0)
	_splash_material.albedo_color.a = maxf(0, 0.8 - _splash_age)
	var stir := 0.7 if fighting else 0.3 if active_float and _cast_age >= 0.85 else 0.0
	if lifting: stir = 0.7 * (1.0 - smoothstep(0.0, 1.0, _phase_age / CATCH_LIFT_S))   # the fight's rings, fading
	if is_instance_valid(_water): _water.interact(on_water, stir)
	if _fx != null: _step_fx(dt, changed and not first, held, on_water, active_float and not lifting, landed, str(result.get("outcome", "")))
	_frame_camera(1.0 - exp(-dt * 7.0))
	if not remote:
		if _fx != null: _clear_gauge()
		panel.anchor_gauge(camera.unproject_position(_landing))

## C-351: the splash for this frame. `changed`: the phase has just changed (not the first look at it); `afloat`: the float
## is on the water at `on_water`; `outcome`: the settled cast's (caught, escaped, cancelled).
func _step_fx(dt: float, changed: bool, held: bool, on_water: Vector3, afloat: bool, landed: bool, outcome: String) -> void:
	var y := water_y if splash_water_y == INF else splash_water_y
	_fx_shot_s = maxf(0.0, _fx_shot_s - dt)
	if afloat and _phase != "result": _fx_at = Vector3(on_water.x, y, on_water.z)
	if changed:
		match _phase:
			"casting": _fx_fought = false
			"hook": _fx_shot(Splash.Effect.BITE)
			"playing":
				_fx_fought = true
				_fx_shot(Splash.Effect.LIFT)
			"result":
				if landed:
					_fx_at = Vector3(_landing.x, y, _landing.z)   # where the fish leaves the water, as its arc
					_fx_shot(Splash.Effect.BREACH)
				elif outcome == "escaped" and _fx_at.is_finite(): _fx_shot(Splash.Effect.ESCAPE)
				else: _fx_stop()
			"ready", "error": _fx_stop()
	var loop: int = Splash.Effect.OFF
	if _phase in ["casting", "waiting", "hook"] and _cast_age >= CAST_LANDS_S:
		loop = Splash.Effect.WAIT   # the float is on the water
	elif _phase == "playing" or _phase == "settling" and _fx_fought:
		loop = Splash.Effect.REEL
	elif _phase == "settling":
		loop = Splash.Effect.WAIT   # a missed bite going to the server: the float still lies there
	if _fx_shot_s <= 0.0 and loop != _fx_effect:
		if loop == Splash.Effect.OFF: _fx_stop()
		elif _fx_at.is_finite():
			_fx.global_position = _fx_at
			_fx.call("play", loop, held)
			_fx_effect = loop
			_log("splash " + str(FX_NAMES[loop]))
	if _fx_effect == Splash.Effect.REEL: _fx.call("set_held", held)
	if _reel_sound != null:
		var reeling := _fx_effect == Splash.Effect.REEL
		_reel_sound.set_level((1.0 if held else REEL_LET_GO) if reeling else 0.0)
		if reeling != _reel_heard:
			_reel_heard = reeling
			_log("sound reel" if reeling else "sound reel off")
	if _fx_at.is_finite():
		_fx.global_position = _fx_at
		# LIFT and BREACH throw toward +X: toward the rod, where the line and the fish go.
		var toward := (actor.global_position - _fx_at) * Vector3(1, 0, 1)
		if toward.length_squared() > 0.0001: _fx.global_basis = Basis(Vector3.UP, atan2(-toward.z, toward.x))

## A one-off splash (it replaces whatever played) and its sound.
func _fx_shot(effect: int) -> void:
	if not _fx_at.is_finite(): return
	_fx.global_position = _fx_at
	_fx.call("play", effect)
	_fx_effect = effect
	_fx_shot_s = Splash.LAPS[effect].y
	var name := str(FX_NAMES[effect])
	_log("splash " + name)
	_sound(name)

func _log(entry: String) -> void:
	fx_log.append(entry)
	if fx_log.size() > FX_LOG_MAX: fx_log.remove_at(0)

func _fx_stop() -> void:
	_quiet_reel()
	if _fx_effect == Splash.Effect.OFF and _fx_shot_s <= 0.0: return
	_fx.call("stop")
	_fx_effect = Splash.Effect.OFF
	_fx_shot_s = 0.0
	_log("splash off")

func _sound(name: String) -> void:
	var sound := str(splash_sounds.get(name, ""))
	if not _audible or sound == "": return
	Sfx.play(StringName(sound))
	_log("sound " + name)

## C-351 (V-1177 on SEN-C-349): while the reel's splash plays, the panel's gauge keeps off its rings on screen (where the
## float can stray to, around where the line landed), not over their side; nothing to keep off otherwise.
func _clear_gauge() -> void:
	if not "gauge_avoid" in panel: return
	var fighting := _fx_effect == Splash.Effect.REEL or _phase in ["playing", "settling"] and _fx_fought
	panel.set("gauge_avoid", reel_rings_rect() if fighting else Rect2())

## The reel's rings on screen (viewport px): a circle of their reach and the float's stray round where the line landed,
## at the water line, and FX_GAUGE_MARGIN_PX round it.
func reel_rings_rect() -> Rect2:
	var y := water_y if splash_water_y == INF else splash_water_y
	var r: float = Splash.LAPS[Splash.Effect.REEL].z + FX_SWAY_M
	var centre := Vector3(_landing.x, y, _landing.z)
	var box := Rect2(camera.unproject_position(centre), Vector2.ZERO)
	for i in 16:
		var a := TAU * i / 16.0
		box = box.expand(camera.unproject_position(centre + Vector3(cos(a), 0, sin(a)) * r))
	return box.grow(FX_GAUGE_MARGIN_PX)

## The landed fish's scale `age` seconds into its arc: catch_pop from CATCH_POP_S out of the water until CATCH_POP_S
## before the hand, eased in and out (smoothstep); 1 at both ends.
func catch_scale(age: float) -> float:
	var up := smoothstep(0.0, 1.0, age / CATCH_POP_S)
	var down := smoothstep(0.0, 1.0, (CATCH_LIFT_S - age) / CATCH_POP_S)
	return lerpf(1.0, catch_pop, minf(up, down))

func _global_pose(bone: int) -> Transform3D:
	var pose := _skeleton.get_bone_pose(bone)
	var parent := _skeleton.get_bone_parent(bone)
	while parent >= 0:
		pose = _skeleton.get_bone_pose(parent) * pose
		parent = _skeleton.get_bone_parent(parent)
	return pose

func _rotate_global(bone: int, rotation: Basis) -> void:
	var parent := _skeleton.get_bone_parent(bone)
	var parent_basis := _global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	_skeleton.set_bone_pose_rotation(bone, (parent_basis.inverse() * rotation).get_rotation_quaternion().normalized())

func _aim(bone: int, from: Vector3, to: Vector3) -> void:
	if from.length_squared() < 0.00001 or to.length_squared() < 0.00001: return
	_rotate_global(bone, Basis(Quaternion(from.normalized(), to.normalized())) * _global_pose(bone).basis)

func _arm(side: String, target_world: Vector3) -> void:
	var upper: int = _bones.get("Shoulder_" + side, -1)
	var elbow: int = _bones.get("Elbow_" + side, -1)
	var wrist: int = _bones.get("Wrist_" + side, -1)
	if mini(upper, mini(elbow, wrist)) < 0: return
	var a := _global_pose(upper).origin
	var b := _global_pose(elbow).origin
	var c := _global_pose(wrist).origin
	var goal := _skeleton.to_local(target_world)
	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	var direction := (goal - a).normalized()
	var distance := clampf(goal.distance_to(a), 0.02, l1 + l2 - 0.003)
	var along := (l1 * l1 - l2 * l2 + distance * distance) / (2.0 * distance)
	var pole := rig.global_basis * Vector3(-0.8 if side == "R" else 0.8, -0.7, -0.2)
	pole = _skeleton.global_basis.inverse() * pole
	pole = (pole - direction * pole.dot(direction)).normalized()
	var bend := a + direction * along + pole * sqrt(maxf(0.00001, l1 * l1 - along * along))
	_aim(upper, b - a, bend - a)
	b = _global_pose(elbow).origin
	c = _global_pose(wrist).origin
	_aim(elbow, c - b, goal - b)
	var finger: int = _bones.get("MiddleFinger1_" + side, -1)
	if finger >= 0:
		var palm := _global_pose(finger).origin - _global_pose(wrist).origin
		_aim(wrist, palm, _skeleton.global_basis.inverse() * _forward)

func _pose_body(grip: Vector3, direction: Vector3, _dt: float) -> void:
	if not _skeleton: return
	if _animation and _animation.is_playing(): _animation.pause()
	for index in _poses.size():
		_skeleton.set_bone_pose_position(index, _poses[index].origin)
		_skeleton.set_bone_pose_rotation(index, _poses[index].basis.get_rotation_quaternion())
	var chest: int = _bones.get("Chest_M", -1)
	if chest >= 0:
		var lean := -pull * 0.26 + sin(_clock * 2.8) * 0.018
		if _cast_age < 0.65: lean += sin(_cast_age / 0.65 * TAU) * 0.13
		_rotate_global(chest, Basis(Vector3.RIGHT, lean) * _global_pose(chest).basis)
	_arm("R", grip - _forward * 0.065)
	var reel := grip - direction * 0.12 + _side * 0.165
	reel += Basis(Quaternion(Vector3.UP, _side)) * Basis(Vector3.UP, _crank_angle) * Vector3(0.035, 0, 0)
	_arm("L", reel - _forward * 0.065)
	for name in _bones:
		if str(name).contains("Finger2_"):
			var index: int = _bones[name]
			_skeleton.set_bone_pose_rotation(index, (_poses[index].basis * Basis(Vector3.FORWARD, 0.7 if str(name).ends_with("R") else -0.7)).get_rotation_quaternion())

func _draw_rod(points: PackedVector3Array) -> void:
	_rod.clear_surfaces()
	_rod.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in points.size() - 1:
		var direction := (points[index + 1] - points[index]).normalized()
		var right := direction.cross(Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > 0.95 else Vector3.UP).normalized()
		var up := direction.cross(right)
		var radius := lerpf(0.027, 0.006, float(index) / (points.size() - 1))
		for side in 8:
			var a := (right * cos(side * TAU / 8) + up * sin(side * TAU / 8)) * radius
			var b := (right * cos((side + 1) * TAU / 8) + up * sin((side + 1) * TAU / 8)) * radius
			var color := Color("544e3c") if index < 2 else Color("b88a51")
			for vertex in [points[index] + a, points[index + 1] + a, points[index + 1] + b, points[index] + a, points[index + 1] + b, points[index] + b]:
				_rod.surface_set_color(color)
				_rod.surface_set_normal(a.normalized())
				_rod.surface_add_vertex(to_local(vertex))
	_rod.surface_end()

## The ring hugs the float's outline on screen: its top, both sides and where it meets the water, plus the gap.
func _place_ring() -> void:
	_ring.visible = _bobber.visible and camera.projection == Camera3D.PROJECTION_ORTHOGONAL
	if not _ring.visible: return
	var s := float_scale
	var at := _bobber.global_position
	var r := camera.global_basis.x * 0.07 * s
	var toward := Vector3(camera.global_basis.z.x, 0, camera.global_basis.z.z).normalized() * 0.07 * s
	var water := Vector3(at.x, minf(at.y, 0.055), at.z)
	var box := Rect2(camera.unproject_position(at + Vector3.UP * 0.135 * s), Vector2.ZERO)
	for p in [at + r, at - r, water + toward, water - toward, water + r, water - r]: box = box.expand(camera.unproject_position(p))
	var radii := box.size * 0.5 + Vector2.ONE * (RING_GAP_PX + RING_PX * 0.5)
	var quad := radii * 2.0 + Vector2.ONE * 4.0
	var px := get_viewport().get_visible_rect().size.x / camera.size   # ortho, KEEP_WIDTH
	var centre := box.get_center() - camera.unproject_position(at)
	var b := camera.global_basis
	_ring.global_basis = Basis(b.x * (quad.x / px), b.y * (quad.y / px), b.z)
	_ring.global_position = at + camera.global_basis.x * (centre.x / px) - camera.global_basis.y * (centre.y / px)
	_ring_material.set_shader_parameter("radii_px", radii)
	_ring_material.set_shader_parameter("quad_px", quad)

func _draw_line(from: Vector3, to: Vector3, slack: float) -> void:
	line_points.clear()
	for i in 21:
		var t := float(i) / 20.0
		line_points.append(from.lerp(to, t) - Vector3.UP * sin(t * PI) * slack)
	_line.clear_surfaces()
	_line.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in line_points.size() - 1:
		var direction := (line_points[i + 1] - line_points[i]).normalized()
		var toward := camera.global_basis.z if line_px > 0.0 and camera.projection == Camera3D.PROJECTION_ORTHOGONAL else camera.global_position - line_points[i]
		var edge := direction.cross(toward).normalized() * _line_half()
		for vertex in [line_points[i] - edge, line_points[i] + edge, line_points[i + 1] + edge, line_points[i] - edge, line_points[i + 1] + edge, line_points[i + 1] - edge]:
			_line.surface_add_vertex(to_local(vertex))
	_line.surface_end()

## Half the line's width in metres: 6 mm, or line_px on screen (an orthographic camera's metres per pixel).
func _line_half() -> float:
	if line_px <= 0.0 or camera.projection != Camera3D.PROJECTION_ORTHOGONAL: return 0.006
	return line_px * 0.5 * camera.size / maxf(1.0, get_viewport().get_visible_rect().size.x)

func _frame_camera(blend: float) -> void:
	if remote or not close_up: return
	if not is_instance_valid(camera): return
	var focus := actor.global_position.lerp(_landing, 0.43) + Vector3.UP * 0.58
	var target := Transform3D(Basis.IDENTITY, focus - _forward * 2.6 + _side * 7.6 + Vector3.UP * 6.8).looking_at(focus)
	camera.global_transform = camera.global_transform.interpolate_with(target, clampf(blend, 0, 1))
	camera.v_offset = 0
	var size := get_viewport().get_visible_rect().size
	camera.size = maxf(6.4, size.x / maxf(1, size.y) * 6.0)
	preload("res://modules/farm/farm_camera.gd").fit_ground_depth(camera)

func finish(keep_splash := true) -> void:
	if _finished: return
	_finished = true
	if is_instance_valid(_water): _water.interact(Vector3.ZERO, 0)
	if splash_fx and not remote and is_instance_valid(panel) and "gauge_avoid" in panel: panel.set("gauge_avoid", Rect2())
	_keep_splash(keep_splash)
	for item in _hidden:
		if is_instance_valid(item.node): item.node.visible = item.visible
	if is_instance_valid(rig):
		if not remote: rig.transform = _rig_transform
		if is_instance_valid(_skeleton):
			for index in _poses.size(): _skeleton.set_bone_pose(index, _poses[index])
		rig.play_motion("idle")
	if not remote and close_up and is_instance_valid(camera):
		camera.transform = _camera_transform
		camera.size = _camera_size
		camera.v_offset = _camera_offset
		camera.near = _camera_near
		camera.far = _camera_far
	queue_free()

## C-351: a one-off still playing as the presentation goes (the panel stows as a landed fish's or an escape's splash
## ends) plays out on the parent; a loop goes with it.
func _keep_splash(keep: bool) -> void:
	if _fx == null or not is_instance_valid(_fx): return
	var parent := get_parent()
	if not keep or _fx_shot_s <= 0.0 or parent == null or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return
	var fx := _fx
	_fx = null
	fx.reparent(parent)
	fx.get_tree().create_timer(_fx_shot_s + 0.1).timeout.connect(fx.queue_free)

## C-692: the reel's loop let down to silence (its level is set each frame in _step_fx; a view that stops stepping,
## its splash stopped or itself hidden, must not keep it sounding at the last level).
func _quiet_reel() -> void:
	if _reel_sound != null: _reel_sound.set_level(0.0)

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree(): _quiet_reel()

func _exit_tree() -> void:
	if not _finished: finish(false)

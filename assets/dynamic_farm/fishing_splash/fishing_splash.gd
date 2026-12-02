## Reusable art emitter. Place at the waterline, Y up; rotate its +X towards the rod
## for LIFT / BREACH. One instance per float. Never parent it to a rising fish.
extends Node3D

enum Effect { OFF, WAIT, REEL, BITE, LIFT, BREACH, ESCAPE }

# Dimensions in metres, times in seconds. Each pulse plays once unless listed as a loop.
const LAPS := { # interval, lifetime, max radius, crest half-width
	Effect.WAIT: Vector4(1.00, 1.32, 0.55, 0.020),
	Effect.REEL: Vector4(0.40, 1.13, 1.05, 0.036),
	Effect.BITE: Vector4(1.0, 0.84, 0.81, 0.036),
	Effect.LIFT: Vector4(1.0, 0.97, 0.94, 0.038),
	Effect.BREACH: Vector4(1.0, 1.35, 1.38, 0.052),
	Effect.ESCAPE: Vector4(1.0, 0.71, 0.49, 0.025),
}
const PLUMES := { # horizontal spread, apex, time in air, bias towards rod
	Effect.REEL: Vector4(0.79, 0.40, 0.53, 0.11),
	Effect.BITE: Vector4(0.63, 0.42, 0.44, 0.00),
	Effect.LIFT: Vector4(0.64, 0.70, 0.58, 0.64),
	Effect.BREACH: Vector4(1.06, 1.13, 0.78, 0.48),
	Effect.ESCAPE: Vector4(0.44, 0.28, 0.35, -0.22),
}
const FLECKS := { # total, including curling sheets
	Effect.WAIT: 0, Effect.REEL: 29, Effect.BITE: 17, Effect.LIFT: 22,
	Effect.BREACH: 40, Effect.ESCAPE: 7,
}
const PETALS := {Effect.REEL: 5, Effect.BITE: 4, Effect.LIFT: 3, Effect.BREACH: 7, Effect.ESCAPE: 2}
## SEN-C-351 (V-1176 on SEN-C-349): a loop left on for long (a float waiting a long while) winds its clock back by whole
## intervals once past this, so the shaders' 32-bit `age` never loses the beat; the rings keep their timing. Only the
## notches' and spray's slow drift jumps, once in this long.
const LOOP_WRAP_S := 600.0
const FROTH := {Effect.WAIT: 0.0, Effect.REEL: 0.93, Effect.BITE: 0.62, Effect.LIFT: 0.67, Effect.BREACH: 1.0, Effect.ESCAPE: 0.26}

@onready var _surface: ShaderMaterial = $Laps.material_override
@onready var _plume: ShaderMaterial = $Spindrift.material_override
@onready var _grains: MultiMesh = $Spindrift.multimesh
## SEN-C-359: warm() is done (both parts drawn, unseen) and the emitter is stopped again.
signal warmed

var _effect := Effect.OFF
var _age := 0.0
var _power := 1.0
var _target_power := 1.0
var _warm_frames := 0

func _ready() -> void:
	# Vertex animation supplies the placement, not particle simulation. Identity transforms
	# are still required by the GLES instance buffer. Allocate the one fixed pool only once.
	_grains.instance_count = FLECKS[Effect.BREACH]
	for i in _grains.instance_count:
		_grains.set_instance_transform(i, Transform3D.IDENTITY)
	stop()

## Replace the previous effect instead of stacking emitters. Call after add_child().
## For a held/released transition during REEL call set_held(), not play() again.
func play(effect: Effect, held := true) -> void:
	if effect == Effect.OFF or not LAPS.has(effect):
		stop()
		return
	_effect = effect
	_warm_frames = 0
	_age = 0.0
	_target_power = 0.60 if effect == Effect.REEL and not held else 1.0
	_power = _target_power
	var lap: Vector4 = LAPS[effect]
	var loops := effect == Effect.WAIT or effect == Effect.REEL
	_surface.set_shader_parameter("looping", loops)
	_surface.set_shader_parameter("interval", lap.x)
	_surface.set_shader_parameter("travel_time", lap.y)
	_surface.set_shader_parameter("reach", lap.z)
	_surface.set_shader_parameter("crest_width", lap.w)
	_surface.set_shader_parameter("froth", FROTH[effect])
	_surface.set_shader_parameter("opacity", 0.63 if effect == Effect.WAIT else 1.0)
	$Spindrift.visible = FLECKS[effect] > 0
	if $Spindrift.visible:
		var jets: Vector4 = PLUMES[effect]
		_plume.set_shader_parameter("looping", loops)
		_plume.set_shader_parameter("span", jets.x)
		_plume.set_shader_parameter("height", jets.y)
		_plume.set_shader_parameter("duration", jets.z)
		_plume.set_shader_parameter("lean", jets.w)
		_plume.set_shader_parameter("sheets", PETALS[effect])
		_plume.set_shader_parameter("thickness", 1.3 if effect == Effect.BREACH else 1.0)
	_apply_power()
	_update_age()
	visible = true
	set_process(true)

## SEN-C-359: draw both parts for `frames` frames, unseen, then stop and emit `warmed`. A renderer that builds a shader
## on its first draw (GL Compatibility) then has the rings' and the spray's before the first real splash. Unseen: the
## rings at no opacity, the spray at no power and age 0 (every sheet and bead collapses to a point). play() sets all of
## these again, so a warmed emitter plays as one that never was. Call after add_child(), in view of the camera.
func warm(frames := 2) -> void:
	_effect = Effect.OFF
	_surface.set_shader_parameter("opacity", 0.0)
	_surface.set_shader_parameter("age", 0.0)
	_plume.set_shader_parameter("power", 0.0)
	_plume.set_shader_parameter("age", 0.0)
	_plume.set_shader_parameter("looping", false)
	_grains.visible_instance_count = -1
	$Spindrift.visible = true
	visible = true
	_warm_frames = maxi(1, frames)
	set_process(true)

func set_held(held: bool) -> void:
	if _effect == Effect.REEL:
		_target_power = 1.0 if held else 0.60

func stop() -> void:
	_effect = Effect.OFF
	_warm_frames = 0
	visible = false
	set_process(false)

func _process(delta: float) -> void:
	if _warm_frames > 0:
		# Each process step comes before that frame's draw: drawn once per step until this one.
		_warm_frames -= 1
		if _warm_frames == 0:
			stop()
			warmed.emit()
		return
	_age += delta
	if _effect != Effect.REEL and _effect != Effect.WAIT and _age >= LAPS[_effect].y:
		stop()
		return
	if _age >= LOOP_WRAP_S and (_effect == Effect.REEL or _effect == Effect.WAIT):
		_age = wrap_loop(_age, LAPS[_effect].x)
	if _power != _target_power:
		_power = move_toward(_power, _target_power, delta*2.8)
		_apply_power()
	_update_age()

## A looping clock `age` wound back by whole `interval`s, keeping three of them so the two older rings still draw.
static func wrap_loop(age: float, interval: float) -> float:
	return fmod(age, interval) + 3.0 * interval

func _apply_power() -> void:
	_surface.set_shader_parameter("power", _power)
	_plume.set_shader_parameter("power", _power)
	_grains.visible_instance_count = roundi(float(FLECKS[_effect]) * _power)

func _update_age() -> void:
	_surface.set_shader_parameter("age", _age)
	if $Spindrift.visible:
		_plume.set_shader_parameter("age", _age)

class_name RigActivity
extends Node
## 角色活动度三档控制：按屏幕可见性+相机距离节流动画/粒子。
## 挂在 AvatarRig 下；rig 上所有 AnimationPlayer/GPUParticles3D 的播放权归本节点。
## socket 部件自带的动画（T1：挂件的待机动画，SEN-C-456）ACTIVE 每帧更新；REDUCED 降到每秒 reduced_anim_fps 次；
## SLEEP 停住。角色自己的动画 REDUCED 照常播，SLEEP 停住。
## 挂件上的粒子特效（GPUParticles3D，SEN-C-460）：ACTIVE 照常（全部粒子、模拟每秒 particle_fps 次）；REDUCED 只发
## reduced_particle_ratio 的粒子、模拟降到每秒 reduced_particle_fps 次；SLEEP 不发、也不画。

enum Level { ACTIVE, REDUCED, SLEEP }

@export var reduced_distance := 8.0
@export var sleep_distance := 16.0
@export var check_interval := 0.25
## REDUCED 档挂件动画每秒更新几次；0 表示这一档也停住。
@export var reduced_anim_fps := 10.0
## 粒子特效（SEN-C-460）：ACTIVE 档的模拟帧率（Godot 默认 30）；REDUCED 档的模拟帧率和发射比例（0.5 是一半的粒子）。
@export var particle_fps := 30
@export var reduced_particle_fps := 10
@export var reduced_particle_ratio := 0.5

signal level_changed(level: int)

var current_level: int = Level.ACTIVE
var _accum := 0.0
var _applied_once := false
var _notifier: VisibleOnScreenNotifier3D
## REDUCED 档由本节点手动推进的挂件动画，和攒下的时间。
var _stepped: Array[AnimationPlayer] = []
var _step_accum := 0.0

func _ready() -> void:
	var rig := get_parent() as Node3D
	_notifier = VisibleOnScreenNotifier3D.new()
	_notifier.aabb = AABB(Vector3(-0.5, 0, -0.5), Vector3(1, 2, 1))
	rig.add_child.call_deferred(_notifier)
	# 装配（换装/初次加载）可能在本节点 _ready 之后才把新部件挂上树，
	# 需要在装配变化后重新按当前档位应用一次，否则新挂件永远不会启动。
	if rig and rig.has_signal("slot_applied"):
		rig.slot_applied.connect(func(_s, _p): apply_level(current_level))
	if rig and rig.has_signal("config_applied"):
		rig.config_applied.connect(func(_c): apply_level(current_level))

func _process(delta: float) -> void:
	step_reduced(delta)
	_accum += delta
	if _accum < check_interval:
		return
	_accum = 0.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var rig := get_parent() as Node3D
	var dist := cam.global_position.distance_to(rig.global_position)
	var visible_on_screen := _notifier.is_on_screen() if _notifier and _notifier.is_inside_tree() else true
	var lv := level_for(dist, visible_on_screen)
	# 稳态 ACTIVE（默认档位从未变化）也必须至少应用一次，否则新装配的
	# T1 socket 动画/T2 粒子永远不会被启动播放。
	if lv != current_level or not _applied_once:
		apply_level(lv)

func level_for(distance: float, on_screen: bool) -> int:
	if not on_screen or distance > sleep_distance:
		return Level.SLEEP
	if distance > reduced_distance:
		return Level.REDUCED
	return Level.ACTIVE

func apply_level(level: int) -> void:
	_applied_once = true
	current_level = level
	_stepped.clear()
	var rig := get_parent()
	var main_player := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if main_player:
		main_player.playback_active = (level != Level.SLEEP)
	_apply_recursive(rig, level)
	level_changed.emit(level)

## REDUCED 档：攒够 1/reduced_anim_fps 秒才把挂件动画一次推进攒下的时间，动作快慢不变，只是更新得少。
func step_reduced(delta: float) -> void:
	if _stepped.is_empty():
		return
	_step_accum += delta
	# 留 1 毫秒余量：60 帧/秒时 6 帧攒出的 0.09999… 秒也算够了 1/10 秒，不然要等第 7 帧。
	if _step_accum < 1.0 / reduced_anim_fps - 0.001:
		return
	for p in _stepped:
		if is_instance_valid(p):
			p.advance(_step_accum)
	_step_accum = 0.0

func _apply_recursive(node: Node, level: int) -> void:
	for c in node.get_children():
		if c == self:
			continue
		if c is AnimationPlayer and c.get_parent() != get_parent():
			_apply_part_player(c as AnimationPlayer, level)
		elif c is GPUParticles3D:
			_apply_particles(c as GPUParticles3D, level)
		_apply_recursive(c, level)

func _apply_particles(p: GPUParticles3D, level: int) -> void:
	p.visible = level != Level.SLEEP
	p.emitting = level != Level.SLEEP
	p.amount_ratio = reduced_particle_ratio if level == Level.REDUCED else 1.0
	p.fixed_fps = reduced_particle_fps if level == Level.REDUCED else particle_fps
	p.interpolate = true

func _apply_part_player(p: AnimationPlayer, level: int) -> void:
	var moving := level == Level.ACTIVE or (level == Level.REDUCED and reduced_anim_fps > 0.0)
	p.playback_active = moving
	p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL if level == Level.REDUCED \
		else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	if not moving:
		return
	if not p.is_playing():
		var list := p.get_animation_list()
		if list.size() > 0:
			p.play(list[0])
	if level == Level.REDUCED:
		_stepped.append(p)

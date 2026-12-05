## SEN-C-460：挂件上的粒子特效。tools/unity_export/particles.py 把 Unity 粒子系统换成描述（配方的 "fx"），这里照着搭
## GPUParticles3D：节点位置和朝向、数量和寿命、ParticleProcessMaterial（发射形状、方向、速度、重力、大小和颜色随寿命、
## 旋转、序列帧、扰动）、绘制用的面片或网格和 AvatarMaterialFactory.particle 的材质。远近降频归 RigActivity。
extends RefCounted

const SHAPES := {
	"point": ParticleProcessMaterial.EMISSION_SHAPE_POINT,
	"sphere": ParticleProcessMaterial.EMISSION_SHAPE_SPHERE,
	"sphere_surface": ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE,
	"box": ParticleProcessMaterial.EMISSION_SHAPE_BOX,
	"ring": ParticleProcessMaterial.EMISSION_SHAPE_RING,
}

## 配方 "fx" 的全部发射器，按描述里的名字命名；子发射器（Unity 里“粒子消失时”放的那种）连好。做不出来的原因进 notes。
static func build_all(fx: Dictionary, notes: Array) -> Array[GPUParticles3D]:
	var out: Array[GPUParticles3D] = []
	var by_name := {}
	for spec in fx.get("emitters", []):
		var p := build(spec, notes)
		if p != null:
			out.append(p)
			by_name[String(spec.name)] = p
	for spec in fx.get("emitters", []):
		var sub = spec.get("sub_emitter")
		if sub is String and by_name.has(sub) and by_name.has(String(spec.name)):
			var parent: GPUParticles3D = by_name[String(spec.name)]
			var child: GPUParticles3D = by_name[sub]
			parent.sub_emitter = NodePath("../" + String(child.name))
			var m := parent.process_material as ParticleProcessMaterial
			m.sub_emitter_mode = ParticleProcessMaterial.SUB_EMITTER_AT_END
			m.sub_emitter_amount_at_end = child.amount
	return out

static func build(spec: Dictionary, notes: Array) -> GPUParticles3D:
	var draw: Dictionary = spec.get("draw", {})
	var mesh := _draw_mesh(draw, notes, String(spec.get("name", "")))
	if mesh == null:
		return null
	var p := GPUParticles3D.new()
	p.name = String(spec.get("name", "Particles")).validate_node_name()
	var b: Array = spec.get("basis", [1, 0, 0, 0, 1, 0, 0, 0, 1])
	p.transform = Transform3D(Basis(_v3(b.slice(0, 3)), _v3(b.slice(3, 6)), _v3(b.slice(6, 9))), _v3(spec.get("origin")))
	p.amount = maxi(1, int(spec.get("amount", 8)))
	p.lifetime = maxf(float(spec.get("lifetime", 1.0)), 0.001)
	p.one_shot = bool(spec.get("one_shot", false))
	p.explosiveness = float(spec.get("explosiveness", 0.0))
	p.preprocess = float(spec.get("preprocess", 0.0))
	p.local_coords = bool(spec.get("local_coords", true))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.process_material = process_material(spec)
	p.draw_pass_1 = mesh
	p.visibility_aabb = visibility(spec)
	return p

static func process_material(spec: Dictionary) -> ParticleProcessMaterial:
	var pr: Dictionary = spec.get("process", {})
	var m := ParticleProcessMaterial.new()
	m.lifetime_randomness = float(spec.get("lifetime_randomness", 0.0))
	m.emission_shape = SHAPES.get(String(pr.get("emission_shape", "point")), ParticleProcessMaterial.EMISSION_SHAPE_POINT)
	m.emission_sphere_radius = float(pr.get("emission_sphere_radius", 0.0))
	m.emission_box_extents = _v3(pr.get("emission_box_extents"), Vector3.ONE)
	m.emission_ring_axis = _v3(pr.get("emission_ring_axis"), Vector3(0, 0, 1))
	m.emission_ring_radius = float(pr.get("emission_ring_radius", 0.0))
	m.emission_ring_inner_radius = float(pr.get("emission_ring_inner_radius", 0.0))
	m.emission_ring_height = float(pr.get("emission_ring_height", 0.0))
	m.emission_shape_offset = _v3(pr.get("emission_shape_offset"))
	m.direction = _v3(pr.get("direction"), Vector3(0, 0, 1))
	m.spread = float(pr.get("spread", 0.0))
	m.flatness = float(pr.get("flatness", 0.0))
	_range(m, "initial_velocity", pr.get("initial_velocity"))
	_range(m, "radial_velocity", pr.get("radial_velocity"))
	_range(m, "damping", pr.get("damping"))
	_range(m, "angle", pr.get("angle"))
	_range(m, "angular_velocity", pr.get("angular_velocity"))
	_range(m, "scale", pr.get("scale"))
	_range(m, "anim_speed", pr.get("anim_speed"))
	_range(m, "anim_offset", pr.get("anim_offset"))
	m.gravity = _v3(pr.get("gravity"))
	var curve = pr.get("scale_curve")
	if curve is Array and curve.size() >= 2:
		var c := Curve.new()
		var top := 1.0
		for pt in curve:
			top = maxf(top, float(pt[1]))
		c.max_value = top
		for pt in curve:
			c.add_point(Vector2(float(pt[0]), float(pt[1])))
		var ct := CurveTexture.new()
		ct.curve = c
		m.scale_curve = ct
	var start: Dictionary = pr.get("color_start", {})
	if start.get("color") is Array:
		m.color = _color(start.color)
	elif start.get("random") is Array:
		m.color_initial_ramp = _gradient(start.random)
	var ramp = pr.get("color_ramp")
	if ramp is Array and ramp.size() >= 2:
		m.color_ramp = _gradient(ramp)
	var turb = pr.get("turbulence")
	if turb is Dictionary:
		m.turbulence_enabled = true
		m.turbulence_noise_strength = maxf(float(turb.get("strength", 1.0)), 0.01)
		m.turbulence_noise_scale = maxf(float(turb.get("scale", 1.0)), 0.01)
		m.turbulence_noise_speed_random = float(turb.get("speed", 0.0))
		var k := clampf(float(turb.get("strength", 0.1)), 0.01, 1.0)
		m.turbulence_influence_min = k
		m.turbulence_influence_max = k
	return m

## 绘制：朝相机的 1×1 面片，或者 Unity 网格粒子的那块网格（取 FBX 里第一块），材质都是 AvatarMaterialFactory.particle。
static func _draw_mesh(draw: Dictionary, notes: Array, name: String) -> Mesh:
	var mat := AvatarMaterialFactory.particle(draw)
	var path = draw.get("mesh")
	if String(draw.get("facing", "billboard")) == "mesh" and path is String and path != "":
		var scene = load(path)
		if scene is PackedScene:
			var inst: Node = (scene as PackedScene).instantiate()
			var found := inst.find_children("*", "MeshInstance3D", true, false)
			var mesh: ArrayMesh = (found[0] as MeshInstance3D).mesh.duplicate(true) if not found.is_empty() else null
			inst.free()
			if mesh != null:
				for s in mesh.get_surface_count():
					mesh.surface_set_material(s, mat)
				return mesh
		notes.append("%s: 网格粒子的模型 %s 载不出来，改用朝相机的面片" % [name, path])
		mat.set_shader_parameter("facing", 0)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = mat
	return quad

## 包围盒：发射范围 + 最快速度 × 寿命 + 重力 × 寿命² / 2 + 最大粒子，不让引擎按看不见剔掉还在飞的粒子。
static func visibility(spec: Dictionary) -> AABB:
	var pr: Dictionary = spec.get("process", {})
	var life := float(spec.get("lifetime", 1.0))
	var reach := maxf(float(pr.get("emission_sphere_radius", 0.0)), float(pr.get("emission_ring_radius", 0.0)))
	reach = maxf(reach, _v3(pr.get("emission_box_extents")).length())
	var speed := 0.0
	for k in ["initial_velocity", "radial_velocity"]:
		var r = pr.get(k)
		if r is Array and r.size() == 2:
			speed = maxf(speed, maxf(absf(float(r[0])), absf(float(r[1]))))
	var size := 0.0
	var sc = pr.get("scale")
	if sc is Array and sc.size() == 2:
		size = maxf(absf(float(sc[0])), absf(float(sc[1])))
	var e := reach + speed * life + _v3(pr.get("gravity")).length() * life * life / 2.0 + size
	e = clampf(e + _v3(pr.get("emission_shape_offset")).length(), 0.1, 50.0)
	return AABB(Vector3(-e, -e, -e), Vector3(e, e, e) * 2.0)

static func _range(m: ParticleProcessMaterial, key: String, r) -> void:
	if r is Array and r.size() == 2:
		m.set(key + "_min", float(r[0]))
		m.set(key + "_max", float(r[1]))

static func _gradient(points: Array) -> GradientTexture1D:
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for pt in points:
		offsets.append(float(pt[0]))
		colors.append(Color(float(pt[1]), float(pt[2]), float(pt[3]), float(pt[4])))
	g.offsets = offsets
	g.colors = colors
	var t := GradientTexture1D.new()
	t.gradient = g
	return t

static func _color(a: Array) -> Color:
	return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() > 3 else 1.0)

static func _v3(a, fallback := Vector3.ZERO) -> Vector3:
	if a is Array and a.size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback

extends GdUnitTestSuite
## SEN-C-460：tools/pipeline/part_fx.gd 照 tools/unity_export/particles.py 的描述搭挂件的粒子特效（GPUParticles3D）。
## 放在 assembly 套件里，合并检查要跑到。

const PartFx := preload("res://tools/pipeline/part_fx.gd")

func _spec(name: String, extra := {}) -> Dictionary:
	var s := {"name": name, "basis": [1, 0, 0, 0, 0, -1, 0, 1, 0], "origin": [-0.5, 1.0, 0.25], "local_coords": false,
		"amount": 6, "lifetime": 2.0, "lifetime_randomness": 0.5, "one_shot": false, "explosiveness": 0.0,
		"preprocess": 2.0,
		"process": {"scale": [0.04, 0.08], "color_start": {"color": [1.0, 0.5, 0.0, 1.0]}, "gravity": [0.0, -1.0, 0.0],
			"emission_shape": "ring", "emission_ring_axis": [0.0, 0.0, 1.0], "emission_ring_radius": 0.7,
			"emission_ring_inner_radius": 0.0, "direction": [0.0, 0.0, 1.0], "spread": 25.0, "initial_velocity": [1.0, 1.0],
			"angle": [-180.0, 180.0], "anim_speed": [1.0, 1.0],
			"scale_curve": [[0.0, 0.5], [1.0, 1.5]],
			"color_ramp": [[0.0, 1.0, 1.0, 1.0, 0.0], [0.5, 1.0, 0.2, 0.0, 1.0], [1.0, 0.0, 0.0, 0.0, 0.0]],
			"turbulence": {"strength": 0.4, "scale": 1.0, "speed": 0.3}},
		"draw": {"facing": "billboard", "texture": "res://modules/avatar/shaders/fx_dot.png", "blend": "add",
			"intensity": 3.0, "anim": [6, 6]},
		"notes": []}
	s.merge(extra, true)
	return s

func test_builds_an_emitter_from_the_spec() -> void:
	var notes := []
	var p: GPUParticles3D = auto_free(PartFx.build(_spec("PS_shizi (1)"), notes))
	assert_str(String(p.name)).is_equal("PS_shizi (1)".validate_node_name())
	assert_vector(p.position).is_equal(Vector3(-0.5, 1.0, 0.25))
	assert_vector(p.transform.basis.y).is_equal_approx(Vector3(0, 0, -1), Vector3.ONE * 0.0001)
	assert_int(p.amount).is_equal(6)
	assert_float(p.lifetime).is_equal_approx(2.0, 0.001)
	assert_float(p.preprocess).is_equal_approx(2.0, 0.001)
	assert_bool(p.local_coords).is_false()
	assert_int(p.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var m := p.process_material as ParticleProcessMaterial
	assert_int(m.emission_shape).is_equal(ParticleProcessMaterial.EMISSION_SHAPE_RING)
	assert_float(m.emission_ring_radius).is_equal_approx(0.7, 0.001)
	assert_float(m.spread).is_equal_approx(25.0, 0.001)
	assert_float(m.initial_velocity_max).is_equal_approx(1.0, 0.001)
	assert_float(m.scale_max).is_equal_approx(0.08, 0.0001)
	assert_float(m.lifetime_randomness).is_equal_approx(0.5, 0.001)
	assert_vector(m.gravity).is_equal(Vector3(0, -1, 0))
	assert_float((m.scale_curve as CurveTexture).curve.sample(1.0)).is_equal_approx(1.5, 0.01)
	assert_int((m.color_ramp as GradientTexture1D).gradient.get_point_count()).is_equal(3)
	assert_bool(m.turbulence_enabled).is_true()
	assert_float(m.color.g).is_equal_approx(0.5, 0.001)
	var quad := p.draw_pass_1 as QuadMesh
	assert_object(quad).is_not_null()
	var mat := quad.material as ShaderMaterial
	assert_str(mat.shader.resource_path).is_equal(AvatarMaterialFactory.PARTICLE_SHADERS["add"])
	assert_int(mat.get_shader_parameter("anim_h_frames")).is_equal(6)
	assert_float(p.visibility_aabb.size.x).is_greater(1.4)
	assert_array(notes).is_empty()

func test_sub_emitter_and_missing_mesh() -> void:
	var notes := []
	var fx := {"emitters": [_spec("bubble", {"sub_emitter": "bubble_burest1"}),
		_spec("bubble_burest1", {"one_shot": true, "explosiveness": 1.0, "amount": 12,
			"draw": {"facing": "mesh", "mesh": "res://does/not/exist.fbx"}})]}
	var built := PartFx.build_all(fx, notes)
	for p in built:
		auto_free(p)
	assert_int(built.size()).is_equal(2)
	var parent: GPUParticles3D = built[0]
	assert_str(String(parent.sub_emitter)).is_equal("../bubble_burest1")
	var m := parent.process_material as ParticleProcessMaterial
	assert_int(m.sub_emitter_mode).is_equal(ParticleProcessMaterial.SUB_EMITTER_AT_END)
	assert_int(m.sub_emitter_amount_at_end).is_equal(12)
	# 网格粒子的模型载不出来：改成朝相机的面片，记一条
	var child: GPUParticles3D = built[1]
	assert_object(child.draw_pass_1 as QuadMesh).is_not_null()
	assert_int(((child.draw_pass_1 as QuadMesh).material as ShaderMaterial).get_shader_parameter("facing")).is_equal(0)
	assert_int(notes.size()).is_equal(1)

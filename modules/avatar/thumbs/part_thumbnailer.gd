class_name PartThumbnailer
extends Node
## 运行时离屏渲染部件缩略图，按 part_id 缓存。
##
## 为什么不用 assets/avatar/thumbs/ 里的图：那 25 张是同一张 64×64 / 168 字节的
## 占位图（管线缺口，tools/pipeline/extract_parts.gd 的 _write_thumb 对所有部件都
## 没解析到真实贴图），信息量为零。等管线补齐要排期，而"不试穿就知道长什么样"
## 是换装页最缺的一环，所以在客户端自己渲。
##
## 材质不用额外处理：管线在 extract_parts 阶段就把 AvatarMaterialFactory 造好的
## 材质烘进了 .res（assembler_merged 也是直接读 mesh.surface_get_material），
## 所以单独实例化一个部件就带着正确外观。
##
## 光照刻意与换装房一致（环境光显式取色 0.3 白 + 平行光 1.0 + filmic 色调映射）：
## 缩略图和穿在身上的样子若打光不同，颜色对不上就失去了参考意义。见交接文档 §2.7。
## 从身后取景时灯跟着相机转半圈（SEN-C-571）：换装房看背面是人物转身、灯不动，朝外那面仍被主光照着。

## 渲染分辨率。显示时由主题的 icon_max_width 收到约 52 单位，留足超采样余量。
const RENDER_SIZE := 160
## 包围盒四周留白系数。
const FRAME_PADDING := 1.18
## 相机竖直视角；比换装房的 35 更窄，单个部件的透视更平。
const FOV_DEG := 28.0
## 主光朝向（正面取景时）。
const LIGHT_ROT_DEG := Vector3(-35.0, 35.0, 0.0)

var catalog: PartCatalog
## 槽位表：决定哪些槽位的部件从身后取景（AvatarSlotDef.thumb_from_back）。
var slot_table: AvatarSlotTable = preload("res://modules/avatar/data/slot_table.tres")
## 部件穿在哪副骨架上：socket 部件按挂点骨骼的静止朝向摆成穿上后的样子再拍（worn_basis）。换装房传 rig 的骨架；
## 为空时部件按自身坐标摆放，bone_axes 槽位（Shoulder、Waist、Sling、手持）的件会拍成侧面。
var skeleton: Skeleton3D

var _viewport: SubViewport
var _cam: Camera3D
var _light: DirectionalLight3D
var _stage: Node3D
var _cache: Dictionary = {}
## 单个 SubViewport 串行复用；并发请求排队，避免两个部件同时挂在台上。
var _busy := false


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(RENDER_SIZE, RENDER_SIZE)
	_viewport.transparent_bg = true
	# 必须自带 World3D：否则会把宿主场景（角色、背板、地图）一起拍进来。
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	_light = DirectionalLight3D.new()
	_light.basis = light_basis()
	_light.light_energy = 1.0
	_viewport.add_child(_light)

	_cam = Camera3D.new()
	_cam.fov = FOV_DEG
	_viewport.add_child(_cam)

	_stage = Node3D.new()
	_viewport.add_child(_stage)


## 取 part_id 的缩略图；首次调用会渲一帧，之后走缓存。
## 渲染失败（部件缺失/无可见几何）返回 null，调用方应保留纯文案回退。
func thumbnail(part_id: String) -> Texture2D:
	if part_id.is_empty():
		return null
	if _cache.has(part_id):
		return _cache[part_id]
	while _busy:
		await get_tree().process_frame
		if not is_inside_tree():
			return null
		if _cache.has(part_id):
			return _cache[part_id]
	_busy = true
	var tex := await _render(part_id)
	_busy = false
	# 失败也记进缓存：否则每次切回这个分类都会重试一遍必然失败的渲染。
	_cache[part_id] = tex
	return tex


func _render(part_id: String) -> Texture2D:
	var meta = catalog.part(part_id) if catalog else null
	if meta == null:
		return null
	var def := load(meta.res_path) as AvatarPartDef
	if def == null:
		return null
	var node := _build(def, slot_table.slot(meta.slot) if slot_table else null)
	if node == null:
		return null
	_stage.add_child(node)
	# 等一帧让实例的变换与骨骼绑定落地，否则包围盒可能还是退化的。
	await get_tree().process_frame
	var texture: Texture2D = null
	if is_inside_tree():
		var box := subject_box(_stage)
		if box.size.length() > 0.0:
			var from_back := shows_back(meta.slot)
			_cam.transform = camera_transform(box, from_back)
			_light.basis = light_basis(from_back)
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var image := _viewport.get_texture().get_image()
			if image != null and image.get_width() > 0:
				texture = ImageTexture.create_from_image(image)
	# 用 free() 而不是 queue_free()：渲染已经落帧，这里立刻回收是安全的，
	# 而延迟回收会在测试用例结束时被 gdUnit 记成 orphan node（跑测直接非零退出）。
	_stage.remove_child(node)
	node.free()
	return texture


## socket 类部件是 PackedScene（含 manifest 里的偏移），套一层穿上后的朝向（worn_basis）；mesh 类是裸 Mesh。
## mesh 类带蒙皮但这里没有 Skeleton3D，会以绑定姿势渲出来——绑定姿势就是模型系，做缩略图足够。
func _build(def: AvatarPartDef, slot_def: AvatarSlotDef = null) -> Node3D:
	if def.attach == "socket":
		if def.scene == null:
			return null
		var inst := def.scene.instantiate() as Node3D
		if inst == null:
			return null
		inst.position = def.offset_pos
		inst.rotation_degrees = def.offset_rot_deg
		inst.scale = def.offset_scale
		var worn := Node3D.new()
		worn.basis = worn_basis(skeleton, slot_def)
		worn.add_child(inst)
		return worn
	if def.mesh == null:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = def.mesh
	return mi


## 穿上后部件在人物身上（模型系，角色面朝 +Z）的朝向：挂点骨骼静止姿势的朝向 × socket 帧（AvatarAssembler.socket_frame）。
## 做骨骼轴向归一化的槽位两者相消，只剩槽位的授权旋转（背包、帽子等，都是零）；bone_axes 槽位留下骨骼自身的轴向，
## 不套这一层，部件按骨骼系摆在台上，正面相机拍到的是它的侧面（SEN-C-571，例如 pocketbag8 相机）。
## 用静止姿势而不是换装房里待机动作的某一帧：缩略图要稳定，待机动作只让包轻轻晃。
static func worn_basis(rig_skeleton: Skeleton3D, slot_def: AvatarSlotDef) -> Basis:
	if rig_skeleton == null or slot_def == null:
		return Basis.IDENTITY
	var bone := rig_skeleton.find_bone(slot_def.attach_bone)
	var rest := rig_skeleton.get_bone_global_rest(bone).basis.orthonormalized() if bone >= 0 else Basis.IDENTITY
	return (rest * AvatarAssembler.socket_frame(rig_skeleton, bone, slot_def).basis).orthonormalized()


## 取景用的包围盒：合并可见几何，同 DressingCamera.merged_aabb，另外两类按实际位置量（SEN-C-571）：
## - 带蒙皮、自带骨架的网格（backpack17 这类会动的挂件）按骨架当前姿势蒙皮后量。网格自身的包围盒是建模时的位置，
##   和骨架摆出来的位置能差近 0.9 m，按它取景，主体就落到画面下方。
## - 粒子：GPUParticles3D 的 get_aabb() 是空的，纯特效的件（pocketbag2、pocketbag3）因此量出零大小、不出图。
##   按 particle_box 估；不在发射的、给别的粒子当子发射器的（跟着母粒子走）不计。
static func subject_box(root: Node3D) -> AABB:
	var out := AABB()
	var found := false
	var visuals := root.find_children("*", "GeometryInstance3D", true, false)
	var sub_emitters := {}
	for node in visuals:
		if node is GPUParticles3D and not (node as GPUParticles3D).sub_emitter.is_empty():
			sub_emitters[node.get_node_or_null((node as GPUParticles3D).sub_emitter)] = true
	for node in visuals:
		var vi := node as GeometryInstance3D
		if not vi.is_visible_in_tree() or sub_emitters.has(vi):
			continue
		if vi is GPUParticles3D and not (vi as GPUParticles3D).emitting:
			continue
		var box := AABB()
		if vi is MeshInstance3D and (vi as MeshInstance3D).skin != null:
			box = skinned_box(vi as MeshInstance3D)
		elif vi is GPUParticles3D:
			box = vi.get_global_transform() * particle_box(vi as GPUParticles3D)
		else:
			box = vi.get_global_transform() * vi.get_aabb()
		if found:
			out = out.merge(box)
		else:
			out = box
			found = true
	return out


## 蒙皮网格按所绑骨架当前姿势蒙皮后的包围盒（全局坐标）；没有骨架或拿不到顶点时退回网格自身的包围盒。
static func skinned_box(mi: MeshInstance3D) -> AABB:
	var fallback := mi.get_global_transform() * mi.get_aabb()
	var skel := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if skel == null or mi.mesh == null:
		return fallback
	var mats: Array[Transform3D] = []
	for b in mi.skin.get_bind_count():
		var bind_name := mi.skin.get_bind_name(b)
		var bone := skel.find_bone(bind_name) if bind_name != &"" else mi.skin.get_bind_bone(b)
		var pose := skel.get_bone_global_pose(bone) if bone >= 0 and bone < skel.get_bone_count() else Transform3D.IDENTITY
		mats.append(skel.get_global_transform() * pose * mi.skin.get_bind_pose(b))
	var out := AABB()
	var found := false
	for s in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones = arrays[Mesh.ARRAY_BONES]
		var weights = arrays[Mesh.ARRAY_WEIGHTS]
		if verts.is_empty() or bones == null or weights == null or bones.size() != weights.size():
			continue
		var per: int = bones.size() / verts.size()
		for i in verts.size():
			var p := Vector3.ZERO
			for j in per:
				var w: float = weights[i * per + j]
				var b: int = bones[i * per + j]
				if w > 0.0 and b < mats.size():
					p += (mats[b] * verts[i]) * w
			if found:
				out = out.expand(p)
			else:
				out = AABB(p, Vector3.ZERO)
				found = true
	return out if found else fallback


## 粒子可能飞到的范围（粒子节点自身坐标）：发射形状，沿发射方向飞满一个生命周期，加重力位移和粒子大小。
## 认不出发射形状时退回 visibility_aabb。
static func particle_box(p: GPUParticles3D) -> AABB:
	var mat := p.process_material as ParticleProcessMaterial
	if mat == null:
		return p.visibility_aabb
	var box := AABB()
	match mat.emission_shape:
		ParticleProcessMaterial.EMISSION_SHAPE_POINT:
			box = AABB()
		ParticleProcessMaterial.EMISSION_SHAPE_SPHERE, ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE:
			var r := mat.emission_sphere_radius
			box = AABB(-Vector3.ONE * r, Vector3.ONE * r * 2.0)
		ParticleProcessMaterial.EMISSION_SHAPE_BOX:
			box = AABB(-mat.emission_box_extents, mat.emission_box_extents * 2.0)
		ParticleProcessMaterial.EMISSION_SHAPE_RING:
			var axis := mat.emission_ring_axis.normalized()
			var half := Vector3.ZERO
			for k in 3:
				var c := absf(axis[k])
				half[k] = mat.emission_ring_radius * sqrt(maxf(0.0, 1.0 - c * c)) + mat.emission_ring_height * 0.5 * c
			box = AABB(-half, half * 2.0)
		_:
			return p.visibility_aabb
	box = AABB(box.position * mat.emission_shape_scale + mat.emission_shape_offset, box.size * mat.emission_shape_scale)
	var t := p.lifetime
	var reach := mat.initial_velocity_max * t
	var dir := mat.direction.normalized() if mat.direction.length() > 0.0 else Vector3.ZERO
	var travelled := box
	if reach > 0.0:
		if mat.spread >= 90.0 or dir == Vector3.ZERO:
			travelled = travelled.grow(reach)
		else:
			var tip := AABB(box.position + dir * reach, box.size)
			travelled = travelled.merge(tip.grow(reach * sin(deg_to_rad(mat.spread))))
	var fall := mat.gravity * (0.5 * t * t)
	if fall.length() > 0.0:
		travelled = travelled.merge(AABB(travelled.position + fall, travelled.size))
	var quad := p.draw_pass_1 as QuadMesh
	var size := maxf(quad.size.x, quad.size.y) if quad else 1.0
	return travelled.grow(size * mat.scale_max * 0.5)


## 该槽位的部件是否从身后取景。按槽位表里的挂点设定判断，不按部件名。
func shows_back(slot: StringName) -> bool:
	var slot_def := slot_table.slot(slot) if slot_table else null
	return slot_def != null and slot_def.thumb_from_back


## 平视取景。角色零旋转时面朝 +Z（与换装房相机同侧），所以默认相机放在 +Z 朝 -Z 拍；
## from_back 时放到 -Z 并绕 Y 转半圈朝 +Z 拍，等同于把人物转到背面再看。
static func camera_transform(box: AABB, from_back := false) -> Transform3D:
	var center := box.position + box.size * 0.5
	var half_tan := tan(deg_to_rad(FOV_DEG) * 0.5)
	# 视口是正方形，取长边当约束，宽高都不会被裁。
	var radius := maxf(box.size.x, box.size.y) * 0.5 * FRAME_PADDING
	var distance := maxf(radius / half_tan, 0.05)
	if from_back:
		return Transform3D(Basis(Vector3.UP, PI), Vector3(center.x, center.y, center.z - distance))
	return Transform3D(Basis.IDENTITY, Vector3(center.x, center.y, center.z + distance))


## 主光朝向。from_back 时随相机绕 Y 转半圈：相机和灯一起绕到人物背后，等同于换装房里人物转身、灯和相机不动，
## 朝外那面和正面取景时一样受主光照亮（不然只剩环境光，比正面暗约 20%）。
static func light_basis(from_back := false) -> Basis:
	var basis := Basis.from_euler(LIGHT_ROT_DEG * (PI / 180.0))
	return Basis(Vector3.UP, PI) * basis if from_back else basis

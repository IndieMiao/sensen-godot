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
## 粒子节点所在的点把取景框的长边撑到网格长边的这么多倍以上，就只按网格取景（frame_box，SEN-C-587）。
## 量过全部带粒子的件（tools/dev/thumb_frame_audit.tscn）：backpack41 2.20、hairhat101 1.68、backpack42 1.53，
## 其余 5 件不超过 1.04，取景不变。
const PARTICLE_STRETCH_LIMIT := 1.2

var catalog: PartCatalog
## 槽位表：决定哪些槽位的部件从身后取景（AvatarSlotDef.thumb_from_back）。
var slot_table: AvatarSlotTable = preload("res://modules/avatar/data/slot_table.tres")
## 部件穿在哪副骨架上：socket 部件按挂点骨骼的静止朝向摆成穿上后的样子再拍（worn_basis）。换装房传 rig 的骨架；
## 只对槽位表里开了 thumb_worn_pose 的槽位（Shoulder、Waist、Sling）生效；为空时部件按自身坐标摆放，这几个槽位的件会拍成侧面。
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
		stand_in_effects(node)
		var box := frame_box(_stage, meta.slot, part_id)
		if box.size.length() > 0.0:
			var from_back := shows_back(meta.slot, part_id)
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


## socket 类部件是 PackedScene（含 manifest 里的偏移），槽位开了 thumb_worn_pose 时套一层穿上后的朝向（worn_basis）；
## 手持等其它槽位这一层是单位朝向，和改前一样。mesh 类是裸 Mesh。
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
		if slot_def != null and slot_def.thumb_worn_pose:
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


## 取景用的包围盒：合并可见几何，同 DressingCamera.merged_aabb（粒子节点 get_aabb() 为空，照旧只记它所在的点，
## 带粒子的背饰、帽子取景和改前一样）；只有带蒙皮、自带骨架的网格，骨架摆出来的位置连中心都不在网格自身包围盒里时，
## 改按蒙皮后的位置量（SEN-C-571：backpack17 网格自身的包围盒是建模时的位置，比骨架摆出来的高近 0.9 m，按它取景
## 主体就落到画面下方）。两者大致重合的（hairhat37、hairhat38 等）仍用网格自身的包围盒，缩略图和改前一样。
## meshes_only：不记粒子节点所在的点，只按网格取景（frame_box 判定被粒子撑大的件、槽位表 thumb_front_parts 点名的件）。
static func subject_box(root: Node3D, meshes_only := false) -> AABB:
	var out := AABB()
	var found := false
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var vi := node as GeometryInstance3D
		if not vi.is_visible_in_tree():
			continue
		if meshes_only and (vi is GPUParticles3D or vi is CPUParticles3D):
			continue
		var box := vi.get_global_transform() * vi.get_aabb()
		if vi is MeshInstance3D and (vi as MeshInstance3D).skin != null:
			var posed := skinned_box(vi as MeshInstance3D)
			if not box.has_point(posed.get_center()):
				box = posed
		if found:
			out = out.merge(box)
		else:
			out = box
			found = true
	return out


## 缩略图实际取景的包围盒。默认同 subject_box（连粒子节点所在的点一起量）；粒子把长边撑到网格的
## PARTICLE_STRETCH_LIMIT 倍以上时只按网格取景，主体完整居中（SEN-C-587：backpack41 水晶球坐垫、hairhat101 的粒子
## 点散在主体外，主体缩成一小块、偏在格子一边）。槽位表 thumb_front_parts 点名的件一律只按网格（SEN-C-583）。
## 纯特效的件已换成粒子面片（stand_in_effects），网格包围盒就是面片，取景不变；量不出网格的件也照旧。
func frame_box(root: Node3D, slot: StringName, part_id := "") -> AABB:
	var mesh := subject_box(root, true)
	if faces_front(slot, part_id):
		return mesh
	var full := subject_box(root)
	return mesh if particles_stretch(full, mesh) else full


## full（含粒子点）的长边是否超过 mesh（只算网格）长边的 PARTICLE_STRETCH_LIMIT 倍。取景只看 x/y 的长边（camera_transform）。
static func particles_stretch(full: AABB, mesh: AABB) -> bool:
	var mesh_long := maxf(mesh.size.x, mesh.size.y)
	return mesh_long > 0.0 and maxf(full.size.x, full.size.y) > mesh_long * PARTICLE_STRETCH_LIMIT


## 纯特效的件（pocketbag2、pocketbag3 只有粒子，没有网格）：量不出大小，原来不出图；真按粒子拍，几颗 1～3 cm 的
## 小粒子散在半米多的范围里，缩成 52 单位也只剩几个点，而且每次随机。这里给每个持续发射的粒子节点放一片它自己
## 的粒子面片（同一网格、同一材质，单位大小）代替，缩略图拍的就是那个特效图案（小狮子头、泡泡），稳定、居中。
## 子发射器（跟着母粒子炸开）和一次性的不算；有网格的件不动，返回放了几片。
static func stand_in_effects(root: Node3D) -> int:
	var visuals := root.find_children("*", "GeometryInstance3D", true, false)
	var emitters: Array[GPUParticles3D] = []
	var sub_emitters := {}
	for node in visuals:
		var vi := node as GeometryInstance3D
		if not vi.is_visible_in_tree():
			continue
		if not (vi is GPUParticles3D):
			return 0
		var p := vi as GPUParticles3D
		emitters.append(p)
		if not p.sub_emitter.is_empty():
			sub_emitters[p.get_node_or_null(p.sub_emitter)] = true
	var placed := 0
	for p in emitters:
		if sub_emitters.has(p) or p.one_shot or not p.emitting or p.draw_pass_1 == null:
			continue
		var sample := MeshInstance3D.new()
		sample.mesh = p.draw_pass_1
		sample.material_override = p.material_override
		sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sample)
		sample.global_position = p.global_position
		placed += 1
	for p in emitters:
		if placed > 0:
			p.visible = false
	return placed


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
			var total := 0.0
			for j in per:
				var w: float = weights[i * per + j]
				var b: int = bones[i * per + j]
				if w > 0.0 and b < mats.size():
					p += (mats[b] * verts[i]) * w
					total += w
			if total <= 0.0:
				continue
			p /= total   # 跳过的骨骼不把顶点拉向原点
			if found:
				out = out.expand(p)
			else:
				out = AABB(p, Vector3.ZERO)
				found = true
	return out if found else fallback


## 该部件是否从身后取景。按槽位表判断：整个槽位挂在背后（thumb_from_back），或槽位里点名的个别件包身挂在背后
## （thumb_back_parts，SEN-C-571：Sling 的 messengerbag18 系列）；整个槽位挂在背后、但点名朝前挂的件除外（faces_front）。
func shows_back(slot: StringName, part_id := "") -> bool:
	var slot_def := slot_table.slot(slot) if slot_table else null
	if slot_def == null:
		return false
	if slot_def.thumb_from_back:
		return not faces_front(slot, part_id)
	return not part_id.is_empty() and slot_def.thumb_back_parts.has(part_id)


## 挂在背后的槽位里朝前挂的个别件（thumb_front_parts，SEN-C-583：Backpack 的 backpack42 光环）：从正面拍，只按网格取景。
func faces_front(slot: StringName, part_id := "") -> bool:
	var slot_def := slot_table.slot(slot) if slot_table else null
	return slot_def != null and not part_id.is_empty() and slot_def.thumb_front_parts.has(part_id)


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

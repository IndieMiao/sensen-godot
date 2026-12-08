class_name AvatarSlotDef
extends Resource

@export var slot_name: StringName = &""
@export var attach_bone: String = ""
@export var required: bool = false
@export var default_part: String = ""

## socket 帧的授权偏移（对应 Unity DT_AvatarBase.prefab 里 AvatarStructureConfig.sockets
## 那一层 *_socket 变换中「超出骨骼轴向归一化」的部分，例如 backpack_socket 的位移）。
## 骨骼轴向归一化本身不存在这里——它由 assembler 按目标骨架的 bone rest 实时推导，
## 因为 Unity 是左手系、Godot 是右手系，那边的四元数不能逐字照搬。
@export var socket_offset_pos: Vector3 = Vector3.ZERO
@export var socket_offset_rot_deg: Vector3 = Vector3.ZERO

## Unity 里这个挂点就是骨骼自己的坐标系（DT_AvatarBase.prefab 里 *_socket 的局部旋转是单位四元数）：斜挎包、
## 腰包、肩包和两只手。头部四个挂点和背饰的 *_socket 带着骨骼轴向归一化那一层旋转，其余没有，所以部件
## 自身的偏移是在原始骨骼系里写的。为 true 时 assembler 不做轴向归一化（SEN-C-429：不然 messengerBag17
## 这种挂点斜挎包会横着戳出去）。
@export var bone_axes: bool = false

## 部件挂在角色背后、朝外的一面冲着 -Z（角色零旋转时面朝 +Z）。缩略图据此从身后取景，
## 看到的和试穿后把人物转到背面时一致；从正面拍只能拍到贴背的背带面，左右也是反的。
@export var thumb_from_back: bool = false

## 槽位整体不从身后取景，但这几件穿上后包身挂在背后（部件 ID）：从正面只看得到一根背带，缩略图拍到的是贴背那面。
## 这几件单独从身后取景（SEN-C-571：Sling 的 messengerbag18 系列，逐件核对见 tools/dev/bag_orientation_sheet.tscn）。
## 默认值必须写 PackedStringArray()：写成 [] 时脚本记的默认值是普通 Array，导出安卓包重存资源时会把这里的值
## 当成默认值丢掉，编辑器和测试里却一切正常（tests/data/test_slot_table.gd 的默认值类型检查）。
@export var thumb_back_parts: PackedStringArray = PackedStringArray()

## 反过来：槽位整体从身后取景，但这几件朝前挂（部件 ID），从身后拍不出东西，单独从正面取景，并且只按网格取景。
## SEN-C-583：Backpack 的 backpack42 光环挂在头后、正面朝前，是一片单面网格，从背后看被剔掉，缩略图空白；它的粒子
## 散到人物腰下，按粒子所在的点量主体，光环会偏到画面上方。Backpack 71 件里只有这一件从背后看不到任何网格面。
@export var thumb_front_parts: PackedStringArray = PackedStringArray()

## 缩略图把部件按穿上后挂在骨骼上的朝向摆好再拍（PartThumbnailer.worn_basis）。只给 Shoulder、Sling、Waist 开
## （SEN-C-571：这几个按骨骼系摆放的槽位原来拍成侧面）；手持两个槽位同样按骨骼系摆放，但 T 姿势下手骨的朝向
## 让风车、火把只剩一条边或一团，保持原来按部件自身坐标拍。
@export var thumb_worn_pose: bool = false

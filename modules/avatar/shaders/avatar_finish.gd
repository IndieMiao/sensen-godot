extends RefCounted
## Dynamic farm only. The source materials, socket scenes and pack resources
## also dress the pizzeria and P0. Never write into those shared resources.
const FLAT := {
	"res://modules/avatar/shaders/avatar_toon.gdshader": preload("res://modules/avatar/shaders/avatar_flat.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_double.gdshader": preload("res://modules/avatar/shaders/avatar_flat_double.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_clip.gdshader": preload("res://modules/avatar/shaders/avatar_flat_clip.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_clip_double.gdshader": preload("res://modules/avatar/shaders/avatar_flat_clip_double.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_alpha.gdshader": preload("res://modules/avatar/shaders/avatar_flat_alpha.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_alpha_double.gdshader": preload("res://modules/avatar/shaders/avatar_flat_alpha_double.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_fx.gdshader": preload("res://modules/avatar/shaders/avatar_flat_fx.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_fx_double.gdshader": preload("res://modules/avatar/shaders/avatar_flat_fx_double.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_fx_alpha.gdshader": preload("res://modules/avatar/shaders/avatar_flat_fx_alpha.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_fx_alpha_double.gdshader": preload("res://modules/avatar/shaders/avatar_flat_fx_alpha_double.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_fx_clip.gdshader": preload("res://modules/avatar/shaders/avatar_flat_fx_clip.gdshader"),
	"res://modules/avatar/shaders/avatar_toon_fx_clip_double.gdshader": preload("res://modules/avatar/shaders/avatar_flat_fx_clip_double.gdshader"),
	"res://modules/avatar/shaders/avatar_crystal.gdshader": preload("res://modules/avatar/shaders/avatar_flat_crystal.gdshader"),
}

static func finish(node: Node) -> StringName:
	while node != null:
		if node.has_meta(&"avatar_finish"): return node.get_meta(&"avatar_finish")
		node = node.get_parent()
	return &""

static func paint(source: Material, slot: StringName, style: StringName, contact := false) -> Material:
	if style == &"" or not source is ShaderMaterial: return source
	var original := (source as ShaderMaterial).shader
	if original == null or not FLAT.has(original.resource_path): return source
	var mat := source.duplicate() as ShaderMaterial
	mat.shader = FLAT[original.resource_path]
	mat.set_shader_parameter(&"skin", slot == &"body")
	mat.set_shader_parameter(&"fabric", slot == &"cloth")
	mat.set_shader_parameter(&"hair", slot == &"hairHat")
	mat.set_shader_parameter(&"contact", contact)
	return mat

# Signed gaps per body00 vertex, baked separately for each built-in garment,
# hairstyle, shoe and the eyes. Rebake after any body00 topology/order change.
# 0.5 = touching. White = open skin, including slots without a bake.
const GAPS := preload("res://modules/avatar/shaders/skin_contacts.res")

static func _gaps(parts: Dictionary, slot: StringName, fallback: PackedByteArray) -> PackedByteArray:
	var part: AvatarPartDef = parts.get(slot)
	if part == null or not GAPS.has_meta(part.id): return fallback
	var field: PackedByteArray = GAPS.get_meta(part.id)
	return field if field.size() == fallback.size() else fallback

# Called at outfit merge only. Never write into a shared body mesh. Eyes and
# shoes can share a channel because their influence regions never overlap.
static func skin_contacts(arrays: Array, parts: Dictionary) -> bool:
	var jaw: PackedByteArray = GAPS.get_meta(&"body00")
	if arrays[Mesh.ARRAY_VERTEX].size() != jaw.size() or arrays[Mesh.ARRAY_COLOR] != null: return false
	var clear := PackedByteArray()
	clear.resize(jaw.size())
	clear.fill(255)
	var fringe := _gaps(parts, &"hairHat", clear)
	var eyes := _gaps(parts, &"eyes", clear)
	var cuffs := _gaps(parts, &"cloth", clear)
	var shoes := _gaps(parts, &"shoes", clear)
	var colours := PackedColorArray()
	colours.resize(jaw.size())
	for i in jaw.size():
		colours[i] = Color8(fringe[i], cuffs[i], mini(eyes[i], shoes[i]), jaw[i])
	arrays[Mesh.ARRAY_COLOR] = colours
	return true

static func dress(mesh: MeshInstance3D, slot: StringName, style: StringName) -> void:
	if style == &"" or mesh.mesh == null: return
	for i in mesh.mesh.get_surface_count():
		var source := mesh.mesh.surface_get_material(i)
		var material := paint(source, slot, style)
		mesh.set_surface_override_material(i, material if material != source else null)
	if style == &"sun": mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

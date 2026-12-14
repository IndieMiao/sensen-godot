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
}

static func finish(node: Node) -> StringName:
	while node != null:
		if node.has_meta(&"avatar_finish"): return node.get_meta(&"avatar_finish")
		node = node.get_parent()
	return &""

static func paint(source: Material, slot: StringName, style: StringName) -> Material:
	if style == &"" or not source is ShaderMaterial: return source
	var original := (source as ShaderMaterial).shader
	if original == null or not FLAT.has(original.resource_path): return source
	var mat := source.duplicate() as ShaderMaterial
	mat.shader = FLAT[original.resource_path]
	mat.set_shader_parameter(&"skin", slot == &"body")
	mat.set_shader_parameter(&"fabric", slot == &"cloth")
	mat.set_shader_parameter(&"hair", slot == &"hairHat")
	# Only the close-up body's skin receives contact. Cloth, hair, FX and
	# distant rigs in the world incur no extra pass or scene depth read.
	if slot == &"body" and style == &"close" and mat.next_pass == null:
		mat.next_pass = preload("res://modules/avatar/shaders/avatar_contact.tres")
	return mat

static func dress(mesh: MeshInstance3D, slot: StringName, style: StringName) -> void:
	if style == &"" or mesh.mesh == null: return
	for i in mesh.mesh.get_surface_count():
		var source := mesh.mesh.surface_get_material(i)
		var material := paint(source, slot, style)
		mesh.set_surface_override_material(i, material if material != source else null)
	if style == &"sun": mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

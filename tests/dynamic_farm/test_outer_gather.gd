extends SceneTree
## C-60 outer gathering, without the scene: the rules the client reads match the server's
## config and the art recipe; every parcel numbers its gatherable trees, flowers and rocks
## the same way on every opening (C-58 id contract, pinned per r4 parcel in
## fixtures/outer_gather_ids.json); and the local stand-in replays the server's `gather` command.
## `-- <farm.json> ...` adds real parcels (CI passes the r4 fixtures); the synthetic one always runs.
## OUTER_GATHER_WRITE_PINS=1 rewrites the pins (only when the outer recipe version changes).
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")
const Gather = preload("res://modules/dynamic_farm/parcel_gather.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const GatherFx = preload("res://modules/dynamic_farm/gather_fx.gd")
const WildArt = preload("res://modules/dynamic_farm/parcel_wild_art.gd")
const PINS_PATH := "res://tests/dynamic_farm/fixtures/outer_gather_ids.json"
const T0 := 1_800_000_000_000
const DAY_MS := 86_400_000
var checks := 0
var failures := 0
var pins := {}
var new_pins := {}

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	_rules()
	_presentation()
	_ids()
	_commands()
	if FileAccess.file_exists(PINS_PATH): pins = JSON.parse_string(FileAccess.get_file_as_string(PINS_PATH))
	_parcel(Fixture.farm(), false)
	var files := OS.get_cmdline_user_args()
	if files.is_empty(): print("OUTER_GATHER SKIP real parcels (pass r4 JSON paths after --)")
	for path in files: _parcel(JSON.parse_string(FileAccess.get_file_as_string(path)), true)
	if OS.get_environment("OUTER_GATHER_WRITE_PINS") == "1" and not new_pins.is_empty():
		var file := FileAccess.open(PINS_PATH, FileAccess.WRITE)
		file.store_string(JSON.stringify(new_pins, "  ", true) + "\n")
		file.close()
		print("OUTER_GATHER wrote %d pins" % new_pins.size())
	print("OUTER_GATHER checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The owner's answer (C-30#29 q4, C-30#36): 24 h, kinds map to the recipe's models. C-236 (SEN-Q-342 §5, SEN-Q-345 Q3):
## a tree 3 hits, 3 Energy, 2 Timber; a rock 2 hits, 2 Energy, 1 Stone; a flower 1 pick, 2 Energy, 1 Wild Herb.
func _rules() -> void:
	var gather := Gather.rules()
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Scenery.RECIPE_PATH))
	var outer: Dictionary = recipe.outer_groves
	_check(not gather.is_empty(), "economy.gather parses")
	_check(gather.recipe_version == outer.version, "ids lock the outer recipe version (%s)" % outer.version)
	_check(gather.respawn_ms == DAY_MS, "grows back after 24 hours")
	var expected := {"tree": "wood", "flower": "wild_herb", "rock": "stone"}
	var numbers := {"tree": [3, 3, 2], "flower": [1, 2, 1], "rock": [2, 2, 1]}
	_check(gather.sources.keys().size() == 3, "three kinds")
	var trees: Array = outer.grove.tree_weights.keys() + [outer.grove.young_pine_id]
	var rocks: Array = outer.rock_pile.main_ids + outer.rock_pile.companion_ids
	var models := {"tree": trees, "flower": recipe.roles.flower.ids, "rock": rocks}
	var names := {}
	# Loaded at run time: P0Logic needs the autoloads, which a --script does not see when it compiles.
	var p0 = load("res://modules/p0/p0_logic.gd")
	var materials: Dictionary = p0.content().materials
	for kind: String in expected:
		var src: Dictionary = gather.sources.get(kind, {})
		_check(src.get("item") == expected[kind] and [src.get("hits"), src.get("energy"), src.get("amount")] == numbers[kind],
			"%s: %s hits, Energy, %s (SEN-Q-342)" % [kind, numbers[kind], expected[kind]])
		_check(src.get("max_objects") == int(outer.targets[kind].cap), "%s cap equals the recipe's" % kind)
		for model in models[kind]:
			_check(gather.kind_of.get(model) == kind, "%s is a %s" % [model, kind])
		# Main-farm item definitions are reused; none is new (stone included).
		_check(materials.has(expected[kind]) and not str(materials[expected[kind]].name).is_empty(), "%s is a main-farm material" % expected[kind])
		names[expected[kind]] = materials[expected[kind]].name
	_check(names == {"wood": "Timber", "wild_herb": "Wild Herb", "stone": "Stone"}, "existing names")
	for id: String in ["wood", "wild_herb", "stone"]:
		_check(p0.icon(id) != p0.icon("field"), "%s has its own icon" % id)
	for model in recipe.roles.shrub.ids + recipe.roles.groundcover.ids:
		_check(not gather.kind_of.has(model), "%s is not gatherable" % model)
	# The server's bounds.
	var bad := {"recipe_version": "outer-groves-v2", "respawn_seconds": 0, "sources": {"tree": {"item": "wood", "amount": 1, "max_objects": 1, "models": ["a"]}}}
	_check(Gather.parse(bad).is_empty(), "respawn below 1 s is refused")
	bad.respawn_seconds = 60
	bad.sources["rock"] = {"item": "stone", "amount": 1, "max_objects": 1, "models": ["a"]}
	_check(Gather.parse(bad).is_empty(), "a model in two kinds is refused")
	bad.sources.erase("rock")
	_check(not Gather.parse(bad).is_empty() and Gather.parse(bad).sources.tree.energy == -1 and Gather.parse(bad).sources.tree.hits == 1,
		"without energy / hits: the general price, one hit")
	for change: Dictionary in [{"energy": -1}, {"energy": 1001}, {"energy": 1.5}, {"hits": 0}, {"hits": 21}]:
		var odd := bad.duplicate(true)
		odd.sources.tree.merge(change, true)
		_check(Gather.parse(odd).is_empty(), "out of the server's bounds: %s" % change)

## C-236: SEN-C-234's approved presentation (D-558) as the client reads it: verbs and tools per kind, every gatherable
## model and yard obstacle with its C-235 scene, the yard's hits, the clips, the eight synthesised sounds.
func _presentation() -> void:
	_check(GatherFx.config().get("version") == "gather-fx-v1", "gather_presentation.json reads")
	var verbs := {"tree": ["Chop", "axe"], "rock": ["Break", "pickaxe"], "flower": ["Pick", "hand"], "weed": ["Pull", "hand"], "bush": ["Chop", "axe"]}
	for kind: String in verbs:
		_check([GatherFx.verb(kind), GatherFx.tool_of(kind)] == verbs[kind] and GatherFx.tool_icon(kind) != null, "%s: %s" % [kind, verbs[kind]])
	_check(GatherFx.clip("tree") == "gather/labour_chop" and GatherFx.clip("rock") == "gather/labour_break" and GatherFx.clip("weed") == "gather/labour_pluck",
		"C-235's clips: chop, break, pluck")
	_check(is_equal_approx(GatherFx.contact_s("tree"), 0.3) and is_equal_approx(GatherFx.cycle_s("rock"), 0.64), "contact 300 ms, a rock hit 640 ms")
	_check(GatherFx.core("tree") == {"kind": "tree", "hits": 3} and GatherFx.core("stone") == {"kind": "rock", "hits": 2}
		and GatherFx.core("bush") == {"kind": "bush", "hits": 2} and GatherFx.core("weed") == {"kind": "weed", "hits": 1}, "the yard's obstacles")
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Scenery.RECIPE_PATH))
	var models: Array = Gather.rules().kind_of.keys()
	for role: String in recipe.core_obstacles.roles: models += recipe.core_obstacles.roles[role].ids
	for model: String in models: _check(GatherFx.scene_of(model) != null, "%s has its gathering scene" % model)
	# C-345: the yard's refreshed saplings, young trees and branches (SEN-C-308's models) are cleared with their own.
	var regrowth: Dictionary = WildArt.art().get("models", {})
	_check(regrowth.size() - int(regrowth.has("_note")) == 9, "nine regrowth models")
	for model: String in regrowth:
		if model == "_note": continue
		var packed := GatherFx.scene_of(model)
		var target: Node3D = packed.instantiate() if packed != null else null
		var anim: AnimationPlayer = target.get_node_or_null("AnimationPlayer") if target != null else null
		var mesh: MeshInstance3D = target.get_node_or_null("Plant/%s" % model) if target != null else null
		_check(anim != null and anim.has_animation("hit") and anim.has_animation("collapse"),
			"%s has hit and collapse animations" % model)
		# SEN-C-849: the animated target uses vertex colours to distinguish bark, cuts and leaves.
		var source := mesh.mesh if mesh != null else null
		var colours = source.surface_get_arrays(0)[Mesh.ARRAY_COLOR] if source != null and source.get_surface_count() == 1 else null
		_check(colours is PackedColorArray and not colours.is_empty(), "%s has vertex colours" % model)
		var paint := mesh.material_override as ShaderMaterial if mesh != null else null
		var pine := model in ["FirSapling", "FirYoung", "SpruceSapling", "SpruceYoung"]
		_check(paint != null and paint.shader != null
			and paint.shader.resource_path == "res://assets/dynamic_farm/gathering/gather_surface.gdshader"
			and paint.get_shader_parameter("subject") == (2 if pine else 1),
			"%s uses the gathering shader with its woodland subject" % model)
		# Only crowns use the gradient. Tree scenes store the mesh top to the nearest centimetre.
		if model != "FallenBranch":
			var height = paint.get_shader_parameter("height_m") if paint != null else null
			_check(source != null and height is float and is_equal_approx(height, snappedf(source.get_aabb().end.y, 0.01)),
				"%s normalises foliage by its own height" % model)
		if target != null: target.free()
	for name in ["chop_hit", "tree_crack", "tree_thud", "stone_hit", "stone_crumble", "rustle", "pluck_pop", "item_pickup"]:
		_check(GatherFx.sound(name) != null, "sound %s" % name)
	_check(GatherFx.stage("rock", 1, 2) == 1 and GatherFx.stage("rock", 1, 3) == 0 and GatherFx.stage("tree", 2, 5) == 1, "stages >= thresholds")

## The C-58 id shape, as the server's parseObjectId reads it.
func _ids() -> void:
	var good = Gather.parse_id("p-3512001:outer-groves-v2:wild_pz_tree_20:41,7:0")
	_check(good is Dictionary and good.parcel_id == "p-3512001" and good.cell == "41,7" and good.ordinal == 0, "the documented example parses")
	for wrong in ["p-1:outer-groves-v2:wild_pz_tree_20:041,7:0", "p-1:outer-groves-v2:wild_pz_tree_20:1024,7:0",
			"p-1:outer-groves-v2:wild_pz_tree_20:4,7:100", "1:outer-groves-v2:wild_pz_tree_20:4,7:0",
			"p-1:Outer:wild_pz_tree_20:4,7:0", "p-1:outer-groves-v2:wild_pz_tree_20:4,7", 7]:
		_check(Gather.parse_id(wrong) == null, "refused: %s" % str(wrong))

## The local stand-in's `gather`, against the server's rules (C-58 farm.ts).
func _commands() -> void:
	var rules := ParcelFarm.rules()
	var gather := Gather.rules()
	var own := "p-A"
	var tree := "p-A:%s:wild_pz_tree_20:40,3:0" % gather.recipe_version
	var flower := "p-A:%s:wild_pz_flower_23:41,3:0" % gather.recipe_version
	var rock := "p-A:%s:wild_pz_rock_08:42,3:0" % gather.recipe_version
	var state := ParcelFarm.empty_state()
	var step := ParcelFarm.apply(rules, state, [{"type": "gather", "object": tree}, {"type": "gather", "object": flower},
		{"type": "gather", "object": rock}], T0, own)
	_check(step.ok, "one tree, flower and rock gather in one batch")
	state = step.state
	_check(state.bag == {"wood": 2, "wild_herb": 1, "stone": 1}, "a tree 2 Timber, a flower and a rock one of theirs")
	_check(int(state.energy.value) == ParcelFarm.max_energy(rules, state) - 3 - 2 - 2, "whole prices once each: 3 + 2 + 2 Energy")
	for pair: Array in [[tree, 3], [flower, 2], [rock, 2]]:
		_check(ParcelFarm.energy_cost(rules, {"type": "gather", "object": pair[0]}) == pair[1], "the key's price is the object's (%s)" % pair[1])
	var tired := ParcelFarm.empty_state()
	tired.energy = {"value": 2, "at": T0, "rested_on": null}
	var short := ParcelFarm.apply(rules, tired, [{"type": "gather", "object": tree}], T0, own)
	_check(not short.ok and short.code == "NO_ENERGY" and tired.gathered.is_empty(), "2 Energy is short of a tree's 3: nothing gathered")
	_check(state.gathered == {tree: T0, flower: T0, rock: T0}, "the gather times are kept")
	var again := ParcelFarm.apply(rules, state, [{"type": "gather", "object": tree}], T0 + DAY_MS - 1, own)
	_check(not again.ok and again.code == "NOT_RESPAWNED" and again.detail.ready_at == T0 + DAY_MS, "not again before 24 h")
	var later := ParcelFarm.apply(rules, state, [{"type": "gather", "object": tree}], T0 + DAY_MS, own)
	_check(later.ok and later.state.bag.wood == 4, "again after 24 h")
	_check(later.ok and later.state.gathered.size() == 1, "grown-back records are dropped")
	var codes := {
		"NOT_YOUR_PARCEL": ["p-B:%s:wild_pz_tree_20:40,3:0" % gather.recipe_version, own],
		"STALE_RECIPE": ["p-A:outer-groves-v1:wild_pz_tree_20:40,3:0", own],
		"UNKNOWN_OBJECT": ["p-A:%s:wild_pz_shrub_09:40,3:0" % gather.recipe_version, own],
	}
	for code: String in codes:
		var out := ParcelFarm.apply(rules, ParcelFarm.empty_state(), [{"type": "gather", "object": codes[code][0]}], T0, codes[code][1])
		_check(not out.ok and out.code == code, code)
	_check(ParcelFarm.apply(rules, ParcelFarm.empty_state(), [{"type": "gather", "object": tree}], T0).code == "NOT_YOUR_PARCEL",
		"no parcel, no gathering")
	var tilled := ParcelFarm.empty_state()
	tilled.tilled.append("40,3")
	_check(ParcelFarm.apply(rules, tilled, [{"type": "gather", "object": tree}], T0, own).code == "NOT_OUTER", "a core cell is not outer")
	_check(ParcelFarm.apply(rules, state, [{"type": "gather", "object": "x".repeat(257)}], T0, own).code == "SCHEMA", "an overlong id is malformed")
	var capped := ParcelFarm.empty_state()
	for i in int(gather.sources.rock.max_objects):
		capped.gathered["p-A:%s:wild_pz_rock_13:%d,900:0" % [gather.recipe_version, i]] = T0
	var full := ParcelFarm.apply(rules, capped, [{"type": "gather", "object": rock}], T0 + 1, own)
	_check(not full.ok and full.code == "TOO_MANY_OBJECTS" and full.detail.max == gather.sources.rock.max_objects, "a kind stops at its cap")
	_check(ParcelFarm.apply(rules, capped, [{"type": "gather", "object": tree}], T0 + 1, own).ok, "other kinds are not capped by it")
	# A saved farm keeps its gather records (and a save from before C-58 reads as none).
	var read := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(state)))
	_check(read.gathered == state.gathered and read.bag == state.bag, "gather records survive a save")
	var old := ParcelFarm.empty_state()
	old.erase("gathered")
	_check(ParcelFarm.normalize(old).gathered == {}, "an old save has gathered nothing")

## One parcel opened twice: same ids at the same places, all outer, within the caps, as pinned.
func _parcel(raw: Dictionary, real: bool) -> void:
	var first := _open(raw)
	var second := _open(raw)
	if first.is_empty() or second.is_empty():
		_check(false, "%s opens" % raw.get("block_id"))
		return
	var data: Dictionary = first.data
	var objects: Array = first.objects
	if real: _check(not objects.is_empty(), "%s has gatherable objects" % data.block_id)
	_check(_signature(objects) == _signature(second.objects), "%s: same ids and places on every opening" % data.block_id)
	var ids := {}
	var kinds := {}
	for object: Dictionary in objects:
		ids[object.id] = true
		kinds[object.kind] = int(kinds.get(object.kind, 0)) + 1
		var parsed = Gather.parse_id(object.id)
		_check(parsed != null and parsed.parcel_id == data.block_id and parsed.model == object.asset, "%s parses as its own" % object.id)
		var cell: Vector2i = object.cell
		_check(data.by_cell.has(cell) and data.by_cell[cell].zone == "extension", "%s stands in the extension" % object.id)
	_check(ids.size() == objects.size(), "%s: ids are unique" % data.block_id)
	for kind: String in kinds:
		_check(kinds[kind] <= int(Gather.rules().sources[kind].max_objects), "%s: %s within the cap" % [data.block_id, kind])
	if not real: return
	var pin := {"count": objects.size(), "kinds": kinds, "sha256": _signature(objects).sha256_text(),
		"first": {}}
	for object: Dictionary in objects:
		if not pin.first.has(object.kind): pin.first[object.kind] = object.id
	new_pins[data.block_id] = pin
	if not pins.has(data.block_id):
		_check(false, "%s has pinned ids in %s" % [data.block_id, PINS_PATH])
		print("OUTER_GATHER pin %s %s" % [data.block_id, JSON.stringify(pin)])
		return
	var pinned: Dictionary = pins[data.block_id]
	_check(int(pinned.count) == pin.count and pinned.sha256 == pin.sha256 and pinned.first == pin.first,
		"%s: ids and places match the pinned numbering" % data.block_id)

func _open(raw: Dictionary) -> Dictionary:
	var data := Data.decode(raw)
	if not data.ok: return {}
	var walk := Walk.new(data)
	var plan := Scenery.plan(data, walk)
	if not plan.ok: return {}
	Shade.enforce_budget(plan, data, walk)
	return {"data": data, "objects": Gather.objects(plan.layout, walk, data.block_id, Gather.rules(), plan.recipe.outer_groves.version)}

## Ids with their origins to the millimetre, in order.
func _signature(objects: Array) -> String:
	var lines := PackedStringArray()
	for object: Dictionary in objects:
		lines.append("%s@%d,%d" % [object.id, roundi(object.origin.x * 1000.0), roundi(object.origin.z * 1000.0)])
	return "\n".join(lines)

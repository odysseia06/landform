@tool
class_name LandformWater
extends Node3D
## A world's water, shown: a piece for each mesh LandformWaterSurface builds, every piece drawn with the one material
## that takes every value of the look, each under its own name. A game places this scene beside its terrain, at the
## world's origin (the meshes are in the world's frame), and its parent calls show_world() after a new world is made,
## clear() to remove the water and set_shown() to hide it. It looks for nothing itself.
##
## The shader lifts the water with its distance from the camera, by the look's lift_most_m at most, for display only:
## the meshes still stand at their ground plus their depth. It is there because Terrain3D draws distant ground from
## points farther apart than 1 m, so beyond some hundred metres a bed flattens and the ground would cover its water;
## the game's camera, 40 m from its focus, sees no water far enough away to be lifted. Every piece's box is grown by
## lift_most_m (extra_cull_margin), so a flat piece is not culled by its unlifted box.

## The layer the extension builds the surface from.
const WATER_LAYER := "water"
## What show_world() answers for a world that has rivers or lakes but did not keep the water layer.
const NO_LAYER_REASON := "The world's config did not keep the water layer, so its water is not drawn: add \"water\" to export_layers."
## What show_world() answers when it has water to show and no look to show it with.
const NO_LOOK_REASON := "The water has no look, so it is not drawn: give it a LandformWaterLook."

## The look the material is given; the scene ships with water_look.tres. It is read when a world is shown: after
## changing the look, or a value of it, show the world again.
@export var look: LandformWaterLook
## One piece of the water; the scene holds a MeshInstance3D that casts no shadow.
@export var piece_scene: PackedScene
## The material every piece shares. Local to the scene, so each water node has its own.
@export var material: ShaderMaterial

## Opt in before show_world(). Metres above the generated river, zero for a static surface.
@export var river_rise_limit_m := 0.0
var river_stage: LandformRiverStage
var _prepared_limit_m := 0.0
var _levels: ImageTexture
var _clouds: ImageTexture
var _course_count := 0
var _stage_world: WeakRef

var _pieces: Array[MeshInstance3D] = []
var _triangles := 0


## Shows this world's water in place of whatever was shown. Returns "" when the water is shown or the world has none
## (no world, an empty one, one without rivers and lakes). Returns a reason, and shows nothing, when the world has
## rivers or lakes but its config did not keep the water layer (NO_LAYER_REASON), or when it has the layer but this
## node has no look to show it with (NO_LOOK_REASON).
func show_world(world: LandformWorld) -> String:
	clear()
	if world == null or world.get_size() == 0:
		return ""
	if world.get_river_count() + world.get_lake_count() == 0:
		return ""
	if not world.get_layer_names().has(WATER_LAYER):
		return NO_LAYER_REASON
	if look == null:
		return NO_LOOK_REASON
	_hand_over_look()
	var meshes: Array[ArrayMesh]
	if river_rise_limit_m > 0.0 and is_finite(river_rise_limit_m):
		_prepared_limit_m = river_rise_limit_m
		_course_count = world.get_river_count()
		_stage_world = weakref(world)
		river_stage = LandformRiverStage.new()
		meshes = river_stage.prepare(world, _prepared_limit_m, DisplayServer.get_name() != "headless")
	else:
		meshes = LandformWaterSurface.build(world)
	set_river_rise(0.0)
	for mesh: ArrayMesh in meshes:
		var piece := piece_scene.instantiate() as MeshInstance3D
		piece.mesh = mesh
		piece.material_override = material
		piece.extra_cull_margin = look.lift_most_m + _prepared_limit_m
		add_child(piece)
		_pieces.append(piece)
		# Three corners a triangle, so the division is exact.
		@warning_ignore("integer_division")
		_triangles += mesh.surface_get_array_index_len(0) / 3
	return ""


## Removes the water shown. The pieces leave the tree at once and are freed at the end of the frame.
func clear() -> void:
	for piece: MeshInstance3D in _pieces:
		remove_child(piece)
		piece.queue_free()
	_levels = null
	_clouds = null
	_stage_world = null
	_course_count = 0
	if material:
		material.set_shader_parameter(&"use_river_cloudiness", false)
		material.set_shader_parameter(&"use_reach_cloudiness", false)
		material.set_shader_parameter(&"river_cloudiness", null)
	river_stage = null
	_prepared_limit_m = 0.0
	_pieces.clear()
	_triangles = 0


## Change the shared material without rebuilding the meshes. Returns the applied rise.
func set_river_rise(metres: float) -> float:
	var rise := clampf(metres, 0.0, _prepared_limit_m) if is_finite(metres) else 0.0
	material.set_shader_parameter(&"use_river_stage", river_stage != null)
	material.set_shader_parameter(&"river_rise_m", rise)
	material.set_shader_parameter(&"local_river_levels", false)
	return rise


## One signed (body, source) pair in metres for every course. Query with
## river_stage.sample_local(). The shared scalar setting remains available
## through set_river_rise() and sample_cell().
func set_river_levels(levels: PackedVector2Array) -> bool:
	if not river_stage or not river_stage.set_levels(levels):
		return false
	if DisplayServer.get_name() != "headless":
		var rows := 1 + (levels.size() >> 8)
		var pairs := PackedVector2Array()
		pairs.resize(256 * rows)
		for i in levels.size():
			pairs[i + 1] = levels[i]
		var data := Image.create_from_data(256, rows, false, Image.FORMAT_RGF, pairs.to_byte_array())
		if _levels == null:
			_levels = ImageTexture.create_from_image(data)
			material.set_shader_parameter(&"river_levels", _levels)
		else:
			_levels.update(data)
	material.set_shader_parameter(&"use_river_stage", true)
	material.set_shader_parameter(&"local_river_levels", true)
	return true


## Optional obstruction of the view through the water, one value in [0, 1]
## per river. A zero leaves the original look untouched. Requires a stage.
func set_river_cloudiness(amounts: PackedFloat32Array, tint: Color) -> bool:
	if not river_stage or amounts.size() != _course_count or not _valid_tint(amounts, tint):
		return false
	if DisplayServer.get_name() != "headless":
		_apply_tint(amounts, tint, PackedInt32Array())
	return true


## One opacity per transport reach, including placeholders for lakes.
## Only staged river vertices are tinted. A tributary blends into the
## receiving reach near its mouth. Either setter replaces the previous mode.
func set_reach_cloudiness(graph: LandformWaterTransport, amounts: PackedFloat32Array, tint: Color) -> bool:
	if not river_stage or not _stage_world or not graph or _course_count == 0:
		return false
	if amounts.size() != graph.reach_count() or not _valid_tint(amounts, tint):
		return false
	var layout := graph.river_layout(_stage_world.get_ref())
	if layout.size() != _course_count * 3:
		return false
	# Keep lookup addresses exactly representable as floats, even on
	# large networks. Each row in the lookup texture holds 256 values.
	if amounts.size() + layout.size() + 1 > 256 * 16384:
		return false
	if DisplayServer.get_name() != "headless":
		_apply_tint(amounts, tint, layout)
	return true


static func _valid_tint(amounts: PackedFloat32Array, tint: Color) -> bool:
	if not (is_finite(tint.r) and is_finite(tint.g) and is_finite(tint.b) and is_finite(tint.a)):
		return false
	for value in amounts:
		if not is_finite(value) or value < 0.0 or value > 1.0:
			return false
	return true


func _apply_tint(amounts: PackedFloat32Array, tint: Color, layout: PackedInt32Array) -> void:
	# Texel zero is clear water. Optional triples point into the reach
	# values following them. The legacy course mode has no triples.
	var offset := layout.size() + 1
	var rows := 1 + ((layout.size() + amounts.size()) >> 8)
	var values := PackedFloat32Array()
	values.resize(256 * rows)
	for i in range(0, layout.size(), 3):
		values[i + 1] = layout[i] + offset
		values[i + 2] = layout[i + 1]
		values[i + 3] = layout[i + 2] + offset if layout[i + 2] >= 0 else 0
	for i in amounts.size():
		values[i + offset] = amounts[i]
	var image := Image.create_from_data(256, rows, false, Image.FORMAT_RF, values.to_byte_array())
	if _clouds == null or _clouds.get_height() != rows:
		_clouds = ImageTexture.create_from_image(image)
		material.set_shader_parameter(&"river_cloudiness", _clouds)
	else:
		_clouds.update(image)
	material.set_shader_parameter(&"river_tint", tint)
	material.set_shader_parameter(&"use_reach_cloudiness", not layout.is_empty())
	material.set_shader_parameter(&"use_river_cloudiness", true)


## How hard rain falls on the water, from 0 for none to 1 for a downpour: drops leave rings near the camera and
## roughen the water beyond. The look stays as it is.
func set_rain(amount: float) -> void:
	material.set_shader_parameter(&"rain", clampf(amount, 0.0, 1.0) if is_finite(amount) else 0.0)


## How strong the ripples stand, in place of the look's ripple_strength until a world is shown again: a game may raise
## them with the wind.
func set_ripple_strength(strength: float) -> void:
	material.set_shader_parameter(&"ripple_strength", maxf(strength, 0.0) if is_finite(strength) else look.ripple_strength)


## Shows or hides the water without rebuilding it.
func set_shown(on: bool) -> void:
	visible = on


## The pieces shown, for whatever lies on the same surface.
func pieces() -> Array[MeshInstance3D]:
	return _pieces.duplicate()


## How many pieces are shown.
func piece_count() -> int:
	return _pieces.size()


## How many triangles all the pieces hold.
func triangle_count() -> int:
	return _triangles


## Gives the material every script variable of the look, each under its own name: the shader has a uniform of that
## name for each, so a value added to the look and the shader needs nothing here.
func _hand_over_look() -> void:
	for property: Dictionary in look.get_property_list():
		var usage: int = property["usage"]
		if usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var property_name: String = property["name"]
			material.set_shader_parameter(property_name, look.get(property_name))

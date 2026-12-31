class_name LandformMeadow
extends Node3D
## The grass, flowers and ferns of a Landform land, drawn around the camera only: rings of clumps, close and fine near by,
## wide apart and coarse far off, each ring a grid that follows the camera in whole steps, and drifts of each kind of
## flower among them. The shaders place every plant from the land's own maps, so a meadow costs nothing to keep up with
## the camera and stands where the ground map says it does. For the eye only: LandformVegetation keeps the plants that a
## game picks, cuts or saves.
##
## Its parent calls show_world() with a land's world; LandformScenery does it for a LandformLandView. Everything else may
## be set before or after.

const GRASS := preload("res://addons/landform/scenery/meadow_grass.gdshader")
const PLANTS := preload("res://addons/landform/scenery/meadow_plants.gdshader")
const Plants := preload("res://addons/landform/scenery/meadow_plants.gd")
const PlantDrift := preload("res://addons/landform/scenery/plant_drift.gd")
## The rings, nearest first: `spacing` metres between clumps out to `outer` metres from the
## camera, drawn in square tiles of `tile` clumps a side, so that those out of sight cost nothing.
## A clump has `blades` blades of `segments` segments and `stalks` stalks that may carry seed; at
## a height of 1 m its feet stand within `spread` m of each other. `broad` widens the blades of a
## ring that has fewer.
const RINGS: Array[Dictionary] = [
	{"spacing": 0.2, "outer": 12.0, "tile": 20, "blades": 13, "stalks": 2, "segments": 3, "broad": 1.0, "spread": 0.72},
	{"spacing": 0.32, "outer": 28.0, "tile": 22, "blades": 11, "stalks": 2, "segments": 2, "broad": 1.35, "spread": 1.1},
	{"spacing": 0.6, "outer": 60.0, "tile": 22, "blades": 10, "stalks": 2, "segments": 2, "broad": 1.7, "spread": 2.0},
	{"spacing": 1.0, "outer": 125.0, "tile": 28, "blades": 8, "stalks": 1, "segments": 1, "broad": 2.4, "spread": 3.2},
]
## Metres over which one ring gives way to the next.
const BAND := 4.0
## The tiles' boxes are fitted to the ground again after the eye has moved this far, m.
const FIT_STEP := 1.5
## The land's heights reach this far above and below the grid, for the box that says where the
## grass may be seen, m.
const HEIGHT_REACH := 400.0
## How many ground materials the shaders have room for, and how many clearings.
const MATERIALS := 8
const CLEARINGS := 32
## With more clearings than that, the nearest are looked for again after the camera has moved this far, m.
const CLEARING_STEP := 2.0
## Seasons between which the grass comes into seed and loses it, and between which it withers in autumn and greens in
## spring; how much of it withers, and the share of clumps in seed at most.
const SEEDS := Vector4(0.95, 1.3, 2.2, 2.9)
const WITHERS := Vector2(1.75, 3.0)
const GREENS := Vector2(0.0, 0.7)
const MOST_WITHERED := 0.5
const MOST_SEED := 0.5
## Seasons between which leaves turn brown.
const BROWNS := Vector2(1.9, 2.6)

## What grows where and in which colours. Read when a world is shown.
@export var look: LandformMeadowLook

## The rings of grass, nearest first, then the flowers and ferns. Each only carries its material and holds its tiles.
var _rings: Array[MultiMeshInstance3D] = []
var _spacings: Array[float] = []
var _maps := {}
var _heights: Image
var _fitted := Vector2.INF
var _clearings := PackedVector3Array()
var _cleared_at := Vector2.INF
## What was last set, for the materials of the next world shown.
var _values := {&"wind_angle": 0.0, &"wind_strength": 0.2, &"wetness": 0.0}
var _season := 1.3
var _canopy: Texture2D


## Grow the meadow of this world, which lies centred on the origin, in place of any other; none for null.
func show_world(world: LandformWorld) -> void:
	clear()
	if world == null or world.get_size() == 0:
		return
	if look == null:
		look = LandformMeadowLook.new()
	var names := world.get_material_names()
	var thickness := PackedFloat32Array()
	var dryness := PackedFloat32Array()
	var tallness := PackedFloat32Array()
	for index in MATERIALS:
		var cover: Vector3 = look.cover.get(names[index], Vector3.ZERO) if index < names.size() else Vector3.ZERO
		thickness.append(cover.x)
		dryness.append(cover.y)
		tallness.append(cover.z)
	_heights = world.get_height_image()
	var ground := world.get_ground_image()
	_maps = {
		&"height_map": ImageTexture.create_from_image(_heights),
		&"ground_map": ImageTexture.create_from_image(ground),
		&"water_map": _layer(world, "water", 0.0),
		&"vigour_map": _layer(world, "vigour", 0.6),
		&"land_size": float(world.get_size()),
		&"thickness": thickness,
		&"dryness": dryness,
		&"tallness": tallness,
		&"lush_root": look.lush_root,
		&"lush_tip": look.lush_tip,
		&"dry_root": look.dry_root,
		&"dry_tip": look.dry_tip,
	}

	var inner := 0.0
	for ring in RINGS:
		var spacing: float = ring["spacing"]
		var outer: float = ring["outer"]
		var material := _material(GRASS)
		material.set_shader_parameter(&"spacing", spacing)
		material.set_shader_parameter(&"inner", inner)
		material.set_shader_parameter(&"outer", outer)
		material.set_shader_parameter(&"band", BAND)
		material.set_shader_parameter(&"broad", ring["broad"])
		material.set_shader_parameter(&"blade_height", look.blade_height_m)
		_lay(material, _grid(spacing, ring["tile"], _clump(ring)), spacing, ring["tile"], inner, outer)
		inner = outer
	if look.flowers and DisplayServer.get_name() != "headless":
		for index in Plants.KINDS.size():
			_lay_plants(index, names, ground)
	for value: StringName in _values:
		_set_all(value, _values[value])
	set_season(_season)
	set_canopy(_canopy)
	_show_clearings(Vector2.ZERO)


## Remove the meadow.
func clear() -> void:
	for node in _rings:
		node.queue_free()
	_rings.clear()
	_spacings.clear()
	_maps.clear()
	_heights = null
	_fitted = Vector2.INF


## The time of year: 0 the spring equinox, 1 midsummer, 2 the autumn equinox, 3 midwinter, and on to 4. Grass comes into
## seed and withers with it, and each flower blooms in its own weeks.
func set_season(season: float) -> void:
	_season = fposmod(season, 4.0)
	var heading := MOST_SEED * smoothstep(SEEDS.x, SEEDS.y, _season) * (1.0 - smoothstep(SEEDS.z, SEEDS.w, _season))
	_set_all(&"withered", withered())
	for index in _rings.size():
		var material := _rings[index].material_override as ShaderMaterial
		if index < RINGS.size():
			material.set_shader_parameter(&"heading", heading)
			continue
		var window: Vector4 = Plants.KINDS[index - RINGS.size()]["season"]
		var bloom := smoothstep(window.x, window.y, _season) * (1.0 - smoothstep(window.z, window.w, _season))
		material.set_shader_parameter(&"bloom", bloom)
		material.set_shader_parameter(&"browned", smoothstep(BROWNS.x, BROWNS.y, _season))
		_rings[index].visible = bloom > 0.0


## How far the season has withered the grass, 0 to MOST_WITHERED.
func withered() -> float:
	return MOST_WITHERED * maxf(smoothstep(WITHERS.x, WITHERS.y, _season), 1.0 - smoothstep(GREENS.x, GREENS.y, _season))


## The way the wind blows, radians (0 towards +x, a quarter turn towards +z), and how hard: 0 still air, 1 strong.
func set_wind(angle: float, strength: float) -> void:
	_keep(&"wind_angle", angle)
	_keep(&"wind_strength", strength)


## How wet the plants are, 0 dry to 1 soaked.
func set_wetness(amount: float) -> void:
	_keep(&"wetness", clampf(amount, 0.0, 1.0))


## Where trees stand: a map over the same square as the land, 0 open sky to 1 under a crown, none for no trees. Grass
## grows thin and short there, and ferns grow only there.
func set_canopy(canopy: Texture2D) -> void:
	_canopy = canopy
	if _maps.is_empty():
		return
	_maps[&"canopy_map"] = canopy
	_set_all(&"canopy_map", canopy)
	var crowns := canopy.get_image() if canopy and _rings.size() > RINGS.size() else null
	if crowns and crowns.is_compressed():
		crowns.decompress()
	for index in range(RINGS.size(), _rings.size()):
		_rings[index].call(&"show_canopy", crowns)
	_fitted = Vector2.INF


## Ground cleared by the game, such as fields, roads or burnt land: a map over the same square as the land, 0 as it grows
## to 1 bare; none for no such ground.
func set_cleared(cleared: Texture2D) -> void:
	_keep(&"cleared_map", cleared)


## Round spots where nothing stands, in place of those given before: x and z of each and how far around it the ground is
## bare, m. The nearest CLEARINGS of them are shown.
func set_clearings(spots: PackedVector3Array) -> void:
	_clearings = spots
	_show_clearings(_cleared_at if _cleared_at.is_finite() else Vector2.ZERO)


## What says which plants grow where and in which colour, by the names of sward.gdshaderinc's uniforms, for whatever else
## is to agree with the meadow; empty when no world is shown.
func sward_maps() -> Dictionary:
	var maps := {}
	for map: StringName in [&"ground_map", &"vigour_map", &"land_size", &"thickness", &"dryness", &"tallness", &"canopy_map",
			&"lush_root", &"lush_tip", &"dry_root", &"dry_tip"]:
		if _maps.has(map):
			maps[map] = _maps[map]
	return maps


## How far from the camera grass is drawn, m.
static func reach_m() -> float:
	return RINGS[-1]["outer"]


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _rings.is_empty():
		return
	var eye := Vector2(camera.global_position.x, camera.global_position.z)
	if _clearings.size() > CLEARINGS and _cleared_at.distance_squared_to(eye) > CLEARING_STEP * CLEARING_STEP:
		_show_clearings(eye)
	for index in RINGS.size():
		# Whole steps of the grid, so each clump keeps the spot it stands for.
		_rings[index].global_position = Vector3(snappedf(eye.x, _spacings[index]), 0.0, snappedf(eye.y, _spacings[index]))
	if _fitted.distance_squared_to(eye) > FIT_STEP * FIT_STEP:
		_fitted = eye
		_fit_tiles()
		for index in range(RINGS.size(), _rings.size()):
			_rings[index].call(&"follow", eye)


func _show_clearings(eye: Vector2) -> void:
	_cleared_at = eye
	var spots := _clearings.duplicate()
	if spots.size() > CLEARINGS:
		var by_distance := Array(spots)
		by_distance.sort_custom(func(a: Vector3, b: Vector3) -> bool:
			return Vector2(a.x, a.y).distance_to(eye) - a.z < Vector2(b.x, b.y).distance_to(eye) - b.z)
		spots = PackedVector3Array(by_distance.slice(0, CLEARINGS))
	var count := spots.size()
	spots.resize(CLEARINGS)
	_set_all(&"clearings", spots)
	_set_all(&"clearing_count", count)


# A value every plant takes, kept for the next world shown.
func _keep(value: StringName, to: Variant) -> void:
	_values[value] = to
	_set_all(value, to)


func _set_all(value: StringName, to: Variant) -> void:
	for node in _rings:
		(node.material_override as ShaderMaterial).set_shader_parameter(value, to)


# The flowers or ferns of one kind.
func _lay_plants(index: int, names: PackedStringArray, ground: Image) -> void:
	var kind := Plants.KINDS[index]
	var soils := PackedFloat32Array()
	for material_index in MATERIALS:
		soils.append(kind["soils"].get(names[material_index], 0.0) if material_index < names.size() else 0.0)
	var drift := PlantDrift.new()
	var material := _material(PLANTS)
	material.set_shader_parameter(&"outer", kind["outer"])
	material.set_shader_parameter(&"shade_between", kind["shade"])
	material.set_shader_parameter(&"heights", kind["tall"])
	drift.material_override = material
	drift.configure(kind, index, Plants.new().shape(kind["shape"]), soils, {"ground": ground, "heights": _heights})
	add_child(drift)
	_rings.append(drift)


# A material that knows the land's maps.
func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for map: StringName in _maps:
		material.set_shader_parameter(map, _maps[map])
	return material


# Close each tile's box around the ground it covers, so that tiles out of sight are left out. The
# land rises and falls between the points looked at, and moves under the tiles until they are
# fitted again.
func _fit_tiles() -> void:
	if _heights == null:
		return
	var half := 0.5 * _heights.get_width()
	var last := _heights.get_size() - Vector2i.ONE
	for index in RINGS.size():
		var ring := _rings[index]
		for tile: MultiMeshInstance3D in ring.get_children():
			var across: float = tile.get_meta(&"across")
			var low := INF
			var high := -INF
			for corner: Vector2 in [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(0.5, 0.5)]:
				var x := ring.global_position.x + tile.position.x + corner.x * across
				var z := ring.global_position.z + tile.position.z + corner.y * across
				var height := _heights.get_pixelv(Vector2i(roundi(x + half), roundi(z + half)).clamp(Vector2i.ZERO, last)).r
				low = minf(low, height)
				high = maxf(high, height)
			var slack := 1.5 + 0.12 * across
			tile.custom_aabb = AABB(Vector3(-2.0, low - slack, -2.0), Vector3(across + 4.0, high - low + 2.0 * slack + 1.0, across + 4.0))


# A layer of the world as a texture of values from 0 to 1; a world without the layer gives
# `missing` everywhere.
func _layer(world: LandformWorld, layer: String, missing: float) -> ImageTexture:
	var image: Image
	if world.get_layer_names().has(layer):
		image = world.get_layer_image(layer)
		image.convert(Image.FORMAT_R8)
	else:
		image = Image.create_empty(1, 1, false, Image.FORMAT_R8)
		image.fill(Color(missing, missing, missing))
	return ImageTexture.create_from_image(image)


# Cover a ring with square tiles, `side` plants a side, that all share one grid. The ring itself
# draws nothing: it carries the look and moves its tiles with the camera.
func _lay(material: ShaderMaterial, grid: MultiMesh, spacing: float, side: int, inner: float, outer: float) -> void:
	var ring := MultiMeshInstance3D.new()
	ring.material_override = material
	add_child(ring)
	_rings.append(ring)
	_spacings.append(spacing)
	var across := spacing * side
	var reach := ceili(outer / across)
	for z in range(-reach, reach):
		for x in range(-reach, reach):
			var low := Vector2(x, z) * across
			var near := Vector2.ZERO.clamp(low, low + Vector2.ONE * across).length()
			var far := (low + 0.5 * across * Vector2.ONE).abs() + 0.5 * across * Vector2.ONE
			# Nothing of this ring grows beyond its reach, nor within the one before it.
			if near > outer + 2.0 or far.length() < inner - BAND - 2.0:
				continue
			var tile := MultiMeshInstance3D.new()
			tile.multimesh = grid
			tile.material_override = material
			tile.set_meta(&"across", across)
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# The shader stands the clumps on the land, far from where the grid's own box lies.
			tile.custom_aabb = AABB(Vector3(-2.0, -HEIGHT_REACH, -2.0), Vector3(across + 4.0, 2.0 * HEIGHT_REACH, across + 4.0))
			tile.position = Vector3(low.x, 0.0, low.y)
			ring.add_child(tile)


# A square grid of `side` clumps a side, `spacing` apart.
func _grid(spacing: float, side: int, clump: Mesh) -> MultiMesh:
	var buffer := PackedFloat32Array()
	buffer.resize(side * side * 12)
	var at := 0
	for z in side:
		for x in side:
			buffer[at] = 1.0
			buffer[at + 3] = x * spacing
			buffer[at + 5] = 1.0
			buffer[at + 10] = 1.0
			buffer[at + 11] = z * spacing
			at += 12
	var grid := MultiMesh.new()
	grid.transform_format = MultiMesh.TRANSFORM_3D
	grid.mesh = clump
	grid.instance_count = side * side
	grid.buffer = buffer
	return grid


# One clump of grass a metre tall, standing on its origin: blades that lean out and taper to a
# point, and stalks with a head of seed that stand over them. Every blade is a line without
# width: the second texture coordinate says which way and how far, as a share of half the width
# at a blade's foot, the shader is to move the point. The first runs from 0 at the foot to 1 at
# the tip. The colour holds the blade's own random number, whether it is a stalk, and whether
# the point belongs to its head.
func _clump(ring: Dictionary) -> ArrayMesh:
	var blades: int = ring["blades"]
	var stalks: int = ring["stalks"]
	var segments: int = ring["segments"]
	var spread: float = ring["spread"]
	var random := RandomNumberGenerator.new()
	random.seed = 20371
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var sides := PackedVector2Array()
	var colours := PackedColorArray()
	var corners := PackedInt32Array()
	for blade in blades + stalks:
		var stalk := blade >= blades
		var angle := TAU * (blade + random.randf_range(0.0, 0.6)) / blades
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var foot := out * 0.5 * spread * sqrt(random.randf_range(0.02, 1.0))
		var leaning := (out + Vector3(random.randf_range(-0.9, 0.9), 0.0, random.randf_range(-0.9, 0.9))).normalized()
		var lean := random.randf_range(0.05, 0.16) if stalk else random.randf_range(0.12, 0.75)
		var tall := random.randf_range(1.35, 1.75) if stalk else random.randf_range(0.5, 1.05)
		var across := leaning.cross(Vector3.UP).normalized()
		var side := Vector2(across.x, across.z)
		# Lit as the top of the grass, a little towards where the blade leans.
		var normal := (Vector3.UP * 0.8 + leaning * 0.45).normalized()
		var own := random.randf()
		# How far up each pair of points lies, and how wide the blade is there.
		var steps: Array[Vector2] = []
		if stalk:
			steps.assign([Vector2(0.0, 0.42), Vector2(0.76, 0.34), Vector2(0.86, 1.5)] if segments > 1 else [Vector2(0.0, 0.42), Vector2(0.8, 0.9)])
		else:
			for step in segments:
				var t := float(step) / segments
				steps.append(Vector2(t, 1.0 - 0.72 * t * t))
		var first := points.size()
		for step in steps:
			var middle := foot + Vector3.UP * tall * step.x + leaning * tall * lean * step.x * step.x
			points.append_array([middle, middle])
			normals.append_array([normal, normal])
			uvs.append_array([Vector2(0.0, step.x), Vector2(1.0, step.x)])
			sides.append_array([-side * step.y, side * step.y])
			var paint := Color(own, 1.0 if stalk else 0.0, 1.0 if stalk and step.x > 0.8 else 0.0)
			colours.append_array([paint, paint])
		points.append(foot + Vector3.UP * tall + leaning * tall * lean)
		normals.append(normal)
		uvs.append(Vector2(0.5, 1.0))
		sides.append(Vector2.ZERO)
		colours.append(Color(own, 1.0 if stalk else 0.0, 1.0 if stalk else 0.0))
		for step in steps.size() - 1:
			var low := first + 2 * step
			corners.append_array([low, low + 1, low + 2, low + 1, low + 3, low + 2])
		var last := first + 2 * (steps.size() - 1)
		corners.append_array([last, last + 1, last + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = sides
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = corners
	var clump := ArrayMesh.new()
	clump.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return clump

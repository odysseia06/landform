extends SceneTree
## Pass the path of a land with a river and its water layer after --.
var passed := 0
var failed := 0


func check(value: bool, label: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		push_error(label)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Supply a land file after --")
		quit(1)
		return
	var land := LandformLand.load_file(args[0])
	if land == null:
		push_error(LandformLand.get_last_error())
		quit(1)
		return
	var world := land.get_world()
	var water := preload("res://addons/landform/water/landform_water.tscn").instantiate() as LandformWater
	check(water.show_world(world).is_empty() and water.piece_count() > 0, "Default surface")
	check(water.river_stage == null and water.set_river_rise(0.5) == 0.0, "Stage is opt-in")
	water.river_rise_limit_m = 1.25
	check(water.show_world(world).is_empty() and water.river_stage != null, "Prepare a field")
	if water.river_stage:
		var field := water.river_stage
		var cell := _channel(world, field)
		var base := field.sample_cell(cell, 0.0)
		check(base.y > 0.0 and is_equal_approx(base.y, world.get_layer_image("water").get_pixelv(cell).r), "Original depth")
		var raised := field.sample_cell(cell, water.set_river_rise(0.5))
		check(is_equal_approx(raised.y, base.y + 0.5), "Depth follows stage")
		check(water.set_river_rise(3.0) == 1.25 and water.set_river_rise(NAN) == 0.0, "Bounded material input")
		check(field.sample_cell(Vector2i(-1, 0), 0.5) == Vector3.ZERO, "Outside the grid")
		check(field.sample_cell(cell, 0.0) == base, "Recession")
		var basins := field.catchments(world)
		check(basins.size() == world.get_river_count(), "Every course has a local catchment")
		var area := 0.0
		for basin in basins:
			area += basin.x
		check(area > 0.0 and area <= float(world.get_size()) * world.get_size(), "A cell contributes at most once")
		var rises := PackedVector2Array()
		rises.resize(basins.size())
		rises.fill(Vector2(0.2, 0.2))
		check(water.set_river_levels(rises), "Valid course levels")
		var sample := field.sample_local(cell)
		check(sample.y >= base.y and sample.y <= base.y + 0.201, "Level stays within junction endpoints")
		rises[0] = Vector2(NAN, 0.1)
		check(not water.set_river_levels(rises) and field.sample_local(cell) == sample, "Invalid update leaves field intact")
		check(not water.set_river_levels(PackedVector2Array()), "Reject missing levels")
		var separate := LandformRiverStage.new()
		var meshes := separate.prepare(world, 1.25, true)
		check(not meshes.is_empty() and separate.sample_cell(cell, 0.5) == raised, "Same query with and without meshes")
		if not meshes.is_empty():
			var arrays := meshes[0].surface_get_arrays(0)
			var count: int = arrays[Mesh.ARRAY_VERTEX].size()
			check(count > 0 and arrays[Mesh.ARRAY_CUSTOM1].size() == 4 * count, "Four extra floats per vertex")
			check(arrays[Mesh.ARRAY_CUSTOM2].size() == 4 * count, "Per-vertex routing fields")
	water.clear()
	check(water.river_stage == null and water.piece_count() == 0 and water.set_river_rise(0.5) == 0.0, "Clear")
	water.free()
	print("River stage checks: %d passed, %d failed." % [passed, failed])
	quit(1 if failed else 0)


func _channel(world: LandformWorld, field: LandformRiverStage) -> Vector2i:
	for river in world.get_river_count():
		for point in world.get_river_points(river):
			var cell := Vector2i(Vector2(point.x, point.z).round()) + Vector2i.ONE * (world.get_size() >> 1)
			if field.course_at_cell(cell) >= 0 and field.sample_cell(cell, 0.0).y > 0.0:
				return cell
	return Vector2i.ZERO

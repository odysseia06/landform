extends SceneTree
## Pass the path of a land with at least one river and its water layer after --.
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
	if land == null or land.get_world().get_river_count() == 0:
		push_error("A land with rivers is required")
		quit(1)
		return
	var world := land.get_world()
	var graph := LandformWaterTransport.new()
	check(graph.reach_count() == 0 and graph.river_reach(0, Vector3.ZERO) == -1, "Unprepared graph")
	check(graph.prepare(world, 100.0), "Prepare a graph")
	var count := graph.reach_count()
	check(count >= world.get_river_count() + world.get_lake_count(), "Each river and lake has a reach")
	if count == 0:
		quit(1)
		return
	check(not graph.prepare(world, NAN) and graph.reach_count() == count, "Invalid preparation preserves the graph")
	check(graph.reach_owner(count) == Vector2i(-1, -1) and graph.receivers(-1).is_empty(), "Invalid reach")
	check(graph.river_reach(-1, Vector3.ZERO) == -1 and graph.lake_reach(-1) == -1, "Invalid water")
	check(graph.river_reach(0, Vector3.INF) == -1, "Invalid coordinates")
	var positions := true
	for i in world.get_river_count():
		var first := graph.river_reach(i, world.get_river_points(i)[0])
		positions = positions and graph.reach_owner(first) == Vector2i(i, -1)
		positions = positions and graph.reach_centre(first).is_finite() and graph.channel_size(first).is_finite()
	for i in world.get_lake_count():
		positions = positions and graph.reach_owner(graph.lake_reach(i)) == Vector2i(-1, i)
	check(positions, "River and lake indices")
	var mass := PackedFloat64Array()
	mass.resize(count)
	var mobile := mass.duplicate()
	mass[0] = 4.0
	check(graph.route(mass, mobile) == mass, "No flow")
	mobile[0] = 0.75
	var next := graph.route(mass, mobile)
	check(next.size() == count and next[0] == 1.0 and mass[0] == 4.0, "Inputs stay unchanged")
	var out := graph.receivers(0)
	if out.is_empty():
		check(graph.exports_at_edge(0), "Export at world edge")
	else:
		check(next[out[0]] == 3.0, "Downstream arrival")
	mobile[0] = -0.5
	check(graph.route(mass, mobile).is_empty(), "Invalid fractions")
	check(graph.route(mass, PackedFloat64Array()).is_empty(), "Mismatched lengths")
	var view := preload("res://addons/landform/water/landform_water.tscn").instantiate() as LandformWater
	var cloud := PackedFloat32Array()
	cloud.resize(world.get_river_count())
	cloud.fill(0.4)
	check(not view.set_river_cloudiness(cloud, Color.GRAY), "The material extension requires a stage")
	view.river_rise_limit_m = 1.0
	check(view.show_world(world).is_empty(), "Show a stage")
	check(view.set_river_cloudiness(cloud, Color.GRAY), "Apply a tint")
	cloud[0] = NAN
	check(not view.set_river_cloudiness(cloud, Color.GRAY), "Reject nonfinite input")
	cloud[0] = 1.01
	check(not view.set_river_cloudiness(cloud, Color.GRAY), "Reject out-of-range input")
	cloud.resize(0)
	check(not view.set_river_cloudiness(cloud, Color.GRAY), "Reject missing courses")
	var local := PackedFloat32Array()
	local.resize(count)
	local[0] = 1.0
	var layout := graph.river_layout(world)
	check(layout.size() == world.get_river_count() * 3, "Each river has its own range and receiver")
	var offset := 0
	var valid := true
	for i in world.get_river_count():
		var first := layout[3 * i]
		var length := layout[3 * i + 1]
		var receiver := layout[3 * i + 2]
		valid = valid and first == offset and length > 0
		for id in range(first, first + length):
			valid = valid and graph.reach_owner(id).x == i
		var outlets := graph.receivers(first + length - 1)
		var feeds_river := not outlets.is_empty() and graph.reach_owner(outlets[0]).x >= 0
		valid = valid and receiver == (outlets[0] if feeds_river else -1)
		offset += length
	check(valid and offset + world.get_lake_count() == count, "Layout matches every reach, river mouth and lake")
	check(view.set_reach_cloudiness(graph, local, Color.BROWN), "Apply one local pulse")
	check(not view.set_reach_cloudiness(null, local, Color.GRAY), "Require a graph")
	check(not view.set_reach_cloudiness(graph, PackedFloat32Array(), Color.GRAY), "Require one value per reach")
	check(not view.set_reach_cloudiness(graph, local, Color(INF, 0, 0)), "Reject an invalid tint")
	for invalid in [-0.1, 1.01, NAN, INF]:
		local[0] = invalid
		check(not view.set_reach_cloudiness(graph, local, Color.GRAY), "Reject invalid local opacity")
	local[0] = 0.0
	var another := LandformLand.load_file(args[0])
	check(graph.river_layout(another.get_world()).is_empty(), "Do not reuse a layout across generated worlds")
	check(graph.prepare(another.get_world(), 100.0) and not view.set_reach_cloudiness(graph, local, Color.GRAY), "Reject another world of the same size")
	check(graph.prepare(world, 10.0), "Prepare shorter reaches")
	local.resize(graph.reach_count())
	check(view.set_reach_cloudiness(graph, local, Color.GRAY), "Change resolution without rebuilding the water")
	cloud.resize(world.get_river_count())
	check(view.set_river_cloudiness(cloud, Color.GRAY), "Switch back to whole rivers")
	view.clear()
	check(not view.set_reach_cloudiness(graph, local, Color.GRAY), "Clear drops the layout")
	view.free()
	print("Water transport checks: %d passed, %d failed." % [passed, failed])
	quit(1 if failed else 0)

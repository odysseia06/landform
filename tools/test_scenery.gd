extends SceneTree
## Pass the path of a land with water after --. See docs/scenery.md.

const SCENE := preload("res://addons/landform/scenery/landform_scenery.tscn")
const VIEW := preload("res://addons/landform/land/landform_land_view.tscn")

var passed := 0
var failed := 0
var sections := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, label: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		push_error(label)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Supply a land file after --")
		quit(1)
		return
	_sun()
	await _clearings(LandformLand.load_file(args[0]).get_world())
	await _scenery(args[0])
	# A script error ends its section early and says nothing here otherwise.
	_check(sections == 3, "Every section ran to its end")
	print("Scenery checks: %d passed, %d failed." % [passed, failed])
	quit(1 if failed else 0)


func _sun() -> void:
	var noon := LandformSky.sun_direction(12.0, 0.0, 47.0)
	_check(is_equal_approx(rad_to_deg(asin(noon.y)), 43.0) and noon.z > 0.0 and is_zero_approx(noon.x), "Noon at the equinox stands in the south")
	_check(is_equal_approx(rad_to_deg(asin(LandformSky.sun_direction(12.0, 1.0, 47.0).y)), 43.0 + 23.44), "Midsummer noon is higher")
	_check(is_equal_approx(rad_to_deg(asin(LandformSky.sun_direction(12.0, 3.0, 47.0).y)), 43.0 - 23.44), "Midwinter noon is lower")
	var morning := LandformSky.sun_direction(6.0, 0.0, 47.0)
	_check(morning.x > 0.99 and is_zero_approx(morning.y), "The equinox sun rises due east at six")
	_check(LandformSky.sun_direction(18.0, 0.0, 47.0).x < -0.99, "It sets due west")
	_check(LandformSky.sun_direction(0.0, 1.0, 47.0).y < 0.0, "Midnight is dark")
	sections += 1


func _clearings(world: LandformWorld) -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var meadow := LandformMeadow.new()
	root.add_child(meadow)
	meadow.set_wetness(0.7)
	meadow.set_season(2.0)
	var spots := PackedVector3Array()
	for i in 40:
		spots.append(Vector3(i, 0.0, 0.5))
	meadow.set_clearings(spots)
	_check(meadow.sward_maps().is_empty(), "No maps before a world")
	meadow.show_world(world)
	_check(meadow._rings.size() == LandformMeadow.RINGS.size(), "Rings of grass without flowers when headless")
	var material := meadow._rings[0].material_override as ShaderMaterial
	_check(is_equal_approx(material.get_shader_parameter(&"wetness"), 0.7), "Values set before the world reach it")
	_check(is_equal_approx(material.get_shader_parameter(&"withered"), meadow.withered()) and meadow.withered() > 0.0, "Autumn withers the grass")
	_check(material.get_shader_parameter(&"clearing_count") == LandformMeadow.CLEARINGS, "No more clearings than there is room for")
	_check(_shown(material).has(0.0) and not _shown(material).has(39.0), "Nearest clearings at the start")
	camera.position = Vector3(39.0, 0.0, 0.0)
	await process_frame
	await process_frame
	_check(_shown(material).has(39.0) and not _shown(material).has(0.0), "Nearest clearings after a walk")
	_check(meadow._rings[0].global_position.distance_to(Vector3(39.0, 0.0, 0.0)) < 0.2, "The grass follows the camera")
	meadow.set_clearings(PackedVector3Array())
	_check(material.get_shader_parameter(&"clearing_count") == 0, "Clearings are taken back")
	_check(meadow.sward_maps().has(&"ground_map"), "Maps for the ground")
	meadow.show_world(null)
	_check(meadow._rings.is_empty() and meadow.sward_maps().is_empty(), "No world, no meadow")
	meadow.free()
	camera.free()
	sections += 1


func _shown(material: ShaderMaterial) -> Array:
	return Array(material.get_shader_parameter(&"clearings")).map(func(spot: Vector3) -> float: return spot.x)


func _scenery(land: String) -> void:
	var view := VIEW.instantiate() as LandformLandView
	view.look = _look()
	view.water_look = load("res://addons/landform/water/clear_water_look.tres")
	view.land_file = land
	var scenery := SCENE.instantiate() as LandformScenery
	scenery.view = view
	scenery.rain = 0.5
	scenery.wetness = 0.8
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	# The scenery is ready before the view, and dresses the land once the view shows it.
	root.add_child(scenery)
	root.add_child(view)
	await process_frame
	await process_frame
	_check(view.get_open_error().is_empty(), "The land opens")
	_check(scenery.ground_reason.is_empty(), "Terrain3D's shader takes the ground cover")
	var water := view.get_node(^"%Water") as LandformWater
	_check(water.look == view.water_look, "The view hands over its water look")
	_check(is_equal_approx(water.material.get_shader_parameter(&"rain"), 0.5), "Rain falls on the water")
	var terrain := (view.get_node(^"%Terrain3D") as Terrain3D).material
	_check(is_equal_approx(_painted(terrain, &"landform_wetness"), 0.8), "The ground is wet")
	var code := terrain.shader_override.code
	scenery.refresh()
	_check(terrain.shader_override.code == code, "Dressing again adds nothing twice")
	_check(scenery.get_node(^"%Mist").get_child_count() >= water.piece_count() * LandformWaterMist.SHEETS.size() and water.piece_count() > 0, "Mist over each piece of water")
	scenery.hour = 0.0
	scenery.wind_speed = 12.0
	await process_frame
	await process_frame
	_check(scenery.sky().to_sun.y < 0.0 and not (scenery.sky().get_node(^"%Sun") as Light3D).visible, "Night has no sun")
	_check(is_equal_approx(water.material.get_shader_parameter(&"ripple_strength"), LandformScenery.RIPPLES.y), "Wind raises the ripples")
	view.water_look = null
	_check(water.look.resource_path.ends_with("/water_look.tres"), "An emptied look gives back the water's own")
	var crowns := Image.create_empty(8, 8, false, Image.FORMAT_R8)
	crowns.fill(Color.WHITE)
	scenery.set_canopy(ImageTexture.create_from_image(crowns))
	await process_frame
	_check(is_equal_approx(scenery.sky().shade, 1.0), "The eyes open under trees")
	scenery.set_canopy(null)
	await process_frame
	_check(is_zero_approx(scenery.sky().shade), "And close without them")
	scenery.free()
	view.free()

	var bare := SCENE.instantiate() as LandformScenery
	bare.view = VIEW.instantiate() as LandformLandView
	bare.lights_sky = false
	root.add_child(bare.view)
	root.add_child(bare)
	await process_frame
	await process_frame
	_check(bare.sky() == null, "A project keeps its own sky")
	bare.view.free()
	bare.free()
	camera.free()
	sections += 1


# Terrain3D asks the renderer for a value, and a headless one keeps none: this is what the material was given.
func _painted(material: Terrain3DMaterial, value: StringName) -> float:
	var given: Dictionary = material.get(&"_shader_parameters")
	return given.get(value, NAN)


func _look() -> LandformTerrainLook:
	var example := (load("res://addons/landform/examples/living_valley.tscn") as PackedScene).instantiate()
	var look := (example.get_node(^"LandView") as LandformLandView).look
	example.free()
	return look

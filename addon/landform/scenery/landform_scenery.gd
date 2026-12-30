class_name LandformScenery
extends Node3D
## The open country around a LandformLandView in a running scene, looking like a real valley: a meadow with flowers, the
## ground under it, the sky and its light, mist and rain on the water, all following the hour, the season and the weather
## set here. Place landform_scenery.tscn in the scene, point `view` at the land's view, and set the values below from the
## game's own clock and weather as they change.
##
## It is for the eye only and changes nothing of the land. It needs no project settings. A project with a sky of its own
## turns `lights_sky` off; the other parts are told of the hour and the weather all the same.

## Rain and wind as strong as the looks count them, m/s, and how steep the water's ripples stand in still air and in that
## wind.
const STRONG_WIND := 12.0
const RIPPLES := Vector2(0.16, 0.62)
## How far around the camera the shade of trees is judged, m.
const SHADE_AROUND := 9.0

## The land to dress. It may be shown, changed or regrown at any time.
@export var view: LandformLandView
## What grows where; empty, the values LandformMeadowLook starts with.
@export var meadow_look: LandformMeadowLook
@export_group("Parts")
## Read when the scene starts.
@export var grows_meadow := true
@export var paints_ground := true
@export var lights_sky := true
@export_group("Time")
## The hour of the day; the sun is highest at 12.
@export_range(0.0, 24.0, 0.01) var hour := 10.0:
	set(value):
		hour = value
		_changed = true
## The time of year: 0 the spring equinox, 1 midsummer, 2 the autumn equinox, 3 midwinter.
@export_range(0.0, 4.0, 0.01) var season := 1.3:
	set(value):
		season = value
		_changed = true
@export_range(-66.0, 66.0, 0.1, "suffix:°") var latitude := 47.0:
	set(value):
		latitude = value
		_changed = true
@export_group("Weather")
## The share of the sky under cloud.
@export_range(0.0, 1.0, 0.01) var cloud_cover := 0.3:
	set(value):
		cloud_cover = value
		_changed = true
## How hard it rains, up to a downpour.
@export_range(0.0, 1.0, 0.01) var rain := 0.0:
	set(value):
		rain = value
		_changed = true
## How wet the land is, dry to soaked: it lags the rain, so the game keeps it.
@export_range(0.0, 1.0, 0.01) var wetness := 0.0:
	set(value):
		wetness = value
		_changed = true
## How damp the air is, which pales the distance.
@export_range(0.0, 1.0, 0.01) var haze := 0.4:
	set(value):
		haze = value
		_changed = true
## How much mist lies on the water.
@export_range(0.0, 1.0, 0.01) var mist := 0.0:
	set(value):
		mist = value
		_changed = true
## The wind's speed, and the way it blows: 0 towards +x, 90 towards +z.
@export_range(0.0, 25.0, 0.1, "suffix:m/s") var wind_speed := 2.5:
	set(value):
		wind_speed = value
		_changed = true
@export_range(0.0, 360.0, 0.1, "suffix:°") var wind_direction := 35.0:
	set(value):
		wind_direction = value
		_changed = true
## Whether a roof keeps the rain off the camera.
var sheltered := false:
	set(value):
		sheltered = value
		_changed = true

## Why the ground is not painted (LandformGroundCover.paint), empty when it is.
var ground_reason := ""

var _changed := true
var _ground := LandformGroundCover.new()
var _canopy: Image


func _ready() -> void:
	if not grows_meadow:
		meadow().hide()
	if not lights_sky:
		sky().queue_free()
	if view == null:
		push_error("The scenery has no land to dress: set its view to a LandformLandView.")
		return
	view.shown.connect(func(_import_ms: float, _water_ms: float) -> void: refresh())
	if view.get_land():
		refresh()


## The meadow, for what it alone is told: clearings, cleared ground and its look.
func meadow() -> LandformMeadow:
	return %Meadow as LandformMeadow


## The sky with its lights and environment; null when lights_sky was off at the start.
func sky() -> LandformSky:
	return get_node_or_null(^"%Sky") as LandformSky


## Dress the land the view shows now. Called by itself whenever the view shows another; call it after giving the view
## another terrain material.
func refresh() -> void:
	var land := view.get_land()
	if land == null:
		return
	if meadow_look:
		meadow().look = meadow_look
	meadow().show_world(land.get_world())
	if paints_ground:
		ground_reason = _ground.paint((view.get_node(^"%Terrain3D") as Terrain3D).material, meadow())
		if not ground_reason.is_empty():
			push_warning(ground_reason)
	(%Mist as LandformWaterMist).show_water(_water())
	_apply()


## Where trees stand: a map over the same square as the land, 0 open sky to 1 under a crown; none for no trees. Grass is
## thin there, ferns grow, old leaves cover the ground, and the eyes open to the shade.
func set_canopy(canopy: Texture2D) -> void:
	meadow().set_canopy(canopy)
	_canopy = canopy.get_image() if canopy else null
	if _canopy and _canopy.is_compressed():
		_canopy.decompress()
	if view and view.get_land():
		if paints_ground:
			_ground.paint((view.get_node(^"%Terrain3D") as Terrain3D).material, meadow())
		_changed = true


func _process(_delta: float) -> void:
	if _changed:
		_apply()
	var above := sky()
	if above:
		above.shade = _shade()


# Tell every part of the hour and the weather.
func _apply() -> void:
	_changed = false
	var to_sun := LandformSky.sun_direction(hour, season, latitude)
	var angle := deg_to_rad(wind_direction)
	var wind := Vector2.from_angle(angle) * wind_speed
	var strength := wind_speed / STRONG_WIND
	var plants := meadow()
	plants.set_season(season)
	plants.set_wind(angle, clampf(strength, 0.0, 1.5))
	plants.set_wetness(wetness)
	_ground.set_state(plants.withered(), wetness)
	var above := sky()
	if above:
		above.to_sun = to_sun
		above.cloud_cover = cloud_cover
		above.rain = rain
		above.haze = haze
		above.wind = wind
	var over_water := %Mist as LandformWaterMist
	over_water.amount = mist
	over_water.wind = wind
	var falling := %Rain as LandformRain
	falling.rain = rain
	falling.wind = wind
	falling.daylight = smoothstep(-0.12, 0.1, to_sun.y)
	falling.sheltered = sheltered
	if view and view.is_node_ready():
		_water().set_rain(rain)
		_water().set_ripple_strength(lerpf(RIPPLES.x, RIPPLES.y, clampf(strength, 0.0, 1.0)))


func _water() -> LandformWater:
	return view.get_node(^"%Water") as LandformWater


# How much of the sky around the camera crowns hide.
func _shade() -> float:
	var camera := get_viewport().get_camera_3d()
	if _canopy == null or camera == null or view == null or view.get_land() == null:
		return 0.0
	var size := float(view.get_land().get_size())
	var shaded := 0.0
	for spot: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		var at := Vector2(camera.global_position.x, camera.global_position.z) + spot * SHADE_AROUND
		var texel := Vector2i((at / size + Vector2.ONE * 0.5) * Vector2(_canopy.get_size()))
		if Rect2i(Vector2i.ZERO, _canopy.get_size()).has_point(texel):
			shaded += _canopy.get_pixelv(texel).r / 5.0
	return shaded

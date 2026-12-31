class_name LandformSky
extends Node3D
## How the hour and the weather look over a land: turns the sun and the moon and colours their light, gives the sky
## (sky.gdshader) its sun, moon and cloud, thickens the air with damp and rain, and opens the eyes in the dark. The scene
## landform_sky.tscn holds the lights and the environment, which a project may change there or in its own copy.
## LandformScenery sets the values below; a scene without it may set them itself.

## Light of the sun high in a clear sky and of the moon.
const SUN_ENERGY := 1.5
const MOON_ENERGY := 0.42
const LOW_SUN := Color(1.0, 0.6, 0.36)
const HIGH_SUN := Color(1.0, 0.96, 0.9)
## How much of its light the sun keeps under a full cover of cloud.
const SUN_THROUGH_CLOUD := 0.1
## Fog density in dry air, in air heavy with damp, and what a downpour adds.
const DRY_AIR := 0.00032
const DAMP_AIR := 0.0009
const RAIN_AIR := 0.0035
## How bright the picture is made by day and by night, when the eyes open to the dark, and how much colour they still
## see by moonlight.
const DAY_EXPOSURE := 1.06
const NIGHT_EXPOSURE := 1.75
const NIGHT_COLOUR := 0.62
## How much wider the eyes open under a closed cover of cloud and under the crowns of a wood by day, and how long they
## take, s.
const GREY_EXPOSURE := 1.22
const SHADE_EXPOSURE := 1.32
const EYES_TAKE := 1.6
## Light thrown about under the sky by the land, by day and by night, and the share the sky itself gives.
const DAY_BOUNCE := Color(0.54, 0.55, 0.44)
const NIGHT_BOUNCE := Color(0.35, 0.45, 0.7)
const DAY_SKY := 0.72
const NIGHT_SKY := 0.85
## Turns of the cloud pattern the cloud is carried in a second for each m/s of wind.
const CLOUD_DRIFT := 0.0003
## The tilt of the earth's axis, degrees.
const AXIS_TILT := 23.44

## The way to the sun, a unit vector.
var to_sun := Vector3(0.3, 0.8, 0.5).normalized()
## Share of the sky under cloud, how hard it rains and how damp the air is, each 0 to 1.
var cloud_cover := 0.3
var rain := 0.0
var haze := 0.4
## The wind along x and z, m/s.
var wind := Vector2.ZERO
## How much of the sky around the eye crowns hide, 0 to 1.
var shade := 0.0

var _drift := Vector2.ZERO
var _shaded := 0.0


## The way to the sun at an hour of the day (0 to 24, noon at 12), a season (0 the spring equinox, 1 midsummer) and a
## latitude in degrees, for a land with north along -z.
static func sun_direction(hour: float, season: float, latitude: float) -> Vector3:
	var tilt := deg_to_rad(AXIS_TILT) * sin(TAU * season / 4.0)
	var turn := TAU * (hour - 12.0) / 24.0
	var north := deg_to_rad(latitude)
	var up := sin(north) * sin(tilt) + cos(north) * cos(tilt) * cos(turn)
	var northward := cos(north) * sin(tilt) - sin(north) * cos(tilt) * cos(turn)
	return Vector3(-cos(tilt) * sin(turn), up, -northward).normalized()


func _process(delta: float) -> void:
	var sun := %Sun as DirectionalLight3D
	var moon := %Moon as DirectionalLight3D
	var environment := (%Air as WorldEnvironment).environment
	var height := to_sun.y
	var through_cloud := lerpf(1.0, SUN_THROUGH_CLOUD, smoothstep(0.3, 1.0, cloud_cover))
	# The moon stands across the sky from the sun, and never sets while the sun is down.
	var to_moon := Vector3(-to_sun.x, absf(to_sun.y) + 0.4, -to_sun.z).normalized()

	sun.global_basis = _shining(-to_sun)
	sun.light_color = LOW_SUN.lerp(HIGH_SUN, smoothstep(0.0, 0.32, height))
	sun.light_energy = SUN_ENERGY * smoothstep(-0.03, 0.14, height) * through_cloud
	sun.visible = sun.light_energy > 0.001
	sun.shadow_enabled = height > 0.0
	moon.global_basis = _shining(-to_moon)
	moon.light_energy = MOON_ENERGY * (1.0 - smoothstep(0.0, 0.3, height)) * through_cloud
	moon.visible = moon.light_energy > 0.001

	_drift += wind * CLOUD_DRIFT * delta
	_drift = Vector2(fposmod(_drift.x, 1.0), fposmod(_drift.y, 1.0))
	var sky := environment.sky.sky_material as ShaderMaterial
	sky.set_shader_parameter(&"sun_direction", to_sun)
	sky.set_shader_parameter(&"moon_direction", to_moon)
	sky.set_shader_parameter(&"cloud_cover", cloud_cover)
	sky.set_shader_parameter(&"rain_weight", rain)
	sky.set_shader_parameter(&"cloud_drift", _drift)

	var night := 1.0 - smoothstep(-0.16, 0.06, height)
	_shaded += (shade - _shaded) * (1.0 - exp(-delta / EYES_TAKE))
	var day_exposure := DAY_EXPOSURE * lerpf(1.0, SHADE_EXPOSURE, _shaded) * lerpf(1.0, GREY_EXPOSURE, smoothstep(0.6, 1.0, cloud_cover))
	environment.tonemap_exposure = lerpf(day_exposure, NIGHT_EXPOSURE, night)
	environment.ambient_light_color = DAY_BOUNCE.lerp(NIGHT_BOUNCE, night)
	environment.ambient_light_sky_contribution = lerpf(DAY_SKY, NIGHT_SKY, night)
	environment.adjustment_saturation = lerpf(1.0, NIGHT_COLOUR, night)
	environment.fog_density = lerpf(DRY_AIR, DAMP_AIR, haze) + RAIN_AIR * rain


# A basis whose -Z, the way a light shines, points along `direction`.
func _shining(direction: Vector3) -> Basis:
	var up := Vector3.UP if absf(direction.y) < 0.99 else Vector3.FORWARD
	return Basis.looking_at(direction, up)

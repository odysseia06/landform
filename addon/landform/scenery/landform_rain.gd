class_name LandformRain
extends GPUParticles3D
## Rain falling around the camera, as fine streaks that lean with the wind. For the eye only: LandformWater.set_rain
## draws its rings on the water. LandformScenery sets the values below; a scene without it may set them itself.

const SHADER := preload("res://addons/landform/scenery/rain_streak.gdshader")
const STREAKS := 9000
## How far above the eye the drops begin, m, and how long a streak is.
const ABOVE := 6.0
const STREAK := 0.3
## Drops nearer than this are not drawn in the open and under a roof, m.
const CLEAR_TO := 0.7
const ROOF_CLEAR_TO := 2.5

## How hard it rains, 0 none to 1 a downpour, and how light the day is, 0 night to 1.
var rain := 0.0
var daylight := 1.0
## The wind along x and z, m/s.
var wind := Vector2.ZERO
## Whether a roof keeps the rain off the camera.
var sheltered := false

var _fall := ParticleProcessMaterial.new()
var _look := ShaderMaterial.new()


func _init() -> void:
	emitting = false
	amount = STREAKS
	lifetime = 1.35
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-19, -14, -19), Vector3(38, 19, 38))
	_fall.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_fall.emission_box_extents = Vector3(11, 0.5, 11)
	_fall.particle_flag_align_y = true
	_fall.spread = 1.0
	_fall.initial_velocity_min = 7.5
	_fall.initial_velocity_max = 9.0
	_fall.scale_min = 0.65
	_fall.scale_max = 1.35
	_fall.gravity = Vector3.DOWN
	process_material = _fall
	_look.shader = SHADER
	var streak := QuadMesh.new()
	# The shader gives a streak its width; this is its length.
	streak.size = Vector2(1.0, STREAK)
	streak.material = _look
	draw_pass_1 = streak


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	emitting = rain > 0.0 and camera != null
	if not emitting:
		return
	amount_ratio = clampf(rain, 0.05, 1.0)
	_fall.direction = (Vector3.DOWN * 8.0 + Vector3(wind.x, 0.0, wind.y) * 0.45).normalized()
	_look.set_shader_parameter(&"clear_to", ROOF_CLEAR_TO if sheltered else CLEAR_TO)
	_look.set_shader_parameter(&"strength", lerpf(0.45, 1.0, rain) * lerpf(0.14, 0.42, daylight))
	global_position = camera.global_position - _fall.direction * ABOVE

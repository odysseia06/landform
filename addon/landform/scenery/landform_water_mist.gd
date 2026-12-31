class_name LandformWaterMist
extends Node3D
## Mist over a land's lakes and rivers, as at dawn after a clear night. For the eye only: a game says how much there is.
## Its parent calls show_water() after the water shows a world; LandformScenery does it for a LandformLandView.

const SHADER := preload("res://addons/landform/scenery/water_mist.gdshader")
## How far above the water each sheet stands, m, and its share of the mist.
const SHEETS: Array[Vector2] = [Vector2(0.25, 1.0), Vector2(0.65, 0.8), Vector2(1.15, 0.55), Vector2(1.8, 0.3)]
const SHOWN_TO := 700.0
## Most of the mist is gone or come in this long, s.
const SETTLES_IN := 4.0

## How thick the mist is to be, 0 none to 1, and the wind that carries it along x and z, m/s.
var amount := 0.0
var wind := Vector2.ZERO

var _look: ShaderMaterial
var _strength := 0.0
var _drift := Vector2.ZERO


func _init() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 4
	var pattern := NoiseTexture2D.new()
	pattern.noise = noise
	pattern.seamless = true
	pattern.generate_mipmaps = true
	_look = ShaderMaterial.new()
	_look.shader = SHADER
	_look.set_shader_parameter(&"pattern", pattern)
	visible = false


## Lay the mist over the water this node shows now, in place of any other.
func show_water(water: LandformWater) -> void:
	for sheet in get_children():
		sheet.queue_free()
	for piece in water.pieces():
		for index in SHEETS.size():
			var sheet := MeshInstance3D.new()
			sheet.mesh = piece.mesh
			sheet.material_override = _look
			sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sheet.visibility_range_end = SHOWN_TO
			sheet.sorting_offset = float(index)
			sheet.set_instance_shader_parameter(&"lift", SHEETS[index].x)
			sheet.set_instance_shader_parameter(&"share", SHEETS[index].y)
			add_child(sheet)
			sheet.global_transform = piece.global_transform


func _process(delta: float) -> void:
	_strength = lerpf(_strength, clampf(amount, 0.0, 1.0), 1.0 - exp(-delta / SETTLES_IN))
	visible = _strength > 0.01
	if visible:
		_drift -= (wind.normalized() * 0.15 + wind * 0.35) * delta
		_look.set_shader_parameter(&"strength", _strength)
		_look.set_shader_parameter(&"drift", _drift)

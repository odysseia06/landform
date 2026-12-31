extends Node3D
## A land to walk about in, with its hour, season and weather on sliders. Give the LandView node a land file, or set this
## scene as `landform/walk_preview_scene` and use Walk from here in the editor, which passes `--land=` and `--at=`.
##
## W, A, S and D walk, Shift runs, the right mouse button held turns the head, the wheel raises and lowers the eye, and H
## hides the sliders.

const WALK := 3.0
const RUN := 14.0
const EYE := Vector2(0.4, 60.0)
const TURN := 0.003
const HELP := "WASD walk, Shift run, right mouse look, wheel height, H hide"
const NO_LAND := "There is no land to show: give the LandView node a land file."
## The values of the scenery on sliders, with the most each goes to.
const SLIDERS := {
	&"hour": 24.0, &"season": 4.0, &"cloud_cover": 1.0, &"rain": 1.0, &"wetness": 1.0, &"haze": 1.0, &"mist": 1.0, &"wind_speed": 20.0,
}

@onready var view: LandformLandView = $LandView
@onready var scenery: LandformScenery = $Scenery
@onready var camera: Camera3D = $Camera3D

var _eye := 1.7


func _enter_tree() -> void:
	# Before the view is ready, so that it reads the land asked for and no other.
	var land := _argument("land")
	if not land.is_empty():
		($LandView as LandformLandView).land_file = land


func _ready() -> void:
	var shown := view.get_land() != null
	var help := Label.new()
	help.text = HELP if shown else NO_LAND
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	$Panel/Rows.add_child(help)
	set_process(shown)
	if not shown:
		return
	(view.get_node(^"%Terrain3D") as Terrain3D).set_camera(camera)
	var at := _argument("at").split_floats(",")
	if at.size() == 2:
		camera.position = Vector3(at[0], 0.0, at[1])
	for value: StringName in SLIDERS:
		_add_slider(value, SLIDERS[value])


func _add_slider(value: StringName, most: float) -> void:
	var row := HBoxContainer.new()
	var title := Label.new()
	title.text = String(value).capitalize()
	title.custom_minimum_size.x = 100.0
	var slider := HSlider.new()
	slider.max_value = most
	slider.step = 0.01
	slider.value = scenery.get(value)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(func(to: float) -> void: scenery.set(value, to))
	row.add_child(title)
	row.add_child(slider)
	$Panel/Rows.add_child(row)


func _process(delta: float) -> void:
	var way := Vector3.ZERO
	# By place on the keyboard, so that every layout walks with the same fingers.
	way.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	way.z = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	var speed := RUN if Input.is_physical_key_pressed(KEY_SHIFT) else WALK
	camera.position += way.normalized().rotated(Vector3.UP, camera.rotation.y) * speed * delta
	var half := 0.5 * view.get_land().get_size() - 2.0
	camera.position.x = clampf(camera.position.x, -half, half)
	camera.position.z = clampf(camera.position.z, -half, half)
	var ground: float = (view.get_node(^"%Terrain3D") as Terrain3D).data.get_height(camera.position)
	if is_finite(ground):
		camera.position.y = ground + _eye


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		camera.rotation.y -= event.relative.x * TURN
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * TURN, -1.5, 1.5)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_eye = minf(_eye * 1.15, EYE.y)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_eye = maxf(_eye / 1.15, EYE.x)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_H:
		$Panel.visible = not $Panel.visible


func _argument(title: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--%s=" % title):
			return argument.trim_prefix("--%s=" % title)
	return ""

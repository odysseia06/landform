class_name LandformSurfaceMarks
extends Node3D
## A runtime layer of world-space stamps on a LandformLandView's terrain.
## The caller owns the clock, the camera and the textures. Only nearby marks
## use Decals. The others can outlive the scene through save_state().
## This node does not change the land file, the terrain data or the editor overlay.

const CELL_M := 8.0
const VERSION := 1

## The oldest surviving mark makes room for the next one at this limit.
@export_range(1, 65536) var capacity := 8192:
	set(value):
		capacity = clampi(value, 1, 65536)
		while count() > capacity:
			_erase(_first)
## The pool grows on demand, up to this number of simultaneous projections.
@export_range(1, 1024) var projection_limit := 128:
	set(value):
		projection_limit = clampi(value, 1, 1024)
		while _pool.size() > projection_limit:
			var excess: Decal = _pool.pop_back()
			excess.hide()
			excess.queue_free()

class Mark:
	var style: StringName
	var point: Vector3
	var size: Vector3
	var yaw: float
	var tint: Color
	var lifetime: float
	var age: float
	var distance_squared: float


var _styles := {}
var _marks := {}
var _cells := {}
var _next := 0
var _first := 0
var _pool: Array[Decal] = []


## Register each style before stamping or loading. In a headless simulation
## the albedo can be null. Keep the same names when changing the artwork.
func register_style(style: StringName, albedo: Texture2D, normal: Texture2D = null) -> void:
	_styles[style] = [albedo, normal]


## World metres, with size.y the projection depth. A lifetime of zero
## lasts until clear() or eviction. Time units are the caller's.
func stamp(style: StringName, point: Vector3, size: Vector3, yaw := 0.0, tint := Color.WHITE, lifetime := 0.0) -> bool:
	if not _valid(style, point, size, yaw, tint, lifetime, 0.0):
		return false
	_insert(style, point, size, yaw, tint, lifetime, 0.0)
	return true


func count() -> int:
	return _marks.size()


func clear() -> void:
	_cells.clear()
	_marks.clear()
	_first = 0
	_next = 0
	for decal in _pool:
		decal.hide()


## Rate, when supplied, takes (style, world_point) and returns a nonnegative
## multiplier. Use it to age exposed surfaces faster than sheltered ones.
func advance(elapsed: float, rate := Callable()) -> void:
	if elapsed <= 0.0 or not is_finite(elapsed):
		return
	var expired: Array[int] = []
	for id in _marks:
		var mark: Mark = _marks[id]
		if mark.lifetime == 0.0:
			continue
		var step: float = elapsed * float(rate.call(mark.style, mark.point)) if rate.is_valid() else elapsed
		if step > 0.0:
			mark.age += step
			if mark.age >= mark.lifetime:
				expired.append(id)
	for id in expired:
		_erase(id)


## Refresh the pool after changing marks, the clock or the viewpoint.
## Only the closest marks in range are projected, on render layer 20.
func show_near(eye: Vector3, radius: float) -> int:
	var nearby: Array[Mark] = []
	if radius > 0.0 and is_finite(radius) and eye.is_finite():
		var low := _cell(eye - Vector3.ONE * radius)
		var high := _cell(eye + Vector3.ONE * radius)
		# For broad views visit occupied buckets instead of walking empty kilometres.
		if (high.x - low.x + 1) * (high.y - low.y + 1) > _cells.size():
			for key: Vector2i in _cells:
				if key.x >= low.x and key.x <= high.x and key.y >= low.y and key.y <= high.y:
					_collect(_cells[key], eye, radius * radius, nearby)
		else:
			for x in range(low.x, high.x + 1):
				for z in range(low.y, high.y + 1):
					var key := Vector2i(x, z)
					if _cells.has(key):
						_collect(_cells[key], eye, radius * radius, nearby)
	var used := mini(nearby.size(), projection_limit)
	if nearby.size() > used:
		nearby.sort_custom(func(a: Mark, b: Mark) -> bool: return a.distance_squared < b.distance_squared)
	for i in used:
		_project(i, nearby[i])
	for i in range(used, _pool.size()):
		_pool[i].hide()
	return used


## Value data in insertion order. No textures, nodes or external paths.
func save_state() -> Dictionary:
	var rows := []
	for mark: Mark in _marks.values():
		rows.append([mark.style, mark.point, mark.size, mark.yaw, mark.tint, mark.lifetime, mark.age])
	return {"version": VERSION, "marks": rows}


func accepts_state(data: Variant) -> bool:
	if not data is Dictionary or data.get("version") != VERSION or not data.get("marks") is Array:
		return false
	if data.marks.size() > capacity:
		return false
	for row in data.marks:
		if not row is Array or row.size() != 7:
			return false
		if not row[0] is StringName or not row[1] is Vector3 or not row[2] is Vector3 or not row[3] is float:
			return false
		if not row[4] is Color or not row[5] is float or not row[6] is float:
			return false
		if not _valid(row[0], row[1], row[2], row[3], row[4], row[5], row[6]):
			return false
	return true


## Invalid or unregistered entries leave the current layer intact.
func load_state(data: Variant) -> bool:
	if not accepts_state(data):
		return false
	clear()
	for row: Array in data.marks:
		_insert(row[0], row[1], row[2], row[3], row[4], row[5], row[6])
	return true


func _valid(style: StringName, point: Vector3, size: Vector3, yaw: float, tint: Color, life: float, age: float) -> bool:
	return capacity > 0 and _styles.has(style) and point.is_finite() and size.is_finite() \
			and size.x > 0.0 and size.y > 0.0 and size.z > 0.0 and is_finite(yaw) \
			and is_finite(tint.r) and is_finite(tint.g) and is_finite(tint.b) and is_finite(tint.a) \
			and is_finite(life) and is_finite(age) and age >= 0.0 and (life > age or (life == 0.0 and age == 0.0))


func _cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CELL_M), floori(point.z / CELL_M))


func _insert(style: StringName, point: Vector3, size: Vector3, yaw: float, tint: Color, life: float, age: float) -> void:
	while count() >= capacity:
		_erase(_first)
	var mark := Mark.new()
	mark.style = style
	mark.point = point
	mark.size = size
	mark.yaw = yaw
	mark.tint = tint
	mark.lifetime = life
	mark.age = age
	_marks[_next] = mark
	var key := _cell(point)
	if not _cells.has(key):
		_cells[key] = {}
	_cells[key][_next] = true
	_next += 1


func _erase(id: int) -> void:
	var mark: Mark = _marks[id]
	var key := _cell(mark.point)
	_cells[key].erase(id)
	if _cells[key].is_empty():
		_cells.erase(key)
	_marks.erase(id)
	while _first < _next and not _marks.has(_first):
		_first += 1


func _collect(cell: Dictionary, eye: Vector3, radius_squared: float, nearby: Array[Mark]) -> void:
	for id in cell:
		var mark: Mark = _marks[id]
		mark.distance_squared = eye.distance_squared_to(mark.point)
		if mark.distance_squared <= radius_squared:
			nearby.append(mark)


func _project(index: int, mark: Mark) -> void:
	if index == _pool.size():
		var node := Decal.new()
		node.cull_mask = LandformLandView.OVERLAY_LAYER_MASK
		node.top_level = true
		node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(node)
		_pool.append(node)
	var decal := _pool[index]
	var style: Array = _styles[mark.style]
	decal.texture_albedo = style[0]
	decal.texture_normal = style[1]
	decal.size = mark.size
	decal.global_transform = Transform3D(Basis(Vector3.UP, mark.yaw), mark.point)
	var color := mark.tint
	if mark.lifetime > 0.0:
		color.a *= smoothstep(0.0, 0.35, 1.0 - mark.age / mark.lifetime)
	decal.modulate = color
	decal.show()

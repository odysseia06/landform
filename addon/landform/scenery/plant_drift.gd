extends MultiMeshInstance3D
## One kind of flower or fern (meadow_plants.gd) around the camera. The land is split into fixed squares; as one comes
## within reach a worker thread picks the spots in it where the kind grows, and only those are drawn. The node itself
## draws nothing: it carries the look and holds the squares.

## Squares asked of the worker threads at a time.
const AT_ONCE := 6

var _kind: Dictionary
var _number := 0
var _mesh: Mesh
var _soils: PackedFloat32Array
var _ground: Image
var _heights: Image
var _canopy: Image
var _half := 0.0
var _across := 0.0
## The squares that are filled, by their place; an empty one is null.
var _squares: Dictionary[Vector2i, MultiMeshInstance3D] = {}
var _wanted: Array[Vector2i] = []
var _tasks: Dictionary[Vector2i, int] = {}
var _found: Dictionary[Vector2i, Array] = {}


## `number` tells this kind's drifts and spots from the others'.
func configure(kind: Dictionary, number: int, mesh: Mesh, soils: PackedFloat32Array, maps: Dictionary) -> void:
	_kind = kind
	_number = number
	_mesh = mesh
	_soils = soils
	_ground = maps["ground"]
	_heights = maps["heights"]
	_half = 0.5 * _ground.get_width()
	_across = kind["spacing"] * kind["tile"]
	set_process(false)


func _exit_tree() -> void:
	_wait()


func _wait() -> void:
	for square in _tasks:
		WorkerThreadPool.wait_for_task_completion(_tasks[square])
	_tasks.clear()


## Tell shade from open ground by this map from now on, 0 open sky to 1 under a crown; none is open sky everywhere. The
## squares are filled again at the next follow().
func show_canopy(canopy: Image) -> void:
	_canopy = canopy
	_wait()
	_found.clear()
	for square in _squares:
		if _squares[square]:
			_squares[square].queue_free()
	_squares.clear()


## Fill the squares around this place, nearest first, and drop those out of reach.
func follow(eye: Vector2) -> void:
	var reach: float = _kind["outer"]
	for square: Vector2i in _squares.keys():
		if _distance(square, eye) > reach + 0.5 * _across:
			if _squares[square]:
				_squares[square].queue_free()
			_squares.erase(square)
	_wanted.clear()
	var low := Vector2i(((eye - Vector2.ONE * reach) / _across).floor())
	var high := Vector2i(((eye + Vector2.ONE * reach) / _across).floor())
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var square := Vector2i(x, z)
			if not _squares.has(square) and not _tasks.has(square) and _distance(square, eye) <= reach:
				_wanted.append(square)
	_wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _distance(a, eye) > _distance(b, eye))
	set_process(not _wanted.is_empty() or not _tasks.is_empty())


func _process(_delta: float) -> void:
	for square: Vector2i in _tasks.keys():
		if WorkerThreadPool.is_task_completed(_tasks[square]):
			WorkerThreadPool.wait_for_task_completion(_tasks[square])
			_tasks.erase(square)
			_stand(square, _found[square])
			_found.erase(square)
	while _tasks.size() < AT_ONCE and not _wanted.is_empty():
		var square: Vector2i = _wanted.pop_back()
		var found := []
		_found[square] = found
		_tasks[square] = WorkerThreadPool.add_task(_look_over.bind(square, found, _canopy))
	if _tasks.is_empty():
		set_process(false)


func _distance(square: Vector2i, eye: Vector2) -> float:
	var low := Vector2(square) * _across
	return eye.distance_to(eye.clamp(low, low + Vector2.ONE * _across))


# On a worker thread: the places in this square where the kind grows, and its lowest and highest
# ground.
func _look_over(square: Vector2i, found: Array, canopy: Image) -> void:
	var side: int = _kind["tile"]
	var spacing: float = _kind["spacing"]
	var drift: float = _kind["drift"]
	var edge: float = 1.0 - _kind["covers"]
	var shade: Vector2 = _kind["shade"]
	var cells := _ground.get_width()
	var crowns := canopy.get_width() if canopy else 0
	var spots := PackedVector2Array()
	var low := INF
	var high := -INF
	for z in side:
		for x in side:
			var cell := square * side + Vector2i(x, z)
			var chance := _chance(cell, 0)
			var at := (Vector2(cell) + (Vector2(_chance(cell, 1), _chance(cell, 2)) - Vector2.ONE * 0.5) * 1.5) * spacing
			var spot := Vector2i((at + Vector2.ONE * (_half + 0.5)).floor())
			if spot.x < 0 or spot.y < 0 or spot.x >= cells or spot.y >= cells:
				continue
			var ground := _ground.get_pixelv(spot)
			var share := lerpf(_soils[ground.r8], _soils[ground.g8], ground.b)
			if chance >= share:
				continue
			var under := 0.0
			if canopy:
				under = canopy.get_pixelv(Vector2i((at + Vector2.ONE * _half) / (2.0 * _half) * crowns).clamp(Vector2i.ZERO, Vector2i.ONE * (crowns - 1))).r
			if under < shade.x or under > shade.y:
				continue
			# Thick in the middle of a drift, scattered at its edge.
			var thick := 0.7 * _patches(at / drift, 3) + 0.3 * _patches(at / drift * 3.3, 4)
			if chance >= share * smoothstep(edge - 0.12, edge + 0.22, thick * 0.9 + 0.12):
				continue
			spots.append(at)
			var height := _heights.get_pixelv(spot).r
			low = minf(low, height)
			high = maxf(high, height)
	if spots.is_empty():
		return
	var corner := Vector2(square) * _across
	var buffer := PackedFloat32Array()
	buffer.resize(spots.size() * 12)
	for index in spots.size():
		buffer[index * 12] = 1.0
		buffer[index * 12 + 3] = spots[index].x - corner.x
		buffer[index * 12 + 5] = 1.0
		buffer[index * 12 + 10] = 1.0
		buffer[index * 12 + 11] = spots[index].y - corner.y
	found.append_array([buffer, low, high])


func _stand(square: Vector2i, found: Array) -> void:
	if found.is_empty():
		_squares[square] = null
		return
	var plants := MultiMesh.new()
	plants.transform_format = MultiMesh.TRANSFORM_3D
	plants.mesh = _mesh
	@warning_ignore("integer_division")
	plants.instance_count = found[0].size() / 12
	plants.buffer = found[0]
	var node := MultiMeshInstance3D.new()
	node.multimesh = plants
	node.material_override = material_override
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-2.0, found[1] - 1.5, -2.0), Vector3(_across + 4.0, found[2] - found[1] + 4.5, _across + 4.0))
	node.position = Vector3(square.x, 0.0, square.y) * _across
	add_child(node)
	_squares[square] = node


# This kind's own random number for a spot, 0 to 1.
func _chance(cell: Vector2i, which: int) -> float:
	return (hash(Vector4i(cell.x, cell.y, _number, which)) & 0xffffff) / 16777216.0


# Soft patches about a metre across, 0 to 1.
func _patches(at: Vector2, which: int) -> float:
	var cell := Vector2i(at.floor())
	var x := smoothstep(0.0, 1.0, at.x - cell.x)
	var z := smoothstep(0.0, 1.0, at.y - cell.y)
	return lerpf(lerpf(_chance(cell, which), _chance(cell + Vector2i(1, 0), which), x),
			lerpf(_chance(cell + Vector2i(0, 1), which), _chance(cell + Vector2i(1, 1), which), x), z)

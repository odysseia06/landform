class_name LandformVegetation
extends RefCounted
## Persistent edits to a reproducible set of vegetation sites. IDs are the
## original array indices. Removing or replanting never renumbers a neighbour.
## Each plant is Vector3(kind, uniform_scale, yaw_radians), or EMPTY.

const EMPTY := Vector3(-1, 0, 0)
const VERSION := 1
const MAX_INDEX := 100000000

var _sites := PackedVector3Array()
var _original := PackedVector3Array()
var _kinds := 0
var _cell_m := 32.0
var _identity := 0
var _count := 0
var _cells: Dictionary[Vector2i, PackedInt32Array] = {}
var _edits: Dictionary[int, Vector3] = {}
var _dirty: Dictionary[int, bool] = {}


## Prepare one field per planting. Include vacant sites for future growth.
## A failed configure leaves the old field and its pending changes untouched.
func configure(sites: PackedVector3Array, plants: PackedVector3Array, kinds: int, cell_m := 32.0) -> bool:
	if sites.size() != plants.size() or kinds < 1 or kinds > 65536:
		return false
	if not is_finite(cell_m) or cell_m < 0.01 or cell_m > 10000.0:
		return false
	var cells: Dictionary[Vector2i, PackedInt32Array] = {}
	var occupied := 0
	for id in sites.size():
		var point := sites[id]
		if not point.is_finite() or maxf(absf(point.x), absf(point.z)) / cell_m > MAX_INDEX:
			return false
		if not _valid_plant(plants[id], kinds):
			return false
		if plants[id] != EMPTY:
			occupied += 1
		var cell := Vector2i(floori(point.x / cell_m), floori(point.z / cell_m))
		if not cells.has(cell):
			cells[cell] = PackedInt32Array()
		cells[cell].append(id)
	_sites = sites.duplicate()
	_original = plants.duplicate()
	_identity = hash([_sites, _original, kinds])
	_kinds = kinds
	_count = occupied
	_cell_m = cell_m
	_cells = cells
	_edits.clear()
	_dirty.clear()
	return true


static func _valid_plant(plant: Vector3, kinds: int) -> bool:
	return plant == EMPTY or (plant.is_finite() and plant.x >= 0 and plant.x < kinds
		and plant.x == floorf(plant.x) and plant.y > 0.0 and plant.y <= 10000.0)


func site_count() -> int:
	return _sites.size()


func count() -> int:
	return _count


func point_at(id: int) -> Vector3:
	return _sites[id] if id >= 0 and id < site_count() else Vector3.INF


func initial(id: int) -> Vector3:
	return _original[id] if id >= 0 and id < site_count() else EMPTY


func plant_at(id: int) -> Vector3:
	return _edits.get(id, initial(id))


func present(id: int) -> bool:
	return plant_at(id) != EMPTY


## Update a site in place. Applying the same value twice is a successful no-op.
func set_plant(id: int, plant: Vector3) -> bool:
	if id < 0 or id >= site_count() or not _valid_plant(plant, _kinds):
		return false
	var previous := plant_at(id)
	if previous == plant:
		return true
	_count += int(plant != EMPTY) - int(previous != EMPTY)
	if plant == _original[id]:
		_edits.erase(id)
	else:
		_edits[id] = plant
	_dirty[id] = true
	return true


func remove(id: int) -> bool:
	return set_plant(id, EMPTY)


func reset(id: int) -> bool:
	return set_plant(id, initial(id))


func clear_edits() -> void:
	for id: int in _edits.keys():
		reset(id)


## Drain once after a batch of edits, then refresh affected cells. Dirty IDs
## include removals, even when no living plants remain in the cell.
func take_changes() -> PackedInt32Array:
	var ids := PackedInt32Array(_dirty.keys())
	ids.sort()
	_dirty.clear()
	return ids


func cell_of(id: int) -> Vector2i:
	if id < 0 or id >= site_count():
		return Vector2i.MAX
	var at := _sites[id]
	return Vector2i(floori(at.x / _cell_m), floori(at.z / _cell_m))


func sites_in(cell: Vector2i, include_empty := false) -> PackedInt32Array:
	var all: PackedInt32Array = _cells.get(cell, PackedInt32Array())
	if include_empty:
		return all.duplicate()
	var found := PackedInt32Array()
	for id in all:
		if present(id):
			found.append(id)
	return found


## Inclusive, horizontal disk. A very large disk scans the occupied cells
## instead of iterating an unbounded rectangle of empty space.
func nearby(point: Vector3, radius_m: float, include_empty := false) -> PackedInt32Array:
	var found := PackedInt32Array()
	if not point.is_finite() or not is_finite(radius_m) or radius_m < 0.0:
		return found
	var square := radius_m * radius_m
	var at := Vector2(point.x, point.z)
	if maxf(absf(point.x), absf(point.z)) - radius_m > MAX_INDEX * _cell_m:
		return found
	if radius_m / _cell_m > sqrt(_cells.size()):
		for cell: Vector2i in _cells:
			_collect(_cells[cell], at, square, include_empty, found)
	else:
		var low := Vector2i(floori((point.x - radius_m) / _cell_m), floori((point.z - radius_m) / _cell_m))
		var high := Vector2i(floori((point.x + radius_m) / _cell_m), floori((point.z + radius_m) / _cell_m))
		for z in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				var cell := Vector2i(x, z)
				if _cells.has(cell):
					_collect(_cells[cell], at, square, include_empty, found)
	found.sort()
	return found


func _collect(ids: PackedInt32Array, at: Vector2, square: float, include_empty: bool, found: PackedInt32Array) -> void:
	for id in ids:
		var point := _sites[id]
		var x := point.x - at.x
		var z := point.z - at.y
		if x * x + z * z <= square and (include_empty or present(id)):
			found.append(id)


## Sparse and canonical regardless of edit order or renderer cell size.
func save_state() -> Dictionary:
	var ids := PackedInt32Array(_edits.keys())
	ids.sort()
	var plants := PackedVector3Array()
	for id in ids:
		plants.append(_edits[id])
	return {"version": VERSION, "identity": _identity, "sites": site_count(), "ids": ids, "plants": plants}


func accepts_state(data: Variant) -> bool:
	if _kinds == 0 or not data is Dictionary or not data.get("version") is int or data.version != VERSION:
		return false
	if not data.get("identity") is int or data.identity != _identity or not data.get("sites") is int or data.sites != site_count():
		return false
	if not data.get("ids") is PackedInt32Array or not data.get("plants") is PackedVector3Array:
		return false
	if data.ids.size() > site_count() or data.plants.size() != data.ids.size():
		return false
	var previous := -1
	for index in data.ids.size():
		var id: int = data.ids[index]
		var value: Vector3 = data.plants[index]
		if id <= previous or id >= site_count() or not _valid_plant(value, _kinds) or value == _original[id]:
			return false
		previous = id
	return true


## Validate before applying. Pending changes are preserved, and only sites
## whose current state differs from the snapshot are added to the queue.
func load_state(data: Variant) -> bool:
	if not accepts_state(data):
		return false
	var incoming: Dictionary[int, Vector3] = {}
	for index in data.ids.size():
		incoming[data.ids[index]] = data.plants[index]
	for id: int in _edits.keys():
		if not incoming.has(id):
			reset(id)
	for id: int in incoming:
		set_plant(id, incoming[id])
	return true

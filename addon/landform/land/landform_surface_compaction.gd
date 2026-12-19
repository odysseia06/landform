class_name LandformSurfaceCompaction
extends RefCounted
## Sparse, bounded surface pressure history in world XZ. A separate layer
## per material or terrain lets the caller choose its own recovery rules.

const VERSION := 1
const MAX_INDEX := 1000000000
const MAX_RADIUS_CELLS := 16.0

var _spacing: float
var _capacity: int
# In least to most recently pressed order. The last contact height travels
# with each value for weather-dependent recovery, with no terrain queries.
var _cells := {}


func _init(spacing_m := 0.25, capacity := 32768) -> void:
	_spacing = clampf(spacing_m, 0.01, 1000.0) if is_finite(spacing_m) else 0.25
	_capacity = clampi(capacity, 1, 1048576)


func count() -> int:
	return _cells.size()


func clear() -> void:
	_cells.clear()


## Apply a round footprint to the grid. Strength closes a fraction of the
## gap to full compaction. The edge falls off across one cell spacing.
func press(point: Vector3, radius_m: float, strength: float) -> bool:
	if not _valid_point(point) or not is_finite(radius_m) or not is_finite(strength):
		return false
	var radius := radius_m / _spacing
	if radius < 1.0 or radius > MAX_RADIUS_CELLS or strength <= 0.0 or strength > 1.0:
		return false
	var px := point.x / _spacing
	var pz := point.z / _spacing
	for x in range(ceili(px - radius), floori(px + radius) + 1):
		for z in range(ceili(pz - radius), floori(pz + radius) + 1):
			var distance := sqrt((x - px) * (x - px) + (z - pz) * (z - pz))
			if distance >= radius:
				continue
			var key := Vector2i(x, z)
			var amount := strength * minf(1.0, radius - distance)
			if _cells.has(key):
				amount = lerpf(_cells[key][1], 1.0, amount)
				_cells.erase(key)
			elif count() >= _capacity:
				_cells.erase(_oldest())
			_cells[key] = [float(point.y), amount]
	return true


func _oldest() -> Vector2i:
	for key: Vector2i in _cells:
		return key
	return Vector2i.ZERO


func _valid_point(point: Vector3) -> bool:
	return point.is_finite() and maxf(absf(point.x), absf(point.z)) / _spacing <= MAX_INDEX - MAX_RADIUS_CELLS


func _value(x: int, z: int) -> float:
	var key := Vector2i(x, z)
	return _cells[key][1] if _cells.has(key) else 0.0


## Bilinear interpolation across the four surrounding samples. Unknown
## locations have zero compaction. Sampling leaves eviction order intact.
func sample(point: Vector3) -> float:
	if _cells.is_empty() or not _valid_point(point):
		return 0.0
	var px := point.x / _spacing
	var pz := point.z / _spacing
	var x := floori(px)
	var z := floori(pz)
	return lerpf(lerpf(_value(x, z), _value(x + 1, z), px - x),
			lerpf(_value(x, z + 1), _value(x + 1, z + 1), px - x), pz - z)


## Subtract a normalized amount, optionally scaled by a nonnegative
## multiplier at each grid point. Keep the callback free of side effects.
func recover(amount: float, rate := Callable()) -> void:
	_recover(amount, rate, 0.0)


## Where recovery depends only on height, sample the multiplier once per
## occupied band. The callback takes the band's centre elevation in metres.
func recover_by_height(amount: float, band_m: float, rate: Callable) -> void:
	if is_finite(band_m) and band_m >= 0.01 and rate.is_valid():
		_recover(amount, rate, band_m)


func _recover(amount: float, rate: Callable, band_m: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	if amount >= 1.0 and not rate.is_valid():
		clear()
		return
	var losses := {}
	var expired: Array[Vector2i] = []
	for key: Vector2i in _cells:
		var pair: Array = _cells[key]
		var loss := amount
		if band_m > 0.0:
			var height := snappedf(pair[0], band_m)
			if not losses.has(height):
				losses[height] = amount * float(rate.call(height))
			loss = losses[height]
		elif rate.is_valid():
			var point := Vector3(key.x * _spacing, pair[0], key.y * _spacing)
			loss *= float(rate.call(point))
		if loss > 0.0:
			if loss >= pair[1]:
				expired.append(key)
			else:
				pair[1] -= loss
	for key in expired:
		_cells.erase(key)


func save_state() -> Dictionary:
	var rows := []
	for key: Vector2i in _cells:
		var pair: Array = _cells[key]
		rows.append([key, pair[0], pair[1]])
	return {"version": VERSION, "spacing": _spacing, "cells": rows}


func accepts_state(data: Variant) -> bool:
	if not data is Dictionary or not data.get("version") is int or data.version != VERSION:
		return false
	if not data.get("spacing") is float or data.spacing != _spacing:
		return false
	if not data.get("cells") is Array or data.cells.size() > _capacity:
		return false
	var seen := {}
	for row in data.cells:
		if not row is Array or row.size() != 3 or not row[0] is Vector2i:
			return false
		var key: Vector2i = row[0]
		if absi(key.x) > MAX_INDEX or absi(key.y) > MAX_INDEX or seen.has(key):
			return false
		if not row[1] is float or not is_finite(row[1]) or not is_finite(Vector3(0, row[1], 0).y):
			return false
		if not row[2] is float or not is_finite(row[2]) or row[2] <= 0.0 or row[2] > 1.0:
			return false
		seen[key] = true
	return true


func load_state(data: Variant) -> bool:
	if not accepts_state(data):
		return false
	clear()
	for row: Array in data.cells:
		_cells[row[0]] = [row[1], row[2]]
	return true

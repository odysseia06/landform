extends RefCounted
## The shapes of the meadow's flowers and the woods' ferns, a metre tall and standing on their origin, and where and when
## each kind grows. LandformMeadow lays them out around the camera. They are for the eye only.

## For each kind: metres between the spots it may stand on, how far off it is drawn, m, and the spots along a tile's side;
## the share of those spots it takes on each ground material inside its drifts, how far apart the drifts lie, m, and how
## much of the land they cover; the shade it stands in, 0 open sky to 1 under a crown; how tall it grows, m; and the
## seasons (LandformScenery.season) in which it comes up, is at its fullest, begins to go and is gone.
const KINDS: Array[Dictionary] = [
	{"shape": &"daisy", "spacing": 0.55, "outer": 36.0, "tile": 24, "soils": {"meadow_grass": 0.55, "dry_grass": 0.12},
		"drift": 19.0, "covers": 0.3, "shade": Vector2(-1.0, 0.35), "tall": Vector2(0.46, 0.68), "season": Vector4(0.85, 1.1, 1.75, 2.1)},
	{"shape": &"knapweed", "spacing": 0.7, "outer": 36.0, "tile": 20, "soils": {"meadow_grass": 0.3, "dry_grass": 0.4},
		"drift": 23.0, "covers": 0.3, "shade": Vector2(-1.0, 0.25), "tall": Vector2(0.5, 0.78), "season": Vector4(1.05, 1.35, 2.0, 2.3)},
	{"shape": &"clover", "spacing": 0.5, "outer": 24.0, "tile": 24, "soils": {"meadow_grass": 0.6},
		"drift": 11.0, "covers": 0.3, "shade": Vector2(-1.0, 0.3), "tall": Vector2(0.34, 0.5), "season": Vector4(0.7, 1.0, 1.9, 2.3)},
	{"shape": &"harebell", "spacing": 0.6, "outer": 28.0, "tile": 22, "soils": {"dry_grass": 0.5, "meadow_grass": 0.06, "scree": 0.06},
		"drift": 14.0, "covers": 0.32, "shade": Vector2(-1.0, 0.5), "tall": Vector2(0.45, 0.66), "season": Vector4(1.1, 1.35, 2.0, 2.4)},
	{"shape": &"yarrow", "spacing": 0.8, "outer": 40.0, "tile": 18, "soils": {"dry_grass": 0.34, "meadow_grass": 0.16, "bare_soil": 0.05},
		"drift": 27.0, "covers": 0.32, "shade": Vector2(-1.0, 0.25), "tall": Vector2(0.5, 0.74), "season": Vector4(1.1, 1.4, 2.3, 2.7)},
	{"shape": &"meadowsweet", "spacing": 0.75, "outer": 44.0, "tile": 20, "soils": {"wet_ground": 0.6},
		"drift": 15.0, "covers": 0.4, "shade": Vector2(-1.0, 0.6), "tall": Vector2(0.9, 1.3), "season": Vector4(1.05, 1.3, 1.9, 2.25)},
	{"shape": &"fern", "spacing": 1.5, "outer": 50.0, "tile": 12, "soils": {"meadow_grass": 0.75, "bare_soil": 0.5, "wet_ground": 0.8, "dry_grass": 0.16},
		"drift": 21.0, "covers": 0.42, "shade": Vector2(0.45, 2.0), "tall": Vector2(0.55, 0.95), "season": Vector4(0.25, 0.7, 2.9, 3.4)},
]

const STEM := Color(0.2, 0.28, 0.11)
const LEAF := Color(0.15, 0.23, 0.08)

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _uvs := PackedVector2Array()
var _colours := PackedColorArray()
var _random := RandomNumberGenerator.new()


func shape(kind: StringName) -> ArrayMesh:
	_points.clear()
	_normals.clear()
	_uvs.clear()
	_colours.clear()
	_random.seed = 4817 + hash(kind) % 1000
	match kind:
		&"daisy":
			for i in 3:
				var top := _stem(i, 3, 0.24)
				_daisy(top[0], top[1], 0.058)
			_leaves(5, 0.18, 0.018)
		&"knapweed":
			for i in 4:
				var top := _stem(i, 4, 0.3)
				_tuft(top[0], top[1], 0.036, Color(0.5, 0.19, 0.46), Color(0.2, 0.17, 0.1))
			_leaves(6, 0.24, 0.013)
		&"clover":
			for i in 4:
				var top := _stem(i, 4, 0.5)
				_ball(top[0], 0.042, Color(0.66, 0.36, 0.45), Color(0.78, 0.6, 0.62))
			_leaves(9, 0.36, 0.042)
		&"harebell":
			for i in 3:
				var top := _stem(i, 3, 0.34)
				_bell(top[0], top[1], 0.044, Color(0.42, 0.43, 0.76))
		&"yarrow":
			for i in 2:
				var top := _stem(i, 2, 0.16)
				_umbel(top[0], 0.1, Color(0.86, 0.84, 0.78))
			_leaves(6, 0.26, 0.022)
		&"meadowsweet":
			for i in 3:
				var top := _stem(i, 3, 0.18)
				_plume(top[0], 0.075, Color(0.87, 0.83, 0.68))
			_leaves(6, 0.3, 0.034)
		&"fern":
			for i in 8:
				_frond(TAU * (i + _random.randf_range(-0.3, 0.3)) / 8.0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_COLOR] = _colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# A triangle lit along `normal`. Leaves carry 1 in the colour's alpha: they brown with the year.
func _triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, colour: Color, leaf := false) -> void:
	colour.a = 1.0 if leaf else 0.0
	for point: Vector3 in [a, b, c]:
		_points.append(point)
		_normals.append(normal)
		_uvs.append(Vector2(0.0, clampf(point.y, 0.0, 1.0)))
		_colours.append(colour)


func _out(angle: float) -> Vector3:
	return Vector3(cos(angle), 0.0, sin(angle))


# Two directions across `axis`.
func _across(axis: Vector3) -> Array[Vector3]:
	var one := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.UP).normalized()
	return [one, axis.cross(one).normalized()]


# Stem `index` of `count`, leaning out by up to `lean`: its top and the way it points there.
func _stem(index: int, count: int, lean: float) -> Array[Vector3]:
	var out := _out(TAU * (index + _random.randf_range(0.0, 0.7)) / count)
	var tall := _random.randf_range(0.74, 1.0)
	var foot := out * 0.04
	var middle := foot + Vector3.UP * tall * 0.55 + out * lean * 0.3 * tall
	var top := foot + Vector3.UP * tall + out * lean * _random.randf_range(0.6, 1.0) * tall
	var wide := out.cross(Vector3.UP) * 0.006
	var lit := (Vector3.UP * 0.6 + out).normalized()
	_triangle(foot - wide, foot + wide, middle + wide * 0.8, lit, STEM, true)
	_triangle(foot - wide, middle + wide * 0.8, middle - wide * 0.8, lit, STEM, true)
	_triangle(middle - wide * 0.8, middle + wide * 0.8, top, lit, STEM, true)
	return [top, (top - middle).normalized()]


# Narrow leaves low on the plant.
func _leaves(count: int, reach: float, width: float) -> void:
	for i in count:
		var out := _out(TAU * (i + _random.randf_range(0.0, 0.8)) / count)
		var low := Vector3.UP * _random.randf_range(0.02, 0.4)
		var bend := low + out * reach * 0.55 + Vector3.UP * 0.09
		var tip := low + out * reach * _random.randf_range(0.8, 1.1) + Vector3.UP * _random.randf_range(-0.02, 0.08)
		var side := out.cross(Vector3.UP) * width
		var lit := (Vector3.UP + out * 0.3).normalized()
		_triangle(low, bend + side, bend - side, lit, LEAF, true)
		_triangle(bend - side, bend + side, tip, lit, LEAF, true)


func _daisy(at: Vector3, axis: Vector3, radius: float) -> void:
	# The head turns up to the light.
	axis = (axis + Vector3.UP * 0.8).normalized()
	var across := _across(axis)
	for petal in 11:
		var angle := TAU * (petal + _random.randf_range(-0.12, 0.12)) / 11.0
		var way := across[0] * cos(angle) + across[1] * sin(angle)
		var side := axis.cross(way) * radius * 0.24
		var tip := at + way * radius - axis * radius * _random.randf_range(0.0, 0.18)
		var middle := at + way * radius * 0.6 + axis * radius * 0.05
		var white := Color(0.9, 0.9, 0.86) * _random.randf_range(0.92, 1.0)
		_triangle(at, middle + side, middle - side, (axis + way * 0.25).normalized(), white)
		_triangle(middle - side, middle + side, tip, (axis + way * 0.25).normalized(), white)
	for part in 6:
		var a := TAU * part / 6.0
		var b := TAU * (part + 1) / 6.0
		_triangle(at + axis * radius * 0.2, at + (across[0] * cos(a) + across[1] * sin(a)) * radius * 0.28 + axis * radius * 0.07,
				at + (across[0] * cos(b) + across[1] * sin(b)) * radius * 0.28 + axis * radius * 0.07, axis, Color(0.78, 0.55, 0.12))


# A thistle-like head: a dark bud and a brush of thin florets over it.
func _tuft(at: Vector3, axis: Vector3, radius: float, colour: Color, bud: Color) -> void:
	var across := _across(axis)
	for part in 5:
		var a := TAU * part / 5.0
		var b := TAU * (part + 1) / 5.0
		var one := across[0] * cos(a) + across[1] * sin(a)
		var two := across[0] * cos(b) + across[1] * sin(b)
		_triangle(at - axis * radius * 0.9, at + one * radius * 0.5, at + two * radius * 0.5, (one + two).normalized(), bud)
	for floret in 14:
		var angle := TAU * floret * 0.381966
		var out := across[0] * cos(angle) + across[1] * sin(angle)
		var spread := sqrt((floret + 0.5) / 14.0)
		var way := (axis * (1.15 - 0.75 * spread) + out * spread).normalized()
		var side := axis.cross(out).normalized() * radius * 0.17
		var root := at + out * radius * 0.3 * spread
		_triangle(root, root + way * radius * 1.5 + side, root + way * radius * 1.5 - side, (axis + out * spread).normalized(), colour * _random.randf_range(0.8, 1.15))


func _ball(at: Vector3, radius: float, colour: Color, pale: Color) -> void:
	for ring in 3:
		var low := -0.6 + ring * 0.55
		var high := low + 0.62
		for part in 7:
			var a := TAU * (part + ring * 0.5) / 7.0
			var b := a + TAU / 7.0
			var foot_a := _out(a) * cos(asin(clampf(low, -1.0, 1.0))) + Vector3.UP * low
			var foot_b := _out(b) * cos(asin(clampf(low, -1.0, 1.0))) + Vector3.UP * low
			var tip := _out((a + b) * 0.5) * cos(asin(clampf(high, -1.0, 1.0))) * 1.06 + Vector3.UP * high
			_triangle(at + foot_a * radius, at + foot_b * radius, at + tip * radius, (foot_a + foot_b + tip).normalized(), pale.lerp(colour, 0.35 + 0.3 * ring))


# A bell that nods from a thin neck, open below.
func _bell(at: Vector3, axis: Vector3, radius: float, colour: Color) -> void:
	var out := Vector3(axis.x, 0.0, axis.z).normalized()
	var top := at + out * radius * 0.8 + Vector3.DOWN * radius * 0.2
	_triangle(at, at + Vector3.UP * 0.005, top, Vector3.UP, STEM)
	var down := (Vector3.DOWN + out * 0.4).normalized()
	var across := _across(down)
	for part in 5:
		var a := TAU * part / 5.0
		var b := TAU * (part + 1) / 5.0
		var one := (across[0] * cos(a) + across[1] * sin(a))
		var two := (across[0] * cos(b) + across[1] * sin(b))
		var lit := ((one + two) + Vector3.UP * 0.6).normalized()
		var rim := down * radius * 1.5
		_triangle(top, top + one * radius * 0.62 + down * radius * 0.7, top + two * radius * 0.62 + down * radius * 0.7, lit, colour)
		_triangle(top + one * radius * 0.62 + down * radius * 0.7, top + two * radius * 0.62 + down * radius * 0.7, top + (one + two).normalized() * radius * 0.95 + rim, lit, colour.lightened(0.08))


# A flat head of many small white flowers.
func _umbel(at: Vector3, radius: float, colour: Color) -> void:
	for floret in 16:
		var angle := TAU * floret * 0.381966
		var spread := sqrt((floret + 0.5) / 16.0)
		var middle := at + _out(angle) * radius * spread + Vector3.UP * radius * 0.16 * (1.0 - spread * spread)
		var size := radius * _random.randf_range(0.17, 0.26)
		var turn := _random.randf() * TAU
		var white := colour * _random.randf_range(0.86, 1.03)
		var lit := (Vector3.UP + _out(angle) * spread * 0.4).normalized()
		var corners: Array[Vector3] = []
		for corner in 4:
			corners.append(middle + _out(turn + TAU * corner / 4.0) * size)
		_triangle(corners[0], corners[1], corners[2], lit, white)
		_triangle(corners[0], corners[2], corners[3], lit, white)
		if floret % 3 == 0:
			_triangle(at - Vector3.UP * radius * 0.7, middle + Vector3.RIGHT * 0.003, middle, lit, STEM, true)


# A loose plume of cream specks.
func _plume(at: Vector3, radius: float, colour: Color) -> void:
	for speck in 26:
		var up := _random.randf()
		var middle := at + _out(_random.randf() * TAU) * radius * sqrt(_random.randf()) * (1.0 - 0.65 * up) + Vector3.UP * (up * 0.17 - 0.09)
		var size := radius * _random.randf_range(0.2, 0.36)
		var way := _out(_random.randf() * TAU)
		var lit := (Vector3.UP * 0.7 + (middle - at).normalized() * 0.5).normalized()
		_triangle(middle + way * size, middle - way * size * 0.6 + Vector3.UP * size * 0.7, middle - way * size * 0.5 - Vector3.UP * size * 0.6, lit, colour * _random.randf_range(0.86, 1.04))


# A fern's frond: a rib that arches over, with leaflets on both sides that shorten to its tip.
func _frond(angle: float) -> void:
	var out := _out(angle)
	var side := out.cross(Vector3.UP)
	var reach := _random.randf_range(0.62, 0.9)
	var rise := _random.randf_range(0.78, 1.05)
	var green := Color(0.2, 0.31, 0.1).lerp(Color(0.31, 0.4, 0.14), _random.randf())
	var pairs := 11
	var rib: Array[Vector3] = []
	for step in pairs + 2:
		var t := float(step) / (pairs + 1)
		rib.append(out * reach * t * (0.55 + 0.45 * t) + Vector3.UP * rise * (1.75 * t - 1.05 * t * t))
	for step in pairs + 1:
		var wide := side * 0.006
		_triangle(rib[step] - wide, rib[step] + wide, rib[step + 1], Vector3.UP, green * 0.75, true)
		if step == 0:
			continue
		var t := float(step) / (pairs + 1)
		# Longest a third of the way along.
		var long := 0.3 * reach * smoothstep(0.0, 0.3, t) * pow(1.0 - t, 0.75) * 1.5
		var along := (rib[step + 1] - rib[step]).normalized()
		var up := side.cross(along).normalized()
		if up.y < 0.0:
			up = -up
		for hand: float in [-1.0, 1.0]:
			var way := (side * hand + along * 0.38 - up * 0.16).normalized()
			var half := along * reach * 0.042
			var root := rib[step]
			var middle := root + way * long * 0.5 + up * long * 0.05
			var lit := (up * 0.85 + side * hand * 0.25 + Vector3.UP * 0.3).normalized()
			var shade := green * _random.randf_range(0.88, 1.12)
			_triangle(root - half, root + half, middle + half * 0.8, lit, shade, true)
			_triangle(root - half, middle + half * 0.8, middle - half * 0.8, lit, shade, true)
			_triangle(middle - half * 0.8, middle + half * 0.8, root + way * long - up * long * 0.08, lit, shade, true)

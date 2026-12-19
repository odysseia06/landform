extends SceneTree
## Run against the installed addon as described in docs/surface-compaction.md.
const Grid := preload("res://addons/landform/land/landform_surface_compaction.gd")
var passed := 0
var failed := 0


func check(value: bool, label: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		push_error(label)


func _initialize() -> void:
	var grid := Grid.new(0.5, 5)
	var a := Vector3(-1.0, 12.0, -0.5)
	var b := Vector3(-0.5, 15.0, -0.5)
	check(grid.count() == 0 and grid.sample(a) == 0.0, "Untouched field")
	check(not grid.press(Vector3.INF, 0.5, 0.5), "Nonfinite centre")
	check(not grid.press(a, 0.1, 0.5) and not grid.press(a, 9.0, 0.5), "Reject unsupported radii")
	check(not grid.press(a, 0.5, NAN) and not grid.press(a, 0.5, 1.5), "Reject unsupported strength")
	check(grid.press(a, 0.5, 0.5) and grid.count() == 1, "Single sample")
	check(grid.press(a, 0.5, 0.5) and grid.sample(a) == 0.75, "Repeat closes half of remaining gap")
	check(grid.sample(a + Vector3.UP) == 0.75, "Horizontal projection")
	check(grid.sample(b) == 0.0 and grid.sample(a.lerp(b, 0.5)) == 0.375, "Interpolate through negative coordinates")
	grid.press(b, 0.5, 1.0)
	check(grid.sample(a.lerp(b, 0.25)) == 0.8125, "Blend two heights")
	grid.recover(0.25, func(p: Vector3) -> float: return 2.0 if p.y > 13.0 else 0.0)
	check(grid.sample(a) == 0.75 and grid.sample(b) == 0.5, "Local recovery")
	grid.recover(0.5)
	check(grid.sample(a) == 0.25 and grid.count() == 1, "Retire recovered cells")
	grid.recover(INF)
	check(grid.count() == 1, "Ignore invalid recovery")
	grid.clear()
	grid.press(Vector3.ZERO, 0.7, 1.0)
	check(grid.count() == 5 and is_equal_approx(grid.sample(Vector3.LEFT * 0.5), 0.4), "Round footprint and edge")
	var visits := []
	grid.recover_by_height(0.125, 1.0, func(height: float) -> float:
		visits.append(height)
		return 1.0)
	check(visits == [0.0] and grid.sample(Vector3.ZERO) == 0.875, "Share one rate across the occupied height band")
	grid.recover_by_height(0.5, 0.0, func(_h: float) -> float: return 1.0)
	check(grid.sample(Vector3.ZERO) == 0.875, "Ignore invalid band size")
	grid.clear()
	grid.press(a.lerp(b, 0.5), 0.5, 1.0)
	check(grid.sample(a) == 0.5 and grid.sample(b) == 0.5, "Between nodes")

	var limited := Grid.new(0.5, 2)
	limited.press(a, 0.5, 0.75)
	limited.press(b, 0.5, 0.25)
	limited.press(a, 0.5, 0.25)
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(limited.save_state()))
	var restored := Grid.new(0.5, 2)
	check(restored.load_state(snapshot) and restored.save_state() == snapshot, "Binary round trip")
	check(not Grid.new(0.25).accepts_state(snapshot) and not Grid.new(0.5, 1).accepts_state(snapshot), "Spacing and capacity")
	for field in [limited, restored]:
		field.sample(b)
		field.press(Vector3.ZERO, 0.5, 1.0)
		check(field.count() == 2 and field.sample(a) > 0.75 and field.sample(b) == 0.0, "Evict least recently pressed")
	check(limited.save_state() == restored.save_state(), "Deterministic continuation")
	var stable := restored.save_state()
	for bad in [null, [], [Vector2i.ZERO, 0.0, INF], [Vector2i.ZERO, NAN, 0.5],
			[Vector2i.ZERO, 0.0, 1.01], [Vector2i.ZERO, 0.0, 0.0], snapshot.cells[1]]:
		var corrupt := snapshot.duplicate(true)
		corrupt.cells[0] = bad
		check(not restored.load_state(corrupt) and restored.save_state() == stable, "Reject invalid or duplicate row atomically")
	restored.recover(1.0)
	check(restored.count() == 0 and restored.sample(a) == 0.0, "Complete recovery")
	print("Surface compaction checks: %d passed, %d failed." % [passed, failed])
	quit(1 if failed else 0)

extends SceneTree
## Run against an imported installation of the addon. See docs/surface-marks.md.

const Layer := preload("res://addons/landform/land/landform_surface_marks.gd")

var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, label: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		push_error(label)


func _run() -> void:
	var marks := Layer.new()
	root.add_child(marks)
	marks.position = Vector3(190, 0, 80)
	marks.register_style(&"a", null)
	marks.register_style(&"b", null)
	marks.capacity = 4
	marks.projection_limit = 1
	var point := Vector3(-8.1, 12.0, -0.1)
	var size := Vector3(0.4, 1.0, 0.8)
	_check(not marks.stamp(&"missing", point, size), "Reject unknown style")
	_check(not marks.stamp(&"a", point, Vector3.ZERO), "Reject zero dimensions")
	_check(not marks.stamp(&"a", Vector3.INF, size), "Reject invalid position")
	_check(not marks.stamp(&"a", point, size, NAN), "Reject invalid rotation")
	_check(marks.stamp(&"a", point, size, 0.45, Color.CORAL, 5.0), "Temporary mark")
	_check(marks.stamp(&"b", Vector3.ZERO, size), "Persistent mark")
	_check(marks.stamp(&"b", point + Vector3.RIGHT, size, 0.0, Color.WHITE, 5.0), "Second cell")
	_check(marks.show_near(point, 20.0) == 1 and marks.get_child_count() == 1, "Pool respects limit")
	var decal := marks.get_child(0) as Decal
	_check(decal.global_position.is_equal_approx(point) and is_equal_approx(decal.rotation.y, 0.45), "Nearest mark in world space")
	_check(decal.cull_mask == LandformLandView.OVERLAY_LAYER_MASK, "Only the terrain overlay layer")
	_check(marks.show_near(Vector3.ZERO, 0.5) == 1 and decal.global_position == Vector3.ZERO, "Reuse at second viewpoint")
	_check(marks.show_near(Vector3.ONE * 50.0, 2.0) == 0 and not decal.visible, "Pool goes idle")
	_check(marks.show_near(point + Vector3.RIGHT, 0.2) == 1 and decal.visible, "Revisit negative cell")
	marks.advance(2.0, func(style: StringName, _at: Vector3) -> float: return 2.0 if style == &"a" else 1.0)
	marks.show_near(point, 0.5)
	_check(decal.modulate.a > 0.0 and decal.modulate.a < 1.0, "Fade before expiry")
	var data: Dictionary = bytes_to_var(var_to_bytes(marks.save_state()))
	marks.advance(1.0)
	_check(marks.count() == 2 and marks.show_near(point, 0.2) == 0, "Erase from spatial index")
	_check(marks.load_state(data) and marks.save_state() == data, "Reload ages and order")
	var invalid := data.duplicate(true)
	invalid.marks[0][0] = &"unknown"
	_check(not marks.load_state(invalid) and marks.save_state() == data, "Reject unknown style atomically")
	invalid.marks[0] = null
	_check(not marks.load_state(invalid), "Reject malformed record")
	invalid = data.duplicate(true)
	invalid.marks[0][6] = INF
	_check(not marks.accepts_state(invalid), "Reject nonfinite age")
	marks.advance(100.0)
	_check(marks.count() == 1, "Keep indefinite stamps")
	for i in 20:
		marks.stamp(&"b", Vector3(i, 0, 0), size)
	_check(marks.count() == 4 and marks.save_state().marks[0][1].x == 16, "Evict oldest after expiry")
	_check(marks.show_near(Vector3.ZERO, 5.0) == 0, "No stale spatial entries")
	_check(not marks.accepts_state({"version": 1, "marks": [0, 1, 2, 3, 4]}), "Reject oversized state")
	marks.capacity = 2
	_check(marks.count() == 2 and marks.save_state().marks[0][1].x == 18, "Lower the retention limit")
	marks.projection_limit = 2
	_check(marks.show_near(Vector3.ZERO, 4000.0) == 2, "Broad query over sparse terrain")
	marks.projection_limit = 1
	_check(marks.show_near(Vector3(19, 0, 0), 0.5) == 1 and decal.global_position.x == 19, "Lower the pool limit")
	marks.clear()
	_check(marks.count() == 0 and marks.show_near(point, 100.0) == 0 and not decal.visible, "Clear and hide")
	marks.free()
	print("Surface marks: %d passed, %d failed." % [passed, failed])
	quit(1 if failed else 0)

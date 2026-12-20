extends SceneTree
## Run against the installed addon as described in docs/vegetation.md.
const Vegetation := preload("res://addons/landform/land/landform_vegetation.gd")
var passed := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error(label)


func _initialize() -> void:
	var field := Vegetation.new()
	var sites := PackedVector3Array([Vector3(-5, 90, 0), Vector3(0, 20, 0), Vector3(3, -7, -4), Vector3(20, 0, 1)])
	var plants := PackedVector3Array([Vector3(0, 1, 0), Vegetation.EMPTY, Vector3(2, 1, 0), Vector3(0, 1, 0)])
	check(field.configure(sites, plants, 3, 4.0), "A mixture of live plants and vacant sites")
	check(field.count() == 3 and field.site_count() == 4 and field.take_changes().is_empty(), "Initial counts")
	check(field.cell_of(0) == Vector2i(-2, 0) and field.cell_of(2) == Vector2i(0, -1), "Negative and exact cell edges")
	check(field.nearby(Vector3.ZERO, 5.0) == PackedInt32Array([0, 2]), "Inclusive XZ radius ignores height")
	check(field.nearby(Vector3.ZERO, 0.0, true) == PackedInt32Array([1]), "Search for a vacant location")
	check(field.nearby(Vector3.ZERO, 1e12, true) == PackedInt32Array([0, 1, 2, 3]), "Wide query")
	check(field.nearby(Vector3.INF, 1.0).is_empty() and field.nearby(Vector3.ZERO, NAN).is_empty(), "Bad queries")
	check(not field.present(-1) and not field.present(4) and not field.reset(-1), "Bad IDs")
	check(field.save_state().ids.is_empty(), "No initial edits")
	var sapling := Vector3(1, 0.25, 1.75)
	check(field.set_plant(1, sapling) and field.remove(0) and field.remove(0), "Replant and remove")
	check(field.count() == 3 and field.plant_at(1) == sapling and field.point_at(2) == sites[2], "Stable identities")
	check(field.sites_in(field.cell_of(0)).is_empty() and field.sites_in(field.cell_of(0), true) == PackedInt32Array([0]), "Empty cell remains addressable")
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(field.save_state()))
	for invalid in [Vector3.INF, Vector3(0, 1, NAN), Vector3(0.5, 1, 0), Vector3(1, 0, 0), Vector3(3, 1, 0), Vector3(-1, 1, 0)]:
		check(not field.set_plant(2, invalid), "Reject invalid plant")
	check(not field.configure(sites, PackedVector3Array(), 3) and not field.configure(sites, plants, 3, INF), "Reject inconsistent configuration")
	var bad_sites := sites.duplicate()
	bad_sites[0] = Vector3.INF
	check(not field.configure(bad_sites, plants, 3) and field.save_state() == snapshot, "Invalid planting is atomic")
	check(field.take_changes() == PackedInt32Array([0, 1]) and field.take_changes().is_empty(), "Dirty IDs drain in sorted order")
	var other := Vegetation.new()
	other.configure(sites, plants, 3, 2.0)
	other.remove(0)
	other.set_plant(1, sapling)
	check(var_to_bytes(other.save_state()) == var_to_bytes(snapshot), "Order and spatial subdivisions do not affect saves")
	other.reset(0)
	other.remove(2)
	other.take_changes()
	check(other.load_state(snapshot) and other.save_state() == snapshot, "Binary round trip")
	check(other.take_changes() == PackedInt32Array([0, 2]) and other.count() == 3, "Only changed sites need redrawing on restore")
	for key in ["version", "identity", "sites", "ids", "plants"]:
		var partial := snapshot.duplicate(true)
		partial.erase(key)
		check(not other.load_state(partial), "Missing save field")
	for ids in [[-1, 1], [0, 4], [0, 0], [1, 0], [0]]:
		var bad := snapshot.duplicate(true)
		bad.ids = PackedInt32Array(ids)
		check(not other.load_state(bad), "Invalid, duplicate or missing site")
	for plant in [Vector3(0, 1, 0), Vector3(1, NAN, 2), Vector3(4, 1, 0)]:
		var bad := snapshot.duplicate(true)
		bad.plants[0] = plant
		check(not other.load_state(bad), "Corrupt or redundant edit")
	check(other.save_state() == snapshot and other.take_changes().is_empty(), "Failed restore never changes the field")
	sites[0] += Vector3.UP
	plants[0] = Vegetation.EMPTY
	check(field.point_at(0).y == 90 and field.initial(0).x == 0, "Caller mutation cannot change the baseline")
	other.configure(sites, plants, 3)
	check(not other.load_state(snapshot), "Reject another planting with the same site count")
	field.clear_edits()
	check(field.count() == 3 and field.present(0) and not field.present(1) and field.save_state().ids.is_empty(), "Reset to original")
	print("Vegetation checks: %d passed, %d failed." % [passed, failed])
	quit(1 if failed else 0)

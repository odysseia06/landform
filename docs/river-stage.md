# River stage and current

Raise or lower a network of rivers at runtime without regenerating the land. A single rise in metres applies to all courses above their generated levels. Static water remains the default. Rebuild the native extension along with the addon before using this API.

## Draw and sample a river

Use a land that exports the `water` layer. Set the positive rise limit before the view opens the land. The example assumes the water scene sits at the world origin with unit scale.

```gdscript
@onready var water: LandformWater = $LandView.get_node("%Water")
var rise_m := 0.0

func _enter_tree() -> void:
    ($LandView.get_node("%Water") as LandformWater).river_rise_limit_m = 1.25

func set_level(metres: float) -> void:
    rise_m = water.set_river_rise(metres)

func flow_at(world: LandformWorld, point: Vector3) -> Vector3:
    var half := world.get_size() >> 1
    var cell := Vector2i(roundi(point.x + half), roundi(point.z + half))
    return water.river_stage.sample_cell(cell, rise_m)
```

`set_river_rise` returns the applied rise, clamped to the prepared range. A nonfinite rise resets to zero. A level change updates a shader uniform. Each sample returns **(eastward velocity in m/s, water depth in m, southward velocity in m/s)**. Depth is measured above the generated bed. Add terrain height and subtract the point's elevation to find immersion. Dry or out-of-range cells return zero. Still water returns its original depth with zero current.

`course_at_cell(cell)` gives the index in the world's river list or −1 for cells outside the prepared network. A bank can have a course while dry. Always test sample depth for current coverage. Calling `clear()` or opening a new land releases the view's field. Calling `show_world()` prepares a new one at zero rise.

## Simulation without a renderer

```gdscript
var field := LandformRiverStage.new()
field.prepare(world, 1.25, false)
var sample := field.sample_cell(cell, 0.4)
```

The last argument to `prepare` requests meshes. The water scene skips them automatically in headless mode when using a variable stage. A rendering client prepares one maximum-extent surface. Each vertex carries peak velocity and depth in `CUSTOM0` plus rise limit, spill threshold and speed coefficients in `CUSTOM1`. The shader and CPU sampler use the same depth and speed curve. The water scene's default material is local to each instance.

## Limits

A search starts at the permanent channels. It visits four neighbours per cell, recording the lowest rise needed to pass all intervening high points. A dry bank fills when the rise exceeds that threshold. The search stops at the existing 12 m flow margin beyond each course's waterline. Surface heights follow the nearest course. Current follows local direction, slope and depth with the existing fades near banks and lake mouths. The velocity at a grid point is unsmoothed. The GPU interpolates between vertices, so a rendered edge can cross a cell partway.

This is a bounded stage model. The application supplies timing and runoff, and owns persistence. Lowering the level immediately drains disconnected depressions. The model has no volume routing, flood travel time or retained pools. The generated water image, terrain collision and land file stay unchanged.

## Checks

Run `cargo test --locked --release -p landform_core surface::stage`. For a Godot project containing the installed addon, run the following from the Landform checkout with a land containing at least one river.

```sh
godot --headless --path /path/to/game --script "$PWD/tools/test_river_stage.gd" -- res://lands/valley.lfland
```

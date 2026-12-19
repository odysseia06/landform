# River stage and current

Raise or lower a network of rivers at runtime without regenerating the land. Use a single rise for the network or drive each tributary independently, including drawdown below the generated level. Static water remains the default. Rebuild the native extension along with the addon before using this API.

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

## Local levels and drainage

Once the view is ready, call `catchments(world)` on its river stage with the same land used to prepare the view. It returns one Vector3 per river in world order. The components give **direct area in m², mean elevation in m and highest elevation in m**. These summaries are static. Compute them once per land. A zero triple means no local grid blocks drain into this course.

```gdscript
func try_local_levels(world: LandformWorld, course: int, cell: Vector2i) -> Vector3:
    var field := water.river_stage
    var basins := field.catchments(world)
    var levels := PackedVector2Array()
    levels.resize(world.get_river_count())
    if course < 0 or course >= basins.size():
        return Vector3.ZERO
    # Lower the stream by 15 cm while a spring at its head holds the old level.
    levels[course] = Vector2(-0.15, 0.0)
    if not water.set_river_levels(levels):
        return Vector3.ZERO
    return field.sample_local(cell)
```

Supply one signed pair of offsets in metres per course. X applies along the body and Y at the head. Headwater influence falls off over the first 35% of the course, capped at 60 m. A tributary blends into the receiver's body level over the final 35%, capped at 32 m. Lake mouths meet the generated lake level. Lake outlets have no source adjustment. Fully drained cells return zero velocity and depth. Deeper hollows can stay wet as the intervening streambed dries.

`set_river_levels` returns false for a missing stage, a wrong count, nonfinite values or offsets outside ±`river_rise_limit_m`. A rejected update keeps the preceding levels. A successful one updates both sampling and drawing. Use `sample_local` for this mode. Calling `set_river_rise` switches the material back to the uniform mode. Use `sample_cell` with its returned rise for that mode. Neither sampler changes the other.

The catchment pass fills depressions in the analysis grid and follows the steepest descent to permanent water. A block contributes to at most one course. Water that reaches a lake, a flat without a descending path or a map edge can be unassigned. Use the river end indices when routing upstream contributions. Adding all upstream areas to each river before propagation can count the same rain several times.

## Simulation without a renderer

```gdscript
var field := LandformRiverStage.new()
field.prepare(world, 1.25, false)
var sample := field.sample_cell(cell, 0.4)
```

For local levels without a view, call `field.set_levels(levels)` and `field.sample_local(cell)` on the prepared stage. The last argument to `prepare` requests meshes. The water scene skips them automatically in headless mode when using a variable stage. A rendering client prepares one maximum-extent surface. Each vertex carries peak velocity and depth in `CUSTOM0` plus rise limit, spill threshold and speed coefficients in `CUSTOM1`. `CUSTOM2` carries local and downstream indices and blending weights. A two-channel floating point texture supplies the levels, so a new set of levels reuses the mesh. The shader and CPU sampler use the same depth and speed curve. The water scene's default material is local to each instance.

## Limits

A search starts at the permanent channels. It visits four neighbours per cell, recording the lowest rise needed to pass all intervening high points. A dry bank fills when the rise exceeds that threshold. The search stops at the existing 12 m flow margin beyond each course's waterline. Surface heights follow the nearest course. Current follows local direction, slope and depth with the existing fades near banks and lake mouths. The velocity at a grid point is unsmoothed. The GPU interpolates between vertices, so a rendered edge can cross a cell partway.

This is a bounded stage model. The application supplies timing and runoff, and owns persistence. Flooded bank cells drain as soon as the level drops below their spill threshold. Any water remaining in low channel cells follows the imposed level. The model has no independent pool storage, volume routing or flood travel time. The generated water image, terrain collision and land file stay unchanged.

## Checks

Run `cargo test --locked --release -p landform_core surface::stage`. For a Godot project containing the installed addon, run the following from the Landform checkout with a land containing at least one river.

```sh
godot --headless --path /path/to/game --script "$PWD/tools/test_river_stage.gd" -- res://lands/valley.lfland
```

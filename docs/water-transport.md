# Water transport

`LandformWaterTransport` derives a directed graph of river stretches and lakes from the generated courses of a `LandformWorld`. Use it to follow dye, sediment or other passive tracers through tributaries. The graph does not require a view, a river stage, a particular clock or any changes to the land file.

## Move a pulse

```gdscript
func pulse(world: LandformWorld, river: int, point: Vector3) -> PackedFloat64Array:
    var graph := LandformWaterTransport.new()
    if not graph.prepare(world, 100.0):
        return PackedFloat64Array()
    var start := graph.river_reach(river, point)
    if start < 0:
        return PackedFloat64Array()
    var mass := PackedFloat64Array()
    mass.resize(graph.reach_count())
    mass[start] = 4.0
    var mobile := PackedFloat64Array()
    mobile.resize(mass.size())
    mobile.fill(0.25)
    return graph.route(mass, mobile)
```

The example releases one unit of four to the next reach. Each step reads the old amounts before adding arrivals. A load can move at most one reach per step. At a confluence, a tributary feeds the reach nearest its mouth on the receiving river. A lake is one mixed compartment. A closed lake keeps all incoming material. A lake with multiple outlets splits its mobile load evenly. At a world edge the mobile load leaves the graph.

Use **amounts** for routing. Divide by the local water volume when sampling concentrations. For each update, the application chooses a nonnegative mobile fraction up to one per reach. A zero fraction can hold a pulse back in a disconnected pool. For long intervals run several shorter updates. Add sources, settling and decay in the simulation that owns the amounts. Keep a separate array per tracer. The graph has no mutable tracer state.

## Look up a reach

- `prepare(world, target_m)` takes a positive finite target length in metres. Each river is split evenly into the nearest whole number of reaches, at least one and at most the number of course points. A rejected preparation leaves the previous graph intact.
- `reach_count()` includes every river reach in river order, upstream first, followed by lakes in world order. Store that ordering only for the same world and target length.
- `river_reach(river, point)` projects world X and Z onto the given river. The point can be on land. To sample only wet cells check [river depth and course](river-stage.md) first. `lake_reach(lake)` returns the reach of that lake. Invalid indices give −1.
- `reach_owner(i)` returns the river and lake indices in X and Y. An absent component is −1. `reach_centre(i)` returns a midpoint or lake centre including surface elevation. `channel_size(i)` gives length, midpoint width and deep-line depth in metres. Lake channel dimensions are zero.
- `receivers(i)` gives the downstream indices. Use `exports_at_edge(i)` to distinguish an edge from a closed basin.
- `river_layout(world)` returns three integers per river in world order. They give the first reach index, the reach count and the receiving reach on another river (−1 at a lake or the map edge). Pass the same world instance used in `prepare`. A different world or an unprepared graph gives an empty array.
- `route(mass, mobile)` returns a fresh `PackedFloat64Array`. It returns an empty array on a wrong length, negative mass, out-of-range fraction, nonfinite input or arithmetic overflow.

## Optional water tint

Call `set_river_cloudiness(amounts, tint)` on a [prepared LandformWater stage](river-stage.md). Use one float in [0, 1] per **river** in a `PackedFloat32Array` and a `Color`. Zero retains the original water appearance. One hides the bed behind the tint. The shader blends the effect at river mouths. Supply zeroes to restore the original look. Invalid input returns false and leaves the previous material unchanged. Headless updates only validate inputs.

For a moving plume, use the same graph that transports the tracer. The following example tints just the reach containing a sample point.

```gdscript
func show_pulse(water: LandformWater, graph: LandformWaterTransport, river: int, point: Vector3) -> bool:
    var id := graph.river_reach(river, point)
    if id < 0:
        return false
    var opacity := PackedFloat32Array()
    opacity.resize(graph.reach_count())
    opacity[id] = 0.85
    return water.set_reach_cloudiness(graph, opacity, Color("846441"))
```

Use the same live world instance for the stage and graph. Supply one value in [0, 1] per reach, including a placeholder for each lake. The shader interpolates between reach centres along the river and blends the mouth into the receiving river's local tint. Lake surfaces stay unchanged. For a simulation, map each concentration to an opacity in your application and submit the array after each update. No mesh rebuild is needed.

Each successful setter replaces the previous tint mode. A mismatched graph, invalid array or nonfinite colour leaves the last successful update in place. The texture holds at most 4,194,304 floats including a clear sample and three values per river in addition to the reach samples.

## Checks

```sh
cargo test --locked --release -p landform_core surface::transport
godot --headless --path /path/to/game --script "$PWD/tools/test_water_transport.gd" -- res://lands/valley.lfland
```

For the second check install the rebuilt extension together with its addon in a project containing a land with a river and its water layer.

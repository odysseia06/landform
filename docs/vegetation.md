# Persistent vegetation

Use `LandformVegetation` when your game scatters trees or other plants reproducibly. The scatter supplies the original plants and site locations. The field indexes those locations and stores the changes made during play. A game can render nearby cells with MultiMeshes, use another representation for distant cells, or run its simulation headless.

## Prepare a field

Create one field per planting. Its sites are fixed world positions in metres. The order of this array assigns permanent integer IDs starting at zero. Each site holds `Vector3(kind, uniform_scale, yaw_radians)` or `LandformVegetation.EMPTY`. Include vacant sites for future seedlings.

```gdscript
var stand := LandformVegetation.new()

func plant() -> void:
    var sites := PackedVector3Array([Vector3(1, 3, 2), Vector3(6, 4, 2)])
    var trees := PackedVector3Array([Vector3(0, 1, 0.5), LandformVegetation.EMPTY])
    if stand.configure(sites, trees, 2, 32.0):
        for id in stand.site_count():
            if stand.present(id):
                print(stand.point_at(id), stand.plant_at(id))
```

The two arrays must have equal length. The third argument gives the number of kinds, from 1 to 65,536. Plant kinds are integers starting at zero, scale is positive and at most 10,000, and all coordinates and plant components must be finite. Cell size defaults to 32 m and accepts 0.01 through 10,000 m. Sites must be within 100 million cells of the origin on each horizontal axis.

`configure` copies the arrays, rebuilds the spatial index and starts with a clean change queue. It returns false on invalid input and preserves the previous field. `site_count()` includes vacant sites. `count()` counts only occupied sites.

## Query, edit and redraw

```gdscript
func replace_tree() -> void:
    stand.remove(0)
    stand.set_plant(1, Vector3(1, 0.35, PI))
    var refresh := {}
    for id in stand.take_changes():
        refresh[stand.cell_of(id)] = true
    for cell in refresh:
        var live := stand.sites_in(cell)
        print("Rebuild ", cell, " with ", live)
```

`set_plant`, `remove` and `reset` return false for invalid IDs or plants. The same edit applied twice succeeds without recording a second change. `initial(id)` reads the original plant. `reset(id)` restores it. `clear_edits()` restores all sites. Invalid IDs return `EMPTY` from plant reads, `Vector3.INF` from `point_at` and `Vector2i.MAX` from `cell_of`.

`take_changes()` returns the unique changed IDs in ascending order and empties the queue. Drain it once, then notify every interested renderer, physics cache or gameplay system. Neighbours may also need updating when a canopy crosses a cell boundary.

`sites_in(cell)` returns occupied IDs within that grid cell. Cell coordinates are the floor of X and Z divided by the cell size. `nearby(point, radius_m)` searches an inclusive horizontal disk and returns IDs in ascending order. Pass a final `true` to either query to include vacant sites. Invalid radii and nonfinite points return no matches. Ordinary queries inspect the cells bounding the disk. Wide searches switch to a scan of indexed cells.

## Save and restore

Save `save_state()` using Godot binary value serialization alongside your land identity, scatter seed and generation version. Each changed site costs one packed integer and one packed vector, regardless of how many times it was edited. Restoring a plant to its original value removes its record. The spatial index and change queue stay local.

Recreate the original planting before calling `load_state(data)`. An identity hash checks the ordered positions, initial plants and kind count. Cell size may change. The hash detects accidental planting mismatches. Use your own land versioning for deliberate changes to the scatter. `accepts_state(data)` validates the header, array lengths, sorted unique IDs and plant values without changing the field. A failed load returns false and leaves all pending edits intact. A successful load replaces the edits and queues resulting changes for redraw.

## Verification

From the Landform checkout, run the checks against a Godot project containing the addon.

```powershell
godot --headless --path C:/path/to/project --script "$PWD/tools/test_vegetation.gd"
```

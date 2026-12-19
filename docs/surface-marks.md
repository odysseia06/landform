# Runtime surface marks

Use `LandformSurfaceMarks` to project temporary or persistent textures onto the ground in a running scene. Each layer has its own clock, spatial index and pool of Godot decals. The terrain, authoring overlay and `.lfland` file stay unchanged. The layer uses the default land view's terrain mask on render layer 20. Reserve that layer for the terrain.

## Place a mark

The following script expects a land view, a camera and a texture with an alpha channel. Supply a world point on the ground, for example from `LandformLandView.find_ground()`. The projection box is in metres. Its Y dimension should cover local height changes across the image. Rotation is in radians around world Y.

```gdscript
extends Node3D

@export var view: LandformLandView
@export var camera: Camera3D
@export var texture: Texture2D

var marks := LandformSurfaceMarks.new()

func _ready() -> void:
    view.add_child(marks)
    marks.register_style(&"print", texture)

func place(point: Vector3, yaw: float) -> void:
    if point != LandformLandView.NO_GROUND:
        marks.stamp(&"print", point, Vector3(0.2, 0.8, 0.35), yaw, Color.WHITE, 90.0)

func _process(delta: float) -> void:
    marks.advance(delta)
    marks.show_near(camera.global_position, 12.0)
```

The last argument to `stamp` is a lifetime in the same units as `advance`. The example uses seconds. Zero keeps the mark until eviction or `clear()`. A temporary mark fades over the final 35% of its life. An optional second argument to `advance` is a callable taking `(style: StringName, world_point: Vector3)` and returning a nonnegative rate multiplier. A rate of zero pauses aging. Keep this callback free of side effects.

`register_style` also accepts an optional normal texture. A headless process can register a null texture and skip `show_near`. Rendering requires a Godot renderer that supports decals. Test dense overlaps against the renderer's decal budget. This layer projects onto existing geometry. It leaves collision and terrain heights unchanged.

## Save and restore

Save `marks.save_state()` alongside the identity of the land in your own save file. Use Godot's value serialization to preserve types such as Vector3 and StringName. Register the same style names before loading. The state contains no textures or resource paths.

```gdscript
var bytes := var_to_bytes(marks.save_state())
var restored := marks.load_state(bytes_to_var(bytes))
if restored:
    marks.show_near(camera.global_position, 12.0)
```

`accepts_state` checks the version, capacity, record types, styles and numeric ranges. `load_state` leaves the current layer intact if validation fails. Reproject after loading and after moving the camera. Clear the layer when switching to a different land. Stored world positions stay fixed through terrain edits.

## Budgets

- `capacity` defaults to 8,192 saved marks. At capacity the oldest surviving entry makes room for a new one. Lowering the limit immediately evicts excess entries.
- `projection_limit` defaults to 128 simultaneous decals. `show_near` reuses them for the nearest marks inside the requested radius and hides unused instances. Calling it less frequently reduces work when the camera is stationary.
- Spatial queries use 8 m cells. Aging visits all retained marks. For large layers, accumulate elapsed time and call `advance` at a coarser interval. Very dense cells cost more to sort when the projection limit is exceeded.

## Run the tests

Import the updated addon into a Godot project with Terrain3D installed. From this repository in PowerShell, run the following command with the project path set to that installation.

```powershell
godot --headless --path C:/path/to/project --script "$PWD/tools/test_surface_marks.gd"
```

The suite checks bounds, cell crossings, nearest selection, pool reuse, clock rates, expiry and binary save round trips.

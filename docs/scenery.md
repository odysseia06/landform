# Scenery

Use `LandformScenery` to make a land look like open country in a running scene. It grows a meadow with flowers around the camera, paints the ground under it, and lights the sky for the hour, the season and the weather. Mist and rain rings lie on the land's water. It is for the eye only: the terrain, collision and `.lfland` file stay unchanged, and no project settings are needed.

![A meadow and a river in a summer morning](scenery.jpg)

## Walk about in the example

1. Make a land. From the repository root, the following command grows the 2 km valley of the picture.

   ```sh
   cargo run --locked --release -p landform_cli -- land new --drawing drawings/valley --seed 11 --out target/valley.lfland
   ```

2. Copy the file into your project and copy `res://addons/landform/examples/living_valley.tscn` to a scene of your own. Assign the land to the **Land File** property of its **LandView** node.
3. Run the scene. W, A, S and D walk, Shift runs, the right mouse button held turns the head, and the wheel raises the eye. The sliders set the hour, the season and the weather. H hides them.

To open it with **Walk from here**, set the project setting `landform/walk_preview_scene` to that scene.

## Dress your own land

Add `res://addons/landform/scenery/landform_scenery.tscn` to a scene that holds a land view, and set its **View**. The scenery dresses the land whenever the view shows one. Set the hour and the weather from the game's own clock as they change.

```gdscript
@onready var scenery: LandformScenery = $LandformScenery

func _on_weather_changed() -> void:
    scenery.hour = 6.5
    scenery.season = 2.2
    scenery.rain = 0.4
    scenery.wetness = 0.8
    scenery.wind_speed = 6.0
```

- `season` runs from 0 at the spring equinox through 1 at midsummer, 2 and 3 to 4. Each flower has its own weeks, and the grass comes into seed and withers.
- `wetness` darkens the grass and the ground and fills hollows in bare soil. It is apart from `rain` because a land stays wet after a shower.
- `mist` is how much lies on the water. A cold, still dawn after a warm day is the time for it.
- `lights_sky`, `grows_meadow` and `paints_ground` turn parts off when the scene starts. Turn `lights_sky` off in a project that has its own sky and sun.

For clearer water, assign `res://addons/landform/water/clear_water_look.tres` to the **Water Look** of the land view. A land view without one keeps the look it had.

## Trees, fields and camps

Landform draws no trees. Tell the scenery where yours stand with a map over the same square as the land, 0 for open sky to 1 under a crown. Grass grows thin there, ferns come up, old leaves cover the ground, and the picture brightens a little when the camera is in the shade.

```gdscript
scenery.set_canopy(canopy_texture)
scenery.meadow().set_cleared(fields_texture)
scenery.meadow().set_clearings(PackedVector3Array([Vector3(12.0, -40.0, 1.5)]))
```

`set_cleared` takes a map of ground where nothing grows, 1 for bare. `set_clearings` takes round spots, each the x and z of its centre and its radius in metres. The 32 nearest to the camera are shown.

What grows on each ground material, how tall, and in which colours is a `LandformMeadowLook`, assigned to **Meadow Look**. The plants cannot be picked or saved. Use [Persistent vegetation](vegetation.md) for those a player can touch.

## Use the parts alone

`LandformMeadow`, `LandformGroundCover`, `LandformSky`, `LandformWaterMist` and `LandformRain` each work without the others. `LandformWater.set_rain` draws rain rings within 24 m of the camera.

## Cost

A frame of the example at 1920 × 1080 with 2x MSAA takes about 3.5 to 5.1 ms of GPU time on an RTX 4060 Ti. The meadow draws plants out to 125 m and the ground takes over their colour beyond. For shadows, set `rendering/lights_and_shadows/directional_shadow/size` to 2048: the sun's shadows reach 140 m, and a larger map costs more without a visible gain.

The ground cover adds its lines to the shader override of the land view's Terrain3D material. It was written against Terrain3D 1.1.0. If another version's shader lacks the lines it looks for, the ground keeps Terrain3D's own look and `ground_reason` says so.

## Run the tests

Import the updated addon into a Godot project with Terrain3D installed. From this repository in PowerShell, run the following command with the project path set to that installation and a land with water copied into it.

```powershell
godot --headless --path C:/path/to/project --script "$PWD/tools/test_scenery.gd" -- res://lands/valley.lfland
```

The suite checks the sun's path, the clearings, the values handed to each part, and that a land can be dressed before or after its view is ready.

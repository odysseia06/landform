# Surface compaction

Use `LandformSurfaceCompaction` for terrain where repeated contact changes how the ground behaves. For example, a game can sample a snow trail before a step, adjust movement, then press the ground on contact. The same field works with a headless simulation. Use [surface marks](surface-marks.md) separately to draw footprints. Neither layer modifies terrain heights, collisions or land files.

## Record and sample

Create one field per ground surface. All locations are in world metres. Sampling interpolates in XZ, so levels that overlap vertically need separate fields.

```gdscript
var tracks := LandformSurfaceCompaction.new(0.25, 16384)

func land_foot(at: Vector3) -> float:
    var previous := tracks.sample(at)
    tracks.press(at, 0.42, 0.4)
    return previous
```

`sample` ranges from zero on untouched ground to one at full compaction. A press closes a fraction of the remaining gap to one. With strength 0.4, two full contacts at a grid point give 0.64. Strength tapers linearly across the outermost grid spacing of the circle. Four neighbouring grid values contribute to a bilinear sample, so the peak between grid points can be lower.

Choose spacing small enough to resolve the footprint. The default spacing is 0.25 m. The constructor clamps spacing to 0.01–1,000 m and capacity to 1–1,048,576 samples. A radius from one through 16 grid spacings and a strength in (0, 1] are accepted. `press` returns false for invalid input. Samples outside the supported coordinate range or with nonfinite inputs read as zero.

## Recovery

Call these methods on your simulation clock. Each update subtracts an amount and frees samples that reach zero. Keep callbacks free of side effects and return nonnegative multipliers. A multiplier of zero preserves that location.

```gdscript
func settle(elapsed_hours: float) -> void:
    tracks.recover(elapsed_hours / 48.0)

func recover_locally(elapsed_hours: float) -> void:
    tracks.recover(elapsed_hours / 48.0, func(at: Vector3) -> float:
        return 0.5 if at.x < 0.0 else 1.0)

func recover_by_elevation(elapsed_hours: float) -> void:
    tracks.recover_by_height(elapsed_hours / 48.0, 1.0, func(height: float) -> float:
        return 0.5 if height > 500.0 else 1.0)
```

Choose one update for each interval. Local recovery uses the grid XZ location and the height of the last press there. Elevation recovery rounds that height to the nearest multiple of the band size in metres and calls the function once per occupied band. The minimum band size is 0.01 m.

## Lifetime and saves

By default the field retains up to 32,768 active grid samples. `count()` reports the number of active grid samples. Budget for the whole footprint. At capacity, new samples evict the least recently pressed ones. Reading a sample never refreshes it. Sampling has constant cost, pressing visits the footprint and recovery visits all active samples. Run recovery at a coarser interval than rendering for dense fields.

Store `save_state()` with the corresponding land identity using Godot value serialization. Restore into a field with identical spacing and enough capacity. Use the same capacity to reproduce future evictions. `accepts_state(data)` validates the version, spacing, count, unique coordinates, heights and compaction values. `load_state(data)` returns false and leaves the field intact if validation fails. Call `clear()` when changing lands.

## Verification

After importing the addon, run these checks from the Landform repository in PowerShell with your own project path.

```powershell
godot --headless --path C:/path/to/project --script "$PWD/tools/test_surface_compaction.gd"
godot --headless --path C:/path/to/project --script "$PWD/tools/test_surface_marks.gd"
```

class_name LandformMeadowLook
extends Resource
## What grows on a land's ground and in which colours. LandformMeadow reads it when it shows a world.

## For each of the land's ground materials: the share of spots with a clump of grass, how dry the grass is (0 green,
## 1 straw), and how tall, as a multiple of `blade_height_m`. A material left out grows nothing.
@export var cover: Dictionary[String, Vector3] = {
	"meadow_grass": Vector3(1.0, 0.16, 1.0),
	"dry_grass": Vector3(0.86, 0.74, 1.2),
	"bare_soil": Vector3(0.12, 0.5, 0.7),
	"rock": Vector3(0.04, 0.4, 0.6),
	"scree": Vector3(0.02, 0.4, 0.6),
	"wet_ground": Vector3(0.9, 0.05, 1.8),
}
## Height of ordinary meadow grass.
@export_range(0.05, 2.0, 0.01, "suffix:m") var blade_height_m := 0.46
## Whether flowers grow among the grass, and ferns under trees.
@export var flowers := true
@export_group("Colours")
## Green grass and dry grass, at the foot of a blade and at its tip.
@export var lush_root := Color(0.15, 0.2, 0.08)
@export var lush_tip := Color(0.4, 0.5, 0.22)
@export var dry_root := Color(0.33, 0.28, 0.17)
@export var dry_tip := Color(0.67, 0.6, 0.41)

class_name LandformGroundCover
extends RefCounted
## The ground of a land as its meadow, its trees and the rain leave it, painted by Terrain3D's own shader: dark between
## the blades near by, the meadow's own colour where the grass is too far off to be drawn, old leaves under the crowns,
## and wet after rain, with pools in bare hollows. For the eye only; LandformScenery paints it.
##
## It adds its lines to the shader override of the Terrain3D material (paint() turns the override on), so whatever else a
## project writes into that shader stays. It was written against the shader that Terrain3D 1.1.0 makes: where that lacks
## the lines looked for, paint() says so and leaves the ground alone.

const UNIFORMS := """
#include "res://addons/landform/scenery/sward.gdshaderinc"
// How wet the ground is, 0 dry to 1 soaked.
uniform float landform_wetness : hint_range(0.0, 1.0) = 0.0;
// Beyond this far from the eye no grass is drawn, m.
uniform float landform_grass_to = 125.0;
"""
const FRAGMENT := """
	{
		vec2 spot = v_vertex.xz;
		vec2 wobble = vec2(patches(spot * 0.8), patches(spot * 0.8 + 53.1)) - 0.5;
		wobble += 0.6 * (vec2(patches(spot * 3.1), patches(spot * 3.1 + 21.7)) - 0.5);
		Sward sward = sward_between(spot, wobble * 4.0);
		float level = smoothstep(0.55, 0.85, w_normal.y);
		// Moss and turf between the blades are never as bright a green as in their pictures.
		float most = max(ALBEDO.r, max(ALBEDO.g, ALBEDO.b));
		float vivid = (most - min(ALBEDO.r, min(ALBEDO.g, ALBEDO.b))) / max(most, 0.001);
		ALBEDO = mix(vec3(dot(ALBEDO, vec3(0.3, 0.6, 0.1))), ALBEDO, min(1.0, 0.45 / max(vivid, 0.001)));
		// Twigs and last year's leaves lie under the crowns, light and dark as the ground is.
		float under = sward.shaded * level * smoothstep(0.15, 0.6, 0.35 + 0.65 * patches(spot * 0.35) + 0.4 * wobble.x);
		// Crumbs and stalks close by, for ground whose texture is plain.
		float away = distance(v_vertex, CAMERA_POSITION_WORLD);
		float crumbs = mix(0.45 + 0.7 * patches(spot * 19.0) + 0.45 * patches(spot * 57.0 + 11.3), 1.0, smoothstep(3.0, 16.0, away));
		float grain = dot(ALBEDO, vec3(0.3, 0.6, 0.1)) * crumbs;
		ALBEDO *= mix(1.0, crumbs, 0.45);
		vec3 floor_colour = mix(vec3(0.05, 0.045, 0.034), vec3(0.085, 0.068, 0.048), patches(spot * 1.7)) * clamp(grain * 6.0, 0.35, 1.8);
		ALBEDO = mix(ALBEDO, floor_colour, under * 0.86);
		// Little light comes down between the blades; from afar their tips hide the ground.
		float gone = smoothstep(landform_grass_to * 0.2, landform_grass_to * 0.75, away);
		// Old growth covers the ground under the crowns too, where few blades stand.
		float cover = clamp(sward.thick / mix(1.0, under_trees, sward.shaded), 0.0, 1.0) * level;
		// Dead blades lie between the living ones, light and dark as the soil is.
		vec3 litter = mix(vec3(0.034, 0.038, 0.02), vec3(0.075, 0.062, 0.04), clamp(sward.dry + 0.1, 0.0, 1.0)) * clamp(grain * 6.0, 0.25, 1.8);
		ALBEDO = mix(ALBEDO, litter, cover * (1.0 - gone) * 0.9);
		vec3 meadow = sward_colour(clamp(sward.dry + 0.08, 0.0, 1.0), 0.66) * (0.8 + 0.2 * patches(spot * 0.6));
		ALBEDO = mix(ALBEDO, meadow, cover * gone * 0.9);
		// Blades hide the ground's shine and crumbs break it up. Bare of a normal texture it would mirror a low sun whole.
		SPECULAR *= mix(0.35, 0.08, cover);
		// Rain darkens the ground and lies in the hollows of bare soil.
		if (landform_wetness > 0.0) {
			float bare = (1.0 - cover) * smoothstep(0.93, 0.99, w_normal.y);
			float pool = bare * smoothstep(0.62, 0.78, patches(spot * 0.55 + 7.3) * 0.75 + patches(spot * 2.3) * 0.25) * smoothstep(0.55, 1.0, landform_wetness);
			ALBEDO *= 1.0 - landform_wetness * mix(0.42, 0.25, cover);
			ROUGHNESS = mix(ROUGHNESS * (1.0 - 0.42 * landform_wetness), 0.05, pool);
			SPECULAR = mix(mix(SPECULAR, 0.3 * (1.0 - 0.85 * cover), landform_wetness * 0.6), 0.5, pool);
			NORMAL_MAP_DEPTH *= 1.0 - 0.95 * pool;
		}
	}
"""
const START := "void fragment() {"
const SURFACE := "AO_LIGHT_AFFECT = mat.ao_affect;"
## What paint() answers for a shader without those two.
const NO_SURFACE := "The terrain's shader lacks the lines the ground cover is added at, so the ground stays as Terrain3D paints it."

var _material: Terrain3DMaterial


## Paint the ground this material draws to agree with a meadow. Returns "", or why the ground stays as it was. Call it
## again when the terrain is given another material or the meadow another world.
func paint(material: Terrain3DMaterial, meadow: LandformMeadow) -> String:
	_material = null
	material.shader_override_enabled = true
	var shader := material.shader_override
	if shader == null or not shader.code.contains(START) or not shader.code.contains(SURFACE):
		return NO_SURFACE
	if not shader.code.contains(UNIFORMS):
		shader.code = shader.code.replace(START, UNIFORMS + START).replace(SURFACE, SURFACE + FRAGMENT)
	_material = material
	var maps := meadow.sward_maps()
	for map: StringName in maps:
		_material.set_shader_param(map, maps[map])
	_material.set_shader_param(&"landform_grass_to", LandformMeadow.reach_m())
	return ""


## The season's hold on the grass (LandformMeadow.withered) and how wet the ground is, 0 dry to 1 soaked.
func set_state(withered: float, wetness: float) -> void:
	if _material:
		_material.set_shader_param(&"withered", withered)
		_material.set_shader_param(&"landform_wetness", clampf(wetness, 0.0, 1.0))

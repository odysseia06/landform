// Where the small plants of a Landform land stand, and what clears them: water and whatever the game clears. Shared by
// the grass (meadow_grass.gdshader) and the flowers and ferns (meadow_plants.gdshader). Include sward.gdshaderinc first.

// The land: heights in metres and metres of water, laid out as the maps of the sward are.
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D water_map : filter_nearest, repeat_disable;
// Ground the game has cleared, over the same square as the land: 0 as it grows to 1 bare.
uniform sampler2D cleared_map : hint_default_black, filter_linear, repeat_disable;

// Round spots where nothing stands: x and z of each, and how far around it the ground is bare, m. The plants come back
// over half a metre beyond that.
uniform vec3 clearings[32];
uniform int clearing_count = 0;

// 1 where a plant may stand, 0 where it may not, and between them how much of it is left. `grown` is the plant's own
// random number.
float left_standing(vec2 at, vec2 uv, float grown) {
	float on_land = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	float left = on_land * step(textureLod(water_map, uv, 0.0).r, 0.0);
	if (left <= 0.0) {
		return 0.0;
	}
	left *= 1.0 - smoothstep(0.02, 0.48 + 0.32 * grown, textureLod(cleared_map, uv, 0.0).r);
	for (int spot = 0; spot < clearing_count; spot++) {
		left *= smoothstep(clearings[spot].z, clearings[spot].z + 0.5, distance(at, clearings[spot].xy));
	}
	return left;
}

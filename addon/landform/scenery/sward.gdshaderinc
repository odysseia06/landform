// What grows on each spot of a Landform land, shared by the grass, the meadow's flowers and ferns
// and the ground under them, so that all of them agree on where the meadow ends and what colour it
// is. LandformMeadow hands over the maps and its look the colours.

// The ground map: red the strongest material's index, green the second's, blue the second's share.
// Cell (x, z) of the maps is the spot (x - land_size / 2, z - land_size / 2).
uniform sampler2D ground_map : filter_nearest, repeat_disable;
uniform sampler2D vigour_map : filter_linear, repeat_disable;
// The ground under the crowns of trees, 0 open sky to 1 under a crown, over the same square as
// the land: grass grows thin and short there.
uniform sampler2D canopy_map : hint_default_black, filter_linear, repeat_disable;
uniform float under_trees : hint_range(0.0, 1.0) = 0.3;
uniform float land_size = 2048.0;
// For each ground material, by its index in the ground map: the share of spots that grow a clump,
// how dry the grass is (0 green, 1 straw), and how tall it grows as a multiple of the look's blade_height.
uniform float thickness[8];
uniform float dryness[8];
uniform float tallness[8];
// How far the year has browned the grass: 0 in summer, about a half in the depth of winter.
uniform float withered : hint_range(0.0, 1.0) = 0.0;

uniform vec3 lush_root : source_color = vec3(0.15, 0.2, 0.08);
uniform vec3 lush_tip : source_color = vec3(0.4, 0.5, 0.22);
uniform vec3 dry_root : source_color = vec3(0.33, 0.28, 0.17);
uniform vec3 dry_tip : source_color = vec3(0.67, 0.6, 0.41);

struct Sward {
	// The share of spots with a clump, its height against ordinary meadow grass, how dry it is,
	// and how much of the sky crowns take from it.
	float thick;
	float tall;
	float dry;
	float shaded;
};

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Soft patches about a metre across, 0 to 1; scale the place for larger ones.
float patches(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = p - cell;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
			mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

vec2 land_uv(vec2 at) {
	return (at + 0.5 * land_size + 0.5) / land_size;
}

// How thick, how tall and how dry the ground of one cell grows it.
vec3 ground_growth(vec2 uv) {
	vec3 ground = textureLod(ground_map, uv, 0.0).rgb;
	int first = int(ground.r * 255.0 + 0.5);
	int second = int(ground.g * 255.0 + 0.5);
	return mix(vec3(thickness[first], tallness[first], dryness[first]),
			vec3(thickness[second], tallness[second], dryness[second]), ground.b);
}

// What such ground grows at a place, with the vigour, the drifts, the year and the crowns there.
Sward sward_on(vec3 growth, vec2 at) {
	float vigour = textureLod(vigour_map, land_uv(at), 0.0).r;
	// Broad drifts of taller, thinner and drier growth, as no meadow is one even height.
	float drift = patches(at * 0.045) * 0.65 + patches(at * 0.19 + 31.7) * 0.35 - 0.5;
	Sward here;
	here.thick = growth.x * mix(0.7, 1.0, vigour);
	here.tall = growth.y * mix(0.8, 1.15, vigour) * (1.0 + 0.7 * drift);
	here.dry = growth.z + (0.5 - vigour) * 0.35 + 0.42 * drift + withered;
	here.shaded = textureLod(canopy_map, (at + 0.5 * land_size) / land_size, 0.0).r;
	here.thick *= mix(1.0, under_trees, here.shaded);
	here.tall *= mix(1.0, 0.75, here.shaded);
	return here;
}

// What grows at a place. `aside` moves the look at the ground map only: a clump that looks a step
// or two aside, each its own way, blends one kind of ground into the next.
Sward sward_at(vec2 at, vec2 aside) {
	return sward_on(ground_growth(land_uv(at + aside)), at);
}

// The same for the ground between the clumps, which has no steps to hide an edge: the four cells
// around the place, each by how near it is.
Sward sward_between(vec2 at, vec2 aside) {
	vec2 place = at + aside + 0.5 * land_size;
	vec2 cell = floor(place);
	vec2 along = place - cell;
	vec2 uv = (cell + 0.5) / land_size;
	vec2 next = vec2(1.0 / land_size, 0.0);
	return sward_on(mix(mix(ground_growth(uv), ground_growth(uv + next.xy), along.x),
			mix(ground_growth(uv + next.yx), ground_growth(uv + next.xx), along.x), along.y), at);
}

// The colour of grass this dry at a height of the blade, 0 at its foot to 1 at its tip.
vec3 sward_colour(float dry, float along) {
	return mix(mix(lush_root, dry_root, dry), mix(lush_tip, dry_tip, dry), along);
}

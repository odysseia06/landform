// The grass of a Landform land. LandformMeadow lays a square grid of clumps around the camera and moves it in whole steps
// of the grid, so every clump of the grid stands for one fixed spot of the land. This shader finds what grows on that
// spot: it reads the land's ground map, vigour and water there, stands the clump on the land's height, and gives it its
// size, turn and colour from the spot's own random numbers. A spot where nothing grows, or outside this ring's reach,
// gets a clump of no size.
shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;

// The way the wind blows, radians (0 towards +x, a quarter turn towards +z), and how hard: 0 still air, 1 a strong wind.
uniform float wind_angle = 0.0;
uniform float wind_strength = 0.2;
// How wet the land is, 0 dry to 1 soaked.
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

#include "res://addons/landform/scenery/sward.gdshaderinc"
#include "res://addons/landform/scenery/growth.gdshaderinc"

// This ring: metres between clumps, and the distances from the camera between which it is drawn.
// It grows out of the ground over the last `band` metres before `inner` and sinks back over the
// last `band` metres before `outer`, where the next ring takes over.
uniform float spacing = 0.25;
uniform float inner = 0.0;
uniform float outer = 18.0;
uniform float band = 5.0;

// Height of a clump of ordinary meadow grass, m.
uniform float blade_height = 0.46;
// Half the width of a blade at its foot, m, and the least it may look at a distance, m for each
// metre away: thinner than about a pixel, a far blade would only flicker. `broad` widens the
// blades of a ring that has fewer of them.
uniform float blade_half_width = 0.0042;
uniform float least_half_width = 0.00085;
uniform float broad = 1.0;
// The share of clumps that carry seed heads.
uniform float heading : hint_range(0.0, 1.0) = 0.0;
// How far a strong wind pushes a blade's tip, as a share of the blade's height.
uniform float wind_push : hint_range(0.0, 2.0) = 0.8;

varying float along;
varying float dry;
varying float shade;
// 0 for a blade, 1 for the head of a stalk.
varying float head;
// How far the clump has melted into the field, 0 near by to 1 far off.
varying float blend;

void vertex() {
	// The spot this clump stands for, and its own random numbers.
	vec2 cell = floor(MODEL_MATRIX[3].xz / spacing + 0.5);
	shade = hash(cell + 7.7);
	vec2 at = (cell + vec2(hash(cell), hash(cell + 31.7)) - 0.5) * spacing;

	// This ring's reach: each clump comes up at its own distance within the band.
	float away = distance(at, CAMERA_POSITION_WORLD.xz);
	float reach = 1.0 - smoothstep(outer - band, outer, away);
	if (inner > 0.0) {
		reach *= smoothstep(inner - band, inner, away);
	}
	float own = hash(cell + 151.3) * 0.7;
	float size = smoothstep(own, own + 0.3, reach);

	along = UV.y;
	head = COLOR.b;
	dry = 0.0;
	blend = 0.0;
	// A clump without size is drawn as a single point; nothing more is looked up for it.
	vec3 point = VERTEX;
	VERTEX = vec3(0.0);
	Sward here;
	if (size > 0.0) {
		// What grows there.
		vec2 aside = vec2(hash(cell + 77.1), hash(cell + 19.3)) - 0.5;
		here = sward_at(at, aside * 5.0);
		size *= step(hash(cell + 57.3), here.thick);
		// Stalks stand only where this clump has come into seed, and not under trees.
		size *= 1.0 - COLOR.g * step(heading * (1.0 - 0.9 * here.shaded), hash(cell + 11.9 + COLOR.r));
	}
	if (size > 0.0) {
		vec2 uv = land_uv(at);
		float turn = hash(cell + 113.9) * 6.2832;
		float grown = hash(cell + 91.1);
		size *= left_standing(at, uv, grown) * blade_height * here.tall * mix(0.7, 1.3, grown);
		// Tall growth bends aside for the eye that walks through it, or it would fill the view.
		size = min(size, 0.32 + 0.3 * away);
		float height = textureLod(height_map, uv, 0.0).r;
		// No two clumps are quite the same green, nor two blades of a clump.
		dry = clamp(here.dry + (hash(cell + 201.7) - 0.4) * 0.3 + (COLOR.r - 0.4) * 0.45, 0.0, 1.0);

		// The clump, turned about its foot and grown to its size. Each blade is a line that is
		// given its width here, by how far away it is.
		float c = cos(turn);
		float s = sin(turn);
		vec3 blade = vec3(point.x * c - point.z * s, point.y, point.x * s + point.z * c) * size;
		float half_width = max(blade_half_width, least_half_width * away) * broad * step(0.0001, size);
		vec2 side = UV2 * half_width;
		blade.xz += vec2(side.x * c - side.y * s, side.x * s + side.y * c);
		// Rounded across the blade, so that its two halves catch the light differently.
		vec3 lit = NORMAL + vec3(UV2.x, 0.0, UV2.y) * 0.45;
		vec3 normal = vec3(lit.x * c - lit.z * s, lit.y, lit.x * s + lit.z * c);

		// The wind leans it and rolls over the field in waves, the tip moving most.
		vec2 wind = vec2(cos(wind_angle), sin(wind_angle));
		float wave = 0.6 + 0.4 * sin(TIME * 1.1 - dot(at, wind) * 0.3 + shade * 2.0);
		float flutter = 0.2 * sin(TIME * 3.3 + shade * 6.2832 + at.x * 1.7);
		float push = wind_strength * (wave + flutter) * wind_push * UV.y * UV.y * size;
		blade.xz += wind * push;
		blade.y -= 0.3 * push * UV.y;

		vec3 world = vec3(at.x, height - 0.03, at.y) + blade;
		// From afar a field is one colour, not the light and dark of its tufts.
		blend = smoothstep(16.0, 62.0, away);
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
		NORMAL = normalize(mat3(VIEW_MATRIX) * mix(normal, vec3(0.0, 1.0, 0.0), 0.7 * blend));
	}
}

void fragment() {
	vec3 tip = sward_colour(dry, 1.0);
	vec3 colour = sward_colour(dry, mix(smoothstep(0.0, 0.95, along), 0.66, 0.85 * blend)) * mix(0.84 + 0.32 * shade, 0.92, blend);
	// Seed heads ripen from a dull purple to straw.
	colour = mix(colour, mix(vec3(0.24, 0.15, 0.12), vec3(0.47, 0.36, 0.2), shade), head * (1.0 - 0.7 * blend));
	ALBEDO = colour * (1.0 - 0.14 * wetness);
	// Both faces of a blade are lit as the top of the grass, not as its dark inside.
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ROUGHNESS = mix(0.72, 0.56, wetness);
	SPECULAR = mix(0.22, 0.32, wetness) * (1.0 - 0.8 * blend);
	// Little of the sky reaches the foot of a blade among its neighbours.
	AO = mix(mix(0.42, 1.0, smoothstep(0.0, 0.7, along)), 0.95, blend);
	AO_LIGHT_AFFECT = 0.35;
	BACKLIGHT = tip * (0.45 * along) * (1.0 - head) * (1.0 - 0.6 * blend);
}

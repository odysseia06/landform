// The flowers of the meadow and the ferns of the woods. plant_drift.gd gives each plant its place; this shader stands it
// on the land, gives it its size and turn from the place's own random numbers, and clears it where the grass is cleared.
// Each kind flowers in its season.
shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;

uniform float wind_angle = 0.0;
uniform float wind_strength = 0.2;

#include "res://addons/landform/scenery/sward.gdshaderinc"
#include "res://addons/landform/scenery/growth.gdshaderinc"

// How far off the plants are drawn, and over how far they come up, m.
uniform float outer = 34.0;
uniform float band = 6.0;
// How much shade it stands in, from and to, and how tall it grows, m, from and to.
uniform vec2 shade_between = vec2(-1.0, 0.4);
uniform vec2 heights = vec2(0.5, 0.7);
// How much of it is in flower, or for a fern how much of it is up, and how brown it has turned.
uniform float bloom : hint_range(0.0, 1.0) = 1.0;
uniform float browned : hint_range(0.0, 1.0) = 0.0;

varying vec3 paint;
varying float along;

void vertex() {
	vec2 at = MODEL_MATRIX[3].xz;
	vec2 key = floor(at * 8.0);
	float turn = hash(key + 113.9) * 6.2832;
	float grown = hash(key + 91.1);
	vec2 uv = land_uv(at);
	float shaded = textureLod(canopy_map, (at + 0.5 * land_size) / land_size, 0.0).r;
	float size = step(shade_between.x, shaded) * step(shaded, shade_between.y) * step(hash(key + 23.9), bloom);

	float away = distance(at, CAMERA_POSITION_WORLD.xz);
	float own = hash(key + 151.3) * 0.7;
	size *= smoothstep(own, own + 0.3, 1.0 - smoothstep(outer - band, outer, away));
	if (size > 0.0) {
		size *= left_standing(at, uv, grown) * min(mix(heights.x, heights.y, grown), 0.35 + 0.4 * away);
	}
	float height = textureLod(height_map, uv, 0.0).r;

	float c = cos(turn);
	float s = sin(turn);
	vec3 plant = vec3(VERTEX.x * c - VERTEX.z * s, VERTEX.y, VERTEX.x * s + VERTEX.z * c) * size;
	vec3 normal = vec3(NORMAL.x * c - NORMAL.z * s, NORMAL.y, NORMAL.x * s + NORMAL.z * c);
	vec2 wind = vec2(cos(wind_angle), sin(wind_angle));
	float sway = 0.6 + 0.4 * sin(TIME * 1.1 - dot(at, wind) * 0.3 + grown * 2.0) + 0.25 * sin(TIME * 3.1 + grown * 6.2832);
	float push = wind_strength * sway * 0.5 * UV.y * UV.y * size;
	plant.xz += wind * push;
	plant.y -= 0.3 * push * UV.y;

	along = UV.y;
	paint = COLOR.rgb * (0.86 + 0.28 * hash(key + 7.7));
	// Leaves turn with the year; petals keep their colour while they last.
	paint = mix(paint, dot(paint, vec3(0.35, 0.5, 0.15)) * vec3(1.55, 0.92, 0.42), browned * COLOR.a);
	VERTEX = (VIEW_MATRIX * vec4(vec3(at.x, height - 0.02, at.y) + plant, 1.0)).xyz;
	NORMAL = normalize(mat3(VIEW_MATRIX) * normal);
}

void fragment() {
	ALBEDO = paint;
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ROUGHNESS = 0.75;
	SPECULAR = 0.2;
	AO = mix(0.5, 1.0, smoothstep(0.0, 0.6, along));
	AO_LIGHT_AFFECT = 0.3;
	BACKLIGHT = paint * 0.4;
}

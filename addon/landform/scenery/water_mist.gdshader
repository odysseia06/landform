// Mist standing on the water: sheets of the water's own mesh lifted one above another, torn by
// drifting noise. The more level the eye looks through a sheet, the more mist its ray crosses, so
// it thickens towards the far shore and hardly shows under the feet. LandformWaterMist
// sets how much there is.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled, shadows_disabled, diffuse_lambert_wrap, vertex_lighting;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D pattern : repeat_enable, filter_linear_mipmap;
// How thick the mist is, 0 none, and how far the wind has carried it, m.
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform vec2 drift = vec2(0.0);
// How far this sheet stands above the water, m, and its share of the mist: less higher up.
instance uniform float lift = 0.4;
instance uniform float share = 1.0;

varying float over_water;
varying vec2 at;

void vertex() {
	// A water with a river stage is a mesh of its highest level; the mist lies over the ordinary one.
	VERTEX.y += lift - CUSTOM1.x;
	over_water = smoothstep(0.05, 0.5, CUSTOM0.z - CUSTOM1.x);
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float wisps = texture(pattern, (at + drift) / 38.0 + lift * 0.31).r;
	wisps = wisps * 0.6 + texture(pattern, (at + drift * 1.7) / 13.0 - lift * 0.17).r * 0.4;
	float thick = strength * share * over_water * smoothstep(0.32, 0.72, wisps);
	vec3 up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	float level = max(abs(dot(VIEW, up)), 0.05);
	float alpha = 1.0 - exp(-thick * 0.055 / level);
	// No hard line where the sheet meets the bank or a trunk, nor where it meets the eye.
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth_texture, SCREEN_UV, 0.0).r, 1.0);
	float room = VERTEX.z - behind.z / behind.w;
	alpha *= smoothstep(0.0, 1.8, room) * smoothstep(0.8, 6.0, -VERTEX.z);
	ALBEDO = vec3(0.86, 0.89, 0.92);
	ALPHA = alpha * 0.85;
}

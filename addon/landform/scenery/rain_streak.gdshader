// A falling drop as the eye has it: a thin streak along its way that turns to face the eye, soft at
// both ends. Streaks far off are drawn no thinner than a pixel, and fainter by as much.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, skip_vertex_transform;

// The light in the rain, and how much of a near streak shows.
uniform vec3 colour : source_color = vec3(0.8, 0.86, 0.92);
uniform float strength : hint_range(0.0, 1.0) = 0.3;
// Half a drop's width, m, and the least it is drawn at, m for each metre away.
uniform float half_width = 0.0011;
uniform float least_half_width = 0.0006;
// Nothing is drawn nearer than this, m: a roof keeps the rain off the eye under it.
uniform float clear_to = 0.7;

varying float shown;

void vertex() {
	vec3 middle = MODEL_MATRIX[3].xyz;
	vec3 along = MODEL_MATRIX[1].xyz;
	vec3 to_eye = CAMERA_POSITION_WORLD - middle;
	float away = length(to_eye);
	vec3 side = normalize(cross(along, to_eye) + vec3(0.00001, 0.0, 0.0));
	float wide = max(half_width, least_half_width * away);
	shown = half_width / wide * smoothstep(clear_to, clear_to + 1.4, away);
	vec3 world = middle + along * VERTEX.y + side * wide * sign(VERTEX.x);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
}

void fragment() {
	float ends = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.75, UV.y);
	ALBEDO = colour;
	ALPHA = strength * shown * ends;
}

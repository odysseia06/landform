// The sky over a land: a clear-air gradient that follows the sun through day, dusk and night, the sun and the moon as
// discs with their glow, stars, and heaps of drifting cloud whose cover the weather sets. LandformSky gives it the sun,
// the moon and the weather; nothing here reads a clock.
//
// The cloud is a slab with flat bases and rounded tops. The eye's ray is followed through it in a
// few steps, at half the picture's resolution, which soft cloud does not show. The light the sky
// gives the land takes the cloud from a single step.
shader_type sky;
render_mode use_half_res_pass;

// Unit vectors from the ground towards the sun and the moon.
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_direction = vec3(0.0, -1.0, 0.0);
// Share of the sky under cloud, and how heavy with rain the cloud is: 0 fair, 1 a downpour.
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.2;
uniform float rain_weight : hint_range(0.0, 1.0) = 0.0;
// How far the wind has carried the cloud, in turns of the cloud pattern.
uniform vec2 cloud_drift = vec2(0.0);
// Broad soft shapes, and round cells for the billows.
uniform sampler2D cloud_pattern : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cloud_billows : filter_linear_mipmap_anisotropic, repeat_enable;

group_uniforms clear_air;
uniform vec3 day_zenith : source_color = vec3(0.21, 0.4, 0.7);
uniform vec3 day_horizon : source_color = vec3(0.76, 0.84, 0.91);
uniform vec3 dusk_zenith : source_color = vec3(0.25, 0.36, 0.52);
uniform vec3 dusk_horizon : source_color = vec3(0.95, 0.68, 0.45);
uniform vec3 night_zenith : source_color = vec3(0.055, 0.075, 0.13);
uniform vec3 night_horizon : source_color = vec3(0.12, 0.15, 0.21);
// What the sky's lower half shows, for the light it throws back up at the land.
uniform vec3 ground_color : source_color = vec3(0.2, 0.22, 0.14);
// How fast the sky pales from the zenith to the horizon: higher keeps the blue lower down.
uniform float horizon_power : hint_range(1.0, 8.0) = 3.2;
uniform float energy : hint_range(0.0, 4.0) = 1.0;

group_uniforms sun_and_moon;
// Half the width of the sun and the moon as drawn, radians: the real ones are 0.0047.
uniform float sun_size : hint_range(0.002, 0.05) = 0.011;
uniform float moon_size : hint_range(0.002, 0.05) = 0.014;
uniform float sun_disc_energy : hint_range(0.0, 100.0) = 30.0;
uniform vec3 moon_color : source_color = vec3(0.86, 0.9, 1.0);

group_uniforms clouds;
// Turns of the cloud pattern across the sky, and how far towards the horizon the layer is drawn.
uniform float cloud_scale : hint_range(0.01, 1.0) = 0.07;
uniform float cloud_softness : hint_range(0.02, 0.6) = 0.1;
// How thick the slab of cloud is against its height above the ground, and how much light it stops.
uniform float cloud_depth : hint_range(0.0, 1.0) = 0.07;
uniform float cloud_murk : hint_range(0.0, 200.0) = 100.0;
uniform vec3 cloud_shade : source_color = vec3(0.48, 0.52, 0.6);
uniform vec3 rain_cloud_shade : source_color = vec3(0.2, 0.21, 0.24);

group_uniforms stars;
uniform float star_density : hint_range(0.0, 0.03) = 0.016;
uniform float star_energy : hint_range(0.0, 10.0) = 3.2;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

// One star at most in each cell of a grid of `cells` laid through the sky's sphere: few bright
// ones, many faint, some warm and some blue.
vec3 stars(vec3 direction, float cells, float share) {
	vec3 at = direction * cells;
	vec3 cell = floor(at);
	float chance = hash(cell);
	if (chance > share) {
		return vec3(0.0);
	}
	vec3 place = vec3(hash(cell + 3.1), hash(cell + 7.7), hash(cell + 13.3)) * 0.6 + 0.2;
	float away = length(fract(at) - place);
	// The rarer the number, the brighter the star.
	float brightness = 0.12 + 0.88 * pow(1.0 - chance / share, 6.0);
	vec3 tone = mix(vec3(1.0, 0.8, 0.62), vec3(0.72, 0.84, 1.0), hash(cell + 21.7));
	return tone * brightness * smoothstep(0.1 + 0.1 * brightness, 0.0, away);
}

// The band of the Milky Way: a soft glow around a great circle, torn by dark lanes.
float milky_way(vec3 direction) {
	const vec3 POLE = vec3(0.48, 0.42, -0.77);
	float off = dot(direction, POLE);
	vec2 along = vec2(atan(dot(direction, vec3(0.85, 0.0, 0.53)), dot(direction, vec3(-0.22, 0.91, 0.36))) * 0.3183, off);
	float patchy = texture(cloud_pattern, along * vec2(1.0, 0.8)).r * 0.6 + texture(cloud_billows, along * vec2(2.0, 1.7)).r * 0.4;
	return exp(-off * off * 26.0) * smoothstep(0.28, 0.75, patchy);
}

// How much cloud there is at a place in the slab, 0 to 1: `at` in turns of the pattern, `up` from
// 0 at the base to 1 at the top. Heaps are widest low down.
float cloud_at(vec2 at, float up, float fine) {
	float shape = texture(cloud_pattern, at).r * 0.66 + (1.0 - texture(cloud_billows, at * 2.7 + up * 0.16).r) * 0.34;
	// The patterns' values crowd around a half, so these ends leave about `cloud_cover` of it.
	float gap = mix(0.72, 0.16, cloud_cover) + 0.3 * up * up * (1.0 - 0.85 * cloud_cover);
	float amount = shape - gap;
	if (fine > 0.0 && amount > -0.05 && amount < 0.25) {
		// Frayed edges, more so towards the top.
		float fray = texture(cloud_billows, at * 9.3 - cloud_drift * 0.6 + up * 0.11).r;
		fray = fray * 0.65 + texture(cloud_pattern, at * 21.0 + up * 0.2).r * 0.35;
		amount -= (fray - 0.36) * 0.2 * fine * (0.6 + 0.6 * up);
	}
	return clamp(amount / cloud_softness, 0.0, 1.0);
}

// The cloud along a direction above the horizon, followed in `steps` steps: in rgb the light it
// sends to the eye, in a how much of the sky behind it hides.
vec4 clouds(vec3 direction, vec3 sun, vec3 sun_colour, vec3 sky_colour, vec3 base_colour, int steps, float start) {
	if (direction.y <= 0.0 || cloud_cover < 0.01) {
		return vec4(0.0);
	}
	// A slab seen from below, bent down a little so that it meets the horizon.
	vec2 way = direction.xz / (direction.y + 0.13) * cloud_scale;
	vec2 sunward = sun.xz / (max(sun.y, 0.0) + 0.35) * cloud_scale * 0.2;
	float towards = max(dot(direction, sun), 0.0);
	// Light goes on forwards through thin cloud: the lining around the sun.
	float forwards = 0.75 + 0.5 * pow(towards, 4.0) + 2.2 * pow(towards, 40.0) + 3.0 * pow(towards, 500.0);
	float through = 1.0;
	vec3 light = vec3(0.0);
	float length_each = 1.0 / float(steps);
	for (int i = 0; i < steps; i++) {
		float up = (float(i) + start) * length_each;
		vec2 at = way * (1.0 + cloud_depth * up) + cloud_drift;
		float amount = cloud_at(at, up, 1.0);
		if (amount <= 0.0) {
			continue;
		}
		// How much cloud the sun's light has crossed to get here.
		float crossed = cloud_at(at + sunward * 0.22, min(up + 0.22, 1.0), 0.0) * 0.45
				+ cloud_at(at + sunward * 0.6, min(up + 0.6, 1.0), 0.0) * 0.55;
		float lit = exp(-crossed * 2.4) * 0.85 + 0.15 * exp(-crossed * 0.6);
		vec3 here = sun_colour * lit * forwards + mix(base_colour, sky_colour, 0.25 + 0.75 * up);
		float stopped = 1.0 - exp(-amount * cloud_murk * cloud_depth * length_each);
		light += here * stopped * through;
		through *= 1.0 - stopped;
		if (through < 0.02) {
			break;
		}
	}
	return vec4(light, 1.0 - through);
}

void sky() {
	vec3 direction = normalize(EYEDIR);
	vec3 sun = normalize(sun_direction);
	vec3 moon = normalize(moon_direction);

	// 0 at night and 1 by day, and 1 only while the sun is near the horizon.
	float day = smoothstep(-0.1, 0.2, sun.y);
	float dusk = smoothstep(-0.2, -0.02, sun.y) * (1.0 - smoothstep(0.04, 0.42, sun.y));
	float sun_up = smoothstep(-0.07, 0.02, sun.y);
	vec3 sun_light = mix(vec3(1.0, 0.5, 0.25), vec3(1.0, 0.95, 0.86), smoothstep(0.0, 0.32, sun.y));

	// Clear air.
	float towards_sun = 0.5 + 0.5 * dot(normalize(direction.xz + vec2(0.0001)), normalize(sun.xz + vec2(0.0001)));
	vec3 zenith = mix(mix(night_zenith, day_zenith, day), dusk_zenith, dusk * 0.6);
	vec3 horizon = mix(mix(night_horizon, day_horizon, day), dusk_horizon, dusk * (0.12 + 0.88 * towards_sun * towards_sun));
	vec3 air = mix(zenith, horizon, pow(1.0 - max(direction.y, 0.0), horizon_power));
	float near_sun = max(dot(direction, sun), 0.0);
	air += sun_light * (pow(near_sun, 6.0) * 0.1 + pow(near_sun, 60.0) * 0.3 + pow(near_sun, 700.0) * 1.6) * sun_up;
	float near_moon = max(dot(direction, moon), 0.0);
	float moon_up = smoothstep(-0.05, 0.05, moon.y) * (1.0 - day);
	air += moon_color * pow(near_moon, 40.0) * 0.03 * moon_up;

	// A heavy sky is grey all over.
	float grey = smoothstep(0.6, 1.0, cloud_cover);
	float daylight = mix(0.05, 1.0, day);
	vec3 overcast = mix(vec3(0.6, 0.64, 0.69), rain_cloud_shade * 2.0, rain_weight) * daylight;

	// What lights the cloud: the sun or the moon, the open sky from above, the land from below.
	vec3 cloud_sun = sun_light * (0.95 * sun_up * (1.0 - 0.8 * grey)) + moon_color * (0.07 * moon_up);
	vec3 cloud_sky = mix(mix(cloud_shade, vec3(0.74, 0.79, 0.86), 0.45), rain_cloud_shade * 1.7, rain_weight) * daylight;
	vec3 cloud_base = mix(cloud_shade, rain_cloud_shade * 1.2, max(rain_weight, grey * 0.35)) * daylight;
	cloud_sky = mix(cloud_sky, cloud_sky * (vec3(0.55) + 0.7 * dusk_horizon), dusk * 0.6);
	cloud_base = mix(cloud_base, cloud_base * (vec3(0.5) + 0.8 * dusk_horizon), dusk * 0.6);

	vec4 cloud;
	if (AT_CUBEMAP_PASS) {
		cloud = clouds(direction, sun_up > 0.0 ? sun : moon, cloud_sun, cloud_sky, cloud_base, 2, 0.4);
	} else if (AT_HALF_RES_PASS) {
		// Each pixel starts at a depth of its own, so that the steps leave no edges.
		float start = 0.36 + 0.28 * fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		cloud = clouds(direction, sun_up > 0.0 ? sun : moon, cloud_sun, cloud_sky, cloud_base, 12, start);
	} else {
		cloud = HALF_RES_COLOR;
	}
	if (AT_HALF_RES_PASS) {
		COLOR = cloud.rgb;
		ALPHA = cloud.a;
	} else {
		// Cloud far off pales into the haze over the horizon.
		float near = smoothstep(0.0, 0.2, direction.y);
		air = mix(air, overcast, grey * 0.9);
		vec3 color = air;
		if (!AT_CUBEMAP_PASS) {
			// The discs and the stars, which the land's light has no use for.
			float clear = (1.0 - cloud.a) * (1.0 - grey);
			float dark = (1.0 - day) * smoothstep(-0.02, 0.25, direction.y);
			if (dark > 0.0) {
				float moonless = 1.0 - 0.6 * moon_up;
				color += (stars(direction, 170.0, star_density) + 0.45 * stars(direction, 330.0, star_density * 1.6)) * star_energy * dark * clear;
				color += vec3(0.6, 0.66, 0.8) * milky_way(direction) * 0.045 * dark * clear * moonless;
			}
			color += sun_light * sun_disc_energy * smoothstep(cos(sun_size), cos(sun_size * 0.7), dot(direction, sun)) * sun_up * clear;
			// The moon's face: grey seas on it, and an edge that does not shimmer.
			float moon_face = smoothstep(cos(moon_size), cos(moon_size * 0.86), dot(direction, moon));
			float seas = 0.62 + 0.55 * texture(cloud_pattern, direction.xz * 9.0 + direction.y * 7.0).r;
			color += moon_color * 1.7 * seas * moon_face * moon_up * clear;
		}
		color = color * (1.0 - cloud.a * near) + cloud.rgb * near;
		if (grey > 0.0 && direction.y > 0.0) {
			// Under a closed cover one grey sheet hides the heaps, darker and lighter in broad folds.
			vec2 way = direction.xz / (direction.y + 0.2) * cloud_scale;
			float folds = texture(cloud_pattern, way * 0.8 + cloud_drift).r * 0.6 + texture(cloud_pattern, way * 2.3 + cloud_drift * 1.4 + 0.37).r * 0.4;
			vec3 sheet = mix(cloud_base * 1.12, cloud_sky, clamp(folds * 2.2 - 0.6, 0.0, 1.0));
			sheet = mix(overcast, sheet, near);
			color = mix(color, sheet, grey * grey * 0.85);
		}

		// Under the horizon, past where the land ends: haze first, as over any far country, and only
		// far below it the land as the sky's light finds it.
		vec3 haze = mix(horizon, overcast, grey * 0.9);
		vec3 ground = ground_color * (daylight * mix(vec3(1.0), sun_light, 0.3) + 0.01) * (1.0 - 0.5 * grey);
		vec3 under = AT_CUBEMAP_PASS ? ground : mix(haze * 0.94, ground, smoothstep(-0.12, -0.6, direction.y));
		color = mix(color, under, smoothstep(0.0, AT_CUBEMAP_PASS ? -0.12 : -0.02, direction.y));

		COLOR = color * energy;
	}
}

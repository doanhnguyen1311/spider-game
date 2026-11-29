shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.18, 0.21, 0.26, 1.0);
uniform vec4 trim_color : source_color = vec4(0.32, 0.36, 0.42, 1.0);
uniform vec4 window_color : source_color = vec4(0.06, 0.12, 0.20, 1.0);
uniform vec4 window_lit_color : source_color = vec4(1.0, 0.84, 0.56, 1.0);
uniform float night_glow_strength : hint_range(0.0, 3.0) = 0.65;
uniform float floors_per_meter = 0.30;
uniform float cols_per_meter = 0.45;
uniform float seed_offset = 0.0;
uniform float weather_wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_pos;
varying vec3 face_normal;
varying vec3 ray_local;
varying vec3 world_origin;

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

void vertex() {
	local_pos = VERTEX;
	face_normal = NORMAL;
	world_origin = MODEL_MATRIX[3].xyz;
	ray_local = VERTEX - (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

// Exit times for the first room boundary along each axis, in metres.
vec3 ray_box_intersection(vec3 origin, vec3 ray) {
	vec3 side = step(vec3(0.0), ray);
	return abs(side - origin) / max(abs(ray), vec3(0.00001));
}

void fragment() {
	vec3 n = normalize(face_normal);
	float glass = 0.0;
	float metal = 0.0;
	vec3 albedo = base_color.rgb;
	vec3 light = vec3(0.0);
	vec2 plane = local_pos.xz;
	if (abs(n.y) < 0.5) {
		vec3 horizontal = normalize(cross(vec3(0.0, 1.0, 0.0), n));
		plane = vec2(dot(local_pos, horizontal), local_pos.y);
		vec2 grid = plane * vec2(cols_per_meter, floors_per_meter);
		vec2 bay = fract(grid);
		vec2 pixel = clamp(fwidth(grid), vec2(0.002), vec2(0.09));
		vec2 border = min(bay, 1.0 - bay);
		vec2 opening = smoothstep(vec2(0.09, 0.15) - pixel, vec2(0.09, 0.15) + pixel, border);
		glass = opening.x * opening.y;
		metal = smoothstep(0.045, 0.065, border.x) * step(0.065, border.y);
		albedo = mix(albedo, trim_color.rgb, metal * 0.75);
		vec2 room_id = floor(grid) + world_origin.xz + n.xz * 29.0 + seed_offset;
		float occupancy = hash(room_id);
		float decor = hash(room_id.yx + 17.3);
		vec3 ray = normalize(ray_local);
		vec3 room_ray = vec3(dot(ray, horizontal) * cols_per_meter, ray.y * floors_per_meter,
				max(0.001, -dot(ray, n)) / mix(2.4, 4.8, decor));
		vec3 entry = vec3(bay, 0.0);
		vec3 exits = ray_box_intersection(entry, room_ray);
		float distance_inside = min(min(exits.x, exits.y), exits.z);
		vec3 hit = entry + distance_inside * room_ray;
		vec3 lamp = mix(window_lit_color.rgb, vec3(0.54, 0.77, 1.0), smoothstep(0.38, 0.66, decor));
		float illumination = smoothstep(0.47, 0.83, occupancy) * night_glow_strength;
		float surface = 0.52; // Plaster back wall.
		if (exits.y <= min(exits.x, exits.z)) {
			surface = room_ray.y > 0.0 ? 0.75 : 0.22;
			float fixture = step(0.26, hit.x) * step(hit.x, 0.74) * step(0.3, hit.z) * step(hit.z, 0.7);
			surface += fixture * step(0.0, room_ray.y) * 0.9;
		} else if (exits.x < exits.z) {
			surface = mix(0.31, 0.45, hit.y) * (0.78 + 0.22 * hit.z);
		} else {
			float panel = step(0.18, hit.x) * step(hit.x, 0.53) * step(0.29, hit.y) * step(hit.y, 0.56);
			surface *= 1.0 - 0.48 * panel;
		}
		float slat = smoothstep(0.28, 0.65, fract(bay.y * 13.0));
		float blinds = step(mix(0.42, 1.2, decor), bay.y) * slat;
		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
		vec3 interior = (window_color.rgb + lamp * illumination * 0.36) * surface;
		interior = mix(interior, trim_color.rgb * 0.62, blinds * 0.81);
		albedo = mix(albedo, mix(interior, window_color.rgb, fresnel * 0.92), glass);
		light = lamp * illumination * 0.26 * surface * glass * (1.0 - 0.85 * blinds) * (1.0 - fresnel);

		float street = 1.0 - smoothstep(0.0, 6.0, local_pos.y + world_origin.y);
		// BoxMesh UV.y is zero along the roofline of each setback.
		float roof = 1.0 - smoothstep(0.0, 0.045, UV.y);
		float stain = hash(vec2(floor(plane.x * 1.2), world_origin.y));
		albedo *= 1.0 - (1.0 - glass) * max(street, roof) * (0.1 + stain * 0.32);
	} else {
		vec2 joint = abs(fract(plane * 0.25 + 0.5) - 0.5);
		albedo *= mix(0.51, 0.78, smoothstep(0.001, 0.014, min(joint.x, joint.y)));
	}
	vec2 grit_id = floor(plane * 48.0);
	vec2 grit = vec2(hash(grit_id), hash(grit_id + 4.1)) - 0.5;
	float detail = 1.0 - smoothstep(0.005, 0.055, length(fwidth(plane)));
	float relief = detail * (1.0 - glass) * mix(0.17, 0.055, metal);
	NORMAL_MAP = vec3(0.5 + grit * relief, 1.0);
	ALBEDO = albedo * (1.0 + grit.x * relief) * mix(1.0, 0.73, weather_wetness * (1.0 - glass));
	ROUGHNESS = mix(mix(0.83 + grit.y * relief, 0.44, metal), 0.16, glass) * mix(1.0, 0.48, weather_wetness);
	METALLIC = mix(0.03, 0.66, metal * (1.0 - glass));
	SPECULAR = mix(0.35, 0.9, glass);
	EMISSION = light;
}

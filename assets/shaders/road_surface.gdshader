shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform bool sidewalk = false;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float chunk_size = 96.0;
uniform float road_half_width = 8.0;
varying vec3 world_pos;

float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 f = fract(p);
	vec2 i = floor(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1,0)), f.x), mix(hash(i + vec2(0,1)), hash(i + 1.0), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float damp = noise(p * 0.30) + 0.13 * noise(p * 0.98);
	float patch = noise(p * vec2(0.34, 0.12));
	float puddle = wetness * smoothstep(0.48, 0.74, damp);
	float grain = hash(floor(p * 63.0)) - 0.5;
	float pixel = clamp(length(fwidth(p)), 0.001, 0.18);
	float fine = 1.0 - smoothstep(0.008, 0.08, pixel);
	vec3 color;
	if (sidewalk) {
		vec2 tile = abs(fract(p / vec2(1.5, 2.4) + 0.5) - 0.5) * vec2(1.5, 2.4);
		float joint = smoothstep(0.008 - pixel, 0.014 + pixel, min(tile.x, tile.y));
		color = vec3(0.33, 0.31, 0.29) * (0.81 + 0.17 * patch + 0.13 * joint);
	} else {
		vec2 grid = abs(mod(p + chunk_size * 0.5, chunk_size) - chunk_size * 0.5);
		float across = min(grid.x, grid.y);
		float along = max(grid.x, grid.y);
		float seam = 1.0 - smoothstep(0.005, 0.022, abs(patch - 0.52));
		color = vec3(0.072, 0.079, 0.085) * (0.65 + 0.45 * patch - 0.24 * seam);
		float center = 1.0 - smoothstep(0.046 - pixel, 0.071 + pixel, abs(across - 0.14));
		float marking_zone = smoothstep(road_half_width + 3.6, road_half_width + 3.8, along);
		float dash = step(0.53, fract(along / 7.0)) * (1.0 - smoothstep(0.06 - pixel, 0.09 + pixel, abs(across - road_half_width * 0.52)));
		float crossing = (1.0 - smoothstep(1.25 - pixel, 1.39 + pixel, abs(along - road_half_width - 1.65))) * step(across, road_half_width - 0.42);
		float stripe = smoothstep(0.2 - pixel, 0.23 + pixel, abs(fract(across / 1.1 + 0.5) - 0.5));
		float wear = 0.62 + 0.35 * patch + fine * grain * 0.12;
		color = mix(color, vec3(0.83, 0.55, 0.11), center * marking_zone * wear);
		color = mix(color, vec3(0.72, 0.72, 0.66), max(crossing * stripe, dash * marking_zone) * wear);
	}
	ALBEDO = color * (1.0 + grain * fine * 0.31) * mix(1.0, 0.48, wetness * 0.45 + puddle * 0.55);
	ROUGHNESS = mix(0.88 + grain * fine * 0.13, 0.06 + 0.12 * patch, puddle);
	SPECULAR = mix(0.28, 0.92, puddle);
	NORMAL_MAP = vec3(0.5 + vec2(grain, hash(floor(p * 61.0) + 3.7) - 0.5) * fine * 0.20 * (1.0 - puddle), 1.0);
}

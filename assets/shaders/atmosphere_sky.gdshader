shader_type sky;

uniform vec4 sky_top : source_color = vec4(0.08, 0.16, 0.34, 1.0);
uniform vec4 sky_horizon : source_color = vec4(0.55, 0.62, 0.78, 1.0);
uniform vec4 cloud_color : source_color = vec4(0.72, 0.78, 0.88, 1.0);
uniform float cloud_density : hint_range(0.0, 1.0) = 0.22;
uniform vec3 disc_direction = vec3(0.2, 0.78, 0.12);
uniform vec4 disc_color : source_color = vec4(1.0, 0.72, 0.45, 1.0);
uniform float disc_energy = 1.0;
uniform float cloud_speed : hint_range(0.0, 2.0) = 0.008;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float cloud_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 local = fract(p);
	local = local * local * (3.0 - 2.0 * local);
	float a = hash21(cell);
	float b = hash21(cell + vec2(1.0, 0.0));
	float c = hash21(cell + vec2(0.0, 1.0));
	float d = hash21(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, local.x), mix(c, d, local.x), local.y);
}

void sky() {
	vec3 direction = normalize(EYEDIR);
	float horizon = smoothstep(-0.12, 0.52, direction.y);
	vec3 color = mix(sky_horizon.rgb, sky_top.rgb, horizon);
	vec2 cloud_uv = direction.xz / max(direction.y + 0.18, 0.18);
	cloud_uv = cloud_uv * 0.34 + vec2(TIME * cloud_speed, TIME * cloud_speed * 0.31);
	float clouds = smoothstep(0.58, 0.76, cloud_noise(cloud_uv) * 0.7 + cloud_noise(cloud_uv * 2.1) * 0.3);
	float cloud_mask = clouds * cloud_density * smoothstep(0.06, 0.42, direction.y);
	color = mix(color, cloud_color.rgb, cloud_mask);
	float angle = max(0.0, dot(direction, normalize(disc_direction)));
	float glow = 0.12 * pow(angle, 32.0) + 0.26 * pow(angle, 512.0);
	float disc = smoothstep(0.99992, 0.99998, angle);
	color += disc_color.rgb * (glow + disc) * disc_energy * (1.0 - cloud_mask);
	COLOR = color;
}

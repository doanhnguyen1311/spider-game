shader_type canvas_item;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float time_scale = 22.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float radial_streaks(float angle, float dist, float t_step, float density, float threshold) {
	float sector = floor((angle / 6.2831853 + 0.5) * density);
	float local_u = fract((angle / 6.2831853 + 0.5) * density) - 0.5;
	float h = hash12(vec2(sector, t_step));
	float h2 = hash12(vec2(sector + 71.3, t_step * 0.5 + 19.7));

	float active_line = step(threshold, h);
	float width = mix(0.08, 0.28, h2);
	float sharp_ray = 1.0 - smoothstep(width * 0.35, width, abs(local_u));

	float radial_shift = fract(dist * 1.4 - t_step * 0.17 + h2);
	float dash_mask = smoothstep(0.05, 0.35, radial_shift) * (1.0 - smoothstep(0.75, 0.98, radial_shift));
	return active_line * sharp_ray * mix(0.65, 1.0, dash_mask);
}

void fragment() {
	if (intensity <= 0.001) {
		COLOR = vec4(1.0, 1.0, 1.0, 0.0);
	} else {
		vec2 centered = UV - vec2(0.5);
		// Normalize so screen edges reach ~1.0 while corners reach ~1.41
		float dist = length(centered) * 2.0;

		// Keep center completely clear for crisp gameplay visibility
		float inner_clear = mix(0.74, 0.46, intensity);
		float edge_mask = smoothstep(inner_clear, inner_clear + 0.38, dist);
		edge_mask *= smoothstep(0.55, 1.15, dist);

		float angle = atan(centered.y, centered.x);
		float frame_a = floor(TIME * time_scale);
		float frame_b = floor(TIME * time_scale * 0.65 + 13.0);

		float layer_primary = radial_streaks(angle, dist, frame_a, 96.0, mix(0.84, 0.56, intensity));
		float layer_fine = radial_streaks(angle + 0.021, dist, frame_b, 168.0, mix(0.90, 0.66, intensity));

		float line_val = clamp(layer_primary * 0.85 + layer_fine * 0.55, 0.0, 1.0);
		float alpha = clamp(line_val * edge_mask * intensity * 0.85, 0.0, 0.92);
		COLOR = vec4(1.0, 1.0, 1.0, alpha);
	}
}
